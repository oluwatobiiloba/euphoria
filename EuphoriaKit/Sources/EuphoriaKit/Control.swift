import CoreGraphics

/// Something on a player that can be pressed, turned or dragged.
public struct Control: Sendable {
    public enum Kind: Equatable, Sendable {
        case playPause, next, previous, volumeUp, volumeDown
        /// A number key: jumps to that share of the track.
        case jump(Double)
        /// A progress bar: jumps to where it is clicked.
        case seek
        case volumeKnob, positionKnob
    }

    public let kind: Kind
    /// In picture coordinates.
    public let area: CGRect
    public let cornerRadius: CGFloat

    public var label: String {
        switch kind {
        case .playPause: "Play or pause"
        case .next: "Next track"
        case .previous: "Previous track"
        case .volumeUp: "Volume up"
        case .volumeDown: "Volume down"
        case .jump(let share): "Jump to \(Int((share * 100).rounded()))%"
        case .seek, .positionKnob: "Position in track"
        case .volumeKnob: "Volume"
        }
    }

    fileprivate init(_ kind: Kind, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, radius: CGFloat = 0, depth: CGFloat = 0) {
        let place = PictureSpace.transform(atDepth: depth)
        self.kind = kind
        area = CGRect(x: x, y: y, width: width, height: height).applying(place)
        cornerRadius = radius * place.a
    }

    fileprivate static func knob(_ kind: Kind, _ x: CGFloat, _ y: CGFloat, _ radius: CGFloat, depth: CGFloat) -> Control {
        Control(kind, x - radius, y - radius, 2 * radius, 2 * radius, radius: radius, depth: depth)
    }

    /// Progress bars are thin, so they take clicks a little above and below.
    fileprivate static func seekBar(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, depth: CGFloat = 0) -> Control {
        Control(.seek, x, y - 10, width, height + 20, depth: depth)
    }
}

extension Player {
    /// The first six are Shelflife's measurements. The rest follow `Tools/render/scene.js`, where a hundred
    /// picture units are one, x = 520 is zero, and the table is at y = 490.
    public var controls: [Control] {
        switch self {
        case .phone:
            let keys: [Control.Kind] = (1...9).map { .jump(Double($0) / 10) } + [.volumeDown, .jump(0), .volumeUp]
            return [.seekBar(324, 222, 152, 6),
                    Control(.previous, 313, 281, 52, 42, radius: 20, depth: -0.1), Control(.playPause, 371, 279, 58, 46, radius: 20, depth: -0.1),
                    Control(.next, 435, 281, 52, 42, radius: 20, depth: -0.1)]
                + keys.enumerated().map { Control($1, 309 + CGFloat($0 % 3) * 62, 339 + CGFloat($0 / 3) * 33.5, 58, 28, radius: 10, depth: -0.045) }
        case .dial:
            return [.seekBar(196, 388, 150, 3), .knob(.positionKnob, 545, 292, 104, depth: -0.18),
                    Control(.playPause, 503, 250, 84, 84, radius: 42, depth: -0.2),
                    Control(.previous, 411, 186, 46, 32, radius: 16, depth: -0.1), Control(.next, 411, 360, 46, 32, radius: 16, depth: -0.1)]
        case .tape:
            return [.knob(.volumeKnob, 532, 405, 18, depth: -0.16),
                    Control(.previous, 234, 436, 106, 44, radius: 7, depth: -0.17), Control(.playPause, 347, 436, 106, 44, radius: 7, depth: -0.17),
                    Control(.next, 460, 436, 106, 44, radius: 7, depth: -0.17)]
        case .radio:
            return [.seekBar(464, 178, 206, 44, depth: 0.158),
                    .knob(.volumeKnob, 497, 364, 38, depth: -0.35), .knob(.positionKnob, 637, 364, 38, depth: -0.35),
                    Control(.previous, 466, 431, 58, 28, radius: 5, depth: -0.13), Control(.playPause, 538, 431, 58, 28, radius: 5, depth: -0.13),
                    Control(.next, 610, 431, 58, 28, radius: 5, depth: -0.13)]
        case .boom:
            return [.seekBar(290, 466, 220, 6),
                    .knob(.volumeKnob, 90, 256, 20, depth: -0.25), .knob(.positionKnob, 710, 256, 20, depth: -0.25),
                    Control(.previous, 290, 417, 52, 34, radius: 5, depth: -0.14), Control(.playPause, 348, 417, 104, 34, radius: 5, depth: -0.14),
                    Control(.next, 458, 417, 52, 34, radius: 5, depth: -0.14)]
        case .hifi:
            return [.seekBar(240, 429, 320, 6), .knob(.volumeKnob, 514, 268, 40, depth: -0.37),
                    Control(.previous, 262, 449, 80, 30, radius: 4, depth: -0.1), Control(.playPause, 360, 449, 80, 30, radius: 4, depth: -0.1),
                    Control(.next, 458, 449, 80, 30, radius: 4, depth: -0.1)]
        case .hearth:
            return [Control(.seek, 299, 199, 202, 42, depth: 0.08), .knob(.volumeKnob, 298, 268, 19, depth: -0.14), .knob(.positionKnob, 502, 268, 19, depth: -0.14),
                    Control(.previous, 328, 257, 38, 22, radius: 4, depth: -0.09), Control(.playPause, 372, 257, 56, 22, radius: 4, depth: -0.09),
                    Control(.next, 434, 257, 38, 22, radius: 4, depth: -0.09)]
        case .reel:
            let keys: [Control.Kind] = [.previous, .playPause, .next, .jump(0), .volumeDown, .volumeUp]
            return [.seekBar(284, 509.3, 230, 2.4, depth: -0.035)]
                + keys.enumerated().map { Control($1, 315.5 + CGFloat($0) * 26, 115.3, 21, 15.8, radius: 2.2, depth: 0.39) }
        case .torch:
            return [Control(.seek, 420, 267, 230, 46, depth: -0.05), .knob(.volumeKnob, 627, 418, 21, depth: -0.22),
                    .knob(.previous, 457, 360, 28, depth: -0.16), .knob(.playPause, 535, 360, 37, depth: -0.16), .knob(.next, 613, 360, 28, depth: -0.16)]
        case .trans:
            return [.knob(.positionKnob, 524, 280, 88, depth: -0.1), .knob(.volumeKnob, 602, 378, 21, depth: -0.21),
                    Control(.previous, 429, 405, 58, 34, radius: 5, depth: -0.21), Control(.playPause, 495, 405, 58, 34, radius: 5, depth: -0.21),
                    Control(.next, 561, 405, 58, 34, radius: 5, depth: -0.21)]
        case .tele:
            return [.seekBar(218, 316, 280, 4, depth: 0.28), .knob(.positionKnob, 590, 104, 26, depth: -0.1), .knob(.volumeKnob, 590, 182, 26, depth: -0.1),
                    Control(.previous, 509, 418, 46, 34, radius: 5, depth: -0.16), Control(.playPause, 561, 418, 46, 34, radius: 5, depth: -0.16),
                    Control(.next, 613, 418, 46, 34, radius: 5, depth: -0.16)]
        case .gram:
            return [Control(.seek, 298, 229, 204, 40, depth: 0.1), .knob(.volumeKnob, 316, 358, 22, depth: -0.07), .knob(.positionKnob, 484, 358, 22, depth: -0.07),
                    Control(.previous, 342, 335, 36, 46, radius: 4, depth: -0.05), Control(.playPause, 382, 335, 36, 46, radius: 4, depth: -0.05),
                    Control(.next, 422, 335, 36, 46, radius: 4, depth: -0.05)]
        }
    }
}
