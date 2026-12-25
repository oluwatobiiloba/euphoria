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

    /// What a scene's file says about one of its buttons.
    init?(_ button: SceneFile.Button) {
        let place = PictureSpace.transform(atDepth: button.depth ?? 0)
        guard let rect = button.area?.rect ?? button.round?.rect else { return nil }
        kind = switch button.does {
        case .playPause: .playPause
        case .next: .next
        case .previous: .previous
        case .volumeUp: .volumeUp
        case .volumeDown: .volumeDown
        case .jump: .jump(button.to ?? 0)
        case .seek: .seek
        case .volumeKnob: .volumeKnob
        case .positionKnob: .positionKnob
        }
        area = rect.applying(place)
        cornerRadius = (button.radius ?? button.round?.radius ?? 0) * place.a
    }
}

extension Player {
    /// Later ones lie on top of earlier ones.
    public var controls: [Control] { source.file.buttons.compactMap(Control.init) }
}
