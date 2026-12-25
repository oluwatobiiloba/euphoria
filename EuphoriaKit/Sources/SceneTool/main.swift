import CryptoKit
import EuphoriaKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

// What Tools/scene.sh runs. It says what is wrong with a scene, draws it, and puts it in a folder that holds the gallery.

struct Failure: LocalizedError { let errorDescription: String?; init(_ text: String) { errorDescription = text } }

func heic(_ image: CGImage, quality: Double) throws -> Data {
    let data = NSMutableData()
    guard let file = CGImageDestinationCreateWithData(data, UTType.heic.identifier as CFString, 1, nil) else { throw Failure("no HEIC on this Mac") }
    CGImageDestinationAddImage(file, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
    guard CGImageDestinationFinalize(file) else { throw Failure("a picture could not be written") }
    return data as Data
}

/// Reads and draws the scene, as Euphoria does before it adds one.
func looked(at folder: URL) throws -> SceneSource {
    let source = try ScenePack.read(folder)
    try ScenePack.tryOut(source)
    return source
}

// MARK: The key

let keyName = "Private key for signing Euphoria scenes", keyAccount = "euphoria-scenes"

/// Runs macOS's own keychain tool. The key only passes through pipes, so that no list of programs ever shows it.
func security(_ arguments: [String], input: String? = nil) throws -> (status: Int32, output: String) {
    let program = Process(), output = Pipe(), feed = Pipe()
    program.executableURL = URL(filePath: "/usr/bin/security")
    program.arguments = arguments
    program.standardOutput = output
    program.standardError = FileHandle.nullDevice
    program.standardInput = feed
    try program.run()
    if let input { feed.fileHandleForWriting.write(Data(input.utf8)) }
    try feed.fileHandleForWriting.close()
    let answer = output.fileHandleForReading.readDataToEndOfFile()
    program.waitUntilExit()
    return (program.terminationStatus, String(data: answer, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "")
}

func storedKey() throws -> Curve25519.Signing.PrivateKey? {
    let found = try security(["find-generic-password", "-s", keyName, "-a", keyAccount, "-w"])
    guard found.status == 0, let raw = Data(base64Encoded: found.output) else { return nil }
    return try Curve25519.Signing.PrivateKey(rawRepresentation: raw)
}

func makeKey() throws -> Curve25519.Signing.PrivateKey {
    let key = Curve25519.Signing.PrivateKey()
    _ = try security(["-i"], input: "add-generic-password -s \"\(keyName)\" -a \(keyAccount) -j \"Installed copies of Euphoria accept no scenes without it. Keep a copy somewhere safe.\" -w \(key.rawRepresentation.base64EncodedString())\n")
    guard try storedKey()?.publicKey.rawRepresentation == key.publicKey.rawRepresentation else { throw Failure("the key could not be put in the keychain") }
    return key
}

// MARK: The gallery's folder

func catalogue(in gallery: URL, key: Curve25519.Signing.PrivateKey) throws -> SceneCatalogue {
    let url = gallery.appending(path: SceneCatalogue.fileName)
    guard FileManager.default.fileExists(atPath: url.path) else { return SceneCatalogue() }
    return try SceneCatalogue.read(try Data(contentsOf: url), publicKey: key.publicKey.rawRepresentation.base64EncodedString())
}

func write(_ list: SceneCatalogue, in gallery: URL, key: Curve25519.Signing.PrivateKey) throws {
    try list.signed(with: key).write(to: gallery.appending(path: SceneCatalogue.fileName), options: .atomic)
}

func signingKey() throws -> Curve25519.Signing.PrivateKey {
    guard let key = try storedKey() else { throw Failure("there is no key for signing scenes in this Mac's keychain. If you have a copy, put it back; Tools/scene.sh key makes a new one, which installed copies of Euphoria don't know") }
    guard key.publicKey.rawRepresentation.base64EncodedString() == SceneCatalogue.publicKey else { throw Failure("the key in the keychain isn't the one this Euphoria accepts scenes from") }
    return key
}

func run() throws {
    let words = Array(CommandLine.arguments.dropFirst()), files = FileManager.default
    func folder(_ index: Int) -> URL { URL(filePath: words[index], directoryHint: .isDirectory) }
    switch (words.first, words.count) {
    case ("key", 1):
        let old = try storedKey(), key = try old ?? makeKey()
        print(old == nil ? "Made a key and put it in the login keychain, as “\(keyName)”." : "There is a key already, in the login keychain, as “\(keyName)”.")
        print("Its public half, for SceneCatalogue.publicKey:  \(key.publicKey.rawRepresentation.base64EncodedString())")
    case ("check", 2):
        let file = try looked(at: folder(1)).file
        print("\(file.name) (\(file.id)), version \(file.version): nothing wrong. \(file.finishes.count) finishes, \(file.parts.count) parts, \(file.buttons.count) buttons, \((Double(try ScenePack.pack(folder(1)).count) / 1e6).formatted(.number.precision(.fractionLength(1)))) MB.")
    case ("draw", 3):
        let source = try looked(at: folder(1)), out = folder(2)
        try files.createDirectory(at: out, withIntermediateDirectories: true)
        for finish in source.file.finishes.indices { for light in Light.allCases {
            guard let still = ScenePack.still(of: source, finish: finish, light: light, size: CGSize(width: 1800, height: 1142)) else { throw Failure("it can't be drawn") }
            try heic(still, quality: 0.8).write(to: out.appending(path: "\(source.file.id)-\(finish)-\(light.rawValue).heic"))
        } }
        print("Drew \(source.file.name) in \(out.path)")
    case ("add", 3), ("add", 4):
        let key = try signingKey(), source = try looked(at: folder(1)), gallery = folder(2), file = source.file
        guard !file.id.hasPrefix(SceneLibrary.ownPrefix), !Player.builtIn.contains(Player(file.id)) else { throw Failure("“\(file.id)” can't be the id of a scene in the gallery") }
        var list = try catalogue(in: gallery, key: key)
        let old = list.scenes.first { $0.id == file.id }, pack = try ScenePack.pack(folder(1))
        if let old, old.pack != SceneCatalogue.fingerprint(pack), old.version >= file.version { throw Failure("the gallery has version \(old.version) of \(file.name). Raise “version” in scene.json to \(old.version + 1), so that people who have it are offered the new one") }
        guard let still = ScenePack.still(of: source, size: CGSize(width: 480, height: 305), scale: 2) else { throw Failure("it can't be drawn") }
        let preview = try heic(still, quality: 0.75), entry = SceneCatalogue.Entry(file, about: words.count == 4 ? words[3] : old?.about, pack: pack, preview: preview)
        for (path, data) in [(entry.packPath, pack), (entry.previewPath, preview)] {
            let url = gallery.appending(path: path)
            try files.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
        }
        if let index = list.scenes.firstIndex(where: { $0.id == file.id }) { list.scenes[index] = entry } else { list.scenes.insert(entry, at: 0) }
        try write(list, in: gallery, key: key)
        if let old, old.version != entry.version { for path in [old.packPath, old.previewPath] { try? files.removeItem(at: gallery.appending(path: path)) } }
        print("\(file.name), version \(file.version), is in \(gallery.path): \((Double(pack.count) / 1e6).formatted(.number.precision(.fractionLength(1)))) MB. Nobody sees it until that is pushed.")
    case ("remove", 3):
        let key = try signingKey(), gallery = folder(2)
        var list = try catalogue(in: gallery, key: key)
        guard let index = list.scenes.firstIndex(where: { $0.id == words[1] }) else { throw Failure("the gallery has no scene “\(words[1])”") }
        let old = list.scenes.remove(at: index)
        try write(list, in: gallery, key: key)
        for path in [old.packPath, old.previewPath] { try? files.removeItem(at: gallery.appending(path: path)) }
        print("\(old.name) is no longer in the gallery once that is pushed. People who have it keep it.")
    case ("verify", 2):
        let gallery = folder(1), list = try SceneCatalogue.read(Data(contentsOf: gallery.appending(path: SceneCatalogue.fileName)))
        for entry in list.scenes {
            let pack = try Data(contentsOf: gallery.appending(path: entry.packPath)), preview = try Data(contentsOf: gallery.appending(path: entry.previewPath))
            guard SceneCatalogue.fingerprint(pack) == entry.pack, SceneCatalogue.fingerprint(preview) == entry.preview, pack.count == entry.size else { throw Failure("the files of \(entry.name) aren't the ones that were signed") }
        }
        print("The gallery is signed and whole: \(list.scenes.map { "\($0.name) \($0.version)" }.joined(separator: ", "))")
    default:
        throw Failure("use Tools/scene.sh check, draw, add, remove, verify or key: it says how at its top")
    }
}

do { try run() } catch {
    FileHandle.standardError.write(Data("\(error.localizedDescription)\n".utf8))
    exit(1)
}
