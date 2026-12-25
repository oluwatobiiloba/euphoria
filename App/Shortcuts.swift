import AppIntents
import EuphoriaKit

/// What Euphoria offers to Shortcuts, Siri and Focus. macOS opens Euphoria for these if it isn't running.
/// It asks which players there are, because people can add some.
struct PlayerChoice: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Player"
    static let defaultQuery = PlayerQuery()

    let id: String
    let name: String

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
    var player: Player { Player(id) }

    init(_ player: Player) { (id, name) = (player.rawValue, player.name) }
}

struct PlayerQuery: EntityStringQuery {
    func entities(for ids: [String]) async throws -> [PlayerChoice] { ids.compactMap(Player.ifThere).map(PlayerChoice.init) }
    func entities(matching text: String) async throws -> [PlayerChoice] { try await suggestedEntities().filter { $0.name.localizedStandardContains(text) } }
    func suggestedEntities() async throws -> [PlayerChoice] { (Player.builtIn + SceneLibrary.added()).map(PlayerChoice.init) }
}

enum LightChoice: String, AppEnum {
    case automatic, day, dusk, night

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Light"
    static let caseDisplayRepresentations: [LightChoice: DisplayRepresentation] = [
        .automatic: "Auto (Time of Day)", .day: "Morning", .dusk: "Dusk", .night: "Night",
    ]
}

struct ChangePlayer: AppIntent {
    static let title: LocalizedStringResource = "Change Player"
    static let description = IntentDescription("Puts another music player on the desktop.")

    @Parameter(title: "Player") var player: PlayerChoice

    static var parameterSummary: some ParameterSummary { Summary("Change the player to \(\.$player)") }

    @MainActor
    func perform() async throws -> some IntentResult {
        if player.player.isThere { AppModel.shared.look.player = player.player }
        return .result()
    }
}

struct ChangeLight: AppIntent {
    static let title: LocalizedStringResource = "Change Light"
    static let description = IntentDescription("Changes the light in the player's room.")

    @Parameter(title: "Light") var light: LightChoice

    static var parameterSummary: some ParameterSummary { Summary("Change the light to \(\.$light)") }

    @MainActor
    func perform() async throws -> some IntentResult {
        AppModel.shared.light = Light(rawValue: light.rawValue)
        return .result()
    }
}

/// In System Settings > Focus, under Focus Filters. macOS runs it without a player when the Focus ends.
struct PlayerDuringFocus: SetFocusFilterIntent {
    static let title: LocalizedStringResource = "Choose a Player"
    static let description = IntentDescription("Shows this player while the Focus is on.")

    @Parameter(title: "Player") var player: PlayerChoice?

    var displayRepresentation: DisplayRepresentation {
        player?.displayRepresentation ?? "No player"
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        AppModel.shared.focusPlayer = player?.player
        return .result()
    }
}

struct EuphoriaShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: ChangePlayer(), phrases: ["Change the player in \(.applicationName)", "Show the \(\.$player) in \(.applicationName)"],
                    shortTitle: "Change Player", systemImageName: "radio")
        AppShortcut(intent: ChangeLight(), phrases: ["Change the light in \(.applicationName)", "Make it \(\.$light) in \(.applicationName)"],
                    shortTitle: "Change Light", systemImageName: "sun.horizon")
    }
}
