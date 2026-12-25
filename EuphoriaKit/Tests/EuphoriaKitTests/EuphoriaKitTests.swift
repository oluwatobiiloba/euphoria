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
    @Test(arguments: everyPlayer) func everyPlayerCanPlaySkipAndSeek(player: Player) {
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
    @Test(arguments: everyPlayer) func aPlayerBringsItsTable(player: Player) throws {
        let (folder, name) = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let look = Look(player: player, finish: 0, background: name), photo = try #require(PlayerScene.picture(for: look))
        let placed = try #require(Backdrop.place(photo, of: look, on: name, in: folder))
        let wall = colour(placed, -110, -50)
        #expect(wall.greenComponent > 0.9 && wall.blueComponent < 0.1)
        // What stands on the floor has no table, and the picture shows on both sides of it.
        let ground = colour(placed, -110, 590), isOnFloor = player.source.file.standsOnFloor == true
        if isOnFloor { #expect(ground.blueComponent > 0.8 && ground.greenComponent < 0.1) }
        for (x, y) in (isOnFloor ? [(400.0, 590.0)] : [(-110.0, 590.0), (400, 590), (910, 590)]) + player.controls.filter({ $0.kind == .playPause }).map({ ($0.area.midX, $0.area.minY + 6) }) {
            let before = colour(photo, x, y), after = colour(placed, x, y)
            #expect(abs(before.redComponent - after.redComponent) < 0.06 && abs(before.greenComponent - after.greenComponent) < 0.06 && abs(before.blueComponent - after.blueComponent) < 0.06, "\(x), \(y)")
        }
    }

    private static let size = CGSize(width: 1536, height: 1024)

    @Test(arguments: everyPlayer) func onFurnitureOnlyThePlayerIsKept(player: Player) throws {
        let (folder, name) = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let spot = Spot.byHand(player, at: CGPoint(x: 0.5, y: 0.9), in: Self.size), look = Look(player: player, finish: 0, background: name, stand: Stand([player: spot])), photo = try #require(PlayerScene.picture(for: look))
        let placed = try #require(Backdrop.place(photo, of: look, on: name, in: folder)), placement = look.placement(in: folder)
        let wall = colour(placed, -110, -50), ground = colour(placed, -110, 590)
        #expect(wall.greenComponent > 0.9 && wall.blueComponent < 0.1)
        // The fireplace is as much the scene as the radio on it, so only the wall above it changes.
        if player == .hearth { #expect(ground.blueComponent < 0.5 && placement == .identity) } else { #expect(ground.blueComponent > 0.8 && ground.greenComponent < 0.1 && placement.a <= 1, "\(ground), \(placement.a)") }
        for control in player.controls where control.kind == .playPause {
            let there = CGPoint(x: control.area.midX, y: control.area.minY + 6), now = there.applying(placement)
            let before = colour(photo, there.x, there.y), after = colour(placed, now.x, now.y)
            #expect(abs(before.redComponent - after.redComponent) < 0.1 && abs(before.greenComponent - after.greenComponent) < 0.1)
        }
    }

    private func bitmap(_ scene: PlayerScene) throws -> NSBitmapImageRep {
        scene.show(Moment(SceneTests.track, levels: Levels(), artwork: Artwork.image(for: SceneTests.track)))
        return NSBitmapImageRep(ciImage: CIImage(ioSurface: try #require(scene.snapshot())))
    }

    /// The average difference of points on a grid over a part of two pictures.
    private func difference(_ a: NSBitmapImageRep, _ from: CGRect, _ b: NSBitmapImageRep, _ to: CGRect) -> CGFloat {
        var sum: CGFloat = 0, count: CGFloat = 0
        for x in stride(from: 0.04, to: 1, by: 0.04) { for y in stride(from: 0.04, to: 1, by: 0.04) {
            guard let a = a.colorAt(x: Int(from.minX + x * from.width), y: Int(from.minY + y * from.height)), let b = b.colorAt(x: Int(to.minX + x * to.width), y: Int(to.minY + y * to.height)) else { continue }
            sum += abs(a.redComponent - b.redComponent) + abs(a.greenComponent - b.greenComponent) + abs(a.blueComponent - b.blueComponent)
            count += 3
        } }
        return sum / count
    }

    /// The invisible windows that take the clicks are put where `placement` says. The buttons, and all that moves, must be drawn there.
    @Test(arguments: everyPlayer.filter(\.canChangeTables)) func theButtonsAreWhereTheClicksGo(player: Player) throws {
        let (folder, name) = try makeFolder(), size = CGSize(width: 1800, height: 1182)
        defer { try? FileManager.default.removeItem(at: folder) }
        let look = Look(player: player, finish: 0, background: name, stand: Stand([player: .byHand(player, at: CGPoint(x: 0.4, y: 0.8), in: Self.size)])), placement = look.placement(in: folder)
        let own = try bitmap(#require(PlayerScene(look: Look(player: player, finish: 0), size: size, scale: 1))), placed = try bitmap(#require(PlayerScene(look: look, size: size, scale: 1, folder: folder)))
        for control in player.controls {
            let before = PictureSpace.onScreen(control.area, screen: size), after = PictureSpace.onScreen(control.area.applying(placement), screen: size)
            #expect(difference(own, before, placed, after) < 0.09, "\(control.label)")
            #expect(CGRect(origin: .zero, size: size).contains(after))
        }
    }

    /// While someone drags the player, only what is needed is drawn again. It must look as if all of it were.
    @Test(arguments: [Player.radio, .phone, .gram]) func movingThePlayerLooksLikeStartingAgain(player: Player) throws {
        let (folder, name) = try makeFolder(), size = CGSize(width: 520, height: 342), all = CGRect(x: 0, y: 0, width: 1040, height: 684)
        defer { try? FileManager.default.removeItem(at: folder) }
        let start = Spot.byHand(player, at: CGPoint(x: 0.5, y: 0.8), in: Self.size), goal = start.resized(to: start.size * 1.2, player: player).moved(by: CGSize(width: -30, height: 8), on: size, player: player)
        func look(_ spot: Spot) -> Look { Look(player: player, light: .dusk, background: name, stand: Stand([player: spot])) }
        let moved = try #require(PlayerScene(look: look(start), size: size, scale: 2, folder: folder)), before = try bitmap(moved)
        #expect(moved.move(to: goal) && moved.look == look(goal))
        let after = try bitmap(moved), fresh = try bitmap(#require(PlayerScene(look: look(goal), size: size, scale: 2, folder: folder)))
        #expect(difference(after, all, fresh, all) < 0.01 && difference(before, all, fresh, all) > 0.02, "\(difference(after, all, fresh, all)), \(difference(before, all, fresh, all))")
        // On its own table there is nothing to move.
        #expect(PlayerScene(look: Look(player: player, background: name), size: size, scale: 1, folder: folder)?.move(to: goal) == false)
    }

    /// A shadow falls on the furniture the player stands on, and not on the wall behind.
    @Test func theShadowStaysOnTheFurniture() throws {
        let (folder, name) = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let height = Outline.height(of: Self.size), half = Outline(height: height) { x, y in x < Outline.width / 2 && y > height / 3 } // ends right under the player
        func shade(_ x: Double, outline: String?) throws -> CGFloat {
            let spot = Spot.byHand(.radio, at: CGPoint(x: 0.49, y: 0.8), in: Self.size), look = Look(player: .radio, finish: 0, background: name, stand: Stand([.radio: spot], outline: outline))
            let photo = try #require(PlayerScene.picture(for: look)), placed = try #require(Backdrop.place(photo, of: look, on: name, in: folder)), foot = CGPoint(x: x, y: 484).applying(spot.placement)
            return colour(placed, foot.x, foot.y).blueComponent
        }
        let outline = try Backdrop.save(half, to: folder)
        let left = try shade(330, outline: outline), right = try shade(480, outline: outline), anywhere = try shade(480, outline: nil)
        #expect(left < 0.9 && anywhere < 0.9 && right > 0.97, "\(left), \(right), \(anywhere)")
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
        let outline = try Backdrop.save(Outline(height: 600) { x, _ in x > 500 }, to: folder), old = try Backdrop.save(Outline(height: 600) { x, _ in x > 500 }, to: folder)
        Backdrop.removeAll(except: [second, outline], in: folder)
        #expect(Set(try FileManager.default.contentsOfDirectory(atPath: folder.path)) == ["mine.png", second, outline] && second != name && old != outline)
    }

    /// The state file of an earlier version has no background, or a table that is no longer used.
    @Test func readsAnOlderLook() throws {
        let look = try JSONDecoder().decode(Look.self, from: Data(#"{"player":"hifi","light":"night","finishes":{"hifi":2}}"#.utf8))
        #expect(look.player == .hifi && look.finish == 2 && look.light == .night && look.background == nil && look.stand == nil)
        let table = try JSONDecoder().decode(Look.self, from: Data(#"{"player":"hifi","light":"day","finishes":{},"background":"x","pictureTable":{"edge":0.85,"middle":0.5,"zoom":1}}"#.utf8))
        #expect(table.background == "x" && table.spot == nil && table.placement() == .identity)
    }
}

@Suite struct FurnitureTests {
    private static let size = CGSize(width: 1600, height: 1000), height = Outline.height(of: size)

    /// The shape of a cabinet seen from the front and a little above: `back`, `front` and `bottom` are how far down they are, from 0 to 1.
    private func cabinet(back: Double = 0.5, front: Double = 0.6, bottom: Double = 0.9, left: Double = 0.2, right: Double = 0.8, tilt: Double = 0, without things: [Outline] = []) -> Outline {
        Outline(height: Self.height) { column, row in
            let x = (Double(column) + 0.5) / Double(Outline.width), y = (Double(row) + 0.5) / Double(Self.height) - (x - 0.5) * tilt
            guard !things.contains(where: { $0.contains(column, row) }), y >= back, y < bottom else { return false }
            let inset = y < front ? 0.05 * (front - y) / (front - back) : 0.004
            return x > left + inset && x < right - inset
        }
    }

    private func box(_ x: ClosedRange<Double>, _ y: ClosedRange<Double>) -> Outline {
        Outline(height: Self.height) { x.contains((Double($0) + 0.5) / Double(Outline.width)) && y.contains((Double($1) + 0.5) / Double(Self.height)) }
    }

    /// Where the player's feet and sides are, from 0 to 1 across and down the picture.
    private func area(_ player: Player, _ spot: Spot) -> CGRect {
        let body = Body.of(player, isAlone: spot.isAlone).frame.applying(spot.placement)
        return CGRect(x: (body.minX - spot.picture.minX) / spot.picture.width, y: (body.minY - spot.picture.minY) / spot.picture.height, width: body.width / spot.picture.width, height: body.height / spot.picture.height)
    }

    @Test(arguments: [0, 0.06, -0.06]) func findsTheFrontEdge(tilt: Double) throws {
        let furniture = try #require(Furniture(cabinet(tilt: tilt))), height = Double(Self.height)
        #expect(abs(furniture.left.x - 200) < 8 && abs(furniture.right.x - 800) < 8)
        #expect(abs(furniture.left.y / height - 0.6 + 0.3 * tilt) < 0.015 && abs(furniture.right.y / height - 0.6 - 0.3 * tilt) < 0.015, "\(furniture.left.y / height), \(furniture.right.y / height)")
        #expect(furniture.isLevel && furniture.score > 0.3)
    }

    @Test func mistrustsWhatIsNoFurniture() throws {
        #expect(Furniture(Outline(height: Self.height) { _, _ in false }) == nil)
        #expect(Furniture(box(0.5...0.515, 0.2...0.9)) == nil) // a pole
        #expect(Furniture(cabinet(tilt: 0.9))?.isLevel == false)
        #expect(Furniture(cabinet(back: 0.02, front: 0.1))?.score == 0) // no room above it
    }

    /// Every player is between the ends, near the edge, and in the picture.
    @Test(arguments: everyPlayer.filter(\.canChangeTables)) func playersStandOnTheEdge(player: Player) throws {
        let furniture = try #require(Furniture(cabinet())), spot = try #require(furniture.spot(for: player, in: Self.size)), place = area(player, spot)
        #expect(place.minX > 0.2 && place.maxX < 0.8 && place.minY > 0 && abs(place.midX - 0.5) < 0.02)
        #expect(place.maxY > 0.54 && place.maxY < 0.61, "\(place.maxY)")
        #expect(spot.picture.insetBy(dx: -0.01, dy: -0.01).contains(PictureSpace.bounds) && Spot.sizes.contains(spot.size))
    }

    @Test func playersGoWhereSomeoneClicked() throws {
        let furniture = try #require(Furniture(cabinet()))
        let one = try #require(furniture.spot(for: .phone, near: 0.1, in: Self.size)), other = try #require(furniture.spot(for: .phone, near: 0.72, in: Self.size)), left = area(.phone, one), right = area(.phone, other)
        #expect(left.minX > 0.2 && left.midX < 0.42 && right.midX > 0.58 && right.maxX < 0.8)
        #expect(furniture.spot(for: .hearth, in: Self.size) == nil)
    }

    /// Things on the furniture are found where they hide its far edge. A player hides them or leaves them alone.
    @Test(arguments: [Player.phone, .hifi, .radio, .tele]) func mindsWhatIsThereAlready(player: Player) async throws {
        let television = box(0.42...0.56, 0.3...0.56), vase = box(0.26...0.3, 0.47...0.57), things = [television, vase]
        var furniture = try #require(Furniture(cabinet(without: things)))
        await furniture.findThings { point in things.first { $0.contains(point) } }
        #expect(furniture.holds(CGPoint(x: 0.5, y: 0.4)) && furniture.holds(CGPoint(x: 0.28, y: 0.5)) && !furniture.holds(CGPoint(x: 0.7, y: 0.5)))
        #expect(furniture.outline.contains(CGPoint(x: 0.5, y: 0.4)))
        let spot = try #require(furniture.spot(for: player, in: Self.size)), body = Body.of(player, isAlone: spot.isAlone), back = spot.placement.inverted()
        for thing in things {
            var hidden = 0, all = 0
            for x in stride(from: 1, to: Outline.width, by: 4) { for y in stride(from: 1, to: Self.height, by: 4) where thing.contains(x, y) {
                let point = CGPoint(x: spot.picture.minX + Double(x) / Double(Outline.width) * spot.picture.width, y: spot.picture.minY + Double(y) / Double(Self.height) * spot.picture.height).applying(back)
                all += 1
                hidden += body.contains(point.x, point.y) ? 1 : 0
            } }
            let share = Double(hidden) / Double(all)
            #expect(share > 0.88 || share < 0.16, "\(share)")
        }
    }

    /// What is cut out at the foot of a television may be only that. The rest belongs to it, and the wall does not.
    @Test func seesAllOfAThing() async throws {
        let foot = box(0.43...0.55, 0.55...0.57), screen = box(0.42...0.56, 0.3...0.55), wall = box(0...1, 0...0.5)
        var furniture = try #require(Furniture(cabinet(without: [foot, screen])))
        await furniture.findThings { point in [foot, screen, wall].first { $0.contains(point) } }
        #expect(furniture.holds(CGPoint(x: 0.5, y: 0.56)) && furniture.holds(CGPoint(x: 0.5, y: 0.35)) && !furniture.holds(CGPoint(x: 0.5, y: 0.2)) && !furniture.holds(CGPoint(x: 0.1, y: 0.4)))
    }

    @Test func saysWhenThereIsNoRoom() throws {
        #expect(try #require(Furniture(cabinet(back: 0.03, front: 0.06))).spot(for: .gram, in: Self.size) == nil) // it would stick out of the picture
        // Someone can insist on a place all the same.
        let anyway = area(.gram, try #require(Furniture(cabinet())).spotAnyway(for: .gram, near: 0.4, in: Self.size))
        #expect(abs(anyway.maxY - 0.6) < 0.02 && abs(anyway.midX - 0.4) < 0.02, "\(anyway)")
    }

    /// Wherever someone clicks and whatever the shape of the picture, it fills the screen and the player is on it.
    @Test(arguments: everyPlayer.filter(\.canChangeTables)) func everySpotIsOnTheScreen(player: Player) {
        for size in [CGSize(width: 2560, height: 1440), CGSize(width: 1000, height: 1000), CGSize(width: 900, height: 1600), CGSize(width: 5000, height: 1000)] {
            for x in [0, 0.3, 1] { for y in [0, 0.5, 1] { for width in [0, 0.2, 1] {
                let spot = Spot.byHand(player, at: CGPoint(x: x, y: y), width: width, in: size)
                for spot in [spot, spot.resized(to: 3, player: player), spot.moved(by: CGSize(width: 900, height: -900), on: CGSize(width: 520, height: 342), player: player)] {
                    let body = Body.of(player, isAlone: spot.isAlone).frame.applying(spot.placement)
                    #expect(spot.picture.insetBy(dx: -0.01, dy: -0.01).contains(PictureSpace.bounds) && PictureSpace.bounds.insetBy(dx: -0.01, dy: -0.01).contains(body), "\(size) \(x) \(y) \(width)")
                    #expect(abs(spot.picture.width / spot.picture.height - size.width / size.height) < 0.001 && Spot.sizes.contains(spot.size))
                }
            } } }
        }
    }

    @Test func followsTheMouse() {
        let screen = CGSize(width: 520, height: 342), start = Spot.byHand(.phone, at: CGPoint(x: 0.5, y: 0.8), in: Self.size), before = area(.phone, start)
        let moved = area(.phone, start.moved(by: CGSize(width: 20, height: -10), on: screen, player: .phone)), smaller = area(.phone, start.resized(to: start.size * 0.8, player: .phone))
        #expect(moved.midX > before.midX && moved.maxY < before.maxY && abs(moved.width - before.width) < 0.0001)
        #expect(abs(smaller.midX - before.midX) < 0.0001 && abs(smaller.maxY - before.maxY) < 0.0001 && abs(smaller.width - before.width * 0.8) < 0.0001)
    }

    /// Without what lies next to them they are narrower, and otherwise the same.
    @Test(arguments: everyPlayer.filter(\.hasExtras)) func canLeaveOutWhatLiesNextToThem(player: Player) {
        let whole = Body.of(player, isAlone: false), alone = Body.of(player, isAlone: true)
        #expect(alone.frame.width < whole.frame.width - 20 && alone.frame.maxY <= whole.frame.maxY + 1 && player.source.picture(player.shadow(isAlone: true)) != nil)
        #expect(alone.cells.indices.count { alone.cells[$0] && !whole.cells[$0] } < 400)
    }

    @Test func survivesTheTripThroughTheFile() throws {
        let look = Look(player: .tape, background: "x", stand: Stand([.tape: .byHand(.tape, at: CGPoint(x: 0.4, y: 0.7), in: Self.size)], outline: "y"))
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

    /// They are drawn less often to save power, which shouldn't make them slow.
    @Test func levelsMoveAtTheSameSpeedHoweverOftenTheyAreDrawn() {
        func levels(perSecond rate: Int) -> (risen: Double, fallen: Double) {
            var levels = Levels()
            for _ in 0..<(rate / 10) { levels.follow(Sound(bands: Array(repeating: 1, count: Sound.bandCount), thump: 1), after: 1 / Double(rate)) }
            let risen = levels.thump
            for _ in 0..<(rate / 10 * 3) { levels.follow(.silence, after: 1 / Double(rate)) }
            return (risen, levels.thump)
        }
        let often = levels(perSecond: 30), seldom = levels(perSecond: 20)
        #expect(abs(often.risen - seldom.risen) < 1e-9 && abs(often.fallen - seldom.fallen) < 1e-9)
        #expect(often.risen > 0.9 && often.fallen < 0.3)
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
        for player in everyPlayer {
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
        for player in everyPlayer {
            for finish in player.finishes.indices {
                for light in Light.allCases { #expect(PlayerScene.picture(for: Look(player: player, finish: finish, light: light)) != nil) }
            }
            for part in ["mask", "shadow", "table"] where player.canChangeTables || part == "mask" { #expect(player.source.picture(part) != nil) }
        }
    }

    /// The fire comes round again without a break, whatever the time, and moves without music.
    @Test(arguments: Light.allCases) func theFireBurns(light: Light) throws {
        let film = try #require(Film.named("fire-\(light.rawValue)", of: Player.hearth.source))
        #expect(film.count == 240 && film === Film.named("fire-\(light.rawValue)", of: Player.hearth.source))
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

    @Test(arguments: everyPlayer) func draws(player: Player) throws {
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

    private func layers(of layer: CALayer) -> [CALayer] { [layer] + (layer.sublayers ?? []).flatMap(layers) }

    /// The window server runs animations at the display's full rate, which costs more power than everything else here
    /// together. Only short fades may be animations.
    @Test(arguments: everyPlayer) func nothingAnimatesForLong(player: Player) throws {
        let scene = try #require(PlayerScene(look: Look(player: player, finish: 0), size: CGSize(width: 900, height: 591), scale: 1))
        var track = Self.track
        track.isPlaying = true
        for second in 0..<2 { scene.show(Moment(track, levels: Levels(), artwork: Artwork.image(for: track), at: track.measuredAt + Double(second))) }
        for layer in layers(of: scene.root) {
            for animation in (layer.animationKeys() ?? []).compactMap(layer.animation) { #expect(animation.duration < 5 && animation.repeatCount == 0) }
        }
        #expect(scene.turns == [.tape, .boom, .hifi, .gram, mainframe].contains(player))
    }

    /// The reels turn while music plays, and carry on from where they stopped.
    @Test func reelsTurnOnlyWithMusic() throws {
        let scene = try #require(PlayerScene(look: Look(player: .tape, finish: 0), size: CGSize(width: 900, height: 591), scale: 1)), start = Self.track.measuredAt
        func show(isPlaying: Bool, at time: Double) -> [CATransform3D] {
            var track = Self.track
            track.isPlaying = isPlaying
            scene.show(Moment(track, levels: Levels(), artwork: Artwork.image(for: track), at: start + time))
            return layers(of: scene.root).filter { $0.cornerRadius > 0 }.map(\.transform)
        }
        func isSame(_ a: [CATransform3D], _ b: [CATransform3D]) -> Bool { a.count == b.count && zip(a, b).allSatisfy(CATransform3DEqualToTransform) }
        let first = show(isPlaying: true, at: 0), quarter = show(isPlaying: true, at: 0.6)
        #expect(first.count == 2 && !isSame(first, quarter))
        #expect(quarter.allSatisfy { abs(atan2($0.m12, $0.m11) - .pi / 2) < 1e-6 })
        #expect(isSame(quarter, show(isPlaying: false, at: 1)) && isSame(quarter, show(isPlaying: false, at: 50)))
        #expect(isSame(quarter, show(isPlaying: true, at: 90)) && !isSame(quarter, show(isPlaying: true, at: 90.6)))
    }

    /// Each of the Mainframe's lamps follows its own part of the sound, from the bass up.
    @Test(.enabled(if: everyPlayer.contains(mainframe))) func theMainframesLampsFollowTheSound() throws {
        let scene = try #require(PlayerScene(look: Look(player: mainframe, finish: 0), size: CGSize(width: 900, height: 591), scale: 1))
        func brightness(of band: Int) -> [Float] {
            var levels = Levels(), track = Self.track, bands = [Double](repeating: 0, count: Sound.bandCount)
            bands[band] = 1
            track.isPlaying = true
            for _ in 0..<60 { levels.follow(Sound(bands: bands, thump: 0)) }
            scene.show(Moment(track, levels: levels, artwork: Artwork.image(for: track), at: track.measuredAt))
            return layers(of: scene.root).map(\.opacity)
        }
        let bass = brightness(of: 1), treble = brightness(of: 13)
        #expect(zip(bass, treble).filter { $0 > $1 + 0.5 }.count == 1 && zip(bass, treble).filter { $1 > $0 + 0.5 }.count == 1)
    }

    /// The app watches this part of the screen to know whether anyone can see the player.
    @Test(arguments: everyPlayer) func everythingThatMovesIsWhereTheAppWatches(player: Player) throws {
        let size = CGSize(width: 1800, height: 1169), scene = try #require(PlayerScene(look: Look(player: player, finish: 0), size: size, scale: 1))
        var track = Self.track, levels = Levels(), before: [ObjectIdentifier: [AnyHashable]] = [:]
        track.isPlaying = true
        let watched = PictureSpace.onScreen(PictureSpace.player, screen: size).insetBy(dx: -4, dy: -4)
        for tick in 0..<30 {
            levels.follow(.simulated(at: Double(tick) / 5), after: 0.2)
            scene.show(Moment(track, levels: levels, artwork: Artwork.image(for: track), at: track.measuredAt + Double(tick) / 5))
            for layer in layers(of: scene.root) {
                let m = layer.transform, now: [AnyHashable] = [layer.contents.map { ObjectIdentifier($0 as AnyObject) }, layer.position.x, layer.position.y, layer.bounds.width, layer.bounds.height, layer.opacity, m.m11, m.m12, m.m41]
                defer { before[ObjectIdentifier(layer)] = now }
                guard let old = before[ObjectIdentifier(layer)], old != now else { continue }
                let place = layer.convert(layer.bounds, to: scene.root).intersection(scene.root.bounds)
                #expect(place.isEmpty || watched.contains(place), "\(player) \(place) \(watched)")
            }
        }
    }

    /// While music plays the screen saver looks like the desktop. In silence, a pool of light lies on it.
    @Test(arguments: everyPlayer) func theScreenSaverHasWanderingLight(player: Player) throws {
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
        let places: [(Player, CGFloat, ClosedRange<CGFloat>)] = [(.phone, 400, 90...168), (.dial, 285, 200...320), (.tape, 300, 150...178), (.radio, 300, -15...85), (.boom, 328, 275...300), (.hifi, 350, 45...200), (.hearth, 175, 135...250), (mainframe, 246, 295...373),
                                                             (.torch, 780, -20...80), (.trans, 780, -20...80), (.tele, 240, 150...235), (.gram, 250, 10...145)]
        for (player, x, ys) in places where everyPlayer.contains(player) {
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
        let players = everyPlayer.filter { $0.collection == nil }, size = CGSize(width: 900, height: 591)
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

struct PlayerPictureTests {
    /// The welcome window shows these to choose a player by.
    @Test func everyPlayerHasASmallPicture() throws {
        var seen: Set<Data> = []
        for player in everyPlayer {
            let picture = try #require(PlayerScene.still(of: Look(player: player, finish: 0), playing: .nothing, size: CGSize(width: 134, height: 84), scale: 2))
            #expect(picture.width == 268 && picture.height == 168)
            seen.insert(try #require(picture.dataProvider?.data) as Data)
        }
        #expect(seen.count == everyPlayer.count)
    }
}

/// What saves power: the app draws the parts itself, the fast ones stand still in Low Power Mode, and a fire dies down.
/// It is part of `SceneTests` so that the two take turns: scenes share a fire's film, which is made for one queue.
extension SceneTests { @Suite struct PowerTests {
    static let size = CGSize(width: 900, height: 591)

    private func moment(isPlaying: Bool = true, at time: Double = 0, rests: Bool = false, fireIsDown: Bool = false) -> Moment {
        var track = SceneTests.track, levels = Levels()
        track.isPlaying = isPlaying
        for _ in 0..<40 { levels.follow(rests || !isPlaying ? .silence : .simulated(at: 26)) }
        return Moment(track, levels: levels, artwork: Artwork.image(for: track), at: track.measuredAt + time, rests: rests, fireIsDown: fireIsDown)
    }

    /// What is on the screen. Unlike a still for macOS, it leaves out what is out of sight.
    private func picture(of scenes: [PlayerScene]) throws -> [UInt8] {
        let width = Int(Self.size.width), height = Int(Self.size.height)
        let context = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: sRGB, bitmapInfo: pixelLayout))
        context.concatenate(CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: CGFloat(height)))
        for scene in scenes { scene.root.render(in: context) }
        return Array(UnsafeBufferPointer(start: try #require(context.data).assumingMemoryBound(to: UInt8.self), count: width * height * 4))
    }

    private func layers(of layer: CALayer) -> [CALayer] { [layer] + (layer.sublayers ?? []).flatMap(layers) }
    private func reels(of scene: PlayerScene) -> [CATransform3D] { layers(of: scene.root).filter { $0.cornerRadius > 0 }.map(\.transform) }
    private func isSame(_ a: [CATransform3D], _ b: [CATransform3D]) -> Bool { a.count == b.count && zip(a, b).allSatisfy(CATransform3DEqualToTransform) }

    /// The app's window of parts, over a wallpaper that only shows the photograph, looks like the wallpaper drawing it all.
    @Test(arguments: everyPlayer) func thePartsFitOverThePhotograph(player: Player) throws {
        for light in [Light.day, .night] {
            let look = Look(player: player, finish: 1, light: light)
            let whole = try #require(PlayerScene(look: look, size: Self.size, scale: 1)), photograph = try #require(PlayerScene(look: look, size: Self.size, scale: 1))
            let parts = try #require(PlayerScene(look: look, size: Self.size, scale: 1, drawing: .parts))
            photograph.hidesParts = true
            for scene in [whole, photograph, parts] {
                scene.show(moment())
                scene.show(moment(at: 0.6))
            }
            let alone = try picture(of: [whole]), together = try picture(of: [photograph, parts]), bare = try picture(of: [photograph])
            let different = zip(alone, together).filter { abs(Int($0) - Int($1)) > 3 }.count
            #expect(different == 0, "\(player) \(light): \(different) of \(alone.count) differ")
            #expect(bare != alone && !photograph.turns && !photograph.followsSound && !photograph.neverRests, "\(player) \(light)")
            #expect(parts.turns == whole.turns && parts.followsSound == whole.followsSound && parts.neverRests == whole.neverRests)
        }
    }

    /// The same in front of someone's own picture, and standing in it.
    @Test(arguments: [Player.hifi, .tape, .phone, .tele, .hearth]) func thePartsFitInYourOwnPicture(player: Player) throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "euphoria-test-\(UUID().uuidString)"), file = folder.appending(path: "mine.png")
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let mine = try #require(CGContext(data: nil, width: 1536, height: 1024, bitsPerComponent: 8, bytesPerRow: 0, space: sRGB, bitmapInfo: pixelLayout))
        mine.setFillColor(hex(0x2f6f4f)); mine.fill([CGRect(x: 0, y: 512, width: 1536, height: 512)])
        mine.setFillColor(hex(0x6b4a2f)); mine.fill([CGRect(x: 0, y: 0, width: 1536, height: 512)])
        try NSBitmapImageRep(cgImage: try #require(mine.makeImage())).representation(using: .png, properties: [:])!.write(to: file)
        let name = try Backdrop.save(file, to: folder), spot = Spot.byHand(player, at: CGPoint(x: 0.5, y: 0.9), in: CGSize(width: 1536, height: 1024))
        for look in [Look(player: player, finish: 0, background: name), Look(player: player, finish: 0, background: name, stand: Stand([player: spot]))] {
            let whole = try #require(PlayerScene(look: look, size: Self.size, scale: 1, folder: folder)), photograph = try #require(PlayerScene(look: look, size: Self.size, scale: 1, folder: folder))
            let parts = try #require(PlayerScene(look: look, size: Self.size, scale: 1, folder: folder, drawing: .parts))
            photograph.hidesParts = true
            for scene in [whole, photograph, parts] {
                scene.show(moment())
                scene.show(moment(at: 0.6))
            }
            let alone = try picture(of: [whole]), together = try picture(of: [photograph, parts])
            let different = zip(alone, together).filter { abs(Int($0) - Int($1)) > 3 }.count
            #expect(different == 0, "\(player), stands in the picture: \(look.stand != nil): \(different) of \(alone.count) differ")
            #expect(parts.fastAreas == whole.fastAreas)
        }
    }

    /// The app watches these places to know whether anyone can see a part that needs many frames a second.
    @Test(arguments: everyPlayer) func knowsWhereItsFastPartsAre(player: Player) throws {
        let size = CGSize(width: 1800, height: 1169), look = Look(player: player, finish: 0)
        let scene = try #require(PlayerScene(look: look, size: size, scale: 1, drawing: .parts)), whole = try #require(PlayerScene(look: look, size: size, scale: 1))
        #expect(scene.fastAreas == whole.fastAreas)
        #expect(scene.fastAreas.isEmpty == !(scene.turns || scene.followsSound || scene.neverRests))
        #expect(scene.followsSound == player.followsSound)
        let watched = PictureSpace.onScreen(PictureSpace.player, screen: size).insetBy(dx: -4, dy: -4)
        #expect(scene.fastAreas.allSatisfy { !$0.isEmpty && watched.contains($0) }, "\(player) \(scene.fastAreas)")
        // Within one second of a song without an end, only the sound and the time move anything. All of that is in those places.
        let body = try #require(scene.root.sublayers?.first?.sublayers?.first)
        #expect(scene.root.sublayers?.first?.sublayers?.count == 1)
        var track = SceneTests.track, levels = Levels(), before: [ObjectIdentifier: [AnyHashable]] = [:], moved = 0
        track = PlaybackState(title: track.title, artist: track.artist, duration: 0, isPlaying: true, position: 0, measuredAt: track.measuredAt, volume: 0.7)
        for tick in 0..<12 {
            levels.follow(Sound(bands: [Double](repeating: tick % 2 == 0 ? 1 : 0.3, count: Sound.bandCount), thump: tick % 2 == 0 ? 1 : 0.2), after: 0.2)
            scene.show(Moment(track, levels: levels, artwork: Artwork.image(for: track), at: track.measuredAt + Double(tick) * 0.07))
            for part in body.sublayers ?? [] {
                let all = layers(of: part), turn = part.affineTransform(), scale = hypot(turn.a, turn.b)
                let now: [AnyHashable] = all.flatMap { [$0.contents.map { ObjectIdentifier($0 as AnyObject) }, $0.bounds.width, $0.bounds.height, $0.opacity, $0.transform.m11, $0.transform.m12, $0.transform.m41] as [AnyHashable] }
                defer { before[ObjectIdentifier(part)] = now }
                guard let old = before[ObjectIdentifier(part)], old != now else { continue }
                moved += 1
                // A round part turns inside its own circle, whatever the corners of its layer do.
                let frame = part.cornerRadius > 0 ? CGRect(x: part.position.x - part.bounds.width * scale / 2, y: part.position.y - part.bounds.height * scale / 2, width: part.bounds.width * scale, height: part.bounds.height * scale) : part.frame
                let place = body.convert(frame, to: scene.root).intersection(scene.root.bounds)
                #expect(scene.fastAreas.contains { $0.insetBy(dx: -1, dy: -1).contains(place) }, "\(player) \(place)")
            }
        }
        #expect((moved > 0) == !scene.fastAreas.isEmpty, "\(player)")
    }

    /// While the app draws the parts, the wallpaper keeps only the photograph and changes nothing. A still for macOS
    /// shows the whole player all the same, as it is by then.
    @Test func leavesThePartsToTheApp() throws {
        let scene = try #require(PlayerScene(look: Look(player: .tape, finish: 0), size: Self.size, scale: 1))
        scene.show(moment())
        let before = reels(of: scene), shown = try picture(of: [scene])
        #expect(scene.turns && before.count == 2)
        scene.hidesParts = true
        #expect(!scene.turns)
        scene.show(moment(at: 0.6))
        let bare = try picture(of: [scene])
        #expect(isSame(reels(of: scene), before) && bare != shown)
        func still(at moment: Moment?) throws -> Data {
            let surface = try #require(scene.snapshot(at: moment))
            surface.lock(options: .readOnly, seed: nil)
            defer { surface.unlock(options: .readOnly, seed: nil) }
            return Data(bytes: surface.baseAddress, count: surface.allocationSize)
        }
        let stillWithout = try still(at: moment(at: 0.6)), bareAgain = try picture(of: [scene])
        #expect(reels(of: scene).allSatisfy { abs(atan2($0.m12, $0.m11) - .pi / 2) < 1e-6 } && bareAgain == bare)
        scene.hidesParts = false
        scene.show(moment(at: 0.6))
        let stillWith = try still(at: nil), with = try picture(of: [scene])
        #expect(scene.turns && stillWith == stillWithout && with != bare)
    }

    /// In Low Power Mode what moves fast stands still where it was, and goes on from there.
    @Test func standsStillToSavePower() throws {
        let scene = try #require(PlayerScene(look: Look(player: .tape, finish: 0), size: Self.size, scale: 1))
        scene.show(moment())
        scene.show(moment(at: 0.6))
        let quarter = reels(of: scene)
        #expect(quarter.allSatisfy { abs(atan2($0.m12, $0.m11) - .pi / 2) < 1e-6 })
        scene.show(moment(at: 1.2, rests: true))
        scene.show(moment(at: 30, rests: true))
        #expect(isSame(reels(of: scene), quarter))
        scene.show(moment(at: 31))
        #expect(isSame(reels(of: scene), quarter))
        scene.show(moment(at: 31.6))
        #expect(reels(of: scene).allSatisfy { abs(abs(atan2($0.m12, $0.m11)) - .pi) < 1e-6 })

        var state = SharedState(playback: SceneTests.track), source = SoundSource()
        state.playback.isPlaying = true
        #expect(!state.isResting && !state.isFireDown && source.sound(for: state) != .silence)
        state.rests = true
        #expect(state.isResting && state.isFireDown && source.sound(for: state) == .silence)
        let now = Moment(state, levels: Levels(), artwork: Artwork.image(for: state.playback))
        #expect(now.rests && now.fireIsDown)
        state.isScreenSaverOn = true // a screen saver always moves
        #expect(!state.isResting && !state.isFireDown && source.sound(for: state) != .silence)
        state = SharedState(playback: SceneTests.track)
        state.fireIsDown = true
        #expect(state.isFireDown && !state.isResting)
    }

    /// A fire goes on burning while it dies down, then leaves its embers and wants no more frames.
    @Test(arguments: [PlayerScene.Layers.all, .parts]) func theFireDiesDown(drawing: PlayerScene.Layers) throws {
        func scene() throws -> PlayerScene { try #require(PlayerScene(look: Look(player: .hearth, light: .night), size: Self.size, scale: 1, drawing: drawing)) }
        let fire = try scene()
        fire.show(moment(isPlaying: false))
        let film = try #require(layers(of: fire.root).first { $0.contents.map { CFGetTypeID($0 as CFTypeRef) == CVPixelBufferGetTypeID() } ?? false })
        #expect(fire.neverRests && film.opacity == 1)
        fire.show(moment(isPlaying: false, at: 1, fireIsDown: true))
        #expect(fire.neverRests && film.opacity == 0 && film.animation(forKey: "fade") != nil)
        fire.show(moment(isPlaying: false, at: 1 + PlayerScene.fireFade - 0.1, fireIsDown: true))
        #expect(fire.neverRests)
        fire.show(moment(isPlaying: false, at: 1 + PlayerScene.fireFade, fireIsDown: true))
        #expect(!fire.neverRests)
        for animation in (film.animationKeys() ?? []).compactMap(film.animation) { #expect(animation.duration < 5 && animation.repeatCount == 0) }
        fire.show(moment(at: 60))
        #expect(fire.neverRests && film.opacity == 1)
        // One that is made while the fire is down doesn't flare up first.
        let late = try scene()
        late.show(moment(isPlaying: false, fireIsDown: true))
        #expect(!late.neverRests && layers(of: late.root).allSatisfy { $0.contents.map { CFGetTypeID($0 as CFTypeRef) != CVPixelBufferGetTypeID() } ?? true })
    }

    @Test func theStateSaysWhatSavesPower() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "euphoria-test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        var state = SharedState(playback: SceneTests.track, look: Look(player: .hearth))
        state.rests = true
        state.fireIsDown = true
        state.drawnByApp = [1, 3]
        try state.write(to: folder)
        #expect(SharedState.read(from: folder) == state)
        // A file from before any of this.
        var old = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(state)) as? [String: Any])
        for name in ["rests", "fireIsDown", "drawnByApp"] { old[name] = nil }
        let read = try JSONDecoder().decode(SharedState.self, from: JSONSerialization.data(withJSONObject: old))
        #expect(read.rests == nil && read.fireIsDown == nil && read.drawnByApp == nil && !read.isResting && !read.isFireDown)
    }

    /// The wallpaper only leaves the parts to the app while the app shows signs of life.
    @Test func theAppShowsSignsOfLife() throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "euphoria-test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: file) }
        #expect(AppPulse(file) == nil)
        let app = try #require(AppPulse(file, writes: true)), wallpaper = try #require(AppPulse(file))
        #expect(!wallpaper.isAlive())
        app.beat()
        #expect(wallpaper.isAlive() && wallpaper.isAlive(at: .now + AppPulse.interval) && !wallpaper.isAlive(at: .now + 2 * AppPulse.interval))
    }
} }
