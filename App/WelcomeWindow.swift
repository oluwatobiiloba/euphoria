import EuphoriaKit
import SwiftUI

/// Shown the first time Euphoria opens: the few things only the person can do.
struct WelcomeWindow: View {
    @Bindable var model: AppModel
    @Environment(\.dismissWindow) private var dismissWindow

    static let hasBeenSeen = "hasSeenWelcome"

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            ScenePreview(state: model.state)
                .aspectRatio(1.9, contentMode: .fit)
                .clipShape(.rect(cornerRadius: 12))
                .accessibilityLabel("Preview of the wallpaper")
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Welcome to Euphoria").font(.title.bold()).fontWidth(.expanded)
                    Text("Classic music players, live on your desktop and lock screen.").foregroundStyle(.secondary)
                }
                Spacer()
                Image("NovacaneLogo").resizable().scaledToFit().frame(height: 38).accessibilityLabel("By Novacane")
            }
            if WallpaperRegistration.mustMoveFirst {
                Label("Move Euphoria to your Applications folder first. Quit it, drag it there in Finder, then open it again.", systemImage: "folder.badge.questionmark")
                    .foregroundStyle(.yellow)
            }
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
                Label("Choose players and backgrounds from the radio in the menu bar.", systemImage: "radio").foregroundStyle(.secondary)
                Spacer()
                Button { dismissWindow(id: "welcome") } label: {
                    Text("Done").fontWeight(.semibold).foregroundStyle(.black).padding(.horizontal, 20).padding(.vertical, 7).background(Color.novacane, in: .capsule)
                }
                .buttonStyle(.plain) // the standard one turns grey, and too dark to read, when the window isn't in front
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 620)
        .background(Color(white: 0.1))
        .preferredColorScheme(.dark)
        .tint(.novacane)
        .ordinaryAppWhileOpen()
        .onDisappear { UserDefaults.standard.set(true, forKey: Self.hasBeenSeen) }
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
