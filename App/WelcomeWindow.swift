import EuphoriaKit
import SwiftUI

/// Shown the first time Euphoria opens: the choice of a player, and then the few things only the person can do.
struct WelcomeWindow: View {
    let model: AppModel

    static let hasBeenSeen = "hasSeenWelcome"

    /// The first time, no player is chosen until the person does.
    @State private var hasPlayer = UserDefaults.standard.bool(forKey: hasBeenSeen)
    @State private var isSettingUp = false

    var body: some View {
        Group {
            if isSettingUp { SetupPage(model: model) { isSettingUp = false } } else { PlayerPage(model: model, hasPlayer: $hasPlayer) { isSettingUp = true } }
        }
        .padding(24)
        .frame(width: 620)
        .background(Color(white: 0.1))
        .preferredColorScheme(.dark)
        .tint(.novacane)
        .ordinaryAppWhileOpen()
        .onDisappear {
            // Without a player it asks again the next time Euphoria opens.
            if hasPlayer { UserDefaults.standard.set(true, forKey: Self.hasBeenSeen) }
            isSettingUp = false
        }
    }
}

/// All the players, to choose the first one from.
private struct PlayerPage: View {
    @Bindable var model: AppModel
    @Binding var hasPlayer: Bool
    let next: () -> Void
    /// Pictures of the players, by the look each one shows.
    @State private var pictures: [Player: (look: Look, image: CGImage)] = [:]

    private nonisolated static let tile = CGSize(width: 134, height: 84)

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Welcome to Euphoria").font(.title.bold()).fontWidth(.expanded)
                    Text("Classic music players, live on your desktop and lock screen. Which one is your first?").foregroundStyle(.secondary)
                }
                Spacer()
                NovacaneLogo()
            }
            MoveFirst()
            ForEach(Player.grouped(Player.builtIn), id: \.title) { title, players in
                VStack(alignment: .leading, spacing: 8) {
                    if let title { Text(title).font(.headline) }
                    tiles(players)
                }
            }
            HStack {
                if hasPlayer {
                    Picker("Finish", selection: $model.look.finish) {
                        ForEach(Array(model.look.player.finishes.enumerated()), id: \.offset) { Text($1).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .fixedSize()
                } else {
                    Text("You can change it whenever you like.").foregroundStyle(.secondary)
                }
                Spacer()
                MainButton("Continue", action: next).disabled(!hasPlayer)
            }
            .frame(height: 32)
        }
        .task(id: model.look) { await draw() }
    }

    private func tiles(_ players: [Player]) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(Self.tile.width), spacing: 12), count: 4), alignment: .leading, spacing: 12) {
            ForEach(players) { tile($0) }
        }
    }

    private func tile(_ each: Player) -> some View {
        let isChosen = hasPlayer && each == model.look.player
        return Button {
            model.look.player = each
            hasPlayer = true
        } label: {
            VStack(spacing: 5) {
                ZStack {
                    Color(white: 0.16)
                    if let image = pictures[each]?.image { Image(decorative: image, scale: 2).resizable().scaledToFill() }
                }
                .frame(width: Self.tile.width, height: Self.tile.height)
                .clipShape(.rect(cornerRadius: 8))
                .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(isChosen ? Color.novacane : .white.opacity(0.12), lineWidth: isChosen ? 3 : 1) }
                Text(each.name).font(.callout).fontWeight(isChosen ? .semibold : .regular).foregroundStyle(isChosen ? .primary : .secondary)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(each.name)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }

    /// Each player in its own room, in the finish it has now.
    private func look(of player: Player) -> Look {
        var look = model.look
        look.player = player
        look.background = nil
        look.stand = nil
        return look
    }

    private func draw() async {
        for player in Player.builtIn {
            let look = look(of: player)
            guard pictures[player]?.look != look, !Task.isCancelled else { continue }
            if let image = await Self.picture(of: look, playing: model.state.playback) { pictures[player] = (look, image) }
        }
    }

    @concurrent private static func picture(of look: Look, playing playback: PlaybackState) async -> CGImage? {
        PlayerScene.still(of: look, playing: playback, size: tile, scale: 2)
    }
}

/// What only the person can do.
private struct SetupPage: View {
    @Bindable var model: AppModel
    let back: () -> Void
    @Environment(\.dismissWindow) private var dismissWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            ScenePreview(state: model.state)
                .aspectRatio(1.9, contentMode: .fit)
                .clipShape(.rect(cornerRadius: 12))
                .accessibilityLabel("Preview of the wallpaper")
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Bring it to your desktop").font(.title.bold()).fontWidth(.expanded)
                    Text("Three things, and the \(model.look.player.name) is yours.").foregroundStyle(.secondary)
                }
                Spacer()
                NovacaneLogo()
            }
            MoveFirst()
            VStack(alignment: .leading, spacing: 16) {
                Step(1, "Make it your wallpaper", isDone: model.isWallpaperShowing) {
                    Text(model.isWallpaperShowing ? "Euphoria is on your desktop." : "Open Wallpaper settings, scroll down to Euphoria and choose it.")
                } action: {
                    Button("Wallpaper Settings…") { SystemSettings.wallpaper.open() }.disabled(WallpaperRegistration.mustMoveFirst)
                }
                Step(2, "Play some music", isDone: model.isFollowingMusic) {
                    if let app = model.blockedApp {
                        Text("macOS is blocking access to \(app.name). Turn it on for Euphoria in Privacy & Security.")
                    } else if model.isFollowingMusic {
                        Text("Now playing: \(model.state.playback.title)")
                    } else {
                        Text("Play a song in Apple Music, Spotify or any other app. When macOS asks if Euphoria can control the app, choose Allow.")
                    }
                } action: {
                    if model.blockedApp != nil { Button("Privacy & Security…") { SystemSettings.automation.open() } }
                }
                Step(3, "Keep it running", isDone: model.opensAtLogin) {
                    Text("The song, the buttons and the light only follow along while Euphoria is open.")
                } action: {
                    Toggle("Open at Login", isOn: $model.opensAtLogin).toggleStyle(.switch)
                }
            }
            HStack {
                Label("Change players and backgrounds from the radio in the menu bar.", systemImage: "radio").foregroundStyle(.secondary)
                Spacer()
                Button("Back", action: back)
                MainButton("Done") { dismissWindow(id: "welcome") }
            }
        }
    }
}

private struct NovacaneLogo: View {
    var body: some View { Image("NovacaneLogo").resizable().scaledToFit().frame(height: 38).accessibilityLabel("By Novacane") }
}

private struct MoveFirst: View {
    var body: some View {
        if WallpaperRegistration.mustMoveFirst {
            Label("Move Euphoria to your Applications folder first. Quit it, drag it there in Finder, then open it again.", systemImage: "folder.badge.questionmark")
                .foregroundStyle(.yellow)
        }
    }
}

/// The standard one turns grey, and too dark to read, when the window isn't in front.
private struct MainButton: View {
    let title: String, action: () -> Void
    @Environment(\.isEnabled) private var isEnabled

    init(_ title: String, action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(title).fontWeight(.semibold).foregroundStyle(isEnabled ? .black : Color(white: 0.65)).padding(.horizontal, 20).padding(.vertical, 7)
                .background(isEnabled ? Color.novacane : Color(white: 0.25), in: .capsule)
        }
        .buttonStyle(.plain)
        .keyboardShortcut(.defaultAction)
    }
}

private struct Step<Detail: View, Action: View>: View {
    let number: Int, title: String, isDone: Bool, detail: Detail, action: Action

    init(_ number: Int, _ title: String, isDone: Bool, @ViewBuilder detail: () -> Detail, @ViewBuilder action: () -> Action) {
        self.number = number
        self.title = title
        self.isDone = isDone
        self.detail = detail()
        self.action = action()
    }

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: isDone ? "checkmark.circle.fill" : "\(number).circle")
                .font(.title)
                .foregroundStyle(isDone ? Color.novacane : .secondary)
                .contentTransition(.symbolEffect(.replace))
                .accessibilityLabel(isDone ? "Done" : "Step \(number)")
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                detail.foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 16)
            action.fixedSize()
        }
        .animation(.default, value: isDone)
    }
}

extension Color {
    /// Novacane's green.
    static let novacane = Color(red: 0.047, green: 0.961, blue: 0.455)
}

enum SystemSettings: String {
    case wallpaper = "com.apple.Wallpaper-Settings.extension"
    case automation = "com.apple.preference.security?Privacy_Automation"
    case soundRecording = "com.apple.preference.security?Privacy_AudioCapture"

    func open() { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:\(rawValue)")!) }
}

extension View {
    /// A menu bar app doesn't always get the keyboard for its windows and their sheets, so Euphoria is an
    /// ordinary app, with a Dock icon, while one is open.
    func ordinaryAppWhileOpen() -> some View { modifier(OrdinaryApp()) }
}

private struct OrdinaryApp: ViewModifier {
    @MainActor private static var windows = 0

    func body(content: Content) -> some View {
        content
            .onAppear {
                Self.windows += 1
                NSApp.setActivationPolicy(.regular)
                NSApp.activate()
            }
            .onDisappear {
                Self.windows -= 1
                if Self.windows == 0 { NSApp.setActivationPolicy(.accessory) }
            }
    }
}
