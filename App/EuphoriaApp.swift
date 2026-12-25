import AppKit
import EuphoriaKit
import os
import SwiftUI

/// Readable with:  log show --last 10m --predicate 'subsystem == "com.novacaneapp.Euphoria"'
let log = Logger(subsystem: "com.novacaneapp.Euphoria", category: "app")

@main
struct EuphoriaApp: App {
    @State private var model = AppModel.shared
    private let updates = Updates()

    var body: some Scene {
        MenuBarExtra("Euphoria", systemImage: "radio") { MenuView(model: model, updates: updates) }
        Window("Welcome to Euphoria", id: "welcome") { WelcomeWindow(model: model) }
            .windowResizability(.contentSize)
            .windowStyle(.hiddenTitleBar)
            .defaultLaunchBehavior(UserDefaults.standard.bool(forKey: WelcomeWindow.hasBeenSeen) ? .suppressed : .presented)
            .restorationBehavior(.disabled)
        Window("Background", id: "background") { BackgroundWindow(model: model) }
            .windowResizability(.contentSize)
            .defaultLaunchBehavior(.suppressed)
            .restorationBehavior(.disabled)
        Window("Scenes", id: "scenes") { ScenesWindow(model: model) }
            .windowResizability(.contentMinSize)
            .defaultSize(width: 760, height: 640)
            .handlesExternalEvents(matching: [ScenePack.ending]) // a scene's file opens this window
            .defaultLaunchBehavior(.suppressed)
            .restorationBehavior(.disabled)
    }
}

private struct MenuView: View {
    @Bindable var model: AppModel
    let updates: Updates
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        let playback = model.state.playback
        if let app = model.blockedApp {
            Text("macOS is blocking access to \(app.name)")
            Button("Allow in Privacy & Security…") { SystemSettings.automation.open() }
        } else {
            Text(playback.artist.isEmpty ? playback.title : "\(playback.title) – \(playback.artist)")
        }
        switch model.hearing {
        case .fine: EmptyView()
        case .elsewhere: Text("The meters can't hear \(model.sourceName): it isn't playing on this Mac")
        case .silence:
            Text("The meters can't hear \(model.sourceName)")
            Button("Check Privacy & Security…") { SystemSettings.soundRecording.open() }
        }
        Button(playback.isPlaying ? "Pause" : "Play") { model.playPause() }
        Button("Next Track") { model.skip(forward: true) }
        Button("Previous Track") { model.skip(forward: false) }
        Divider()
        Picker("Player", selection: $model.look.player) { PlayerList(players: model.players) }
        Button("Scenes…") {
            openWindow(id: "scenes")
            NSApp.activate()
        }
        if model.displays.count > 1 {
            Menu("Players on Other Displays") {
                ForEach(model.displays) { display in
                    PlayerPicker(display.name, none: "Same as Player", players: model.players, selection: $model[playerOn: display])
                }
            }
        }
        Menu("Players Through the Day") {
            ForEach(DayPart.allCases) { part in
                PlayerPicker("\(part.name), from \(Self.hour(part.hour))", none: "Leave As It Is", players: model.players, selection: $model[playerIn: part])
            }
        }
        if model.look.player.finishes.count > 1 {
            Picker("Finish", selection: $model.look.finish) {
                ForEach(Array(model.look.player.finishes.enumerated()), id: \.offset) { Text($1).tag($0) }
            }
        }
        Picker("Light", selection: $model.light) {
            Text("Auto (Time of Day)").tag(Light?.none)
            ForEach(Light.allCases) { Text($0.name).tag(Light?.some($0)) }
        }
        Button("Background…") {
            openWindow(id: "background")
            NSApp.activate()
        }
        PlayerPicker("Screen Saver", none: "Same as Desktop", players: model.players, selection: $model.screenSaver)
        Divider()
        Picker("Follow", selection: $model.followsAnyApp) {
            Text("Any App").tag(true)
            Text("Music Apps and AirPlay").tag(false)
        }
        Toggle("Meters Follow the Real Sound", isOn: $model.followsRealSound)
        Toggle("Player Sounds", isOn: $model.makesSounds)
        Picker("Hide Icons & Widgets", selection: $model.hideItems) { ForEach(HideItems.allCases) { Text($0.name) } }
        Divider()
        Button("Wallpaper Settings…") { SystemSettings.wallpaper.open() }
        Toggle("Open at Login", isOn: $model.opensAtLogin)
        Divider()
        Button("Welcome…") {
            openWindow(id: "welcome")
            NSApp.activate()
        }
        Button("Check for Updates…") { updates.check() }.disabled(WallpaperRegistration.mustMoveFirst)
        Button("About Euphoria") { showAbout() }
        Button("Quit Euphoria") { NSApp.terminate(nil) }
    }

    /// "6 PM" or "18", as the person has it.
    private static func hour(_ hour: Int) -> String {
        (Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: .now) ?? .now).formatted(.dateTime.hour())
    }

    private func showAbout() {
        let notices = Bundle.main.url(forResource: "THIRD_PARTY_NOTICES", withExtension: "md").flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
        let credits = NSAttributedString(string: "A Novacane app\n\n" + notices, attributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.labelColor])
        NSApp.activate()
        NSApp.orderFrontStandardAboutPanel(options: [.credits: credits])
    }
}

/// Every player, under its heading.
private struct PlayerList: View {
    let players: [Player]

    var body: some View {
        ForEach(Player.grouped(players), id: \.title) { title, players in
            if let title { Section(title) { names(players) } } else { Section { names(players) } }
        }
    }

    private func names(_ players: [Player]) -> some View { ForEach(players) { Text($0.name).tag($0) } }
}

/// Picks a player, or none.
private struct PlayerPicker: View {
    let title: String, none: String, players: [Player]
    @Binding var selection: Player?

    init(_ title: String, none: String, players: [Player], selection: Binding<Player?>) {
        self.title = title
        self.none = none
        self.players = players
        _selection = selection
    }

    var body: some View {
        Picker(title, selection: $selection) {
            Text(none).tag(Player?.none)
            ForEach(Player.grouped(players), id: \.title) { title, players in
                if let title { Section(title) { names(players) } } else { Section { names(players) } }
            }
        }
    }

    private func names(_ players: [Player]) -> some View { ForEach(players) { Text($0.name).tag(Player?.some($0)) } }
}
