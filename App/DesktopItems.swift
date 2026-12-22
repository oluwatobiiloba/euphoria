import Foundation

/// When to clear the desktop's icons and widgets away from the player.
enum HideItems: String, CaseIterable, Identifiable {
    case never, whilePlaying, always

    var id: Self { self }
    var name: String {
        switch self {
        case .never: "Never"
        case .whilePlaying: "While Music Plays"
        case .always: "Always"
        }
    }
}

/// Hides the desktop's icons and widgets with macOS's own switches, the ones in System Settings > Desktop &
/// Dock, and puts them back as they were. macOS reacts at once. No file is touched.
@MainActor
struct DesktopItems {
    // Icons, then widgets: normally, then in Stage Manager.
    private static let switches = ["StandardHideDesktopIcons", "StandardHideWidgets", "HideDesktop", "StageManagerHideWidgets"]
    /// What the switches were before. It is kept on disk, so a crash can't leave the desktop hidden for good.
    private static let saved = "desktopItemsBefore"

    private let windowManager = "com.apple.WindowManager" as CFString
    private let defaults = UserDefaults.standard

    func setHidden(_ hide: Bool) {
        let before = defaults.dictionary(forKey: Self.saved) as? [String: Bool]
        guard hide != (before != nil) else { return }
        if let before {
            // A switch that is no longer on was changed by the person since, so it stays as they left it.
            // One that is missing from `before` had never been set.
            for name in Self.switches where value(name) == true { set(name, to: before[name]) }
            defaults.removeObject(forKey: Self.saved)
        } else {
            defaults.set(Self.switches.reduce(into: [String: Bool]()) { $0[$1] = value($1) }, forKey: Self.saved)
            for name in Self.switches { set(name, to: true) }
        }
        CFPreferencesAppSynchronize(windowManager)
        log.notice("desktop icons and widgets \(hide ? "hidden" : "back as they were", privacy: .public)")
    }

    private func value(_ name: String) -> Bool? {
        CFPreferencesCopyAppValue(name as CFString, windowManager) as? Bool
    }

    private func set(_ name: String, to value: Bool?) {
        CFPreferencesSetAppValue(name as CFString, value.map { $0 as CFBoolean }, windowManager)
    }
}
