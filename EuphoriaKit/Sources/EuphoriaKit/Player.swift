import CoreGraphics
import Foundation

/// Six classics, a radio over a fire, a mainframe's tape unit, and four players from an African childhood. The raw values name their pictures.
public enum Player: String, CaseIterable, Codable, Identifiable, Sendable {
    case phone, dial, tape, radio, boom, hifi, hearth, reel
    case torch, trans, tele, gram

    public static let africanChildhood: [Player] = [.torch, .trans, .tele, .gram]
    public static let classics = allCases.filter { !africanChildhood.contains($0) }

    public var id: Self { self }

    public var name: String {
        switch self {
        case .phone: "Phone"
        case .dial: "Jog Player"
        case .tape: "Cassette"
        case .radio: "Radio"
        case .boom: "Boombox"
        case .hifi: "Hi-Fi"
        case .hearth: "Fireside Radio"
        case .reel: "Mainframe"
        case .torch: "Torch Radio"
        case .trans: "Transistor"
        case .tele: "Parlour TV"
        case .gram: "Radiogram"
        }
    }

    /// Whether it has meters, speakers or lights that move with the sound.
    public var followsSound: Bool {
        switch self {
        case .boom, .hifi, .hearth, .reel, .torch, .tele, .gram: true
        case .phone, .dial, .tape, .radio, .trans: false
        }
    }

    public var finishes: [String] {
        switch self {
        case .phone: ["Pearl", "Plum", "Lagoon", "Graphite"]
        case .dial: ["Coral", "Cream", "Mint", "Navy"]
        case .tape: ["Blue", "Yellow", "Silver", "Red"]
        case .radio: ["Walnut", "Cherry", "Oak", "Ebony"]
        case .boom: ["Silver", "Red", "Black", "Sky"]
        case .hifi: ["Teak", "Walnut", "White Ash", "Black"]
        case .hearth: ["Walnut", "Cherry", "Oak", "Ebony"]
        case .reel: ["Pebble", "Blue", "Red", "Mustard"]
        case .torch: ["Red", "Blue", "Black", "Mustard"]
        case .trans: ["Tan", "Dark Brown", "Oxblood", "Olive"]
        case .tele: ["Charcoal", "Wood", "Maroon", "Cream"]
        case .gram: ["Walnut", "Mahogany", "Blond", "Ebony"]
        }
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
    private var finishes = [Player.boom.rawValue: 1]

    public init(player: Player = .boom, finish: Int = 1, light: Light = .day, background: String? = nil, stand: Stand? = nil) {
        self.player = player
        self.light = light
        self.background = background
        self.stand = stand
        self.finish = finish
    }

    public var finish: Int {
        get { finishes[player.rawValue] ?? 0 }
        set { finishes[player.rawValue] = min(max(newValue, 0), player.finishes.count - 1) }
    }

    /// Where the player stands in the person's picture, or nil if it is on its own table.
    public var spot: Spot? { background != nil && player.canChangeTables ? stand?[player] : nil }

    /// From places in the player's own scene to where they are now. A picture that is gone leaves it in its own room.
    public func placement(in folder: URL = SharedState.folder) -> CGAffineTransform {
        guard let spot, let background, FileManager.default.fileExists(atPath: folder.appending(path: background).path) else { return .identity }
        return spot.placement
    }

    var picture: String { "\(player.rawValue)-\(finish)-\(light.rawValue)" }
}
