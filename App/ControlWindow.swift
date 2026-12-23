import AppKit
import EuphoriaKit

/// What someone did to a control.
enum Touch {
    case press
    /// A click on a progress bar, from 0 at its left end to 1.
    case choose(Double)
    /// A knob turned by some degrees, clockwise if positive.
    case turn(Double)
    case letGo

    var isDone: Bool { if case .turn = self { false } else { true } }
}

extension NSScreen {
    /// The number macOS gives the display while it is connected.
    var displayNumber: Int? { (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.intValue }
}

/// An invisible window over one control in the picture. A wallpaper can't be clicked, so this takes the click.
/// It never becomes key: on the lock screen, typing always goes to the password field.
final class ControlWindow: NSPanel {
    /// `placement` is where the player stands, if that isn't its own table.
    init(_ control: Control, placement: CGAffineTransform, on screen: NSScreen, action: @escaping (Touch) -> Void) {
        let area = PictureSpace.onScreen(control.area.applying(placement), screen: screen.frame.size)
        let frame = CGRect(x: screen.frame.minX + area.minX, y: screen.frame.maxY - area.maxY, width: area.width, height: area.height)
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        setFrame(frame, display: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isReleasedWhenClosed = false
        ignoresMouseEvents = false // setting it, even to the default, makes see-through areas take clicks too
        canBecomeVisibleWithoutLogin = true
        level = NSWindow.Level(Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        contentView = ControlView(control, cornerRadius: control.cornerRadius * area.width / control.area.width, action: action)
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private final class ControlView: NSView {
    private let control: Control
    private let action: (Touch) -> Void
    private var lastAngle: Double?
    private var scrollEnd: Timer?

    init(_ control: Control, cornerRadius: CGFloat, action: @escaping (Touch) -> Void) {
        self.control = control
        self.action = action
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = cornerRadius
        setAccessibilityElement(true)
        setAccessibilityRole(isKnob ? .slider : .button)
        setAccessibilityLabel(control.label)
    }

    required init?(coder: NSCoder) { nil }

    private var isKnob: Bool { control.kind == .volumeKnob || control.kind == .positionKnob }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: isKnob ? .openHand : .pointingHand) }

    override func mouseDown(with event: NSEvent) {
        if isKnob { lastAngle = angle(event) }
        else if control.kind != .seek { layer?.backgroundColor = CGColor(gray: 0, alpha: 0.32) }
    }

    override func mouseDragged(with event: NSEvent) {
        guard let last = lastAngle else { return }
        let now = angle(event)
        lastAngle = now
        action(.turn((now - last + 540).truncatingRemainder(dividingBy: 360) - 180)) // the short way round
    }

    override func mouseUp(with event: NSEvent) {
        let place = convert(event.locationInWindow, from: nil)
        layer?.backgroundColor = nil
        if isKnob {
            lastAngle = nil
            action(.letGo)
        } else if control.kind == .seek {
            action(.choose(min(1, max(0, place.x / bounds.width))))
        } else if bounds.contains(place) {
            action(.press)
        }
    }

    override func scrollWheel(with event: NSEvent) {
        guard isKnob, event.scrollingDeltaY != 0 else { return }
        action(.turn(event.scrollingDeltaY * (event.hasPreciseScrollingDeltas ? 1 : 8)))
        scrollEnd?.invalidate()
        scrollEnd = .scheduledTimer(withTimeInterval: 0.2, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.action(.letGo) }
        }
    }

    override func accessibilityPerformPress() -> Bool {
        guard !isKnob, control.kind != .seek else { return false }
        action(.press)
        return true
    }

    override func accessibilityPerformIncrement() -> Bool { nudge(10) }
    override func accessibilityPerformDecrement() -> Bool { nudge(-10) }

    private func nudge(_ degrees: Double) -> Bool {
        guard isKnob else { return false }
        action(.turn(degrees))
        action(.letGo)
        return true
    }

    /// Clockwise from the right, in degrees.
    private func angle(_ event: NSEvent) -> Double {
        let place = convert(event.locationInWindow, from: nil)
        return -atan2(place.y - bounds.midY, place.x - bounds.midX) * 180 / .pi
    }
}
