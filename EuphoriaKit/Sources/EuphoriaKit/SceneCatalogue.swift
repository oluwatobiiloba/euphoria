import CryptoKit
import Foundation

/// The scenes in the gallery. Its file is signed as a whole and has the fingerprint of every other file in the gallery, so
/// one signature vouches for all of them, wherever they are kept.
public struct SceneCatalogue: Codable, Equatable, Sendable {
    public struct Entry: Codable, Equatable, Identifiable, Sendable {
        public var id, name: String
        public var author, about, collection: String?
        public var version, format: Int
        public var finishes: [String]
        /// Of the pack, in bytes.
        public var size: Int
        /// SHA-256, in hexadecimal.
        public var pack, preview: String

        public init(_ file: SceneFile, about: String?, pack: Data, preview: Data) {
            (id, name, author, collection, version, format, finishes) = (file.id, file.name, file.author, file.collection, file.version, file.format, file.finishes)
            self.about = about
            size = pack.count
            self.pack = SceneCatalogue.fingerprint(pack)
            self.preview = SceneCatalogue.fingerprint(preview)
        }

        /// Where its files are, from the catalogue. A new version has new names, so nothing on the way can mix them up.
        public var packPath: String { "packs/\(id)-\(version).\(ScenePack.ending)" }
        public var previewPath: String { "previews/\(id)-\(version).heic" }

        public var isForThisEuphoria: Bool { format <= SceneFile.newestFormat }
    }

    public var scenes: [Entry]

    public init(scenes: [Entry] = []) { self.scenes = scenes }

    /// An entry that this Euphoria can't read, or that has no place in a gallery, is left out, and the rest are still there.
    public init(from decoder: any Decoder) throws {
        struct Item: Decodable { let entry: Entry?; init(from decoder: any Decoder) throws { entry = try? Entry(from: decoder) } }
        let all = try decoder.container(keyedBy: CodingKeys.self).decode([Item].self, forKey: .scenes).compactMap(\.entry)
        var seen: Set<String> = []
        scenes = all.filter { SceneFile.isName($0.id) && !$0.id.hasPrefix(SceneLibrary.ownPrefix) && !Player.builtIn.contains(Player($0.id)) && (1...100_000).contains($0.version) && (1...ScenePack.largest).contains($0.size) && seen.insert($0.id).inserted }
    }

    // MARK: Its signature

    public static let fileName = "catalogue.signed"
    /// The public half of the key that scenes are signed with. The private half is in the maintainer's keychain, and isn't
    /// the one that updates of Euphoria are signed with. See `Tools/scene.sh`.
    public static let publicKey = "KQXzCoMPdSldjS36z2VEPgRPXUQBbxEvQ3UxOfGRRfg="

    private static let start = "euphoria-scenes-1 "

    public enum Problem: LocalizedError {
        case notSigned, unreadable
        public var errorDescription: String? {
            switch self {
            case .notSigned: "The gallery's list isn't signed by Euphoria's makers, so it wasn't used."
            case .unreadable: "The gallery's list can't be read."
            }
        }
    }

    /// The first line has the signature, and the list follows as it was signed.
    public func signed(with key: Curve25519.Signing.PrivateKey) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let list = try encoder.encode(self)
        return Data((Self.start + (try key.signature(for: Data(Self.start.utf8) + list)).base64EncodedString() + "\n").utf8) + list
    }

    public static func read(_ file: Data, publicKey: String = Self.publicKey) throws -> SceneCatalogue {
        guard file.count < 2_000_000, let end = file.firstIndex(of: 10), let line = String(data: file[..<end], encoding: .utf8), line.hasPrefix(start) else { throw Problem.unreadable }
        let list = Data(file[file.index(after: end)...])
        guard let signature = Data(base64Encoded: String(line.dropFirst(start.count))), let raw = Data(base64Encoded: publicKey), let key = try? Curve25519.Signing.PublicKey(rawRepresentation: raw),
              key.isValidSignature(signature, for: Data(start.utf8) + list) else { throw Problem.notSigned }
        guard let catalogue = try? JSONDecoder().decode(SceneCatalogue.self, from: list) else { throw Problem.unreadable }
        return catalogue
    }

    public static func fingerprint(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }
}
