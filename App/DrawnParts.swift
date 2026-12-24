import AppKit
import EuphoriaKit

/// Draws the players' parts in windows just above the wallpaper: everything on a player that changes, from its meters
/// to its titles.
///
/// macOS makes every frame of a wallpaper cost about three times what the same frame costs in a window, however
/// little of it changes. So on the desktop the app draws the parts itself, and the wallpaper only shows the
/// photograph and changes nothing (`SharedState.drawnByApp`). The parts are where the wallpaper would draw them, to
/// the pixel: both make them with `PlayerScene`.
///
/// What needs many frames a second only gets them while someone can see it. If windows cover all of that, titles and
/// times go on at their slow pace, and if they cover the whole player, nothing is drawn.
@MainActor
final class DrawnParts {
    private var windows: [PartsWindow] = []
    private var state = SharedState()
    private var artwork: (track: [String?], picture: CGImage)?
    private var levels = Levels()
    private var sound = SoundSource()
    private var lastFrame = Date.distantPast
    private var clock: (timer: Timer, interval: TimeInterval)?
    /// Beats while there are windows, whatever else the app is waiting for.
    private var heart: Timer?
    /// Without it the wallpaper wouldn't know that the app is still there, and would draw everything itself.
    private let pulse = AppPulse(writes: true)
    /// Called when the parts turn out to be hidden behind the wallpaper, so that it has to draw them after all.
    var lost: (@MainActor () -> Void)?
    private var isLost = false
    private var doubt: Task<Void, Never>?

    var isAsleep = false {
        didSet { if isAsleep != oldValue { keepTime() } }
    }

    /// Shows the parts on these screens as the state says they look, and returns the displays where it does. This
    /// comes before the state is written, so that they are there before the wallpaper leaves them out. Windows that are
    /// no longer wanted stay for a moment, until the wallpaper has taken over again.
    func follow(_ new: SharedState, on screens: [NSScreen]) -> Set<Int> {
        state = new
        guard let pulse else { return [] }
        var kept: [PartsWindow] = []
        for screen in isLost ? [] : screens {
            guard let display = screen.displayNumber else { continue }
            let key = PartsWindow.Key(display: display, frame: screen.frame, scale: screen.backingScaleFactor, look: new.look(on: display, forScreenSaver: false))
            if let same = windows.first(where: { $0.key == key }) {
                kept.append(same)
            } else if let window = PartsWindow(key, on: screen, sightChanged: { [weak self] in self?.keepTime() }) {
                // A player that changes its look fades in, as the wallpaper under it does.
                let isChange = windows.contains { $0.key.display == display }
                window.alphaValue = isChange ? 0 : 1
                window.show()
                if isChange {
                    NSAnimationContext.runAnimationGroup { fade in
                        fade.duration = 0.45
                        window.animator().alphaValue = 1
                    }
                }
                kept.append(window)
            }
        }
        let gone = windows.filter { old in !kept.contains { $0 === old } }
        windows = kept
        for window in gone {
            // Two copies of a player's parts must never be seen together for long: their times and titles would lie
            // one over the other. A window whose player has changed fades out as the new one fades in. One that hands
            // its parts back only stays until the wallpaper, which is told next, has drawn them.
            let isChange = kept.contains { $0.key.display == window.key.display }
            if isChange {
                NSAnimationContext.runAnimationGroup { fade in
                    fade.duration = 0.45
                    window.animator().alphaValue = 0
                }
            }
            Task {
                try? await Task.sleep(for: .seconds(isChange ? 0.5 : 0.3))
                window.closeAll()
            }
        }
        if windows.isEmpty {
            heart?.invalidate()
            heart = nil
        } else if heart == nil {
            let timer = Timer(timeInterval: AppPulse.interval / 2, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.beat() } }
            timer.tolerance = 1
            RunLoop.main.add(timer, forMode: .common)
            heart = timer
        }
        pulse.beat()
        draw(everywhere: true)
        keepTime()
        return Set(kept.map(\.key.display))
    }

    /// A sign of life for the wallpaper, for while nothing is drawn.
    func beat() { pulse?.beat() }

    /// Someone can see the player, but macOS says that this window of its parts is covered.
    private func isBehindWallpaper(_ window: PartsWindow) -> Bool { isSeen(window) && !window.occlusionState.contains(.visible) }

    /// A player must never be left without its parts. macOS 27 shows wallpapers under these windows. If another macOS
    /// shows them above, the parts can't be seen while the player can, and the wallpaper has to draw them, as it did before.
    private func checkSight() {
        guard windows.contains(where: isBehindWallpaper) else {
            doubt?.cancel()
            return doubt = nil
        }
        guard doubt == nil, !isLost else { return }
        doubt = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3)) // what is seen changes in steps while windows and desktops move
            guard !Task.isCancelled, let self else { return }
            doubt = nil
            guard windows.contains(where: isBehindWallpaper) else { return }
            isLost = true
            log.error("the players' parts can't be seen over the wallpaper, so the wallpaper draws them")
            lost?()
        }
    }

    /// Whether anyone can see any of the player.
    private func isSeen(_ window: PartsWindow) -> Bool { !isAsleep && state.unseen?.contains(window.key.display) != true }

    /// Whether something that needs many frames a second is moving where someone can see it.
    private func wantsFrames(_ window: PartsWindow) -> Bool {
        guard isSeen(window), window.sights.contains(where: \.isSeen) else { return false }
        let scene = window.scene, moves = state.playback.isPlaying && !state.isResting
        return scene.neverRests || moves && scene.turns || scene.followsSound && (moves || !levels.isSilent)
    }

    /// When something other than the time has changed, it is drawn `everywhere`, so that nothing old comes into sight.
    private func draw(everywhere: Bool = false) {
        guard !windows.isEmpty else { return }
        let now = Date.now, track = [state.playback.title, state.playback.artist, state.playback.artwork]
        if artwork?.track != track { artwork = (track, Artwork.image(for: state.playback)) }
        guard let picture = artwork?.picture else { return }
        levels.follow(sound.sound(for: state, at: now), after: now.timeIntervalSince(lastFrame))
        lastFrame = now
        let moment = Moment(state, levels: levels, artwork: picture, at: now), step = Int(now.timeIntervalSinceReferenceDate / Moment.stepDuration)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        // Titles and times only move on with each step.
        for window in windows where everywhere || wantsFrames(window) || isSeen(window) && window.step != step {
            window.scene.show(moment)
            window.step = step
        }
        CATransaction.commit()
        pulse?.beat(at: now)
    }

    /// 30 times a second while something turns, moves with the sound or burns where someone can see it, or 20 times to
    /// save power. About 3 times while only the time and title change, and not at all while the music is paused or
    /// nobody can see the player.
    private func keepTime() {
        checkSight()
        var interval: TimeInterval?
        if windows.contains(where: wantsFrames) { interval = 1 / (state.savesPower == true ? 20.0 : 30) }
        else if state.playback.isPlaying, windows.contains(where: isSeen) { interval = Moment.stepDuration }
        guard interval != clock?.interval else { return }
        clock?.timer.invalidate()
        clock = nil
        guard let interval else { return }
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.draw()
                self?.keepTime() // until everything has come to rest
            }
        }
        timer.tolerance = interval / 10
        RunLoop.main.add(timer, forMode: .common)
        clock = (timer, interval)
        draw() // what comes back into sight is right at once
    }
}

/// One display's parts. It lies above the wallpaper and under the desktop's icons and widgets, and clicks go through it.
private final class PartsWindow: NSPanel {
    /// What it was made for. Anything else needs a new one.
    struct Key: Equatable {
        let display: Int, frame: CGRect, scale: CGFloat, look: Look
    }

    let key: Key
    let scene: PlayerScene
    /// One over each place where something needs many frames a second, to learn from macOS whether anyone can see it.
    private(set) var sights: [SightWindow] = []
    /// The step of titles and times that it shows.
    var step = 0
    private var observer: (any NSObjectProtocol)?

    init?(_ key: Key, on screen: NSScreen, sightChanged: @escaping @MainActor () -> Void) {
        guard let scene = PlayerScene(look: key.look, size: key.frame.size, scale: key.scale, drawing: .parts) else { return nil }
        self.key = key
        self.scene = scene
        super.init(contentRect: key.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        setFrame(key.frame, display: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isReleasedWhenClosed = false
        ignoresMouseEvents = true
        setAccessibilityElement(false)
        // The level of a desktop picture. macOS shows wallpapers one below it.
        level = NSWindow.Level(Int(CGWindowLevelForKey(.desktopWindow)))
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        let view = NSView(frame: CGRect(origin: .zero, size: key.frame.size))
        view.wantsLayer = true
        contentView = view
        view.layer?.addSublayer(scene.root)
        sights = Self.together(scene.fastAreas).map { SightWindow(over: $0, on: screen, changed: sightChanged) }
        observer = NotificationCenter.default.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: self, queue: .main) { _ in
            MainActor.assumeIsolated(sightChanged)
        }
    }

    func show() {
        orderFrontRegardless()
        for sight in sights { sight.orderFrontRegardless() }
    }

    func closeAll() {
        for sight in sights { sight.close() }
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        close()
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    /// Parts that are close to each other share a window.
    static func together(_ areas: [CGRect]) -> [CGRect] {
        var all = areas
        while let (a, b) = all.indices.lazy.flatMap({ a in all.indices.lazy.filter { a < $0 }.map { (a, $0) } }).first(where: { all[$0].insetBy(dx: -24, dy: -24).intersects(all[$1]) }) {
            all[a] = all[a].union(all[b])
            all.remove(at: b)
        }
        return all
    }
}
