import AppKit

/// Tells macOS where the wallpaper extension is, so it appears in System Settings > Wallpaper.
enum WallpaperRegistration {
    private static let identifier = "com.novacaneapp.EuphoriaWallpaper.Extension"

    /// macOS runs a downloaded app from a hidden temporary copy until the person moves it in Finder, and the app may
    /// also be opened inside its disk image. A wallpaper registered from either would be gone the next time.
    static let mustMoveFirst = Bundle.main.bundlePath.contains("/AppTranslocation/")
        || (try? Bundle.main.bundleURL.resourceValues(forKeys: [.volumeIsReadOnlyKey]))?.volumeIsReadOnly == true

    /// Only registers if this build is new or macOS doesn't have it. Registering again, even with nothing changed,
    /// makes macOS stop the wallpaper that is showing. After an update there is no way round that, so
    /// `restartIfChosen` brings it back.
    static func registerIfNeeded() async {
        guard !mustMoveFirst else { return log.notice("not registering the wallpaper until the app is moved") }
        let host = Bundle.main.bundleURL.appending(path: "Contents/Helpers/EuphoriaWallpaper.app")
        let key = "registeredBuild", isNew = UserDefaults.standard.string(forKey: key) != build
        if await isRegistered(in: host), !isNew { log.notice("wallpaper already registered") } else { await register(host) }
        // An updated app opens before macOS has noticed that it was replaced. When macOS does, it forgets the wallpaper.
        for wait in [3, 7] {
            try? await Task.sleep(for: .seconds(wait))
            if await !isRegistered(in: host) { await register(host) }
        }
        if await isRegistered(in: host) { UserDefaults.standard.set(build, forKey: key) }
    }

    /// Changes with every build, even one with the same version number.
    private static let build: String = {
        let date = (try? Bundle.main.executableURL?.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        return "\(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") ?? "") \(Int(date?.timeIntervalSince1970 ?? 0))"
    }()

    private static func register(_ host: URL) async {
        log.notice("registering the wallpaper")
        // macOS only accepts extensions from an app that has been opened. This one quits by itself.
        let quietly = NSWorkspace.OpenConfiguration()
        quietly.activates = false
        quietly.addsToRecentItems = false
        do { _ = try await NSWorkspace.shared.openApplication(at: host, configuration: quietly) }
        catch { log.error("could not open the wallpaper's app: \(error, privacy: .public)") }
        try? await Task.sleep(for: .seconds(1))
        await run("/usr/bin/pluginkit", "-e", "use", "-i", identifier)
        guard await isRegistered(in: host) else { return log.error("macOS did not register the wallpaper") }
        await restartIfChosen()
    }

    /// macOS doesn't start a wallpaper again after its extension is replaced: the desktop stays dark until the
    /// person picks another wallpaper and then this one. Its wallpaper process does start it, whenever that
    /// process itself starts, and macOS starts that again as soon as it quits.
    private static func restartIfChosen() async {
        let choices = URL.applicationSupportDirectory.appending(path: "com.apple.wallpaper/Store/Index.plist")
        guard let data = try? Data(contentsOf: choices), data.range(of: Data(identifier.utf8)) != nil else { return log.notice("the wallpaper is not in use") }
        log.notice("restarting macOS's wallpaper process to load the new wallpaper")
        await run("/usr/bin/killall", "-u", NSUserName(), "WallpaperAgent")
    }

    private static func isRegistered(in host: URL) async -> Bool {
        // The line for an extension that is switched on starts with + and ends with its path.
        await run("/usr/bin/pluginkit", "-m", "-v", "-i", identifier).split(separator: "\n").contains { $0.hasPrefix("+") && $0.contains("\t" + host.path + "/") }
    }

    @discardableResult
    @concurrent private static func run(_ tool: String, _ arguments: String...) async -> String {
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(filePath: tool)
        process.arguments = arguments
        process.standardOutput = pipe
        process.standardError = pipe
        do {
            try process.run()
            let output = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            process.waitUntilExit()
            if process.terminationStatus != 0 { log.error("\(tool, privacy: .public) \(arguments[0], privacy: .public) failed: \(output, privacy: .public)") }
            return output
        } catch {
            log.error("\(tool, privacy: .public) did not run: \(error, privacy: .public)")
            return ""
        }
    }
}
