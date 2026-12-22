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

    /// Called by the wallpaper.
    public static func announce(isShowing: Bool) {
        notify_set_state(token, isShowing ? UInt64(getpid()) : 0)
        notify_post(changed)
    }

    /// Called by the app. The wallpaper may have been stopped without a chance to say so.
    public static var isShowing: Bool {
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
