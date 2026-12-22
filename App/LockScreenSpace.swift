import AppKit

/// Holds windows above the lock screen, using a private window server space. This is the only way to put a
/// button there. Every function is looked up at runtime, so if a macOS update removes one, the app carries
/// on without lock screen controls.
@MainActor
final class LockScreenSpace {
    private typealias Connection = @convention(c) () -> Int32
    private typealias Create = @convention(c) (Int32, Int32, Int32) -> Int32
    private typealias SetLevel = @convention(c) (Int32, Int32, Int32) -> Int32
    private typealias Show = @convention(c) (Int32, CFArray) -> Int32
    private typealias Add = @convention(c) (Int32, Int32, CFArray, Int32) -> Int32

    private let connection: Int32, space: Int32, add: Add

    init?() {
        let library = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_NOW)
        func function<T>(_ name: String, _: T.Type) -> T? { dlsym(library, name).map { unsafeBitCast($0, to: T.self) } }
        guard let connect = function("SLSMainConnectionID", Connection.self), let create = function("SLSSpaceCreate", Create.self),
              let setLevel = function("SLSSpaceSetAbsoluteLevel", SetLevel.self), let show = function("SLSShowSpaces", Show.self),
              let add = function("SLSSpaceAddWindowsAndRemoveFromSpaces", Add.self) else { return nil }
        self.add = add
        connection = connect()
        space = create(connection, 1, 0)
        // 300 is the lock screen, 400 its notifications. The results are only logged:
        // on macOS 27 these calls return nonsense even when they work.
        let level = setLevel(connection, space, 400), shown = show(connection, [space] as CFArray)
        log.notice("lock screen space \(self.space, privacy: .public): level \(level, privacy: .public), show \(shown, privacy: .public)")
    }

    func hold(_ windows: [NSWindow]) {
        _ = add(connection, space, windows.map(\.windowNumber) as CFArray, 7)
    }
}
