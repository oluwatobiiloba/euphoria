import AppKit
import EuphoriaKit
import ServiceManagement

/// Follows the music, runs the controls, and tells the wallpaper what to show.
@MainActor @Observable
final class AppModel {
    private(set) var state = SharedState.read() ?? SharedState()
    /// Why nothing is playing, if there is something the person can do about it.
    private(set) var blockedApp: MusicApp?
    /// The app the controls go to, unless the music comes over AirPlay.
    private(set) var source = UserDefaults.standard.string(forKey: "source").flatMap(MusicApp.init)

    /// The chosen light, or nil to follow the time of day.
    var light: Light? = UserDefaults.standard.string(forKey: "light").flatMap(Light.init) {
        didSet {
            UserDefaults.standard.set(light?.rawValue, forKey: "light")
            followLight()
        }
    }

    /// The name of the person's own background, kept while they use the player's room.
    private(set) var ownPicture = UserDefaults.standard.string(forKey: "ownPicture") {
        didSet { UserDefaults.standard.set(ownPicture, forKey: "ownPicture") }
    }

    var usesOwnPicture: Bool {
        get { look.background != nil }
        set { look.background = newValue ? ownPicture : nil }
    }

    func setOwnPicture(_ picture: URL) throws {
        let name = try Backdrop.save(picture)
        ownPicture = name
        look.background = name
        Task { // once the wallpaper has moved on from the old one
            try? await Task.sleep(for: .seconds(3))
            Backdrop.removeAll(except: ownPicture)
        }
    }

    var hideItems = UserDefaults.standard.string(forKey: "hideItems").flatMap(HideItems.init) ?? .never {
        didSet {
            UserDefaults.standard.set(hideItems.rawValue, forKey: "hideItems")
            tidyDesktop(afterPause: false)
        }
    }

    private(set) var isWallpaperShowing = WallpaperPresence.isOnDesktop
    var isFollowingMusic: Bool { track != nil }

    private var loginItem = SMAppService.mainApp.status
    var opensAtLogin: Bool {
        get { loginItem == .enabled }
        set {
            do {
                if newValue { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            } catch {
                log.error("could not change open at login: \(error, privacy: .public)")
            }
            loginItem = SMAppService.mainApp.status
            // It was turned off in System Settings before, so it has to be turned on there.
            if newValue, loginItem == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
        }
    }

    private let desktopItems = DesktopItems()
    private var tidying: Task<Void, Never>?
    @ObservationIgnored private lazy var music = MusicRemote { [weak self] in Task { await self?.refresh() } }
    @ObservationIgnored private var airPlay: AirPlay?
    private var isAirPlay = false
    private var track: String?
    private var isLocked = false
    private var windows: [ControlWindow] = []
    private let lockScreen = LockScreenSpace()

    private var isReading = false
    private var isTurning = false
    /// After a command, the music app needs a moment before its answers can be trusted.
    private var quietUntil = Date.distantPast

    var look: Look {
        get { state.look }
        set {
            guard newValue != state.look else { return }
            let moved = newValue.player != state.look.player
            state.look = newValue
            publish()
            if moved { placeControls() }
        }
    }

    /// The player to show as the screen saver, or nil for the one on the desktop.
    var screenSaver: Player? {
        get { state.screenSaver }
        set {
            guard newValue != state.screenSaver else { return }
            state.screenSaver = newValue
            log.notice("screen saver: \(newValue?.rawValue ?? "same as desktop", privacy: .public)")
            publish()
        }
    }

    init() {
        state.playback = .nothing
        state.isScreenSaverOn = false
        state.look.light = light ?? .outside()
        publish()
        Task { await WallpaperRegistration.registerIfNeeded() }
        airPlay = AirPlay { [weak self] in Task { await self?.refresh() } }
        listen(to: .default, NSApplication.didFinishLaunchingNotification.rawValue) { $0.placeControls() }
        listen(to: .default, NSApplication.didChangeScreenParametersNotification.rawValue) { $0.placeControls() }
        // Nothing moves the wallpaper on without the app, so it shouldn't look as if it were still playing.
        listen(to: .default, NSApplication.willTerminateNotification.rawValue) {
            $0.state.playback = .nothing
            $0.state.isScreenSaverOn = true // nobody will say when it starts, so it has to be drawn as if it had
            $0.publish()
            $0.tidying?.cancel()
            $0.desktopItems.setHidden(false)
        }
        let system = DistributedNotificationCenter.default()
        listen(to: system, "com.apple.screenIsLocked") { $0.isLocked = true; $0.placeControls() }
        listen(to: system, "com.apple.screenIsUnlocked") { $0.isLocked = false; $0.placeControls() }
        listen(to: system, "com.apple.screensaver.didstart") { $0.setScreenSaver(isOn: true) }
        listen(to: system, "com.apple.screensaver.didstop") { $0.setScreenSaver(isOn: false) }
        // It can also be changed in System Settings.
        for moment in [NSMenu.didBeginTrackingNotification, NSApplication.didBecomeActiveNotification] {
            listen(to: .default, moment.rawValue) { $0.loginItem = SMAppService.mainApp.status }
        }
        observeSystemNotification(WallpaperPresence.changed) { [weak self] in self?.followWallpaper() }
        tidyDesktop()
        for app in MusicApp.allCases { listen(to: system, app.notification) { model in Task { await model.refresh() } } }
        Task { [weak self] in
            while let self {
                await refresh()
                followLight()
                // macOS may have written down the choice only after showing it.
                if isWallpaperShowing != WallpaperPresence.isOnDesktop { followWallpaper() }
                // Track changes arrive as notifications. This catches the rest, such as seeking inside the app.
                try? await Task.sleep(for: .seconds(state.playback.isPlaying ? 3 : 8))
            }
        }
    }

    private func followWallpaper() {
        isWallpaperShowing = WallpaperPresence.isOnDesktop
        placeControls()
        tidyDesktop()
    }

    private func followLight() { look.light = light ?? .outside() }

    // MARK: Following the music

    private func refresh() async {
        guard !isReading, !isTurning, Date.now > quietUntil else { return }
        isReading = true
        defer { isReading = false }

        // The last app used goes first, but one that is playing beats one that is paused.
        let running = MusicApp.allCases.filter(\.isRunning).sorted { a, b in a == source && b != source }
        var best: NowPlaying?, blocked: MusicApp?
        for app in running {
            do {
                guard let found = try await music.nowPlaying(in: app) else { continue }
                if best == nil || found.isPlaying && best?.isPlaying == false { best = found }
                if found.isPlaying { break }
            } catch MusicError.waitingForAnswer {
                continue
            } catch MusicError.notAllowed {
                blocked = app
            } catch {
                log.error("could not read \(app.name, privacy: .public): \(error, privacy: .public)")
            }
        }
        // If nothing is playing, what was shown last stays.
        if var song = airPlay?.now, best == nil || best?.isPlaying == false && (song.isPlaying || isAirPlay) {
            song.volume = await music.macVolume()
            best = song
        }
        guard !isTurning, Date.now > quietUntil else { return }
        blockedApp = best == nil ? blocked : nil
        guard let best else {
            track = nil
            isAirPlay = false
            var nothing = PlaybackState.nothing
            nothing.volume = state.playback.volume
            if state.playback.title != nothing.title || state.playback.isPlaying { update { $0 = nothing } }
            return
        }
        isAirPlay = best.source == .airPlay
        if case .app(let app) = best.source, source != app {
            source = app
            UserDefaults.standard.set(app.rawValue, forKey: "source")
        }
        let isNew = best.track != track
        update { playback in
            if isNew {
                playback.title = best.title
                playback.artist = best.artist
                playback.artwork = nil
            }
            playback.duration = best.duration
            playback.volume = best.volume ?? playback.volume
            // Answers lag by a varying moment. Following each one would make the reels and bars twitch.
            if isNew || playback.isPlaying != best.isPlaying || abs(playback.position(at: .now) - best.position) > 1.2 {
                playback.isPlaying = best.isPlaying
                playback.setPosition(best.position)
            }
        }
        if isNew {
            track = best.track
            Task { await loadArtwork(of: best) }
        }
    }

    private func loadArtwork(of playing: NowPlaying) async {
        // A song that is still loading may not have its artwork yet.
        var data: Data?
        for wait in [0, 0.5, 0.5, 1, 2, 5, 10] {
            try? await Task.sleep(for: .seconds(wait))
            guard playing.track == track else { return }
            data = if playing.source == .airPlay { airPlay?.artwork(for: playing) } else { await music.artwork(for: playing) }
            if data?.isEmpty == false { break }
        }
        guard playing.track == track else { return }
        guard let data, !data.isEmpty else { return log.notice("\(playing.source.name, privacy: .public) has no artwork for this track") }
        let folder = SharedState.folder, files = FileManager.default, name = "artwork-\(UUID().uuidString)"
        do {
            try data.write(to: folder.appending(path: name), options: .atomic)
            update { $0.artwork = name }
            for old in try files.contentsOfDirectory(atPath: folder.path) where old.hasPrefix("artwork-") && old != name {
                try files.removeItem(at: folder.appending(path: old))
            }
        } catch {
            log.error("could not save the artwork: \(error, privacy: .public)")
        }
    }

    // MARK: Controls

    func playPause() {
        if state.playback.duration > 0 { update { $0.togglePlaying() } }
        send(.playPause)
    }

    func skip(forward: Bool) { send(forward ? .next : .previous) }

    private func seek(to share: Double) {
        guard state.playback.duration > 0 else { return }
        let position = state.playback.duration * min(share, 0.995)
        update { $0.setPosition(position) }
        send(.seek(position))
    }

    private func setVolume(_ volume: Double) {
        update { $0.volume = min(1, max(0, volume)) }
        send(.setVolume(state.playback.volume))
    }

    private func handle(_ touch: Touch, on control: Control) {
        if case .turn = touch {} else { log.notice("\(control.label, privacy: .public), locked \(self.isLocked, privacy: .public)") }
        let playback = state.playback
        switch (control.kind, touch) {
        case (.playPause, _): playPause()
        case (.next, _): skip(forward: true)
        case (.previous, _): skip(forward: false)
        case (.volumeUp, _): setVolume(playback.volume + 0.1)
        case (.volumeDown, _): setVolume(playback.volume - 0.1)
        case (.jump(let share), _), (.seek, .choose(let share)): seek(to: share)
        case (.volumeKnob, .turn(let degrees)):
            isTurning = true
            update { $0.volume = min(1, max(0, $0.volume + degrees / 270)) }
        case (.volumeKnob, _):
            isTurning = false
            send(.setVolume(playback.volume))
        case (.positionKnob, .turn(let degrees)):
            guard playback.duration > 0 else { return }
            isTurning = true
            update { $0.setPosition(min($0.duration - 1, max(0, $0.position(at: .now) + degrees / 1080 * $0.duration))) }
        case (.positionKnob, _):
            isTurning = false
            if playback.duration > 0 { send(.seek(playback.position(at: .now))) }
        case (.seek, _): break
        }
    }

    private func send(_ command: MusicCommand) {
        if isAirPlay { return sendOverAirPlay(command) }
        // With nothing open, Play opens the app that was used last. The other buttons do nothing.
        let app = MusicApp.allCases.first { $0 == source && $0.isRunning } ?? MusicApp.allCases.first(where: \.isRunning)
        let target: MusicApp
        if let app { target = app }
        else if case .playPause = command { target = source ?? (MusicApp.spotify.isInstalled ? .spotify : .music) }
        else { return }
        quietUntil = .now + 0.6
        Task {
            do { try await music.send(command, to: target) }
            catch MusicError.waitingForAnswer {}
            catch MusicError.notAllowed { blockedApp = target }
            catch { log.error("\(target.name, privacy: .public) did not take the command: \(error, privacy: .public)") }
            try? await Task.sleep(for: .seconds(0.7))
            await refresh()
        }
    }

    /// The buttons go back to the device that is playing. The volume is this Mac's own, since the music plays here.
    private func sendOverAirPlay(_ command: MusicCommand) {
        quietUntil = .now + 0.6
        switch command {
        case .playPause: airPlay?.send(.toggle)
        case .next: airPlay?.send(.next)
        case .previous: airPlay?.send(.previous)
        case .seek(let position): airPlay?.send(.seek(position))
        case .setVolume(let volume):
            Task {
                do { try await music.setMacVolume(volume) }
                catch { log.error("could not set the Mac's volume: \(error, privacy: .public)") }
            }
        }
        Task {
            try? await Task.sleep(for: .seconds(0.7))
            await refresh()
        }
    }

    // MARK: Icons and widgets

    /// Hides or shows the desktop's icons and widgets as chosen, and only while the wallpaper is showing.
    /// They wait a little before coming back, so they don't flash between songs.
    private func tidyDesktop(afterPause: Bool = true) {
        let hide = isWallpaperShowing && (hideItems == .always || hideItems == .whilePlaying && state.playback.isPlaying)
        tidying?.cancel()
        guard !hide, afterPause else { return desktopItems.setHidden(hide) }
        tidying = Task {
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled { desktopItems.setHidden(false) }
        }
    }

    // MARK: Telling the wallpaper

    /// On a locked Mac the screen saver stays behind the password field, and its player can be used.
    private func setScreenSaver(isOn: Bool) {
        state.isScreenSaverOn = isOn
        publish()
        if state.look(forScreenSaver: true).player != look.player { placeControls() }
    }

    private func update(_ change: (inout PlaybackState) -> Void) {
        let old = state.playback
        change(&state.playback)
        if state.playback != old { publish() }
        if state.playback.isPlaying != old.isPlaying { tidyDesktop() }
    }

    private func publish() {
        do { try state.write() } catch { log.error("could not save the state: \(error, privacy: .public)") }
    }

    /// Puts an invisible window over each control, on every screen, while the wallpaper is showing.
    private func placeControls() {
        for window in windows { window.close() }
        windows = []
        guard isWallpaperShowing else { return }
        for screen in NSScreen.screens {
            for control in state.look(forScreenSaver: state.isScreenSaverOn).player.controls { // later ones go on top: the jog player's button is inside its wheel
                let window = ControlWindow(control, on: screen) { [weak self] in self?.handle($0, on: control) }
                window.orderFrontRegardless()
                windows.append(window)
            }
        }
        if isLocked { lockScreen?.hold(windows) }
        log.notice("placed \(self.windows.count, privacy: .public) controls, locked \(self.isLocked, privacy: .public)")
    }

    private func listen(to center: NotificationCenter, _ name: String, _ action: @escaping @MainActor (AppModel) -> Void) {
        center.addObserver(forName: Notification.Name(name), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { if let self { action(self) } }
        }
    }
}
