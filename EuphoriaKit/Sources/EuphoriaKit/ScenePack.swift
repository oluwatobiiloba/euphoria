import CoreGraphics
import Foundation

/// A scene in one file, `.euphoriascene`: a first line that says what it is, a list of the files in it, and then the files
/// one after the other. They are pictures and films, which don't get any smaller, so nothing is compressed. The names in
/// the list can only ever be those of files in a scene's own folder.
public enum ScenePack {
    public static let ending = "euphoriascene"
    private static let start = Data("EUPHORIA SCENE 1\n".utf8)
    /// More than twice the largest scene so far.
    public static let largest = 64_000_000

    public enum Problem: LocalizedError {
        case notAScene, tooLarge, damaged
        case wrong([String])
        case unexpected(String)
        case cannotDraw
        case notFromAFile

        public var errorDescription: String? {
            switch self {
            case .notAScene: "This isn't a Euphoria scene."
            case .tooLarge: "This scene is too large."
            case .damaged: "This scene is damaged or incomplete."
            case .wrong(let problems): "This scene can't be used: \(problems.prefix(3).joined(separator: "; "))\(problems.count > 3 ? "; and \(problems.count - 3) more" : "")."
            case .unexpected(let id): "This is another scene than expected (“\(id.prefix(40))”)."
            case .cannotDraw: "This scene can't be drawn."
            case .notFromAFile: "Only scenes that people made themselves can be opened from a file. Look for this one in the gallery."
            }
        }
    }

    private struct Item: Codable { let name: String, size: Int }

    /// Packs the scene in a folder. Anything else that lies there is left out.
    public static func pack(_ folder: URL) throws -> Data {
        let source = try read(folder), files = FileManager.default
        var names = ["scene.json"]
        for finish in source.file.finishes.indices { names += Light.allCases.map { "\(finish)-\($0.rawValue).heic" } }
        names += ["mask", "table", "shadow"].map { $0 + ".heic" }
        if source.file.hasExtras == true { names += ["alone-mask.heic", "alone-shadow.heic"] }
        names += source.file.pictures.sorted().map { $0 + ".heic" }
        for film in source.file.films.sorted() { names += Light.allCases.map { "\(film)-\($0.rawValue).mov" } }
        var seen: Set<String> = []
        let there = names.filter { seen.insert($0).inserted && files.fileExists(atPath: folder.appending(path: $0).path) }
        let contents = try there.map { try Data(contentsOf: folder.appending(path: $0)) }
        let list = try JSONEncoder().encode(zip(there, contents).map { Item(name: $0, size: $1.count) })
        var pack = start
        withUnsafeBytes(of: UInt32(list.count).littleEndian) { pack.append(contentsOf: $0) }
        pack.append(list)
        for content in contents { pack.append(content) }
        guard pack.count <= largest else { throw Problem.tooLarge }
        return pack
    }

    /// Puts the files of a pack in an empty folder. Nothing in them has been looked at yet.
    static func unpack(_ pack: Data, into folder: URL) throws {
        guard pack.count <= largest else { throw Problem.tooLarge }
        guard pack.starts(with: start) else { throw Problem.notAScene }
        var rest = pack.dropFirst(start.count)
        guard rest.count >= 4 else { throw Problem.damaged }
        let length = rest.prefix(4).enumerated().reduce(0) { $0 | Int($1.element) << ($1.offset * 8) }
        rest = rest.dropFirst(4)
        guard length <= 100_000, rest.count >= length, let items = try? JSONDecoder().decode([Item].self, from: Data(rest.prefix(length))) else { throw Problem.damaged }
        rest = rest.dropFirst(length)
        guard (1...120).contains(items.count), Set(items.map(\.name)).count == items.count, items.allSatisfy({ isAllowed($0.name) && $0.size >= 0 && $0.size <= largest }),
              items.reduce(0, { $0 + $1.size }) == rest.count else { throw Problem.damaged }
        for item in items {
            try Data(rest.prefix(item.size)).write(to: folder.appending(path: item.name))
            rest = rest.dropFirst(item.size)
        }
    }

    static func isAllowed(_ name: String) -> Bool {
        if name == "scene.json" { return true }
        let halves = name.split(separator: ".", omittingEmptySubsequences: false)
        return halves.count == 2 && SceneFile.isName(String(halves[0])) && (halves[1] == "heic" || halves[1] == "mov")
    }

    // MARK: Looking at a scene before it is used

    /// The scene in a folder, if nothing is wrong with it.
    public static func read(_ folder: URL) throws -> SceneSource {
        let url = folder.appending(path: "scene.json"), data = try Data(contentsOf: url)
        guard data.count <= 400_000 else { throw Problem.tooLarge }
        let file: SceneFile
        do { file = try JSONDecoder().decode(SceneFile.self, from: data) } catch {
            // Something this Euphoria doesn't know may be what a newer one can show.
            if let needs = try? JSONDecoder().decode(Needs.self, from: data), needs.format > SceneFile.newestFormat { throw Problem.wrong(["it needs a newer Euphoria"]) }
            throw Problem.wrong([describe(error)])
        }
        let source = SceneSource(file: file, folder: folder, prefix: "", stamp: "\(folder.path) \(UUID().uuidString)"), problems = source.check()
        guard problems.isEmpty else { throw Problem.wrong(problems) }
        return source
    }

    private struct Needs: Decodable { let format: Int }

    private static func describe(_ error: any Error) -> String {
        func place(_ context: DecodingError.Context) -> String { context.codingPath.map { $0.intValue.map { "\($0 + 1)" } ?? $0.stringValue }.joined(separator: " ") }
        return switch error {
        case DecodingError.keyNotFound(let key, let context): "scene.json: “\(key.stringValue)” is missing\(context.codingPath.isEmpty ? "" : " in \(place(context))")"
        case DecodingError.typeMismatch(_, let context), DecodingError.valueNotFound(_, let context), DecodingError.dataCorrupted(let context): "scene.json: \(context.codingPath.isEmpty ? "" : "\(place(context)): ")\(context.debugDescription)"
        default: "scene.json can't be read"
        }
    }

    /// Opens every picture and draws the scene in every light, with music and without. What can't be shown is found out
    /// here, and not by the wallpaper.
    public static func tryOut(_ source: SceneSource) throws {
        for finish in source.file.finishes.indices {
            for light in Light.allCases { try autoreleasepool { if source.photograph(finish: finish, light: light) == nil { throw Problem.cannotDraw } } }
        }
        for name in source.file.pictures { try autoreleasepool { if source.picture(name) == nil { throw Problem.cannotDraw } } }
        for light in Light.allCases {
            for film in source.file.films where Film.named("\(film)-\(light.rawValue)", of: source)?.frame(at: 0) == nil { throw Problem.cannotDraw }
            try autoreleasepool { if still(of: source, light: light, size: CGSize(width: 900, height: 571), isPlaying: light != .dusk) == nil { throw Problem.cannotDraw } }
        }
    }

    /// A small picture of a scene that may not have been added yet.
    public static func still(of source: SceneSource, finish: Int = 0, light: Light = .day, size: CGSize, scale: CGFloat = 1, isPlaying: Bool = true) -> CGImage? {
        let look = Look(player: Player(source.file.id), finish: 0, light: light)
        let track = PlaybackState(title: "Late Bus Home", artist: "Paper Lanterns", duration: 214, isPlaying: isPlaying, position: 76, volume: 0.6)
        var levels = Levels()
        if isPlaying { for _ in 0..<40 { levels.follow(.simulated(at: 26)) } }
        return PlayerScene(look: look, size: size, scale: scale, source: source, finish: finish)?.still(at: Moment(track, levels: levels, artwork: Artwork.image(for: track), at: track.measuredAt))
    }
}

// MARK: - Adding and removing

extension SceneLibrary {
    /// Adds the scene in a pack, or puts it in the place of an older one. It has to pass every check first, and until then
    /// it lies where nothing looks for scenes.
    /// `id` is the scene it has to be. Without one it is a file from somewhere else, and has to be someone's own scene.
    @discardableResult
    public static func add(_ pack: Data, as id: String?) throws -> Player {
        let files = FileManager.default, new = folder.appending(path: ".new-\(UUID().uuidString)")
        try files.createDirectory(at: new, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: new) }
        try ScenePack.unpack(pack, into: new)
        let source = try ScenePack.read(new), found = source.file.id
        guard id.map({ $0 == found }) ?? found.hasPrefix(ownPrefix), !Player.builtIn.contains(Player(found)) else { throw ScenePack.Problem.unexpected(found) }
        try ScenePack.tryOut(source)
        let place = folder.appending(path: found)
        if files.fileExists(atPath: place.path) { _ = try files.replaceItemAt(place, withItemAt: new) } else { try files.moveItem(at: new, to: place) }
        guard Player(found).isThere else { throw ScenePack.Problem.damaged }
        return Player(found)
    }

    /// Takes an added scene away. Those inside Euphoria stay.
    public static func remove(_ player: Player) throws {
        guard !Player.builtIn.contains(player), SceneFile.isName(player.rawValue) else { return }
        try FileManager.default.removeItem(at: folder.appending(path: player.rawValue))
    }

    /// Clears away what was being added when Euphoria was stopped.
    public static func tidy() {
        for name in (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [] where name.hasPrefix(".new-") { try? FileManager.default.removeItem(at: folder.appending(path: name)) }
    }
}
