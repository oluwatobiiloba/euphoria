import Foundation
import IOSurface

/// Answers macOS. Only the first few methods matter: there is one wallpaper to choose, and nothing to download.
final class WallpaperHandler: NSObject, WallpaperExtensionXPCProtocol {
    func acquire(withId wallpaper: Any?, request: Any?, reply: @escaping (Any?, Error?) -> Void) {
        Surfaces.shared.acquire(SurfaceRequest(wallpaper: wallpaper, request: request)) { contextID in
            guard let contextID, let answer = remoteContextReply(contextID) else {
                return reply(nil, CocoaError(.featureUnsupported))
            }
            reply(answer, nil)
        }
    }

    func update(withId wallpaper: Any?, request: Any?, reply: @escaping (Error?) -> Void) {
        Surfaces.shared.update(SurfaceRequest(wallpaper: wallpaper, request: request))
        reply(nil)
    }

    func invalidate(withId wallpaper: Any?, reply: @escaping (Error?) -> Void) {
        Surfaces.shared.release(SurfaceRequest(wallpaper: wallpaper, request: nil).id)
        reply(nil)
    }

    func snapshot(withId wallpaper: Any?, reply: @escaping (Any?, Error?) -> Void) {
        Surfaces.shared.snapshot(SurfaceRequest(wallpaper: wallpaper, request: nil).id) { picture in
            guard let picture, let answer = snapshotReply(picture) else { return reply(nil, CocoaError(.featureUnsupported)) }
            reply(answer, nil)
        }
    }

    func provideSettingsViewModels(withContentTypes types: Any?, reply: @escaping (Any?, Error?) -> Void) {
        log.notice("settings requested")
        reply(settingsReply(), nil)
    }

    func isChoiceDownloaded(with choice: Any?, reply: @escaping (Bool, Error?) -> Void) { reply(true, nil) }
    func canSkipShuffledContent(withId wallpaper: Any?, reply: @escaping (Bool, Error?) -> Void) { reply(false, nil) }

    func addChoiceRequest(withChoiceRequest request: Any?, onBehalfOfProcess process: Any?, reply: @escaping (Any?, Error?) -> Void) { reply(nil, nil) }
    func migrateSelectedChoice(for choice: Any?, reply: @escaping (Any?, Error?) -> Void) { reply(nil, nil) }
    func handleDebugRequest(for request: Any?, reply: @escaping (Any?, Error?) -> Void) { reply(nil, nil) }

    func removeChoiceRequest(withChoiceRequest request: Any?, reply: @escaping (Error?) -> Void) { reply(nil) }
    func selectedChoicesDidChange(for choices: Any?, reply: @escaping (Error?) -> Void) { reply(nil) }
    func restoreSelectedChoices(for choices: Any?, reply: @escaping (Error?) -> Void) { reply(nil) }
    func invokeContextMenuAction(withMenuItemID item: Any?, groupItemID group: Any?, reply: @escaping (Error?) -> Void) { reply(nil) }
    func download(withChoiceID choice: Any?, reply: @escaping (Error?) -> Void) -> Any? { reply(nil); return nil }
    func pauseDownload(for choice: Any?, reply: @escaping (Error?) -> Void) { reply(nil) }
    func cancelDownload(for choice: Any?, reply: @escaping (Error?) -> Void) { reply(nil) }
    func resumeDownload(for choice: Any?, reply: @escaping (Error?) -> Void) { reply(nil) }
    func removeDownload(for choice: Any?, reply: @escaping (Error?) -> Void) { reply(nil) }
    func migrate(from: Any?, to: Any?, reply: @escaping (Error?) -> Void) { reply(nil) }
    func skipShuffledContent(withId wallpaper: Any?, reply: @escaping (Error?) -> Void) { reply(nil) }
    func handleNotification(withNamed name: Any?, reply: @escaping (Error?) -> Void) { reply(nil) }
}

/// What macOS wants shown, read out of its private request objects by looking for named properties.
struct SurfaceRequest {
    let id: UUID
    var size: CGSize?
    var scale: CGFloat?
    var display: Int?
    /// "default" on the desktop, "locked" on the lock screen, "idle" as a screen saver.
    var mode: String?
    var activity: String?

    init(wallpaper: Any?, request: Any?) {
        id = wallpaper.flatMap { find(in: $0) { $1 as? UUID } } ?? UUID(uuid: UUID_NULL)
        guard let request else { return }
        if let destination = find(in: request, { label, value in label == "destination" ? value : nil }) {
            size = find(in: destination) { $0 == "size" ? $1 as? CGSize : nil }
            scale = find(in: destination) { $0 == "scaleFactor" ? $1 as? CGFloat : nil }
            display = find(in: destination) { $0 == "directDisplayID" ? ($1 as? UInt32).map(Int.init) : nil }
        }
        mode = find(in: request) { $0 == "presentationMode" ? caseName($1) : nil }
        activity = find(in: request) { $0 == "activityState" ? caseName($1) : nil }
    }
}

private func find<Found>(in value: Any, depth: Int = 0, _ match: (String?, Any) -> Found?) -> Found? {
    guard depth < 8 else { return nil }
    for child in Mirror(reflecting: value).children {
        if let found = match(child.label, child.value) ?? find(in: child.value, depth: depth + 1, match) { return found }
    }
    return nil
}

private func caseName(_ value: Any) -> String {
    let mirror = Mirror(reflecting: value)
    if mirror.displayStyle == .optional, let wrapped = mirror.children.first { return caseName(wrapped.value) }
    return mirror.displayStyle == .enum ? mirror.children.first?.label ?? "\(value)" : "\(value)"
}

/// Wraps a context's number in the private object macOS expects back.
private func remoteContextReply(_ contextID: UInt32) -> AnyObject? {
    privateObject("WallpaperRemoteContextXPC", field: "box", size: MemoryLayout<UInt32>.size) { $0.storeBytes(of: contextID, as: UInt32.self) }
}

private func snapshotReply(_ picture: IOSurface) -> AnyObject? {
    privateObject("WallpaperSnapshotXPC", field: "rawValue", size: MemoryLayout<UnsafeRawPointer>.size) {
        // The object owns the picture and releases it when it goes away.
        $0.storeBytes(of: Unmanaged.passRetained(picture).toOpaque(), as: UnsafeRawPointer.self)
    }
}

/// These classes have no usable initialiser, so this makes one and fills in its only field.
private func privateObject(_ name: String, field: String, size: Int, fill: (UnsafeMutableRawPointer) -> Void) -> AnyObject? {
    guard let type = objc_getClass(name) as? AnyClass, let variable = class_getInstanceVariable(type, field),
          ivar_getOffset(variable) + size <= class_getInstanceSize(type), // never write outside the object
          let object = class_createInstance(type, 0) as AnyObject? else {
        log.error("\(name, privacy: .public) has changed in this macOS")
        return nil
    }
    fill(Unmanaged.passUnretained(object).toOpaque().advanced(by: ivar_getOffset(variable)))
    return object
}
