import AppKit
import EuphoriaKit

/// An invisible window over a player, or over a part of it, only to learn from macOS whether any of it can be seen, or
/// whether other windows cover all of it. Clicks go through it. A wallpaper isn't told, and would go on drawing for nobody.
final class SightWindow: NSPanel {
    let display: Int?
    var isSeen: Bool { occlusionState.contains(.visible) }

    private var observer: (any NSObjectProtocol)?

    /// `placement` is where the player stands, if that isn't its own table.
    convenience init(placement: CGAffineTransform, on screen: NSScreen, changed: @escaping @MainActor () -> Void) {
        self.init(over: PictureSpace.onScreen(PictureSpace.player.applying(placement), screen: screen.frame.size), on: screen, changed: changed)
    }

    /// `area` is measured from the top left of the screen.
    init(over area: CGRect, on screen: NSScreen, changed: @escaping @MainActor () -> Void) {
        display = screen.displayNumber
        let frame = CGRect(x: screen.frame.minX + area.minX, y: screen.frame.maxY - area.maxY, width: area.width, height: area.height).intersection(screen.frame)
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        setFrame(frame, display: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isReleasedWhenClosed = false
        ignoresMouseEvents = true
        setAccessibilityElement(false)
        level = NSWindow.Level(Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        observer = NotificationCenter.default.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: self, queue: .main) { _ in
            MainActor.assumeIsolated(changed)
        }
    }

    override func close() {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        super.close()
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}
