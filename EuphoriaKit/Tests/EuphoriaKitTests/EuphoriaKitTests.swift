import AppKit
import Foundation
import Testing
@testable import EuphoriaKit

@Suite struct PictureSpaceTests {
    @Test(arguments: [CGSize(width: 1512, height: 982), CGSize(width: 1800, height: 1182), CGSize(width: 2560, height: 1440), CGSize(width: 1080, height: 1920)])
    func fillsTheScreenWithoutLeavingThePhotograph(screen: CGSize) {
        let visible = PictureSpace.visibleRect(filling: screen)
        #expect(PictureSpace.bounds.insetBy(dx: -0.01, dy: -0.01).contains(visible))
        #expect(abs(visible.width / visible.height - screen.width / screen.height) < 0.0001)
        let whole = PictureSpace.onScreen(visible, screen: screen)
        #expect(abs(whole.minX) < 0.01 && abs(whole.minY) < 0.01 && abs(whole.width - screen.width) < 0.01 && abs(whole.height - screen.height) < 0.01)
    }
}

@Suite struct ControlTests {
    @Test(arguments: Player.allCases) func everyPlayerCanPlaySkipAndSeek(player: Player) {
        let controls = player.controls, kinds = controls.map(\.kind)
        #expect(kinds.contains(.playPause) && kinds.contains(.next) && kinds.contains(.previous))
        #expect(kinds.contains(.seek) || kinds.contains(.positionKnob) || kinds == Player.tape.controls.map(\.kind))
        #expect(controls.allSatisfy { PictureSpace.bounds.contains($0.area) })
    }

    @Test func phoneKeysFollowTheirNumbers() {
        let keys = Player.phone.controls.filter { if case .jump = $0.kind { true } else { false } }
        #expect(keys.map(\.label) == (1...9).map { "Jump to \($0 * 10)%" } + ["Jump to 0%"])
    }
}

@Suite struct StateTests {
    let start = Date(timeIntervalSinceReferenceDate: 1000)

    @Test func movesOnWhilePlayingAndHoldsWhilePaused() {
        var state = PlaybackState(title: "A", artist: "B", duration: 60, isPlaying: true, position: 10, measuredAt: start, volume: 1)
        #expect(state.position(at: start + 5) == 15)
        #expect(state.position(at: start + 500) == 60)
        state.togglePlaying(at: start + 5)
        #expect(!state.isPlaying)
        #expect(state.position(at: start + 100) == 15)
        state.togglePlaying(at: start + 100)
        #expect(state.position(at: start + 102) == 17)
    }

    @Test func survivesTheTripThroughTheFile() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "euphoria-test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let playback = PlaybackState(title: "Été · 夏", artist: "🎧", duration: 60, artwork: "x", isPlaying: true, position: 10, measuredAt: start, volume: 0.5)
        let state = SharedState(playback: playback, look: Look(player: .hifi, finish: 3, light: .night))
        try state.write(to: folder)
        #expect(SharedState.read(from: folder) == state)
        #expect(SharedState.read(from: folder.appending(path: "missing")) == nil)
    }

    @Test func theScreenSaverMayHaveItsOwnPlayer() throws {
        var look = Look(player: .tape, finish: 3, light: .night)
        look.player = .hifi
        look.finish = 2
        var state = SharedState(look: look)
        #expect(state.look(forScreenSaver: true) == look && state.look(forScreenSaver: false) == look)
        state.screenSaver = .tape
        #expect(state.look(forScreenSaver: false) == look)
        let saver = state.look(forScreenSaver: true)
        #expect(saver.player == .tape && saver.finish == 3 && saver.light == .night)
        // A file from before there was a choice.
        var old = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(state)) as? [String: Any])
        old["screenSaver"] = nil
        #expect(try JSONDecoder().decode(SharedState.self, from: JSONSerialization.data(withJSONObject: old)).screenSaver == nil)
    }

    @Test func eachPlayerKeepsItsOwnFinish() {
        var look = Look(player: .boom, finish: 2)
        look.player = .phone
        #expect(look.finish == 0)
        look.finish = 99
        #expect(look.finish == 3)
        look.player = .boom
        #expect(look.finish == 2)
    }
}

@Suite struct WallpaperPresenceTests {
    private func choices(_ record: [String: String]) throws -> Data {
        let full = record.mapValues { ["Content": ["Choices": [["Provider": $0, "Files": []] as [String: Any]]]] }
        return try PropertyListSerialization.data(fromPropertyList: ["AllSpacesAndDisplays": full, "Displays": [String: Any](), "Spaces": ["": ["Displays": ["1": full]]]], format: .binary, options: 0)
    }

    @Test func knowsTheDesktopFromTheScreenSaver() throws {
        let ours = "com.novacaneapp.EuphoriaWallpaper.Extension", apple = "com.apple.wallpaper.choice.sequoia"
        #expect(WallpaperPresence.isChosenForDesktop(in: try choices(["Linked": ours])))
        #expect(WallpaperPresence.isChosenForDesktop(in: try choices(["Desktop": ours, "Idle": apple])))
        #expect(!WallpaperPresence.isChosenForDesktop(in: try choices(["Desktop": apple, "Idle": ours])))
        #expect(!WallpaperPresence.isChosenForDesktop(in: try choices(["Linked": apple])))
        // A file that can't be understood doesn't take the buttons away.
        #expect(WallpaperPresence.isChosenForDesktop(in: Data("?".utf8)))
        #expect(WallpaperPresence.isChosenForDesktop(in: try choices([:])))
    }
}

@Suite struct BackdropTests {
    /// A green picture with a blue bottom half, so that one drawn upside down is noticed.
    private func makeFolder() throws -> (URL, String) {
        let folder = FileManager.default.temporaryDirectory.appending(path: "euphoria-test-\(UUID().uuidString)"), file = folder.appending(path: "mine.png")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let context = CGContext(data: nil, width: 1536, height: 1024, bitsPerComponent: 8, bytesPerRow: 0, space: sRGB, bitmapInfo: pixelLayout)!
        context.setFillColor(hex(0x00ff00)); context.fill([CGRect(x: 0, y: 512, width: 1536, height: 512)])
        context.setFillColor(hex(0x0000ff)); context.fill([CGRect(x: 0, y: 0, width: 1536, height: 512)])
        try NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!.write(to: file)
        return (folder, try Backdrop.save(file, to: folder))
    }

    private func colour(_ image: CGImage, _ x: CGFloat, _ y: CGFloat) -> NSColor {
        let space = PictureSpace.bounds, k = CGFloat(image.width) / space.width
        return NSBitmapImageRep(cgImage: image).colorAt(x: Int((x - space.minX) * k), y: Int((y - space.minY) * k))! // the raw values: AppKit labels them with another colour space
    }

    @Test(arguments: Player.allCases) func onlyThePlayerIsKept(player: Player) throws {
        let (folder, name) = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let look = Look(player: player, finish: 0, background: name), photo = try #require(PlayerScene.picture(for: look))
        let placed = try #require(Backdrop.place(photo, of: look, on: name, in: folder))
        let wall = colour(placed, -110, -50), table = colour(placed, -110, 590)
        #expect(wall.greenComponent > 0.9 && wall.blueComponent < 0.1)
        // The fireplace is as much the scene as the radio on it, so only the wall above it changes.
        if player == .hearth { #expect(table.blueComponent < 0.5) } else { #expect(table.blueComponent > 0.8 && table.greenComponent < 0.1) }
        for control in player.controls where control.kind == .playPause {
            let before = colour(photo, control.area.midX, control.area.minY + 6), after = colour(placed, control.area.midX, control.area.minY + 6)
            #expect(abs(before.redComponent - after.redComponent) < 0.06 && abs(before.greenComponent - after.greenComponent) < 0.06)
        }
    }

    @Test func aMissingPictureLeavesThePlayersRoom() throws {
        let look = Look(background: "background-gone.heic")
        #expect(Backdrop.place(try #require(PlayerScene.picture(for: look)), of: look, on: "background-gone.heic") == nil)
        #expect(PlayerScene(look: look, size: CGSize(width: 900, height: 591), scale: 1) != nil)
    }

    @Test func tidiesUpOldPictures() throws {
        let (folder, name) = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let second = try Backdrop.save(folder.appending(path: "mine.png"), to: folder)
        Backdrop.removeAll(except: second, in: folder)
        #expect(Set(try FileManager.default.contentsOfDirectory(atPath: folder.path)) == ["mine.png", second] && second != name)
    }

    /// The state file of an earlier version has no background.
    @Test func readsAnOlderLook() throws {
        let look = try JSONDecoder().decode(Look.self, from: Data(#"{"player":"hifi","light":"night","finishes":{"hifi":2}}"#.utf8))
        #expect(look.player == .hifi && look.finish == 2 && look.light == .night && look.background == nil)
    }
}

@Suite struct SunTests {
    @Test(arguments: [
        // Lagos hardly changes through the year.
        ("Africa/Lagos", "2026-12-22T01:45", Light.night), ("Africa/Lagos", "2026-12-22T08:00", .day), ("Africa/Lagos", "2026-12-22T16:00", .day),
        ("Africa/Lagos", "2026-12-22T18:30", .dusk), ("Africa/Lagos", "2026-12-22T20:00", .night),
        // London is dark by tea time in winter and light until late in summer.
        ("Europe/London", "2026-12-22T17:00", .night), ("Europe/London", "2026-06-22T17:00", .day), ("Europe/London", "2026-06-22T21:00", .dusk),
        // Sydney's summer is in December.
        ("Australia/Sydney", "2026-12-22T17:00", .day), ("Australia/Sydney", "2026-06-22T18:00", .night),
    ]) func followsTheSun(zone: String, time: String, light: Light) throws {
        let zone = try #require(TimeZone(identifier: zone)), reader = DateFormatter()
        reader.locale = Locale(identifier: "en_US_POSIX")
        reader.timeZone = zone
        reader.dateFormat = "yyyy-MM-dd'T'HH:mm"
        #expect(Light.outside(at: try #require(reader.date(from: time)), in: zone) == light)
    }

    @Test func readsTheTimeZoneTable() throws {
        let lagos = Sun.place(of: try #require(TimeZone(identifier: "Africa/Lagos"))), exact = try #require(Sun.coordinates("-690022+0393524"))
        #expect(abs(lagos.latitude - 6.45) < 0.01 && abs(lagos.longitude - 3.4) < 0.01)
        #expect(abs(exact.latitude + 69.0061) < 0.001 && abs(exact.longitude - 39.59) < 0.001)
        #expect(Sun.coordinates("nonsense") == nil)
        #expect(Sun.place(of: TimeZone(secondsFromGMT: 7200)!).longitude == 30)
    }
}

@Suite struct MomentTests {
    @Test func clock() {
        #expect(Moment.clock(0) == "0:00" && Moment.clock(65.9) == "1:05" && Moment.clock(3661) == "61:01" && Moment.clock(-1) == "0:00")
    }

    @Test func longTitlesRestThenMove() {
        #expect(Moment.marquee("Short", letters: 10, step: 500) == "Short")
        let title = "A title that is too long"
        #expect(Moment.marquee(title, letters: 10, step: 0) == "A title th")
        #expect(Moment.marquee(title, letters: 10, step: 8) == "A title th")
        #expect(Moment.marquee(title, letters: 10, step: 9) == " title tha")
        for step in 0..<200 { #expect(Moment.marquee(title, letters: 10, step: step).count == 10) }
    }

    @Test func levelsStayInRangeAndDieAway() {
        var levels = Levels()
        for tick in 0..<300 {
            levels.follow(Levels.simulated(at: Double(tick) / 30))
            #expect(levels.bands.allSatisfy { (0...1).contains($0) })
        }
        #expect(!levels.isSilent)
        for _ in 0..<60 { levels.follow(Levels.silence) }
        #expect(levels.isSilent)
    }
}

/// Draws every player as the still that macOS shows while it locks and unlocks. To look at them:
///   SNAPSHOTS=/tmp/euphoria swift test --filter SceneTests
/// Add BACKGROUND=/some/picture.heic to see them on that picture.
@Suite(.serialized) struct SceneTests {
    static let track = PlaybackState(title: "Late Bus Home", artist: "Paper Lanterns", duration: 84, isPlaying: false, position: 26, volume: 0.7)

    @Test func everyPictureIsThere() {
        for player in Player.allCases {
            for finish in player.finishes.indices {
                for light in Light.allCases { #expect(PlayerScene.picture(for: Look(player: player, finish: finish, light: light)) != nil) }
            }
            for part in ["mask", "shadow"] where player != .hearth || part == "mask" { #expect(PlayerScene.picture(named: "\(player.rawValue)-\(part)") != nil) }
        }
    }

    /// The fire comes round again without a break, whatever the time, and moves without music.
    @Test(arguments: Light.allCases) func theFireBurns(light: Light) throws {
        let film = try #require(Film.named("hearth-fire-\(light.rawValue)"))
        #expect(film.count == 240 && film === Film.named("hearth-fire-\(light.rawValue)"))
        func brightness(_ time: TimeInterval) throws -> [Int] {
            let frame = try #require(film.frame(at: time))
            CVPixelBufferLockBaseAddress(frame, .readOnly)
            defer { CVPixelBufferUnlockBaseAddress(frame, .readOnly) }
            let row = CVPixelBufferGetBytesPerRowOfPlane(frame, 0), from = try #require(CVPixelBufferGetBaseAddressOfPlane(frame, 0))
            return stride(from: 40, to: CVPixelBufferGetHeight(frame) - 40, by: 16).flatMap { y in
                stride(from: 400, to: CVPixelBufferGetWidth(frame) - 400, by: 16).map { Int((from + y * row).assumingMemoryBound(to: UInt16.self)[$0] >> 6) }
            }
        }
        func difference(_ a: [Int], _ b: [Int]) -> Double { Double(zip(a, b).map { abs($0 - $1) }.reduce(0, +)) / Double(a.count) }
        let second = try brightness(1), next = try brightness(1 + 1 / Film.rate), later = try brightness(3), again = try brightness(1 + 240 / Film.rate)
        #expect(difference(second, next) > 0.2 && difference(second, later) > 2 * difference(second, next))
        #expect(difference(second, again) < 0.01)
        let end = try brightness(239 / Film.rate), start = try brightness(240 / Film.rate)
        #expect(difference(end, start) < 3 * difference(second, next))
        #expect(try #require(PlayerScene(look: Look(player: .hearth, light: light), size: CGSize(width: 900, height: 591), scale: 1)).neverRests)
    }

    @Test(arguments: Player.allCases) func draws(player: Player) throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "euphoria-test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let background = try ProcessInfo.processInfo.environment["BACKGROUND"].map { try Backdrop.save(URL(filePath: $0), to: folder) }
        for light in Light.allCases {
            let size = CGSize(width: 1800, height: 1182)
            let scene = try #require(PlayerScene(look: Look(player: player, finish: 1, light: light, background: background), size: size, scale: 1, folder: folder))
            var levels = Levels(), track = Self.track
            for _ in 0..<40 { levels.follow(Levels.simulated(at: 26)) }
            track.isPlaying = light == .day
            scene.show(Moment(track, levels: levels, artwork: Artwork.image(for: track), at: track.measuredAt))
            let still = try #require(scene.snapshot())
            #expect(still.width == 1800 && still.height == 1182)
            if let folder = ProcessInfo.processInfo.environment["SNAPSHOTS"] {
                let data = NSBitmapImageRep(ciImage: CIImage(ioSurface: still)).representation(using: .png, properties: [:])!
                try data.write(to: URL(filePath: folder).appending(path: "\(player.rawValue)-\(light.rawValue).png"))
            }
        }
    }

    /// While music plays the screen saver looks like the desktop. In silence, a pool of light lies on it.
    @Test(arguments: Player.allCases) func theScreenSaverHasWanderingLight(player: Player) throws {
        let size = CGSize(width: 900, height: 591), scene = try #require(PlayerScene(look: Look(player: player, finish: 0), size: size, scale: 1))
        let middle = Date(timeIntervalSinceReferenceDate: 31 * 19 * 1_400_000) // when the light passes the middle of the screen
        func brightness(isScreenSaver: Bool, isPlaying: Bool) throws -> (middle: Double, corner: Double) {
            var track = Self.track
            track.isPlaying = isPlaying
            scene.isScreenSaver = isScreenSaver
            track.setPosition(26, at: middle)
            scene.show(Moment(track, levels: Levels(), artwork: Artwork.image(for: track), at: middle))
            let still = CIImage(ioSurface: try #require(scene.snapshot())), bitmap = NSBitmapImageRep(ciImage: still)
            if isScreenSaver, !isPlaying, let folder = ProcessInfo.processInfo.environment["SNAPSHOTS"] {
                try bitmap.representation(using: .png, properties: [:])!.write(to: URL(filePath: folder).appending(path: "saver-\(player.rawValue).png"))
            }
            func average(_ xs: Range<Int>, _ ys: Range<Int>) -> Double {
                let points = stride(from: xs.lowerBound, to: xs.upperBound, by: 5).flatMap { x in stride(from: ys.lowerBound, to: ys.upperBound, by: 5).map { (x, $0) } }
                return points.map { bitmap.colorAt(x: $0, y: $1)!.brightnessComponent }.reduce(0, +) / Double(points.count)
            }
            return (average(400..<500, 250..<340), average(0..<60, 0..<60))
        }
        let desktop = try brightness(isScreenSaver: false, isPlaying: false), silent = try brightness(isScreenSaver: true, isPlaying: false)
        let playing = try brightness(isScreenSaver: true, isPlaying: true), desktopPlaying = try brightness(isScreenSaver: false, isPlaying: true)
        #expect(abs(playing.corner - desktopPlaying.corner) < 0.005)
        // It moves while it can be seen, and only then.
        func places(isPlaying: Bool) -> Set<CGPoint> {
            var track = Self.track
            track.isPlaying = isPlaying
            scene.isScreenSaver = true
            return Set((1...5).map { scene.show(Moment(track, levels: Levels(), artwork: Artwork.image(for: track), at: track.measuredAt + Double($0))); return scene.root.sublayers!.last!.position })
        }
        #expect(places(isPlaying: false).count == (player == .hearth ? 1 : 5) && scene.isWandering == (player != .hearth))
        #expect(places(isPlaying: true).count == 1 && !scene.isWandering)
        if player == .hearth { return #expect(abs(silent.corner - desktop.corner) < 0.02) } // its fire is enough
        #expect(silent.corner < desktop.corner * 0.75, "\(silent.corner) \(desktop.corner)")
        #expect(silent.middle > desktop.middle * 0.9, "\(silent.middle) \(desktop.middle)")
    }

    @Test func artworkIsTheRightWayUpEverywhere() throws {
        // Red on top, blue below.
        let context = CGContext(data: nil, width: 300, height: 300, bitsPerComponent: 8, bytesPerRow: 0, space: sRGB, bitmapInfo: pixelLayout)!
        context.setFillColor(hex(0xff0000)); context.fill(CGRect(x: 0, y: 150, width: 300, height: 150))
        context.setFillColor(hex(0x0000ff)); context.fill(CGRect(x: 0, y: 0, width: 300, height: 150))
        let artwork = context.makeImage()!, size = CGSize(width: 1800, height: 1182)
        // A column through each player's artwork, from its top to its bottom.
        let places: [(Player, CGFloat, ClosedRange<CGFloat>)] = [(.phone, 400, 90...168), (.dial, 285, 200...320), (.tape, 300, 150...178), (.radio, 300, -15...85), (.boom, 328, 275...300), (.hifi, 350, 45...200), (.hearth, 175, 135...250),
                                                             (.torch, 780, -20...80), (.trans, 780, -20...80), (.tele, 240, 150...235), (.gram, 250, 10...145)]
        for (player, x, ys) in places {
            let scene = try #require(PlayerScene(look: Look(player: player, finish: 0), size: size, scale: 1))
            scene.show(Moment(Self.track, levels: Levels(), artwork: artwork))
            let bitmap = NSBitmapImageRep(ciImage: CIImage(ioSurface: try #require(scene.snapshot())))
            func colour(_ y: CGFloat) throws -> NSColor {
                let point = PictureSpace.onScreen(CGRect(x: x, y: y, width: 0, height: 0), screen: size)
                return try #require(bitmap.colorAt(x: Int(point.minX), y: Int(point.minY)))
            }
            let top = try colour(ys.lowerBound), bottom = try colour(ys.upperBound)
            if player != .radio { #expect(bottom.blueComponent > bottom.redComponent, "\(player)") } // the radio hides the poster's lower half
            #expect(top.redComponent > top.blueComponent, "\(player)")
        }
    }

    /// The artwork on the parlour wall is part of the room, so it goes when the room does.
    @Test func thePlayersOwnRoomLeavesNothingBehind() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "euphoria-test-\(UUID().uuidString)"), size = CGSize(width: 900, height: 591)
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let plain = CGContext(data: nil, width: 1040, height: 660, bitsPerComponent: 8, bytesPerRow: 0, space: sRGB, bitmapInfo: pixelLayout)!
        plain.setFillColor(hex(0x00ff00)); plain.fill(CGRect(x: 0, y: 0, width: 1040, height: 660))
        try NSBitmapImageRep(cgImage: plain.makeImage()!).representation(using: .png, properties: [:])!.write(to: folder.appending(path: "plain.png"))
        for player in [Player.torch, .trans, .tele, .gram] {
            let look = Look(player: player, finish: 0, background: "plain.png"), scene = try #require(PlayerScene(look: look, size: size, scale: 1, folder: folder))
            scene.show(Moment(Self.track, levels: Levels(), artwork: Artwork.image(for: Self.track)))
            let bitmap = NSBitmapImageRep(ciImage: CIImage(ioSurface: try #require(scene.snapshot()))), place = PictureSpace.onScreen(CGRect(x: 800, y: 30, width: 0, height: 0), screen: size)
            let wall = try #require(bitmap.colorAt(x: Int(place.minX), y: Int(place.minY)))
            #expect(wall.greenComponent > 0.85 && wall.redComponent < 0.15 && wall.blueComponent < 0.15, "\(player) \(wall)")
        }
    }

    /// The six used to share one room. Compares the top corners, where there is only wall.
    @Test func noTwoPlayersShareARoom() throws {
        let players = Player.allCases.filter { !Player.africanChildhood.contains($0) }, size = CGSize(width: 900, height: 591)
        let walls = try players.map { player in
            let scene = try #require(PlayerScene(look: Look(player: player, finish: 0), size: size, scale: 1))
            scene.show(Moment(Self.track, levels: Levels(), artwork: Artwork.image(for: Self.track)))
            let bitmap = NSBitmapImageRep(ciImage: CIImage(ioSurface: try #require(scene.snapshot())))
            return stride(from: 5, to: 895, by: 10).filter { $0 < 60 || $0 > 840 }.map { bitmap.colorAt(x: $0, y: 120)! }
        }
        for a in players.indices { for b in players.indices where a < b {
            let difference = zip(walls[a], walls[b]).map { abs($0.redComponent - $1.redComponent) + abs($0.greenComponent - $1.greenComponent) + abs($0.blueComponent - $1.blueComponent) }.reduce(0, +) / Double(walls[a].count)
            #expect(difference > 0.15, "\(players[a]) and \(players[b]) differ by \(difference)")
        } }
    }

    @Test func isTheRightWayUp() throws {
        let size = CGSize(width: 900, height: 591)
        let scene = try #require(PlayerScene(look: Look(player: .boom, finish: 1), size: size, scale: 2))
        scene.show(Moment(Self.track, levels: Levels(), artwork: Artwork.image(for: Self.track)))
        let bitmap = NSBitmapImageRep(ciImage: CIImage(ioSurface: try #require(scene.snapshot())))
        #expect(bitmap.pixelsWide == 1800)
        // The play button is pink where its click area is, and nothing is pink at the mirrored place.
        let button = PictureSpace.onScreen(try #require(Player.boom.controls.first { $0.kind == .playPause }).area, screen: size)
        func isPink(_ y: CGFloat) -> Bool {
            guard let colour = bitmap.colorAt(x: Int(button.minX + 6) * 2, y: Int(y * 2)) else { return false }
            return colour.redComponent > 0.8 && colour.blueComponent > 0.35 && colour.greenComponent < 0.5
        }
        #expect(isPink(button.midY) && !isPink(size.height - button.midY))
    }
}
