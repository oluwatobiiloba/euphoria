import EuphoriaKit
import Foundation
import IOSurface
import QuartzCore

/// Every place macOS is showing the wallpaper: each display, the lock screen, and the screen saver.
/// Each has its own scene. Everything here runs on one queue.
final class Surfaces: @unchecked Sendable {
    static let shared = Surfaces()

    private struct Surface {
        let context: CAContext
        let stage = CALayer()
        var size = CGSize(width: 1512, height: 982)
        var scale: CGFloat = 2
        var isActive = true
        var display: Int?
        /// macOS keeps one of these ready for the screen saver, next to the one on the desktop, or uses that one.
        var isForScreenSaver = false
        /// The lock screen is above every window, also the app's.
        var isLocked = false
        var scene: PlayerScene?
        var removal: DispatchWorkItem?
        var still: (picture: IOSurface, taken: Date)?

        func look(in state: SharedState) -> Look { state.look(on: display, forScreenSaver: isForScreenSaver) }
    }

    private let queue = DispatchQueue(label: "com.novacaneapp.Euphoria.surfaces")
    private var surfaces: [UUID: Surface] = [:]
    private var state = SharedState.read() ?? SharedState()
    private lazy var artwork = Artwork.image(for: state.playback)
    private var levels = Levels()
    private var sound = SoundSource()
    private var frame = 0
    private var lastFrame = Date.distantPast
    private var clock: (timer: DispatchSourceTimer, interval: TimeInterval)?
    private var pulse: AppPulse?

    /// macOS often lets go of a wallpaper and asks for it again a moment later. Waiting avoids a black flash.
    private let removalDelay: TimeInterval = 15

    // MARK: Requests from macOS

    func acquire(_ request: SurfaceRequest, reply: @escaping (UInt32?) -> Void) {
        queue.async { [self] in
            describe("acquire", request)
            if surfaces[request.id] == nil {
                guard let context = CAContext.remote(), context.contextId != 0 else {
                    log.error("could not create a surface")
                    return reply(nil)
                }
                surfaces[request.id] = Surface(context: context)
                commit { context.layer = surfaces[request.id]?.stage }
            }
            surfaces[request.id]?.removal?.cancel()
            surfaces[request.id]?.removal = nil
            apply(request)
            WallpaperPresence.announce(isShowing: true)
            reply(surfaces[request.id]?.context.contextId)
        }
    }

    func update(_ request: SurfaceRequest) {
        queue.async { [self] in
            describe("update", request)
            apply(request)
        }
    }

    func release(_ id: UUID) {
        queue.async { [self] in
            guard surfaces[id] != nil else { return }
            log.notice("release \(id.uuidString.prefix(4), privacy: .public)")
            let removal = DispatchWorkItem { [self] in
                surfaces.removeValue(forKey: id)?.context.invalidate()
                keepTime()
            }
            surfaces[id]?.removal?.cancel()
            surfaces[id]?.removal = removal
            queue.asyncAfter(deadline: .now() + removalDelay, execute: removal)
            WallpaperPresence.announce(isShowing: surfaces.values.contains { $0.removal == nil })
        }
    }

    /// macOS shows this still where it can't show the live scene, such as before anyone has logged in.
    /// It asks many times in a row, so one still serves for a second.
    func snapshot(_ id: UUID, reply: @escaping (IOSurface?) -> Void) {
        queue.async { [self] in
            guard let surface = surfaces[id], let scene = surface.scene else {
                log.error("snapshot of an unknown surface \(id.uuidString.prefix(4), privacy: .public)")
                return reply(nil)
            }
            if let still = surface.still, still.taken.timeIntervalSinceNow > -1 { return reply(still.picture) }
            var picture: IOSurface?
            // Parts that the app draws otherwise are brought up to date and into sight for this.
            commit { picture = scene.snapshot(at: Moment(state, levels: levels, artwork: artwork)) }
            surfaces[id]?.still = picture.map { ($0, .now) }
            reply(picture)
        }
    }

    // MARK: Following the app

    func stateChanged() {
        queue.async { [self] in
            guard let new = SharedState.read() else { return log.error("could not read the state file") }
            let old = state
            state = new
            if [old.playback.title, old.playback.artist, old.playback.artwork] != [new.playback.title, new.playback.artist, new.playback.artwork] {
                artwork = Artwork.image(for: new.playback)
            }
            for (id, surface) in surfaces where surface.scene?.look != surface.look(in: new) { buildScene(id) }
            drawFrame()
            keepTime()
        }
    }

    // MARK: Drawing

    private func apply(_ request: SurfaceRequest) {
        guard var surface = surfaces[request.id] else { return }
        let size = request.size ?? surface.size, scale = request.scale ?? surface.scale, wasLocked = surface.isLocked
        if let activity = request.activity { surface.isActive = activity == "active" }
        if let mode = request.mode {
            surface.isForScreenSaver = mode == "idle"
            surface.isLocked = mode == "locked"
        }
        surface.display = request.display ?? surface.display
        let isNew = surface.scene?.look != surface.look(in: state) || size != surface.size || scale != surface.scale
        surface.size = size
        surface.scale = scale
        surfaces[request.id] = surface
        if isNew {
            buildScene(request.id)
        } else if let scene = surface.scene, scene.isScreenSaver != surface.isForScreenSaver || wasLocked != surface.isLocked {
            scene.isScreenSaver = surface.isForScreenSaver
            drawFrame() // on a lock screen the parts are the wallpaper's again
        }
        keepTime()
    }

    /// Puts the chosen player on a surface, fading from the one before.
    private func buildScene(_ id: UUID) {
        guard let surface = surfaces[id] else { return }
        guard let scene = PlayerScene(look: surface.look(in: state), size: surface.size, scale: surface.scale) else { return log.error("could not build the scene") }
        let old = surface.scene
        scene.isScreenSaver = surface.isForScreenSaver
        scene.hidesParts = isDrawnByApp(surface)
        surfaces[id]?.scene = scene
        surfaces[id]?.still = nil
        commit {
            surface.stage.frame = CGRect(origin: .zero, size: surface.size)
            scene.show(Moment(state, levels: levels, artwork: artwork))
            surface.stage.addSublayer(scene.root)
            guard old != nil else { return }
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 0
            fade.duration = 0.45
            scene.root.add(fade, forKey: "fade")
        }
        guard let old else { return }
        queue.asyncAfter(deadline: .now() + 0.5) { [self] in commit { old.root.removeFromSuperlayer() } }
    }

    /// Whether windows leave any of its player free, as far as the app knows.
    private func isSeen(_ surface: Surface) -> Bool {
        surface.isActive && surface.display.map { state.unseen?.contains($0) != true } ?? true
    }

    /// Whether the app draws the player's parts over this surface itself, where each frame costs a third, so that only
    /// the photograph is left here. The app has to say so and show signs of life, and this has to be the desktop: its
    /// window isn't over a lock screen or a screen saver.
    private func isDrawnByApp(_ surface: Surface) -> Bool {
        guard !surface.isForScreenSaver, !surface.isLocked, !state.isScreenSaverOn, let display = surface.display, state.drawnByApp?.contains(display) == true else { return false }
        if pulse == nil { pulse = AppPulse() }
        return pulse?.isAlive() == true
    }

    /// When something other than the time has changed, it is drawn `everywhere`, so that nothing old comes into sight.
    private func drawFrame(everywhere: Bool = true) {
        let now = Date.now
        levels.follow(sound.sound(for: state, at: now), after: now.timeIntervalSince(lastFrame))
        lastFrame = now
        let moment = Moment(state, levels: levels, artwork: artwork, at: now)
        // A screen saver nobody is looking at only needs to stay roughly right.
        frame += 1
        let includesScreenSaver = state.isScreenSaverOn || frame % 10 == 0 || (clock?.interval ?? 1) > 0.1
        commit {
            for surface in surfaces.values { surface.scene?.hidesParts = isDrawnByApp(surface) }
            for surface in surfaces.values where (everywhere ? surface.isActive : isSeen(surface)) && (includesScreenSaver || !surface.isForScreenSaver) { surface.scene?.show(moment) }
        }
    }

    /// Draws 30 times a second while something turns or moves with the sound, or 20 times to save power. Draws about 3
    /// times while only the time and title change, and not at all while the music is paused or nobody can see it. A fire
    /// burns whether there is music or not, until it dies down. Everything moves in the same frame: it is the redrawing
    /// of the screen that costs power, however little of it has changed, and the cost rises with every frame a second.
    ///
    /// In Low Power Mode what moves fast stands still, and the slow pace is enough. Where the app draws the parts
    /// itself, nothing changes here at all.
    private func keepTime() {
        let ready = surfaces.values.filter(isSeen), visible = ready.filter { state.isScreenSaverOn || !$0.isForScreenSaver }
        let isPlaying = state.playback.isPlaying, moves = isPlaying && !state.isResting, frame = 1 / (state.savesPower == true ? 20.0 : 30)
        var interval: TimeInterval?
        if visible.contains(where: { $0.scene?.neverRests == true }) { interval = frame }
        else if moves, visible.contains(where: { $0.scene?.turns == true }) { interval = frame }
        else if visible.contains(where: { $0.scene?.followsSound == true }), moves || !levels.isSilent { interval = frame }
        else if visible.contains(where: { $0.scene?.isWandering == true }) { interval = 1.0 / 20 }
        else if ready.contains(where: { isPlaying && $0.scene?.hidesParts != true || $0.scene?.neverRests == true }) { interval = Moment.stepDuration }
        else if surfaces.values.contains(where: { $0.scene?.hidesParts == true }) { interval = AppPulse.interval } // only to notice if the app goes
        guard interval != clock?.interval else { return }
        clock?.timer.cancel()
        clock = nil
        guard let interval else { return }
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + interval, repeating: interval, leeway: .milliseconds(Int(interval * 100))) // a tenth, as Apple advises
        timer.setEventHandler { [self] in
            drawFrame(everywhere: false)
            keepTime() // what moves may have come to rest, or been taken over by the app, or handed back
        }
        clock = (timer, interval)
        timer.resume()
    }

    /// There is no run loop here to send layer changes to the window server, so each change is flushed by hand.
    private func commit(_ changes: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        changes()
        CATransaction.commit()
        CATransaction.flush()
    }

    private func describe(_ what: String, _ request: SurfaceRequest) {
        let size = request.size.map { "\(Int($0.width))x\(Int($0.height))@\(request.scale ?? 0)" } ?? "-"
        log.notice("\(what, privacy: .public) \(request.id.uuidString.prefix(4), privacy: .public) \(size, privacy: .public) display \(request.display ?? 0, privacy: .public) mode \(request.mode ?? "-", privacy: .public) activity \(request.activity ?? "-", privacy: .public)")
    }
}
