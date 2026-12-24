import Foundation
import notify

/// Lets the app know whether its wallpaper is on, so it doesn't leave invisible buttons over another one.
/// The wallpaper's sandbox can't write files the app can find, but it can leave a number with the system's
/// notification service: its process ID while it is showing, or 0.
public enum WallpaperPresence {
    public static let changed = "com.novacaneapp.Euphoria.wallpaper-shown"

    private static let token: Int32 = {
        var token: Int32 = 0
        notify_register_check(changed, &token)
        return token
    }()

    /// Holds the process ID of a wallpaper that leaves a player's parts out where the app draws them itself (see
    /// `SharedState.drawnByApp`). One from before that would draw them as well, so the app has to know which is showing.
    private static let partsToken: Int32 = {
        var token: Int32 = 0
        notify_register_check("com.novacaneapp.Euphoria.wallpaper-leaves-parts", &token)
        return token
    }()

    /// Called by the wallpaper.
    public static func announce(isShowing: Bool) {
        notify_set_state(partsToken, UInt64(getpid()))
        notify_set_state(token, isShowing ? UInt64(getpid()) : 0)
        notify_post(changed)
    }

    /// Called by the app: whether the wallpaper that is showing leaves the parts to the app when asked. Just after an
    /// update an older one may still be running, and both would draw them, one over the other.
    public static var leavesPartsToApp: Bool {
        var showing: UInt64 = 0, able: UInt64 = 0
        notify_get_state(token, &showing)
        notify_get_state(partsToken, &able)
        return showing != 0 && showing == able
    }

    /// Called by the app. Euphoria may be the screen saver only, with another wallpaper on the desktop, and macOS
    /// tells it that it is on the desktop then too, for a few seconds after the screen saver.
    public static var isOnDesktop: Bool {
        let choices = URL.applicationSupportDirectory.appending(path: "com.apple.wallpaper/Store/Index.plist")
        return isShowing && (try? Data(contentsOf: choices)).map { isChosenForDesktop(in: $0) } ?? true
    }

    /// Looks through what macOS keeps of the person's choices. Each display and space may have a "Desktop" and an
    /// "Idle" choice, or a "Linked" one for both. If that has changed, being shown at all has to be enough.
    static func isChosenForDesktop(in choices: Data) -> Bool {
        var isChosen = false, isReadable = false
        func look(in value: Any, forDesktop: Bool) {
            if let list = value as? [Any] { for item in list { look(in: item, forDesktop: forDesktop) } }
            guard let record = value as? [String: Any] else { return }
            if forDesktop, let provider = record["Provider"] as? String {
                isReadable = true
                if provider == "com.novacaneapp.EuphoriaWallpaper.Extension" { isChosen = true }
            }
            for (name, item) in record { look(in: item, forDesktop: forDesktop || name == "Desktop" || name == "Linked") }
        }
        look(in: (try? PropertyListSerialization.propertyList(from: choices, format: nil)) ?? [], forDesktop: false)
        return isChosen || !isReadable
    }

    /// The wallpaper may have been stopped without a chance to say so.
    static var isShowing: Bool {
        var process: UInt64 = 0
        notify_get_state(token, &process)
        return process != 0 && (kill(pid_t(process), 0) == 0 || errno == EPERM)
    }
}

/// Calls `action` on the main thread whenever any process posts the system-wide notification `name`.
@MainActor
public func observeSystemNotification(_ name: String, _ action: @escaping @MainActor @Sendable () -> Void) {
    var token: Int32 = 0
    notify_register_dispatch(name, &token, .main) { _ in MainActor.assumeIsolated(action) }
}
