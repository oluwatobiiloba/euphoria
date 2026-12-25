import CoreGraphics
import Foundation
import ImageIO
import Synchronization

/// A scene that is ready to show: what its file says, and where its pictures are.
public struct SceneSource: Sendable, Equatable {
    public static func == (one: SceneSource, other: SceneSource) -> Bool { one.stamp == other.stamp && one.photograph === other.photograph && one.file == other.file }

    public let file: SceneFile
    let folder: URL
    /// What the names of its files begin with. The scenes inside Euphoria share one folder.
    let prefix: String
    /// Changes when the scene does.
    let stamp: String
    /// A copy of the photograph to use for every finish and light, while the scene is being made.
    var photograph: CGImage?

    func url(_ name: String, _ ending: String) -> URL { folder.appending(path: "\(prefix)\(name).\(ending)") }

    func has(_ name: String, _ ending: String) -> Bool { FileManager.default.fileExists(atPath: url(name, ending).path) }

    func picture(_ name: String) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url(name, "heic") as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
    }

    /// The photograph for a finish and a light. A scene may have only one for each finish, taken by day.
    func photograph(finish: Int, light: Light) -> CGImage? {
        photograph ?? picture("\(finish)-\(light.rawValue)") ?? picture("\(finish)-\(Light.day.rawValue)")
    }

    /// Whether a person's own picture can take the place of its room.
    public var canChangeRoom: Bool { has("mask", "heic") }

    // MARK: Whether it is all there

    /// The longest side a picture may have. The wallpaper has every one it shows in memory, unpacked.
    static let longestSide = 5200

    /// What is wrong with the scene's file, and with the files next to it. Empty if nothing is.
    public func check() -> [String] {
        var problems = file.check()
        guard problems.isEmpty else { return problems }
        func look(at name: String, isNeeded: Bool = true, as shape: CGSize? = nil) {
            guard has(name, "heic") else { return isNeeded ? problems.append("\(name).heic is missing") : () }
            guard let source = CGImageSourceCreateWithURL(url(name, "heic") as CFURL, nil), let facts = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
                  let width = facts[kCGImagePropertyPixelWidth] as? Int, let height = facts[kCGImagePropertyPixelHeight] as? Int, width > 0, height > 0 else { return problems.append("\(name).heic can't be read") }
            if max(width, height) > Self.longestSide { problems.append("\(name).heic is \(width) by \(height) pixels, and \(Self.longestSide) is the most") }
            if let shape, abs(Double(width) / Double(height) - shape.width / shape.height) > 0.02 { problems.append("\(name).heic is \(width) by \(height) pixels: it has to have the shape of \(Int(shape.width)) by \(Int(shape.height))") }
        }
        let shape = PictureSpace.bounds.size
        for finish in file.finishes.indices { for light in Light.allCases { look(at: "\(finish)-\(light.rawValue)", isNeeded: light == .day, as: shape) } }
        look(at: "mask", isNeeded: file.standsOnFurniture == true, as: shape)
        look(at: "shadow", isNeeded: file.standsOnFurniture == true, as: shape)
        look(at: "table", isNeeded: false, as: shape)
        for name in ["alone-mask", "alone-shadow"] { look(at: name, isNeeded: file.hasExtras == true, as: shape) }
        for name in file.pictures { look(at: name) }
        for film in file.films { for light in Light.allCases where !has("\(film)-\(light.rawValue)", "mov") { problems.append("\(film)-\(light.rawValue).mov is missing") } }
        return problems
    }
}

/// The scenes there are: those inside Euphoria, and those people have added, each in a folder of its own.
public enum SceneLibrary {
    /// Where added scenes go. The wallpaper may read everything in Euphoria's folder.
    /// Tests point this elsewhere before anything else happens, and nothing else changes it.
    nonisolated(unsafe) public internal(set) static var folder = SharedState.folder.appending(path: "Scenes")

    /// The ids of scenes that people made themselves begin with this, and no others do.
    public static let ownPrefix = "own-"

    /// What was found last, by id. Added scenes are looked at again when their file has changed.
    private static let known = Mutex<[String: (stamp: String, source: SceneSource?)]>([:])

    /// The scene of a player, or nil if there is none, or it is damaged.
    public static func source(of player: Player) -> SceneSource? {
        let id = player.rawValue
        if Player.builtIn.contains(player) {
            if let found = known.withLock({ $0[id] }) { return found.source }
            let source = Bundle.module.url(forResource: id, withExtension: "json", subdirectory: "Players").flatMap { read($0, prefix: id + "-", stamp: id) }
            known.withLock { $0[id] = (id, source) }
            return source
        }
        guard SceneFile.isName(id) else { return nil }
        return source(in: folder.appending(path: id), id: id)
    }

    /// The scene in a folder, if it is all there.
    static func source(in folder: URL, id: String) -> SceneSource? {
        let url = folder.appending(path: "scene.json"), facts = try? FileManager.default.attributesOfItem(atPath: url.path), key = folder.path
        guard let facts, let changed = facts[.modificationDate] as? Date, let number = facts[.systemFileNumber] as? Int else {
            known.withLock { $0[key] = nil }
            return nil
        }
        let stamp = "\(key) \(number) \(changed.timeIntervalSinceReferenceDate)"
        if let found = known.withLock({ $0[key] }), found.stamp == stamp { return found.source }
        var source = read(url, prefix: "", stamp: stamp)
        if let found = source, found.file.id != id || !found.check().isEmpty { source = nil }
        known.withLock { $0[key] = (stamp, source) }
        return source
    }

    static func read(_ url: URL, prefix: String, stamp: String) -> SceneSource? {
        guard let data = try? Data(contentsOf: url), let file = try? JSONDecoder().decode(SceneFile.self, from: data) else { return nil }
        return SceneSource(file: file, folder: url.deletingLastPathComponent(), prefix: prefix, stamp: stamp)
    }

    /// The scenes people have added that can be shown, by name.
    public static func added() -> [Player] {
        let folders = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return folders.map { Player($0) }.filter { !Player.builtIn.contains($0) && $0.isThere }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}
