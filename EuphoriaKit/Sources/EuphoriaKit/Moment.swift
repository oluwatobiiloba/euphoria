import CoreGraphics
import Foundation

/// Everything that decides how a scene looks at one instant.
public struct Moment {
    let playback: PlaybackState
    let position: TimeInterval
    /// For what moves by itself, such as a fire.
    let time: TimeInterval
    let levels: Levels
    let artwork: CGImage
    /// Moves long titles along, one letter at a time.
    let step: Int

    public init(_ playback: PlaybackState, levels: Levels, artwork: CGImage, at date: Date = .now) {
        self.playback = playback
        self.levels = levels
        self.artwork = artwork
        position = playback.position(at: date)
        time = date.timeIntervalSinceReferenceDate
        step = playback.isPlaying ? Int(date.timeIntervalSinceReferenceDate / Self.stepDuration) : 0
    }

    public static let stepDuration = 0.32

    var progress: Double { playback.duration > 0 ? position / playback.duration : 0 }
    /// Changes when the artwork may have.
    var track: String { [playback.title, playback.artist, playback.artwork ?? ""].joined(separator: "\n") }
    var elapsed: String { Self.clock(position) }
    var remaining: String { playback.duration > 0 ? "-" + Self.clock(playback.duration - position) : "" }

    func title(_ letters: Int) -> String { Self.marquee(playback.title, letters: letters, step: step) }
    func artist(_ letters: Int) -> String { Self.marquee(playback.artist, letters: letters, step: step) }

    static func clock(_ seconds: TimeInterval) -> String {
        let whole = max(0, Int(seconds))
        return "\(whole / 60):" + (whole % 60 < 10 ? "0" : "") + "\(whole % 60)"
    }

    /// Text that is too long for its display rests for a moment, then moves past.
    static func marquee(_ text: String, letters: Int, step: Int) -> String {
        guard text.count > letters else { return text }
        let loop = Array(text + "   ·   "), pause = 8
        let start = max(0, step % (loop.count + pause) - pause)
        return String((0..<letters).map { loop[(start + $0) % loop.count] })
    }
}

/// How loud each of 16 bands is, from bass to treble. They rise quickly and fall slowly.
public struct Levels: Equatable, Sendable {
    public private(set) var bands = [Double](repeating: 0, count: 16)

    public init() {}

    public var isSilent: Bool { bands.allSatisfy { $0 < 0.004 } }

    /// One step towards `target`, 30 times a second.
    public mutating func follow(_ target: [Double]) {
        for (index, goal) in target.enumerated() { bands[index] += (goal - bands[index]) * (goal > bands[index] ? 0.6 : 0.16) }
    }

    public static let silence = [Double](repeating: 0, count: 16)

    /// Shelflife's stand-in for real sound: a steady beat with some life in it.
    public static func simulated(at time: TimeInterval) -> [Double] {
        let beat = exp(-(time * 1.9).truncatingRemainder(dividingBy: 1) * 3.2)
        return (0..<16).map { band in
            let i = Double(band)
            return min(1, 0.2 + 0.5 * beat * (1 - i / 22) + 0.3 * abs(sin(time * (2.1 + i * 0.77) + i * 1.9) * sin(time * 1.3 + i)))
        }
    }
}
