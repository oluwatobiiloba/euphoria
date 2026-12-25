import AppKit
import CryptoKit
import Foundation
import Testing
@testable import EuphoriaKit

/// Scenes come from files, some of them made by strangers. A wrong one must be turned down, and never reach the wallpaper.
@Suite struct SceneFileTests {
    static func file(_ change: (inout [String: Any]) -> Void = { _ in }) throws -> SceneFile {
        var all: [String: Any] = [
            "format": 1, "id": "own-test", "name": "Test", "version": 1, "finishes": ["One"],
            "buttons": [["does": "playPause", "area": [380, 400, 40, 40]]],
            "parts": [["type": "display", "frame": [100, 100, 200, 60], "draw": [["text": "{title:20}", "at": [110, 130], "size": 20, "font": "display", "colour": "#ffffff"]]]],
        ]
        change(&all)
        return try JSONDecoder().decode(SceneFile.self, from: JSONSerialization.data(withJSONObject: all))
    }

    private static func part(_ values: [String: Any]) throws -> [String] { try file { $0["parts"] = [values] }.check() }

    @Test(arguments: everyPlayer) func nothingIsWrongWithOurOwn(player: Player) throws {
        let source = try #require(SceneLibrary.source(of: player))
        #expect(source.check() == [] && source.file.id == player.rawValue)
        #expect(source.file.finishes.count == 4 && source.canChangeRoom)
        let again = try JSONDecoder().decode(SceneFile.self, from: JSONEncoder().encode(source.file))
        #expect(again == source.file)
    }

    @Test func aSimpleOneIsFine() throws { #expect(try Self.file().check() == []) }

    /// Each of these would crash the wallpaper, stall it, fill the memory or show nothing.
    @Test(arguments: [
        ("a band there isn't", ##"{"type":"pulse","frame":[1,1,9,9],"band":16,"draw":[]}"##),
        ("too many bars", ##"{"type":"equaliser","frame":[1,1,9,9],"bars":17,"spacing":3,"width":2,"draw":[]}"##),
        ("a channel there isn't", ##"{"type":"needle","frame":[1,1,9,9],"pivot":[1,1],"length":5,"channel":9}"##),
        ("a part as large as a house", ##"{"type":"lamp","frame":[0,0,1e9,1e9],"draw":[]}"##),
        ("a part turned inside out", ##"{"type":"lamp","frame":[0,0,-50,20],"draw":[]}"##),
        ("a part behind the eye", ##"{"type":"lamp","frame":[1,1,9,9],"depth":-14,"draw":[]}"##),
        ("no place", ##"{"type":"reel"}"##),
        ("lines without end", ##"{"type":"lamp","frame":[1,1,900,900],"draw":[{"grid":[0,0,900,900],"every":0,"line":0.1,"across":true,"colour":"#ffffff"}]}"##),
        ("too many copies", ##"{"type":"lamp","frame":[1,1,9,9],"draw":[{"times":1000000,"by":[1,0],"draw":[{"fill":[1,1,1,1],"colour":"#ffffff"}]}]}"##),
        ("copies of copies of copies", ##"{"type":"lamp","frame":[1,1,9,9],"draw":[{"times":100,"by":[1,0],"draw":[{"times":100,"by":[1,0],"draw":[{"fill":[1,1,1,1],"colour":"#ffffff"}]}]}]}"##),
        ("a colour there isn't", ##"{"type":"bar","frame":[1,1,9,9],"colour":"mauve"}"##),
        ("two things at once", ##"{"type":"lamp","frame":[1,1,9,9],"draw":[{"fill":[1,1,1,1],"circle":[1,1,1],"colour":"#ffffff"}]}"##),
        ("words nobody knows", ##"{"type":"display","frame":[1,1,9,9],"draw":[{"text":"{password}","at":[1,1],"size":9,"font":"print","colour":"#ffffff"}]}"##),
        ("a title on a lamp", ##"{"type":"lamp","frame":[1,1,9,9],"draw":[{"text":"{title:9}","at":[1,1],"size":9,"font":"print","colour":"#ffffff"}]}"##),
        ("one stop", ##"{"type":"lamp","frame":[1,1,9,9],"draw":[{"glow":[1,1,9,9],"stops":[[0,"#ffffff"]]}]}"##),
        ("a film from elsewhere", ##"{"type":"film","frame":[1,1,9,9],"film":"../../secret"}"##),
        ("a picture from elsewhere", ##"{"type":"lamp","frame":[1,1,9,9],"draw":[{"picture":"/etc/passwd","area":[1,1,9,9]}]}"##),
        ("a label that is all hole", ##"{"type":"label","at":[9,9,5],"hole":5}"##),
    ]) func turnsDown(what: String, part: String) throws {
        let values = try #require(try JSONSerialization.jsonObject(with: Data(part.utf8)) as? [String: Any])
        #expect(try !Self.part(values).isEmpty, "\(what)")
    }

    @Test(arguments: ["", "../evil", "Boom", "a/b", ".hidden", "-x", "ü", String(repeating: "a", count: 41)]) func turnsDownTheId(id: String) throws {
        #expect(try !Self.file { $0["id"] = id }.check().isEmpty)
        #expect(SceneLibrary.source(of: Player(id)) == nil)
    }

    @Test func turnsDownTheRest() throws {
        let wrong: [(inout [String: Any]) -> Void] = [
            { $0["format"] = 2 }, { $0["finishes"] = [String]() }, { $0["name"] = "Two\nlines" }, { $0["buttons"] = [[String: Any]]() }, { $0["version"] = 0 },
            { $0["colours"] = ["paint": ["#ffffff", "#000000"]] }, { $0["colours"] = ["paint": ["day": "#ffffff"]] }, { $0["colours"] = ["a": ["b"], "b": ["a"]] },
            { $0["buttons"] = [["does": "playPause"]] }, { $0["buttons"] = [["does": "playPause", "area": [1, 1, 9, 9]], ["does": "jump", "area": [1, 1, 9, 9], "to": 7]] },
            { $0["parts"] = Array(repeating: ["type": "reel", "at": [9, 9, 9]] as [String: Any], count: 81) },
        ]
        for (index, change) in wrong.enumerated() { #expect(try !Self.file(change).check().isEmpty, "number \(index)") }
        // What isn't even the right kind of thing can't be read at all.
        for change: (inout [String: Any]) -> Void in [{ $0["parts"] = [["type": "rocket"]] }, { $0["buttons"] = [["does": "delete", "area": [1, 1, 9, 9]]] }, { $0["parts"] = [["type": "reel", "at": [1, 2]]] }, { $0["parts"] = [["type": "bar", "frame": [1, 1, 9, 9], "colour": "#12"]] }] {
            #expect(throws: (any Error).self) { try Self.file(change) }
        }
    }

    @Test func writesWhatIsPlaying() throws {
        let start = Date.now, track = PlaybackState(title: "A Song With a Rather Long Name", artist: "Someone", duration: 1000, isPlaying: false, position: 754, measuredAt: start, volume: 0.355)
        let moment = Moment(track, levels: Levels(), artwork: Artwork.image(for: track), at: start)
        func text(_ template: String) throws -> String { try #require(SceneFile.Template(template)).text(at: moment) }
        #expect(try text("{artist:20}: {elapsed} of it, {remaining}") == "Someone: 12:34 of it, -4:06")
        #expect(try text("{title:6}") == "A Song" && text("{volume}%") == "36%")
        #expect(try text("{minuteTens}{minuteOnes}.{secondTens}{secondOnes}") == "12.34")
        for wrong in ["{", "{title}", "{title:0}", "{title:900}", "{elapsed:3}", "a {b"] { #expect(SceneFile.Template(wrong) == nil, "\(wrong)") }
        #expect(SceneFile.Template("plain }")?.changes == false)
    }

    @Test func coloursFollowTheFinishAndTheLight() throws {
        let file = try Self.file { $0["finishes"] = ["One", "Two"]; $0["colours"] = ["ring": ["#ff0000", "#00ff00@0.5"], "paint": ["day": "#ffffff", "dusk": "#888888", "night": "#000000"]] }
        #expect(file.check() == [])
        let source = SceneSource(file: file, folder: URL(filePath: "/nowhere"), prefix: "", stamp: "test")
        func colour(_ text: String, _ finish: Int, _ light: Light) throws -> [CGFloat] {
            let colour = try #require(SceneFile.Colour(text))
            return try #require(SceneArtist(source: source, finish: finish, light: light).colour(colour).components)
        }
        #expect(try colour("ring", 0, .day) == [1, 0, 0, 1] && colour("ring", 1, .day) == [0, 1, 0, 0.5] && colour("ring@0.25", 1, .night) == [0, 1, 0, 0.25])
        #expect(try colour("paint", 0, .night) == [0, 0, 0, 1] && colour("#0000ff@0", 0, .day) == [0, 0, 1, 0])
    }
}

/// Adding, replacing and removing scenes. One after another, because they change what the library finds.
@Suite(.serialized) struct SceneLibraryTests {
    /// A small scene: a plain picture with every kind of part that the players inside Euphoria leave out.
    static func scene(_ id: String, version: Int = 1, change: (inout SceneFile) -> Void = { _ in }) throws -> URL {
        _ = everyPlayer // sets up where scenes are
        let folder = FileManager.default.temporaryDirectory.appending(path: "euphoria-scene-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (name, colour, width) in [("0-day", UInt32(0x808080), 1040), ("arm", 0xff0000, 40)] {
            let context = try #require(CGContext(data: nil, width: width, height: name == "arm" ? 200 : 660, bitsPerComponent: 8, bytesPerRow: 0, space: sRGB, bitmapInfo: pixelLayout))
            context.setFillColor(hex(colour)); context.fill([CGRect(x: 0, y: 0, width: 1040, height: 660)])
            let picture = CIImage(cgImage: try #require(context.makeImage()))
            try CIContext().heifRepresentation(of: picture, format: .BGRA8, colorSpace: sRGB)?.write(to: folder.appending(path: "\(name).heic"))
        }
        var file = SceneFile(id: id, name: "Test Scene", version: version, buttons: [.init(.playPause, area: .init(380, 400, 40, 40))])
        var arm = SceneFile.Drawing(), lamp = SceneFile.Drawing()
        arm.picture = "arm"; arm.area = .init(398, 200, 4, 100)
        lamp.circle = .init(200, 200, 20); lamp.colour = .init("#ffffff")
        var hand = SceneFile.Part(.hand, at: .init(400, 300, 100), draw: [arm]), pulse = SceneFile.Part(.pulse, frame: .init(180, 180, 40, 40), draw: [lamp])
        (hand.from, hand.to) = (0, 90)
        pulse.band = 3
        file.parts = [hand, pulse]
        change(&file)
        try JSONEncoder().encode(file).write(to: folder.appending(path: "scene.json"))
        return folder
    }

    private func pixel(_ image: CGImage, _ x: CGFloat, _ y: CGFloat) -> NSColor {
        let place = PictureSpace.onScreen(CGRect(x: x, y: y, width: 0, height: 0), screen: CGSize(width: image.width, height: image.height))
        return NSBitmapImageRep(cgImage: image).colorAt(x: Int(place.minX), y: Int(place.minY))!
    }

    @Test func comesAndGoes() throws {
        let id = "own-comes", folder = try Self.scene(id)
        defer { try? FileManager.default.removeItem(at: folder) }
        #expect(!Player(id).isThere && Player.ifThere(id) == nil)
        let player = try SceneLibrary.add(try ScenePack.pack(folder), as: nil)
        defer { try? SceneLibrary.remove(player) }
        #expect(player == Player(id) && player.isThere && player.isOwn && player.name == "Test Scene" && player.followsSound && !player.canChangeTables)
        #expect(SceneLibrary.added().contains(player) && !Player.builtIn.contains(player))

        // It is shown wherever a player is, and the Boombox stands in for it when it has gone.
        var state = SharedState(look: Look(player: player, finish: 0))
        state.displays = [7: player]
        #expect(state.look(forScreenSaver: false).player == player && state.look(on: 7, forScreenSaver: false).player == player)
        let scene = try #require(PlayerScene(look: state.look, size: CGSize(width: 900, height: 591), scale: 1))
        #expect(scene.followsSound && !scene.turns)

        // An improved one takes its place at once.
        let better = try Self.scene(id, version: 2) { $0.name = "Better" }
        defer { try? FileManager.default.removeItem(at: better) }
        try SceneLibrary.add(try ScenePack.pack(better), as: id)
        #expect(player.name == "Better" && player.version == 2)

        try SceneLibrary.remove(player)
        #expect(!player.isThere && !SceneLibrary.added().contains(player))
        #expect(state.look(forScreenSaver: false).player == .boom && state.look(on: 7, forScreenSaver: false).player == .boom)
        #expect(player.name == "Boombox" && !player.controls.isEmpty) // whatever still asks gets an answer
    }

    @Test func drawsWhatTheOthersDoNot() throws {
        let folder = try Self.scene("own-draws")
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = try ScenePack.read(folder), size = CGSize(width: 1040, height: 660)
        func still(at position: Double, band: Int) throws -> CGImage {
            let track = PlaybackState(title: "", artist: "", duration: 100, isPlaying: false, position: position, volume: 1)
            var levels = Levels(), bands = [Double](repeating: 0, count: Sound.bandCount)
            bands[band] = 1
            for _ in 0..<60 { levels.follow(Sound(bands: bands, thump: 0)) }
            let scene = try #require(PlayerScene(look: Look(player: .boom, finish: 0), size: size, scale: 1, source: source, finish: 0))
            return try #require(scene.still(at: Moment(track, levels: levels, artwork: Artwork.image(for: track))))
        }
        // The arm is a picture that points up at the start and to the right at the end, and the lamp follows its own band.
        let start = try still(at: 0, band: 3), end = try still(at: 100, band: 4)
        #expect(pixel(start, 400, 230).redComponent > 0.9 && pixel(start, 470, 300).redComponent < 0.7)
        #expect(pixel(end, 400, 230).redComponent < 0.7 && pixel(end, 470, 300).redComponent > 0.9)
        #expect(pixel(start, 200, 200).greenComponent > 0.9 && pixel(end, 200, 200).greenComponent < 0.7)
        // A dark light on grey: `screen` would leave it grey.
        let dark = try Self.scene("own-dark") { $0.parts[1].blend = .normal; $0.parts[1].draw?[0].colour = .init("#000000") }
        defer { try? FileManager.default.removeItem(at: dark) }
        let track = PlaybackState(title: "", artist: "", duration: 100, isPlaying: false, position: 0, volume: 1)
        var levels = Levels()
        for _ in 0..<60 { levels.follow(Sound(bands: [Double](repeating: 1, count: Sound.bandCount), thump: 1)) }
        let shaded = try #require(PlayerScene(look: Look(player: .boom, finish: 0), size: size, scale: 1, source: try ScenePack.read(dark), finish: 0)?.still(at: Moment(track, levels: levels, artwork: Artwork.image(for: track))))
        #expect(pixel(shaded, 200, 200).greenComponent < 0.1)
        // With one photograph, it is there for every light.
        try ScenePack.tryOut(source)
    }

    @Test func turnsDownWhatIsNotRight() throws {
        let folder = try Self.scene("own-wrong"), good = try ScenePack.pack(folder)
        defer { try? FileManager.default.removeItem(at: folder) }
        func isTurnedDown(_ pack: Data, as id: String? = nil) -> Bool { (try? SceneLibrary.add(pack, as: id)) == nil }
        #expect(isTurnedDown(Data()) && isTurnedDown(Data("hello".utf8)) && isTurnedDown(good.dropLast(1)) && isTurnedDown(good + [0]))
        #expect(isTurnedDown(good, as: "reel")) // another one than was asked for
        // Any single wrong byte in the list of files, or in what they say, does no harm.
        var random = SystemRandomNumberGenerator()
        for _ in 0..<150 {
            var pack = good
            pack[Int.random(in: 0..<min(1200, pack.count), using: &random)] = UInt8.random(in: 0...255, using: &random)
            let new = FileManager.default.temporaryDirectory.appending(path: "euphoria-unpack-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: new, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: new) }
            if (try? ScenePack.unpack(pack, into: new)) != nil { _ = try? ScenePack.read(new) }
        }
        // A list that names files elsewhere.
        for name in ["../../evil.heic", "/tmp/evil.heic", "a/b.heic", "evil.sh", "..heic", "scene.json/x", "Evil.heic"] {
            let list = try JSONSerialization.data(withJSONObject: [["name": name, "size": 1]])
            var pack = Data("EUPHORIA SCENE 1\n".utf8)
            withUnsafeBytes(of: UInt32(list.count).littleEndian) { pack.append(contentsOf: $0) }
            #expect(isTurnedDown(pack + list + [0]), "\(name)")
        }
        // Someone else's scene can't pass for one of ours, or for one from the gallery.
        for id in ["boom", "reel"] {
            let other = try Self.scene(id)
            defer { try? FileManager.default.removeItem(at: other) }
            #expect(isTurnedDown(try ScenePack.pack(other)))
        }
        #expect((try? FileManager.default.contentsOfDirectory(atPath: SceneLibrary.folder.path))?.contains { $0.hasPrefix(".new-") } != true) // nothing is left lying about
    }

    /// Each sign fills its place, and points the right way.
    @Test func drawsTheSignsOnButtons() throws {
        func dark(_ symbol: SceneFile.Drawing.Symbol) throws -> (left: Int, right: Int) {
            let context = try #require(CGContext(data: nil, width: 100, height: 100, bitsPerComponent: 8, bytesPerRow: 400, space: sRGB, bitmapInfo: pixelLayout))
            context.concatenate(CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: 100))
            var drawing = SceneFile.Drawing()
            (drawing.symbol, drawing.area, drawing.colour) = (symbol, .init(10, 10, 80, 80), .init("#ffffff"))
            let artist = SceneArtist(source: Player.boom.source, finish: 0, light: .day)
            artist.draw(artist.steps([drawing]), Pen(context: context, unit: 1), nil)
            let pixels = UnsafeBufferPointer(start: try #require(context.data).assumingMemoryBound(to: UInt8.self), count: 40_000)
            func count(_ columns: Range<Int>) -> Int { (0..<100).reduce(0) { sum, y in sum + columns.count { pixels[(y * 100 + $0) * 4] > 128 } } }
            #expect(count(0..<9) == 0 && count(91..<100) == 0, "\(symbol)")
            return (count(0..<50), count(50..<100))
        }
        for symbol in SceneFile.Drawing.Symbol.allCases { let ink = try dark(symbol); #expect(ink.left + ink.right > 800, "\(symbol)") }
        let play = try dark(.play), next = try dark(.next), previous = try dark(.previous)
        #expect(play.left > play.right && abs(next.left - previous.right) < 60 && abs(next.right - previous.left) < 60)
    }

    /// A scene that was fine can be damaged later. It is as if it had gone, and it comes back when it is mended.
    @Test func noticesDamage() throws {
        let folder = try Self.scene("own-damaged")
        defer { try? FileManager.default.removeItem(at: folder) }
        let player = try SceneLibrary.add(try ScenePack.pack(folder), as: nil), json = SceneLibrary.folder.appending(path: "own-damaged/scene.json"), good = try Data(contentsOf: json)
        defer { try? SceneLibrary.remove(player) }
        try Data("{}".utf8).write(to: json)
        #expect(!player.isThere)
        try good.write(to: json)
        #expect(player.isThere)
    }

    /// What Euphoria wrote down before scenes were files still means the same.
    @Test func readsAnOlderState() throws {
        let old = #"{"playback":{"title":"A","artist":"B","duration":1,"isPlaying":false,"position":0,"measuredAt":0,"volume":0.5},"look":{"player":"hifi","light":"dusk","finishes":{"hifi":2,"boom":1}},"screenSaver":"gram","isScreenSaverOn":false,"displays":{"3":"tape"}}"#
        let state = try JSONDecoder().decode(SharedState.self, from: Data(old.utf8))
        #expect(state.look.player == .hifi && state.look.finish == 2 && state.screenSaver == .gram && state.displays == [3: .tape])
        let new = try #require(String(data: JSONEncoder().encode(state), encoding: .utf8))
        #expect(new.contains(#""player":"hifi""#) && new.contains(#""screenSaver":"gram""#))
    }
}

@Suite struct SceneCatalogueTests {
    private let key = Curve25519.Signing.PrivateKey()
    private var publicKey: String { key.publicKey.rawRepresentation.base64EncodedString() }

    private func entry(_ id: String, format: Int = 1) -> SceneCatalogue.Entry {
        var file = SceneFile(id: id, name: id.capitalized)
        file.format = format
        return SceneCatalogue.Entry(file, about: "About it", pack: Data("pack".utf8), preview: Data("preview".utf8))
    }

    @Test func onlyTakesWhatWeSigned() throws {
        let list = SceneCatalogue(scenes: [entry("reel"), entry("later", format: 9)]), signed = try list.signed(with: key)
        #expect(try SceneCatalogue.read(signed, publicKey: publicKey) == list)
        #expect(list.scenes.map(\.isForThisEuphoria) == [true, false])
        #expect(throws: SceneCatalogue.Problem.notSigned) { try SceneCatalogue.read(signed) } // another key than Euphoria's own
        for index in stride(from: 0, to: signed.count, by: 7) {
            var changed = signed
            changed[index] ^= 1
            #expect(throws: (any Error).self, "byte \(index)") { try SceneCatalogue.read(changed, publicKey: publicKey) }
        }
        #expect(throws: (any Error).self) { try SceneCatalogue.read(Data(), publicKey: publicKey) }
    }

    @Test func leavesOutWhatHasNoPlaceThere() throws {
        let list = SceneCatalogue(scenes: [entry("reel"), entry("boom"), entry("own-mine"), entry("../up"), entry("reel")])
        #expect(try SceneCatalogue.read(try list.signed(with: key), publicKey: publicKey).scenes.map(\.id) == ["reel"])
        #expect(entry("reel").packPath == "packs/reel-1.euphoriascene")
    }

    @Test func hasARealKey() throws {
        let raw = try #require(Data(base64Encoded: SceneCatalogue.publicKey))
        #expect((try? Curve25519.Signing.PublicKey(rawRepresentation: raw)) != nil)
    }
}
