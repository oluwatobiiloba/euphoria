import AppKit
import EuphoriaKit
import ServiceManagement

/// Follows the music, runs the controls, and tells the wallpaper what to show.
@MainActor @Observable
final class AppModel {
    static let shared = AppModel()

    private(set) var state = SharedState.read() ?? SharedState()
    /// Why nothing is playing, if there is something the person can do about it.
    private(set) var blockedApp: MusicApp?
    /// The music app the controls go to, unless `macApp` is set.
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
        let name = try Backdrop.save(picture), stoodInPicture = standsInPicture
        search?.cancel()
        finder = nil
        search = nil
        placing = nil
        ownPicture = name
        lastStand = nil
        var new = look
        new.background = name
        new.stand = nil // it was in the old picture
        look = new
        if stoodInPicture { lookForFurniture() }
        tidyPictures()
    }

    // MARK: Standing in the person's own picture

    /// What is being done to find a place for the players in the picture.
    enum Placing: Equatable {
        /// macOS is getting what it needs for this, which it does once.
        case fetching
        case looking
        /// The person is asked to click a place. `isUnsure` if that is because nothing was found that is sure to be right.
        case choosing(isUnsure: Bool)
    }

    private(set) var placing: Placing?
    /// The furniture in the picture, for the person to choose from.
    private(set) var furniture: [FurnitureFinder.Find] = []
    @ObservationIgnored private var finder: FurnitureFinder?
    @ObservationIgnored private var search: Task<Void, Never>?

    /// Remembered for when the person comes back from the players' own tables.
    private var lastStand: Stand? {
        get { UserDefaults.standard.data(forKey: "stand").flatMap { try? JSONDecoder().decode(Stand.self, from: $0) } }
        set { UserDefaults.standard.set(newValue.flatMap { try? JSONEncoder().encode($0) }, forKey: "stand") }
    }

    /// Whether the players stand on something in the person's own picture, and not on their own tables in front of it.
    var standsInPicture: Bool {
        get { look.stand != nil || placing != nil }
        set {
            guard newValue != standsInPicture else { return }
            search?.cancel()
            placing = nil
            guard newValue else { return look.stand = nil }
            if let lastStand { look.stand = lastStand } else { lookForFurniture() }
        }
    }

    /// Puts the players on the best furniture in the picture, or asks where if none is sure to be right.
    private func lookForFurniture() {
        find { model, finder, size in
            let all = await finder.all()
            guard !Task.isCancelled else { return }
            model.furniture = all
            guard let best = all.first, best.isSure, let furniture = best.furniture else { return model.placing = .choosing(isUnsure: true) }
            let spots = await Self.spots(on: furniture, near: nil, in: size, for: model.players)
            guard !Task.isCancelled else { return }
            if spots.isEmpty { model.placing = .choosing(isUnsure: true) } else { model.stand(spots, on: furniture) }
        }
    }

    /// Lets the person click a place.
    func choosePlace() {
        placing = .choosing(isUnsure: false)
        guard furniture.isEmpty else { return }
        find(showing: nil) { model, finder, _ in
            let all = await finder.all()
            if !Task.isCancelled { model.furniture = all }
        }
    }

    func stopChoosing() {
        search?.cancel()
        placing = nil
    }

    /// Lets go of what was only needed while the window was open.
    func finishPlacing() {
        stopChoosing()
        search = nil
        finder = nil
        furniture = []
    }

    /// Puts the players at a point the person clicked, from 0 to 1 across and down the picture.
    func stand(at point: CGPoint) {
        find { model, finder, size in
            let player = model.look.player
            switch await finder.place(at: point) {
            case .furniture(let furniture):
                var spots = await Self.spots(on: furniture, near: point.x, in: size, for: model.players)
                if spots[player] == nil { spots[player] = furniture.spotAnyway(for: player, near: point.x, in: size) }
                if !Task.isCancelled { model.stand(spots, on: furniture) }
            case .point(let width):
                let players = model.players.filter(\.canChangeTables)
                if !Task.isCancelled { model.stand(Dictionary(uniqueKeysWithValues: players.map { ($0, .byHand($0, at: point, width: width, in: size)) }), on: nil) }
            case .ground: // only for this player: most don't belong on the floor
                if !Task.isCancelled { model.set(.byHand(player, at: point, in: size)) }
            }
        }
    }

    private nonisolated static func spots(on furniture: Furniture, near x: Double?, in size: CGSize, for players: [Player]) async -> [Player: Spot] {
        await withTaskGroup { group in
            for player in players { group.addTask { (player, furniture.spot(for: player, near: x, in: size)) } }
            return await group.reduce(into: [:]) { $0[$1.0] = $1.1 }
        }
    }

    private func find(showing: Placing? = .looking, _ work: @escaping @MainActor (AppModel, FurnitureFinder, CGSize) async -> Void) {
        guard let ownPicture, let picture = Backdrop.picture(named: ownPicture) else { return }
        search?.cancel()
        let finder = finder ?? FurnitureFinder(picture), size = CGSize(width: picture.width, height: picture.height)
        if self.finder == nil { furniture = [] }
        self.finder = finder
        if let showing { placing = showing }
        search = Task { [weak self] in
            await finder.prepare { await MainActor.run { if showing != nil { self?.placing = .fetching } } }
            guard let self, !Task.isCancelled else { return }
            if let showing { placing = showing }
            await work(self, finder, size)
        }
    }

    private func stand(_ spots: [Player: Spot], on furniture: Furniture?) {
        placing = nil
        var stand = Stand(spots)
        do { stand.outline = try furniture.map { try Backdrop.save($0.outline) } } catch { log.error("could not save the outline: \(error, privacy: .public)") }
        lastStand = stand
        look.stand = stand
        tidyPictures()
    }

    /// Moves the player on show.
    func set(_ spot: Spot) {
        placing = nil
        var stand = look.stand ?? Stand()
        stand[look.player] = spot
        lastStand = stand
        look.stand = stand
    }

    private func tidyPictures() {
        Task { // once the wallpaper has moved on from the old ones
            try? await Task.sleep(for: .seconds(3))
            Backdrop.removeAll(except: Set([ownPicture, look.stand?.outline, lastStand?.outline].compactMap { $0 }))
        }
    }

    /// Whether to follow a browser, a podcast app and so on, and not only the music apps and AirPlay.
    var followsAnyApp = UserDefaults.standard.object(forKey: "followsAnyApp") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(followsAnyApp, forKey: "followsAnyApp")
            Task { await refresh() }
        }
    }

    /// Whether the players' own buttons make a noise.
    var makesSounds = UserDefaults.standard.object(forKey: "makesSounds") as? Bool ?? true {
        didSet { UserDefaults.standard.set(makesSounds, forKey: "makesSounds") }
    }

    /// Whether the meters move with the real sound of the app that plays, which macOS asks the person about.
    var followsRealSound = UserDefaults.standard.bool(forKey: "followsRealSound") {
        didSet {
            UserDefaults.standard.set(followsRealSound, forKey: "followsRealSound")
            state.hasRealSound = followsRealSound
            publish()
            followSound()
            if !followsRealSound { HeardSong.forgetAll() }
        }
    }

    /// Why the meters can't follow the real sound, if they can't.
    private(set) var hearing = SoundFollower.Hearing.fine
    /// The name of the app or device that plays.
    private(set) var sourceName = ""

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

    private let sounds = PlayerSounds()
    private let desktopItems = DesktopItems()
    private var tidying: Task<Void, Never>?
    @ObservationIgnored private lazy var music = MusicRemote { [weak self] in Task { await self?.refresh() } }
    @ObservationIgnored private var mac: MacNowPlaying?
    @ObservationIgnored private var sound: SoundFollower?
    private var areScreensAsleep = false
    /// The app the controls go to if only macOS tells about it.
    private var macApp: String?
    private var track: String?
    /// The last cover Apple Music itself gave, and the album it was for.
    private var lastMusicArtwork: (picture: Data, album: String)?
    private var isLocked = false
    private var windows: [ControlWindow] = []
    private var sights: [SightWindow] = []
    /// Where the displays were when the controls were placed.
    private var places: [Place] = []
    @ObservationIgnored private var hiding: Task<Void, Never>?
    @ObservationIgnored private lazy var power = PowerWatch { [weak self] in self?.followPower() }
    private let lockScreen = LockScreenSpace()
    /// The players' parts, drawn by the app itself in windows over the wallpaper, where that costs a third.
    @ObservationIgnored private let parts = DrawnParts()
    @ObservationIgnored private var dying: Task<Void, Never>?
    /// Windows can only be opened once the app has started, and shouldn't be while it ends.
    @ObservationIgnored private var canDraw = false
    /// For comparing what each saves, two switches that are on unless turned off from Terminal, and take effect within
    /// seconds: `defaults write com.novacaneapp.Euphoria drawsParts -bool false` leaves everything to the wallpaper, and
    /// `restsInLowPowerMode -bool false` lets the fast parts move in Low Power Mode.
    private var drawsParts: Bool { UserDefaults.standard.object(forKey: "drawsParts") as? Bool ?? true }
    private var rests: Bool { power.isLowPower && UserDefaults.standard.object(forKey: "restsInLowPowerMode") as? Bool ?? true }

    private var isReading = false
    private var isTurning = false
    /// After a command, the music app needs a moment before its answers can be trusted.
    private var quietUntil = Date.distantPast

    var look: Look {
        get { state.look }
        set {
            guard newValue != state.look else { return }
            let moved = newValue.player != state.look.player || newValue.stand != state.look.stand || newValue.background != state.look.background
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

    // MARK: The players there are

    /// Those inside Euphoria, and then those the person has added.
    private(set) var players = Player.builtIn + SceneLibrary.added()

    /// A scene was added, replaced by a newer one, or removed. One that is on show changes at once, and whatever showed one
    /// that is gone shows the Boombox, or the main player if it had a choice of its own.
    func scenesChanged(_ changed: Player) {
        players = Player.builtIn + SceneLibrary.added()
        let isShown = state.look.player == changed || state.screenSaver == changed || state.displays?.values.contains(changed) == true
        if !changed.isThere {
            if state.screenSaver == changed { state.screenSaver = nil }
            if state.look.player == changed { state.look.player = .fallback }
        }
        if isShown {
            state.look.edition = (state.look.edition ?? 0) + 1
            publish()
        }
        followDisplays() // one of them may have had this scene, or have it back
        EuphoriaShortcuts.updateAppShortcutParameters()
    }

    @ObservationIgnored private(set) lazy var gallery = SceneGallery { [weak self] in self?.scenesChanged($0) }

    func removeScene(_ player: Player) {
        do { try SceneLibrary.remove(player) } catch { log.error("could not remove \(player.rawValue, privacy: .public): \(error, privacy: .public)") }
        scenesChanged(player)
    }

    // MARK: Players for a display, a time of day, or a Focus

    struct Display: Identifiable, Hashable {
        /// Stays the same when it is connected again, unlike its number.
        let id: String
        let number: Int
        let name: String
    }

    private(set) var displays: [Display] = []
    private var displayPlayers = UserDefaults.standard.dictionary(forKey: "displayPlayers") as? [String: String] ?? [:]
    private var dayPlayers = UserDefaults.standard.dictionary(forKey: "dayPlayers") as? [String: String] ?? [:]

    /// The player of one display, or nil for the main one.
    subscript(playerOn display: Display) -> Player? {
        get { displayPlayers[display.id].flatMap(Player.ifThere) }
        set {
            displayPlayers[display.id] = newValue?.rawValue
            UserDefaults.standard.set(displayPlayers, forKey: "displayPlayers")
            followDisplays()
        }
    }

    /// The player to change to when a part of the day begins, or nil to leave it.
    subscript(playerIn part: DayPart) -> Player? {
        get { dayPlayers[part.rawValue].flatMap(Player.ifThere) }
        set {
            dayPlayers[part.rawValue] = newValue?.rawValue
            UserDefaults.standard.set(dayPlayers, forKey: "dayPlayers")
            if let newValue, part == DayPart.current().part { choose(newValue) }
        }
    }

    /// The player for as long as a Focus is on. The one from before comes back after it.
    var focusPlayer: Player? {
        didSet {
            let key = "playerBeforeFocus", before = UserDefaults.standard.string(forKey: key).map { Player($0).orFallback }
            if let focusPlayer {
                if before == nil { UserDefaults.standard.set(look.player.rawValue, forKey: key) }
                look.player = focusPlayer
            } else if let before {
                UserDefaults.standard.removeObject(forKey: key)
                look.player = before
            }
        }
    }

    /// Changes the player, or, during a Focus with its own player, the one to come back to.
    private func choose(_ player: Player) {
        let key = "playerBeforeFocus"
        if UserDefaults.standard.string(forKey: key) == nil { look.player = player } else { UserDefaults.standard.set(player.rawValue, forKey: key) }
    }

    /// Only when a part of the day begins, so that a player picked by hand stays until the next one.
    private func followDay() {
        let now = DayPart.current(), key = "dayPartBegan"
        guard UserDefaults.standard.object(forKey: key) as? Date != now.began else { return }
        UserDefaults.standard.set(now.began, forKey: key)
        if let player = self[playerIn: now.part] { choose(player) }
    }

    /// macOS also sends its notice when nothing about the displays has changed that matters here, such as how bright
    /// they can get, and that can be several times a minute. Placing the controls again would lose a click on one.
    private func checkDisplays() {
        if places != NSScreen.screens.map(Place.init) { followDisplays() }
    }

    private struct Place: Equatable {
        let number: Int?, frame: CGRect, scale: CGFloat

        init(_ screen: NSScreen) { (number, frame, scale) = (screen.displayNumber, screen.frame, screen.backingScaleFactor) }
    }

    private func followDisplays() {
        places = NSScreen.screens.map(Place.init)
        displays = NSScreen.screens.compactMap { screen in
            guard let number = screen.displayNumber, let id = CGDisplayCreateUUIDFromDisplayID(UInt32(number))?.takeRetainedValue() else { return nil }
            return Display(id: CFUUIDCreateString(nil, id) as String, number: number, name: screen.localizedName)
        }
        let own = displays.reduce(into: [Int: Player]()) { $0[$1.number] = self[playerOn: $1] }
        if own != state.displays ?? [:] {
            state.displays = own
            publish()
        }
        placeControls()
    }

    private init() {
        SceneLibrary.tidy()
        state.playback = .nothing
        state.isScreenSaverOn = false
        state.look.player = state.look.player.orFallback // its scene may have been removed by hand
        if state.screenSaver?.isThere == false { state.screenSaver = nil }
        state.look.light = light ?? .outside()
        state.hasRealSound = followsRealSound
        state.savesPower = power.savesPower
        state.rests = rests
        state.fireIsDown = nil
        state.unseen = nil
        publish()
        followFire()
        parts.lost = { [weak self] in self?.placeParts() }
        Task { await WallpaperRegistration.registerIfNeeded() }
        // A Focus may have begun or ended while Euphoria was closed.
        Task { focusPlayer = (try? await PlayerDuringFocus.current.player?.player).flatMap { $0.isThere ? $0 : nil } }
        mac = MacNowPlaying { [weak self] in Task { await self?.refresh() } }
        listen(to: .default, NSApplication.didFinishLaunchingNotification.rawValue) {
            $0.canDraw = true
            $0.followDisplays()
        }
        listen(to: .default, NSApplication.didChangeScreenParametersNotification.rawValue) { $0.checkDisplays() }
        // Nothing moves the wallpaper on without the app, so it shouldn't look as if it were still playing.
        listen(to: .default, NSApplication.willTerminateNotification.rawValue) {
            $0.state.playback = .nothing
            $0.state.isScreenSaverOn = true // nobody will say when it starts, so it has to be drawn as if it had
            $0.state.unseen = nil
            $0.canDraw = false // the wallpaper draws everything again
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
        let workspace = NSWorkspace.shared.notificationCenter
        listen(to: workspace, NSWorkspace.screensDidSleepNotification.rawValue) { $0.areScreensAsleep = true; $0.parts.isAsleep = true; $0.followSight(); $0.followSound() }
        listen(to: workspace, NSWorkspace.screensDidWakeNotification.rawValue) { $0.areScreensAsleep = false; $0.parts.isAsleep = false; $0.followSight(); $0.followSound() }
        observeSystemNotification(WallpaperPresence.changed) { [weak self] in self?.followWallpaper() }
        tidyDesktop()
        for app in MusicApp.allCases { listen(to: system, app.notification) { model in Task { await model.refresh() } } }
        Task { [weak self] in
            while let self {
                await refresh()
                followLight()
                followDay()
                parts.beat()
                // The switches for comparing may have been turned.
                if state.rests != rests { followPower() }
                placeParts()
                // macOS may have written down the choice only after showing it.
                if isWallpaperShowing != WallpaperPresence.isOnDesktop { followWallpaper() }
                // Track changes arrive as notifications. This catches the rest, such as seeking inside the app.
                let isWatched = state.playback.isPlaying && isWallpaperShowing && !unseenDisplays.isSuperset(of: sights.compactMap(\.display))
                try? await Task.sleep(for: .seconds(isWatched ? 3 : 8), tolerance: .seconds(1))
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
        var best: NowPlaying?, blocked: MusicApp?, answered: Set<String> = []
        for app in running {
            do {
                let answer = try await music.nowPlaying(in: app)
                answered.insert(app.rawValue)
                guard let found = answer else { continue }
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
        // macOS also tells about a music app that can't be asked, because the person hasn't allowed it.
        // If nothing is playing, what was shown last stays.
        if var song = mac?.song(last: macApp, anyApp: followsAnyApp, except: answered),
           best == nil || best?.isPlaying == false && (song.isPlaying || macApp == song.source.macApp) {
            song.volume = await music.macVolume()
            best = song
        }
        guard !isTurning, Date.now > quietUntil else { return }
        blockedApp = best == nil ? blocked : nil
        guard let best else {
            track = nil
            macApp = nil
            var nothing = PlaybackState.nothing
            nothing.volume = state.playback.volume
            if state.playback.title != nothing.title || state.playback.isPlaying { update { $0 = nothing } }
            followSound()
            return
        }
        switch best.source {
        case .mac(let app, _): macApp = app
        case .app(let app):
            macApp = nil
            if source != app {
                source = app
                UserDefaults.standard.set(app.rawValue, forKey: "source")
            }
        }
        let isNew = best.track != track
        track = best.track
        sourceName = best.source.name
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
        followSound()
        if isNew { Task { await loadArtwork(of: best) } }
    }

    private func loadArtwork(of playing: NowPlaying) async {
        // A song that is still loading may not have its artwork yet.
        var data: Data?
        for (attempt, wait) in [0, 0.5, 0.5, 1, 2, 5, 10].enumerated() {
            try? await Task.sleep(for: .seconds(wait))
            guard playing.track == track else { return }
            data = switch playing.source {
            case .mac: mac?.artwork(for: playing)
            case .app(.spotify): await music.artwork(for: playing)
            case .app(.music): await musicArtwork(for: playing, macOSOnly: attempt < 3)
            }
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

    /// For a song that is streamed, Apple Music can go on answering with the cover of the one before for as long as it
    /// plays. macOS has the right one, so Apple Music is only asked if macOS has none. For a song in the library it is
    /// the other way round: Apple Music has the right one, and macOS may only have a grey note.
    private func musicArtwork(for playing: NowPlaying, macOSOnly: Bool) async -> Data? {
        if playing.isStreamed {
            if let picture = mac?.artwork(for: playing), !picture.isEmpty { return picture }
            if macOSOnly, mac?.isFollowing == true { return nil }
        }
        guard let picture = await music.artwork(for: playing), !picture.isEmpty else { return nil }
        // The same picture for another album is left over. A drawn sleeve is better than the wrong cover.
        if playing.isStreamed, let last = lastMusicArtwork, last.picture == picture, last.album != playing.album { return nil }
        lastMusicArtwork = (picture, playing.album)
        return picture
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

    private func handle(_ touch: Touch, on control: Control, of player: Player) {
        if case .turn = touch {} else { log.notice("\(control.label, privacy: .public), locked \(self.isLocked, privacy: .public)") }
        let playback = state.playback
        if makesSounds, touch.isDone { sounds.play(for: control.kind, on: player, wasPlaying: playback.isPlaying) }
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
        if let macApp { return send(command, throughMacOSTo: macApp) }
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

    /// The buttons go to the app or device that is playing. The volume is this Mac's own, since the music plays here.
    private func send(_ command: MusicCommand, throughMacOSTo app: String) {
        quietUntil = .now + 0.6
        switch command {
        case .playPause: mac?.send(.toggle, to: app)
        case .next: mac?.send(.next, to: app)
        case .previous: mac?.send(.previous, to: app)
        case .seek(let position): mac?.send(.seek(position), to: app)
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

    // MARK: The real sound

    /// Listens only while music plays, the wallpaper is showing, and its player has something that moves with the sound.
    private func followSound() {
        guard followsRealSound || sound != nil else { return }
        let app = macApp ?? source?.rawValue
        let moving = !isWallpaperShowing || areScreensAsleep ? [] : NSScreen.screens.map(\.displayNumber).filter {
            state.look(on: $0, forScreenSaver: state.isScreenSaverOn).player.followsSound
        }
        guard followsRealSound, !moving.isEmpty, state.playback.isPlaying, let app, let track else {
            sound?.follow(nil)
            return
        }
        let isSeen = moving.contains { display in display.map { state.unseen?.contains($0) != true } ?? true }
        if sound == nil { sound = SoundFollower { [weak self] in self?.hearing = $0 } }
        sound?.follow(.init(app: app, name: track, isMusic: MacSong.musicApps.contains(app), playback: state.playback), isSeen: isSeen)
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
        if isOn { state.unseen = nil }
        publish()
        followSight()
        if let own = state.screenSaver, displays.contains(where: { state.look(on: $0.number, forScreenSaver: false).player != own }) { placeControls() }
    }

    private func update(_ change: (inout PlaybackState) -> Void) {
        let old = state.playback
        change(&state.playback)
        if state.playback != old { publish() }
        if state.playback.isPlaying != old.isPlaying {
            tidyDesktop()
            followFire()
        }
        if state.playback != old { followSound() }
    }

    // MARK: Saving power

    /// On the battery or when hot, what moves is drawn less often. In Low Power Mode what moves fast stands still.
    private func followPower() {
        state.savesPower = power.savesPower
        state.rests = rests
        log.notice("saves power: \(self.power.savesPower, privacy: .public), Low Power Mode: \(self.power.isLowPower, privacy: .public)")
        publish()
        followFire()
    }

    /// Short of power, a fire dies down to its embers a few minutes after the music has stopped, and flares up with the
    /// next song. In Low Power Mode it is down all the time, like everything else that moves fast.
    private func followFire() {
        let isWanted = power.savesPower && !state.playback.isPlaying
        if !isWanted || state.fireIsDown == true {
            dying?.cancel()
            dying = nil
        }
        if !isWanted, state.fireIsDown != nil {
            state.fireIsDown = nil
            publish()
        } else if isWanted, state.fireIsDown != true, dying == nil {
            dying = Task { [weak self] in
                try? await Task.sleep(for: .seconds(180), tolerance: .seconds(10))
                guard !Task.isCancelled, let self else { return }
                dying = nil
                state.fireIsDown = true
                publish()
            }
        }
    }

    /// Tells the wallpaper on which displays nobody can see the player. It has to be out of sight for a moment, so that
    /// it doesn't stop and start while windows are moved. When it comes back, it moves again at once.
    private func followSight() {
        hiding?.cancel()
        let unseen = unseenDisplays, soFar = state.unseen ?? []
        if !soFar.isSubset(of: unseen) { setUnseen(soFar.intersection(unseen)) }
        guard !unseen.isSubset(of: soFar) else { return }
        hiding = Task { [weak self] in
            try? await Task.sleep(for: .seconds(0.7))
            if !Task.isCancelled, let self { setUnseen(unseenDisplays) }
        }
    }

    /// The lock screen and the screen saver are above every window, so nothing covers the player there.
    private var unseenDisplays: Set<Int> {
        if areScreensAsleep { return Set(sights.compactMap(\.display)) }
        return isLocked || state.isScreenSaverOn ? [] : Set(sights.filter { !$0.isSeen }.compactMap(\.display))
    }

    private func setUnseen(_ displays: Set<Int>) {
        guard displays != state.unseen ?? [] else { return }
        if !(state.unseen ?? []).isSubset(of: displays) { Task { await refresh() } } // it was asked less often meanwhile
        state.unseen = displays.isEmpty ? nil : displays
        log.notice("displays where the player can't be seen: \(displays.count, privacy: .public)")
        publish()
        followSound()
    }

    /// Tells the wallpaper. Before that, the players' parts are brought up to date in the app's own windows, so that
    /// they are there by the time the wallpaper leaves them out, and still there until it has taken them back.
    private func publish() {
        let drawn = parts.follow(state, on: screensToDrawOn)
        state.drawnByApp = drawn.isEmpty ? nil : drawn
        do { try state.write() } catch { log.error("could not save the state: \(error, privacy: .public)") }
    }

    /// Where the app can draw the parts over the wallpaper: on the desktop, if the wallpaper is one that leaves them out
    /// there. A lock screen and a screen saver are above every window.
    ///
    /// Only on macOS 27 so far. That is where wallpapers were seen to lie under the app's windows, and where a frame
    /// of a wallpaper was measured to cost three times as much. On macOS 26 the wallpaper goes on drawing everything.
    private var screensToDrawOn: [NSScreen] {
        guard #available(macOS 27, *) else { return [] }
        return canDraw && drawsParts && isWallpaperShowing && WallpaperPresence.leavesPartsToApp && !isLocked && !state.isScreenSaverOn ? NSScreen.screens : []
    }

    /// Puts an invisible window over each control, on every screen, while the wallpaper is showing.
    private func placeControls() {
        for window in windows { window.close() }
        for window in sights { window.close() }
        windows = []
        sights = []
        defer {
            followSight()
            placeParts()
        }
        followSound()
        guard isWallpaperShowing else { return }
        for screen in NSScreen.screens {
            let look = state.look(on: screen.displayNumber, forScreenSaver: state.isScreenSaverOn), player = look.player, placement = look.placement()
            let sight = SightWindow(placement: placement, on: screen) { [weak self] in self?.followSight() }
            sight.orderFrontRegardless()
            sights.append(sight)
            for control in player.controls { // later ones go on top: the jog player's button is inside its wheel
                let window = ControlWindow(control, placement: placement, on: screen) { [weak self] in self?.handle($0, on: control, of: player) }
                window.orderFrontRegardless()
                windows.append(window)
            }
        }
        if isLocked { lockScreen?.hold(windows) }
        log.notice("placed \(self.windows.count, privacy: .public) controls, locked \(self.isLocked, privacy: .public)")
    }

    /// Whether the app draws the parts may have changed with the lock, the displays or the wallpaper.
    private func placeParts() {
        let drawn = parts.follow(state, on: screensToDrawOn)
        if drawn != state.drawnByApp ?? [] { publish() }
    }

    private func listen(to center: NotificationCenter, _ name: String, _ action: @escaping @MainActor (AppModel) -> Void) {
        center.addObserver(forName: Notification.Name(name), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { if let self { action(self) } }
        }
    }
}
