import CoreGraphics
import Foundation

/// A player in its room, by the id of its scene. Some are inside Euphoria, and people can add others, so there is no
/// list of all of them here: `SceneLibrary` knows which there are.
public struct Player: RawRepresentable, Codable, Hashable, Identifiable, Sendable {
    public let rawValue: String

    public init(rawValue: String) { self.rawValue = rawValue }
    public init(_ id: String) { rawValue = id }

    public init(from decoder: any Decoder) throws { rawValue = try decoder.singleValueContainer().decode(String.self) }
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }

    public var id: Self { self }

    /// Six classics, a radio over a fire, and four players from an African childhood.
    public static let phone = Player("phone"), dial = Player("dial"), tape = Player("tape"), radio = Player("radio"), boom = Player("boom"), hifi = Player("hifi"), hearth = Player("hearth")
    public static let torch = Player("torch"), trans = Player("trans"), tele = Player("tele"), gram = Player("gram")

    /// Those inside Euphoria, which are always there.
    public static let builtIn: [Player] = [.phone, .dial, .tape, .radio, .boom, .hifi, .hearth, .torch, .trans, .tele, .gram]

    /// What is shown when a scene is gone.
    public static let fallback = Player.boom

    /// Whether its scene can be shown now.
    public var isThere: Bool { SceneLibrary.source(of: self) != nil }

    /// This player, or the one that stands in for it if its scene is gone or damaged.
    public var orFallback: Player { isThere ? self : .fallback }

    /// The player if its scene is there. For choices that were made earlier.
    public static func ifThere(_ id: String) -> Player? {
        let player = Player(id)
        return player.isThere ? player : nil
    }

    var source: SceneSource {
        guard let source = SceneLibrary.source(of: self) ?? SceneLibrary.source(of: .fallback) else { fatalError("Euphoria's own scenes are missing") }
        return source
    }

    private var file: SceneFile { source.file }

    public var name: String { file.name }
    public var author: String? { file.author }
    public var collection: String? { file.collection }
    public var version: Int { file.version }
    public var finishes: [String] { file.finishes }
    public var sounds: SceneFile.Sounds? { file.sounds }

    /// Whether the person made it, or got it from someone who did, and not from the gallery.
    public var isOwn: Bool { rawValue.hasPrefix(SceneLibrary.ownPrefix) }

    /// Whether a person's own picture can take the place of its room. Without an outline of the player, it can't.
    public var canChangeRoom: Bool { source.canChangeRoom }

    /// Whether it has meters, speakers or lights that move with the sound.
    public var followsSound: Bool { file.parts.contains { [.pulse, .flare, .cone, .equaliser, .needle].contains($0.type) } }

    /// Players under the headings they are listed by, with those that have none first.
    public static func grouped(_ players: [Player]) -> [(title: String?, players: [Player])] {
        var groups: [(title: String?, players: [Player])] = []
        for player in players {
            let title = player.isOwn ? "Your Scenes" : player.collection
            if let index = groups.firstIndex(where: { $0.title == title }) { groups[index].players.append(player) } else { groups.append((title, [player])) }
        }
        let first = groups.filter { $0.title == nil }, own = groups.filter { $0.title == "Your Scenes" }
        return first + groups.filter { $0.title != nil && $0.title != "Your Scenes" } + own
    }
}

public enum Light: String, CaseIterable, Codable, Identifiable, Sendable {
    case day, dusk, night

    public var id: Self { self }
    public var name: String { self == .day ? "Morning" : rawValue.capitalized }
}

/// Which player is on the table. Each player remembers its own finish.
public struct Look: Codable, Equatable, Sendable {
    public var player = Player.boom
    public var light = Light.day
    /// The name of a picture in Euphoria's folder to put behind the player, or nil for the player's own room.
    public var background: String?
    /// Where the players stand in that picture, or nil for each to stand on its own table in front of it.
    public var stand: Stand?
    /// Changes when the scene on show has been replaced by a newer one, so that it is drawn again.
    public var edition: Int?
    private var finishes = [Player.boom.rawValue: 1]

    public init(player: Player = .boom, finish: Int = 1, light: Light = .day, background: String? = nil, stand: Stand? = nil) {
        self.player = player
        self.light = light
        self.background = background
        self.stand = stand
        self.finish = finish
    }

    /// Never one that the player doesn't have: a newer version of its scene may have fewer.
    public var finish: Int {
        get { min(finishes[player.rawValue] ?? 0, player.finishes.count - 1) }
        set { finishes[player.rawValue] = min(max(newValue, 0), player.finishes.count - 1) }
    }

    /// Where the player stands in the person's picture, or nil if it is on its own table.
    public var spot: Spot? { background != nil && player.canChangeTables ? stand?[player] : nil }

    /// From places in the player's own scene to where they are now. A picture that is gone leaves it in its own room.
    public func placement(in folder: URL = SharedState.folder) -> CGAffineTransform {
        guard let spot, let background, FileManager.default.fileExists(atPath: folder.appending(path: background).path) else { return .identity }
        return spot.placement
    }
}
