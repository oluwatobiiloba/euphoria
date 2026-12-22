import AppKit
import EuphoriaKit
import os
import SwiftUI

/// Readable with:  log show --last 10m --predicate 'subsystem == "com.novacaneapp.Euphoria"'
let log = Logger(subsystem: "com.novacaneapp.Euphoria", category: "app")

@main
struct EuphoriaApp: App {
    @State private var model = AppModel()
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
        Button(playback.isPlaying ? "Pause" : "Play") { model.playPause() }
        Button("Next Track") { model.skip(forward: true) }
        Button("Previous Track") { model.skip(forward: false) }
        Divider()
        Picker("Player", selection: $model.look.player) {
            ForEach(Player.classics) { Text($0.name) }
            Section("An African Childhood") { ForEach(Player.africanChildhood) { Text($0.name) } }
        }
        Picker("Finish", selection: $model.look.finish) {
            ForEach(Array(model.look.player.finishes.enumerated()), id: \.offset) { Text($1).tag($0) }
        }
        Picker("Light", selection: $model.light) {
            Text("Auto (Time of Day)").tag(Light?.none)
            ForEach(Light.allCases) { Text($0.name).tag(Light?.some($0)) }
        }
        Button("Background…") {
            openWindow(id: "background")
            NSApp.activate()
        }
        Picker("Screen Saver", selection: $model.screenSaver) {
            Text("Same as Desktop").tag(Player?.none)
            Section { ForEach(Player.classics) { Text($0.name).tag(Player?.some($0)) } }
            Section("An African Childhood") { ForEach(Player.africanChildhood) { Text($0.name).tag(Player?.some($0)) } }
        }
        Divider()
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

    private func showAbout() {
        let notices = Bundle.main.url(forResource: "THIRD_PARTY_NOTICES", withExtension: "md").flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
        let credits = NSAttributedString(string: "A Novacane app\n\n" + notices, attributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.labelColor])
        NSApp.activate()
        NSApp.orderFrontStandardAboutPanel(options: [.credits: credits])
    }
}
