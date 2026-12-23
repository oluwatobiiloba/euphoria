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

@Suite struct MacSongTests {
    private func song(_ app: String, playing: Bool = false) -> MacSong {
        MacSong(app: app, name: "", title: "A title", artist: "", album: "", isPlaying: playing, duration: 60, position: 1)
    }

    @Test func showsWhatIsPlaying() {
        let tab = "com.google.Chrome", airPlay = MacSong.airPlay, podcast = "com.apple.podcasts"
        func best(_ songs: [MacSong], last: String? = nil, shown: String? = airPlay, anyApp: Bool = true, except: Set<String> = []) -> String? {
            MacSong.best(of: songs, last: last, shown: shown, anyApp: anyApp, except: except)?.app
        }
        // macOS may go on showing music that was paused, while something else plays.
        #expect(best([song(airPlay), song(tab, playing: true)]) == tab)
        #expect(best([song(airPlay), song(tab, playing: true)], anyApp: false) == airPlay)
        #expect(best([song(tab, playing: true), song(podcast, playing: true)], last: podcast) == podcast)
        #expect(best([song(tab, playing: true), song(podcast, playing: true)], shown: podcast) == podcast)
        // With nothing playing, what was followed stays, but a forgotten browser tab doesn't turn up.
        #expect(best([song(airPlay), song(tab)], last: tab) == tab)
        #expect(best([song(tab)], shown: tab) == nil)
        #expect(best([song(airPlay)]) == airPlay)
        #expect(best([song("com.spotify.client", playing: true)], except: ["com.spotify.client"]) == nil)
    }
}

@Suite struct DayPartTests {
    @Test func changesAtItsHours() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Africa/Lagos"))
        func time(_ day: Int, _ hour: Int, _ minute: Int = 0) throws -> Date { try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))) }
        for (hour, part, began) in [(6, DayPart.morning, 6), (11, .morning, 6), (12, .afternoon, 12), (18, .evening, 18), (23, .night, 22)] {
            #expect(DayPart.current(at: try time(22, hour, 59), in: calendar) == (part, try time(22, began)))
        }
        // The night belongs to the evening before, so it doesn't begin again at midnight.
        #expect(DayPart.current(at: try time(23, 0), in: calendar) == (.night, try time(22, 22)))
        #expect(DayPart.current(at: try time(23, 5, 59), in: calendar) == (.night, try time(22, 22)))
    }
}

@Suite struct DisplayTests {
    @Test func aDisplayMayHaveItsOwnPlayer() throws {
        var state = SharedState(look: Look(player: .hearth, finish: 2))
        #expect(state.look(on: 2, forScreenSaver: false) == state.look)
        state.displays = [2: .gram]
        #expect(state.look(on: 2, forScreenSaver: false).player == .gram)
        #expect(state.look(on: 1, forScreenSaver: false) == state.look && state.look(forScreenSaver: false) == state.look)
        state.screenSaver = .tape // is the same everywhere
        #expect(state.look(on: 2, forScreenSaver: true).player == .tape && state.look(on: 1, forScreenSaver: true).player == .tape)
        #expect(try JSONDecoder().decode(SharedState.self, from: JSONEncoder().encode(state)) == state)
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

    /// In front of a picture, a player keeps everything but its wall.
    @Test(arguments: Player.allCases) func aPlayerBringsItsTable(player: Player) throws {
        let (folder, name) = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let look = Look(player: player, finish: 0, background: name), photo = try #require(PlayerScene.picture(for: look))
        let placed = try #require(Backdrop.place(photo, of: look, on: name, in: folder))
        let wall = colour(placed, -110, -50)
        #expect(wall.greenComponent > 0.9 && wall.blueComponent < 0.1)
        for (x, y) in [(-110.0, 590.0), (400, 590), (910, 590)] + player.controls.filter({ $0.kind == .playPause }).map({ ($0.area.midX, $0.area.minY + 6) }) {
            let before = colour(photo, x, y), after = colour(placed, x, y)
            #expect(abs(before.redComponent - after.redComponent) < 0.06 && abs(before.greenComponent - after.greenComponent) < 0.06 && abs(before.blueComponent - after.blueComponent) < 0.06, "\(x), \(y)")
        }
    }

    @Test(arguments: Player.allCases) func onATableInThePictureOnlyThePlayerIsKept(player: Player) throws {
        let (folder, name) = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let look = Look(player: player, finish: 0, background: name, pictureTable: .usual), photo = try #require(PlayerScene.picture(for: look))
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

    /// While someone drags the picture, only the picture is drawn again. It must look as if all of it were.
    @Test(arguments: [Player.radio, .phone, .gram]) func movingThePictureLooksLikeStartingAgain(player: Player) throws {
        let (folder, name) = try makeFolder(), size = CGSize(width: 520, height: 342), goal = PictureTable(edge: 0.6, middle: 0.45, zoom: 1.3)
        defer { try? FileManager.default.removeItem(at: folder) }
        func bitmap(_ scene: PlayerScene) throws -> NSBitmapImageRep {
            scene.show(Moment(SceneTests.track, levels: Levels(), artwork: Artwork.image(for: SceneTests.track)))
            return NSBitmapImageRep(ciImage: CIImage(ioSurface: try #require(scene.snapshot())))
        }
        let moved = try #require(PlayerScene(look: Look(player: player, light: .dusk, background: name, pictureTable: .usual), size: size, scale: 2, folder: folder))
        let before = try bitmap(moved)
        #expect(moved.move(to: goal))
        let after = try bitmap(moved), fresh = try bitmap(#require(PlayerScene(look: Look(player: player, light: .dusk, background: name, pictureTable: goal), size: size, scale: 2, folder: folder)))
        func difference(_ a: NSBitmapImageRep, _ b: NSBitmapImageRep) -> CGFloat {
            var sum: CGFloat = 0, count: CGFloat = 0
            for x in stride(from: 3, to: 1040, by: 23) { for y in stride(from: 3, to: 684, by: 19) {
                let a = a.colorAt(x: x, y: y)!, b = b.colorAt(x: x, y: y)!
                sum += abs(a.redComponent - b.redComponent) + abs(a.greenComponent - b.greenComponent) + abs(a.blueComponent - b.blueComponent)
                count += 3
            } }
            return sum / count
        }
        #expect(difference(after, fresh) < 0.004 && difference(before, fresh) > 0.02, "\(difference(after, fresh)), \(difference(before, fresh))")
        // On its own table there is nothing to move, and the fireside radio has no other.
        #expect(PlayerScene(look: Look(player: player, background: name), size: size, scale: 1, folder: folder)?.move(to: goal) == false)
        #expect(PlayerScene(look: Look(player: .hearth, background: name, pictureTable: .usual), size: size, scale: 1, folder: folder)?.move(to: goal) == false)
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
        #expect(look.player == .hifi && look.finish == 2 && look.light == .night && look.background == nil && look.pictureTable == nil)
    }
}

@Suite struct PictureTableTests {
    /// A wall, and a table with a front: `back`, `front` and `bottom` are how far down they are, and `tilt` how much lower the right side is.
    private func room(width: Int = 1600, height: Int = 1000, back: Double = 0.5, front: Double, bottom: Double, left: Double = 0, right: Double = 1, tilt: Double = 0) -> CGImage {
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: sRGB, bitmapInfo: pixelLayout)!, w = Double(width), h = Double(height)
        func shape(_ colour: UInt32, _ points: [(Double, Double)]) {
            context.setFillColor(hex(colour))
            context.addLines(between: points.map { CGPoint(x: $0.0 * w, y: h - ($0.1 + ($0.0 - 0.5) * tilt) * h) })
            context.fillPath()
        }
        shape(0xd8d2c4, [(-1, -1), (2, -1), (2, 2), (-1, 2)])
        for x in stride(from: 0.03, to: 1, by: 0.11) { shape(0x5a7a68, [(x, 0.1), (x + 0.05, 0.1), (x + 0.05, 0.42), (x, 0.42)]) }
        shape(0xa9764a, [(left + 0.15, back), (right - 0.15, back), (right, front), (left, front)])
        shape(0x5f3c20, [(left, front), (right, front), (right, bottom), (left, bottom)])
        return context.makeImage()!
    }

    @Test(arguments: [(0.8, 0.86), (0.7, 0.75), (0.9, 0.97)]) func findsTheFrontEdge(front: Double, bottom: Double) throws {
        let table = try #require(PictureTable.find(in: room(front: front, bottom: bottom)))
        #expect(abs(table.edge - front) < 0.012 && abs(table.middle - 0.5) < 0.02)
    }

    @Test func findsATiltedTableToOneSide() throws {
        let table = try #require(PictureTable.find(in: room(front: 0.78, bottom: 0.84, left: 0.02, right: 0.86, tilt: 0.03)))
        #expect(abs(table.edge - 0.78) < 0.015 && abs(table.middle - 0.44) < 0.03)
    }

    @Test func findsNothingWhereThereIsNoTable() {
        let context = CGContext(data: nil, width: 1200, height: 800, bitsPerComponent: 8, bytesPerRow: 0, space: sRGB, bitmapInfo: pixelLayout)!
        context.setFillColor(hex(0x88aacc))
        context.fill([CGRect(x: 0, y: 0, width: 1200, height: 800)])
        #expect(PictureTable.find(in: context.makeImage()!) == nil)
        for n in 0..<400 { // leaves, or pebbles
            context.setFillColor(hex(UInt32(n * 7919 % 0xffffff)))
            context.fillEllipse(in: CGRect(x: n * 379 % 1200, y: n * 211 % 800, width: 60, height: 40))
        }
        #expect(PictureTable.find(in: context.makeImage()!) == nil)
    }

    /// Wherever the table is and whatever the shape of the picture, it fills the screen with the table under the player.
    @Test(arguments: Player.allCases) func thePictureAlwaysFillsTheScreen(player: Player) {
        for size in [CGSize(width: 2560, height: 1440), CGSize(width: 1000, height: 1000), CGSize(width: 900, height: 1600)] {
            for edge in [0.0, 0.5, 0.8, 1] { for middle in [0.0, 0.4, 1] { for zoom in [0, 1, 1.7] {
                let table = PictureTable(edge: edge, middle: middle, zoom: zoom), frame = table.frame(of: size, for: player)
                #expect(frame.insetBy(dx: -0.01, dy: -0.01).contains(PictureSpace.bounds))
                #expect(abs(frame.width / frame.height - size.width / size.height) < 0.001)
                #expect(abs(frame.minY + table.edge * frame.height - player.tableFront) < 0.01)
            } } }
        }
    }

    /// Nothing of a player may hang over the front of the table.
    @Test(arguments: Player.allCases.filter(\.canChangeTables)) func thePlayerStandsBehindTheEdge(player: Player) throws {
        let outline = try #require(PlayerScene.picture(named: "\(player.rawValue)-mask")), width = 1040, height = 660
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
        context.draw(outline, in: CGRect(x: 0, y: 0, width: width, height: height))
        let pixels = context.data!.assumingMemoryBound(to: UInt8.self), lowest = (0..<width * height).last { pixels[$0] > 128 }! / width - 60
        #expect(abs(CGFloat(lowest) - player.foot) < 3 && player.foot + 15 < player.tableFront && player.tableFront < 595)
    }

    @Test func followsTheMouse() {
        let size = CGSize(width: 2560, height: 1440), screen = CGSize(width: 520, height: 342), start = PictureTable(edge: 0.7, middle: 0.5, zoom: 1.4)
        let down = start.moved(by: CGSize(width: 0, height: 20), on: screen, picture: size, player: .hifi), right = start.moved(by: CGSize(width: 20, height: 0), on: screen, picture: size, player: .hifi)
        #expect(down.edge < start.edge && down.middle == start.middle && right.middle < start.middle && right.edge == start.edge && down.zoom == 1.4)
    }

    @Test func survivesTheTripThroughTheFile() throws {
        let look = Look(player: .tape, background: "x", pictureTable: PictureTable(edge: 0.7, middle: 0.4, zoom: 1.2))
        #expect(try JSONDecoder().decode(Look.self, from: JSONEncoder().encode(look)) == look)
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
            levels.follow(.simulated(at: Double(tick) / 30))
            #expect(levels.bands.allSatisfy { (0...1).contains($0) })
        }
        #expect(!levels.isSilent)
        for _ in 0..<60 { levels.follow(.silence) }
        #expect(levels.isSilent)
    }
}

@Suite struct SoundTests {
    static let rate = 48000.0

    /// Music of a kind: a drum twice a second, and notes that never repeat in the same order.
    static func music(from start: Double, seconds: Double, volume: Float = 0.5) -> [Float] {
        (0..<Int(seconds * rate)).map { sample in
            let time = start + Double(sample) / rate, beat = (time * 2).truncatingRemainder(dividingBy: 1) / 2
            let step = Int(time * 4), note = 220 * pow(2, Double((step * step * 7 + step * 3) % 29) / 12)
            let hiss = Double((sample &* 1103515245 &+ 12345) >> 8 & 0xffff) / 32768 - 1
            let drum = sin(2 * .pi * 55 * beat) * exp(-beat * 14), other = sin(2 * .pi * note * time) * 0.3
            return volume * Float(drum + other + (step % 5 == 2 ? hiss * 0.1 : 0))
        }
    }

    static func hear(_ samples: [Float], rate: Double = rate) -> [Sound] {
        let meter = SoundMeter(sampleRate: rate)
        return stride(from: 0, to: samples.count, by: 512).flatMap { start in
            samples[start..<min(samples.count, start + 512)].withUnsafeBufferPointer { meter.hear($0) }
        }
    }

    static func remember(from start: Double, seconds: Double, volume: Float = 0.5, position: Double? = nil) -> HeardSong {
        var heard = HeardSong(start: position ?? start)
        for (index, sound) in hear(music(from: start, seconds: seconds, volume: volume)).enumerated() where index % 2 == 0 { heard.append(sound) }
        return heard
    }

    @Test func silenceShowsNothing() {
        #expect(Self.hear([Float](repeating: 0, count: 48000)).allSatisfy { $0 == .silence })
        #expect(Self.hear([Float](repeating: 0, count: 48000)).count == SoundMeter.rate)
    }

    @Test(arguments: [44100.0, 48000]) func keepsTime(rate: Double) {
        #expect(Self.hear([Float](repeating: 0, count: Int(rate) * 30), rate: rate).count == 30 * SoundMeter.rate)
    }

    @Test(arguments: [44100.0, 48000, 96000]) func eachToneHasItsOwnBand(rate: Double) {
        var last = -1
        for tone in [60.0, 200, 700, 2500, 9000] {
            let sounds = Self.hear((0..<Int(rate)).map { 0.3 * Float(sin(2 * .pi * tone * Double($0) / rate)) }, rate: rate)
            let bands = sounds.last!.bands, top = bands.indices.max { bands[$0] < bands[$1] }!
            #expect(top > last && bands[top] > 0.9 && bands.filter { $0 > 0.5 }.count <= 3)
            last = top
        }
    }

    @Test func followsTheDrumAndNotTheVolume() {
        let loud = Self.hear(Self.music(from: 0, seconds: 10)), quiet = Self.hear(Self.music(from: 0, seconds: 10, volume: 0.05))
        let half = SoundMeter.rate / 2 // from drum to drum
        for sounds in [loud, quiet] {
            let beats = (10..<18).map { beat in sounds[(beat * half)..<((beat + 1) * half)].map(\.thump) }
            for beat in beats { #expect(beat.max()! > 0.8 && beat.min()! < 0.45, "\(beat.max()!) \(beat.min()!)") }
        }
        for (a, b) in zip(loud, quiet).dropFirst(half) { #expect(abs(a.thump - b.thump) < 0.12) }
    }

    @Test func findsItsPlaceInASongItKnows() {
        let song = Self.remember(from: 0, seconds: 90)
        // The music app says it is somewhere else, and the volume is lower.
        for (from, says) in [(31.4, 32.9), (50.05, 47.2), (3.3, 3.3)] {
            let place = song.place(of: Self.remember(from: from, seconds: 8, volume: 0.1, position: says))
            #expect(place.map { abs(Double($0) / 20 - (from + 8)) < 0.15 } == true, "\(place ?? -1) for \(from + 8)")
        }
        #expect(song.place(of: Self.remember(from: 300, seconds: 8, position: 40)) == nil) // another version of the song
        #expect(song.place(of: Self.remember(from: 40, seconds: 4)) == nil) // too short to tell
        #expect(song.place(of: Self.remember(from: 40, seconds: 8, volume: 0)) == nil)
    }

    @Test func remembersASong() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        var song = Self.remember(from: 0, seconds: 20)
        #expect(song.count == 400 && song.end == 20)
        song.trim(to: 18)
        #expect(song.count == 360)
        song.setParts(drums: (0..<360).map { $0 % 10 == 0 ? 1 : 0 }, bass: [Float](repeating: 0, count: 360))
        #expect(song.sound(at: 20)?.thump == 1 && song.sound(at: 25)?.thump == 0)
        #expect(song.sound(at: -1) == nil && song.sound(at: 359) == nil)
        #expect(HeardSong.read("A song", from: folder) == nil)
        try song.save(as: "A song", to: folder)
        #expect(HeardSong.read("A song", from: folder) == song && HeardSong.read("Another", from: folder) == nil)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).allSatisfy { !$0.contains("song") })
        HeardSong.forget("A song", in: folder)
        #expect(HeardSong.read("A song", from: folder) == nil)
    }

    @Test func sharesTheSound() throws {
        let file = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        #expect(SharedSound(file) == nil)
        try Data().write(to: file)
        #expect(SharedSound(file) == nil) // too short to read
        let writer = try #require(SharedSound(file, writes: true)), reader = try #require(SharedSound(file))
        #expect(reader.read() == nil)
        let sound = Sound.simulated(at: 3)
        writer.write(sound)
        #expect(reader.read() == sound)
        #expect(reader.read(at: .now + 1) == nil) // the app has gone
    }

    @Test func onlyListensForPlayersThatMove() throws {
        for player in Player.allCases {
            let scene = try #require(PlayerScene(look: Look(player: player, finish: 0), size: CGSize(width: 800, height: 500), scale: 1))
            #expect(scene.followsSound == player.followsSound, "\(player)")
        }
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
            for part in ["mask", "shadow", "table"] where player != .hearth || part == "mask" { #expect(PlayerScene.picture(named: "\(player.rawValue)-\(part)") != nil) }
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
            for _ in 0..<40 { levels.follow(.simulated(at: 26)) }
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
