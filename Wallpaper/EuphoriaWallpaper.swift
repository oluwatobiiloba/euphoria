import EuphoriaKit
import ExtensionFoundation
import Foundation
import os

/// Readable with:  log show --last 10m --predicate 'subsystem == "com.novacaneapp.Euphoria"'
let log = Logger(subsystem: "com.novacaneapp.Euphoria", category: "wallpaper")

/// macOS loads this into its own wallpaper service, which shows it on the desktop and the lock screen.
@main
final class EuphoriaWallpaper: NSObject, AppExtension {
    override required init() {
        super.init()
        let framework = "/System/Library/PrivateFrameworks/WallpaperExtensionKit.framework/WallpaperExtensionKit"
        if dlopen(framework, RTLD_LAZY) == nil { log.error("WallpaperExtensionKit did not load") }
        log.notice("started, pid \(ProcessInfo.processInfo.processIdentifier, privacy: .public)")
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), nil, { _, _, _, _, _ in
            Surfaces.shared.stateChanged()
        }, SharedState.changed as CFString, nil, .deliverImmediately)
    }

    var configuration: some AppExtensionConfiguration { WallpaperConnection() }
}

struct WallpaperConnection: AppExtensionConfiguration {
    /// The private classes that may cross the connection.
    private static let classNames = [
        "WallpaperIDXPC", "WallpaperCreationRequestXPC", "WallpaperUpdateRequestXPC", "WallpaperRemoteContextXPC", "WallpaperSnapshotXPC",
        "WallpaperContentTypeSetXPC", "WallpaperChoiceIDXPC", "WallpaperChoiceIDsXPC", "WallpaperExtensionChoiceRequestXPC",
        "WallpaperChoiceRequestAdditionResultXPC", "WallpaperDebugRequestXPC", "WallpaperDebugResponseXPC", "WallpaperMigrationVersionXPC",
        "WallpaperSettingsViewModelsXPC", "AuditTokenXPC",
    ]

    func accept(connection: NSXPCConnection) -> Bool {
        guard isApple(connection) else {
            log.error("refused a connection from pid \(connection.processIdentifier, privacy: .public)")
            return false
        }
        let missing = Self.classNames.filter { objc_getClass($0) == nil }
        if !missing.isEmpty { log.error("this macOS is missing \(missing.joined(separator: ", "), privacy: .public)") }

        let allowed = NSSet(array: Self.classNames.compactMap { objc_getClass($0) }
            + [NSString.self, NSNumber.self, NSData.self, NSArray.self, NSDictionary.self, NSURL.self, NSError.self]) as! Set<AnyHashable>
        let interface = NSXPCInterface(with: (any WallpaperExtensionXPCProtocol).self)
        typealias Handler = WallpaperHandler
        // Each method with how many objects it takes, and whether its reply carries one.
        let methods: [(Selector, arguments: Int, repliesWithObject: Bool)] = [
            (#selector(Handler.acquire(withId:request:reply:)), 2, true),
            (#selector(Handler.update(withId:request:reply:)), 2, false),
            (#selector(Handler.invalidate(withId:reply:)), 1, false),
            (#selector(Handler.snapshot(withId:reply:)), 1, true),
            (#selector(Handler.provideSettingsViewModels(withContentTypes:reply:)), 1, true),
            (#selector(Handler.addChoiceRequest(withChoiceRequest:onBehalfOfProcess:reply:)), 2, true),
            (#selector(Handler.removeChoiceRequest(withChoiceRequest:reply:)), 1, false),
            (#selector(Handler.selectedChoicesDidChange(for:reply:)), 1, false),
            (#selector(Handler.restoreSelectedChoices(for:reply:)), 1, false),
            (#selector(Handler.invokeContextMenuAction(withMenuItemID:groupItemID:reply:)), 2, false),
            (#selector(Handler.isChoiceDownloaded(with:reply:)), 1, false),
            (#selector(Handler.download(withChoiceID:reply:)), 1, false),
            (#selector(Handler.pauseDownload(for:reply:)), 1, false),
            (#selector(Handler.cancelDownload(for:reply:)), 1, false),
            (#selector(Handler.resumeDownload(for:reply:)), 1, false),
            (#selector(Handler.removeDownload(for:reply:)), 1, false),
            (#selector(Handler.migrateSelectedChoice(for:reply:)), 1, true),
            (#selector(Handler.migrate(from:to:reply:)), 2, false),
            (#selector(Handler.skipShuffledContent(withId:reply:)), 1, false),
            (#selector(Handler.canSkipShuffledContent(withId:reply:)), 1, false),
            (#selector(Handler.handleDebugRequest(for:reply:)), 1, true),
            (#selector(Handler.handleNotification(withNamed:reply:)), 1, false),
        ]
        for method in methods {
            for index in 0..<method.arguments { interface.setClasses(allowed, for: method.0, argumentIndex: index, ofReply: false) }
            if method.repliesWithObject { interface.setClasses(allowed, for: method.0, argumentIndex: 0, ofReply: true) }
        }
        connection.exportedInterface = interface
        connection.exportedObject = WallpaperHandler()
        connection.remoteObjectInterface = NSXPCInterface(with: (any WallpaperExtensionProxyXPCProtocol).self)
        connection.invalidationHandler = { log.notice("connection closed") }
        connection.resume()
        log.notice("connected to pid \(connection.processIdentifier, privacy: .public)")
        return true
    }

    /// Only Apple's own processes may drive the wallpaper.
    private func isApple(_ connection: NSXPCConnection) -> Bool {
        guard connection.responds(to: NSSelectorFromString("auditToken")) else { return false }
        var token = connection.auditToken, code: SecCode?, requirement: SecRequirement?
        let attributes = [kSecGuestAttributeAudit: withUnsafeBytes(of: &token) { Data($0) }] as CFDictionary
        guard SecCodeCopyGuestWithAttributes(nil, attributes, [], &code) == errSecSuccess, let code,
              SecRequirementCreateWithString("anchor apple" as CFString, [], &requirement) == errSecSuccess else { return false }
        return SecCodeCheckValidity(code, [], requirement) == errSecSuccess
    }
}
