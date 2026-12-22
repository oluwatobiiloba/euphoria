import Sparkle
import SwiftUI

/// Looks for new versions, with Sparkle. It only accepts one signed with Euphoria's own key and certificate.
/// The person is asked before it looks by itself, and before anything is installed.
@MainActor
final class Updates {
    private let updater = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: nil, userDriverDelegate: nil)

    init() {
        // It couldn't replace itself inside its disk image, and the welcome window already asks people to move it.
        if !WallpaperRegistration.mustMoveFirst { updater.startUpdater() }
    }

    func check() {
        NSApp.activate()
        updater.checkForUpdates(nil)
    }

    var isAutomatic: Bool {
        get { updater.updater.automaticallyChecksForUpdates }
        set { updater.updater.automaticallyChecksForUpdates = newValue }
    }
}
