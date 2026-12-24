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
    /// Whether what moves fast stands still, to save power. Records and reels don't turn, and `levels` are silence.
    let rests: Bool
    /// Whether a fire has died down to its embers.
    let fireIsDown: Bool

    public init(_ playback: PlaybackState, levels: Levels, artwork: CGImage, at date: Date = .now, rests: Bool = false, fireIsDown: Bool = false) {
        self.playback = playback
        self.levels = levels
        self.artwork = artwork
        self.rests = rests
        self.fireIsDown = fireIsDown
        position = playback.position(at: date)
        time = date.timeIntervalSinceReferenceDate
        step = playback.isPlaying ? Int(date.timeIntervalSinceReferenceDate / Self.stepDuration) : 0
    }

    /// What the app's state says, with what stands still to save power.
    public init(_ state: SharedState, levels: Levels, artwork: CGImage, at date: Date = .now) {
        self.init(state.playback, levels: levels, artwork: artwork, at: date, rests: state.isResting, fireIsDown: state.isFireDown)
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

/// The sound as the meters show it. They rise quickly and fall slowly.
public struct Levels: Equatable, Sendable {
    public private(set) var bands = Sound.silence.bands
    public private(set) var thump = 0.0

    public init() {}

    public var isSilent: Bool { thump < 0.004 && bands.allSatisfy { $0 < 0.004 } }

    /// Moves towards `sound`, by as much as belongs to the time since the last frame. However often the meters are
    /// drawn, they rise and fall at the same speed.
    public mutating func follow(_ sound: Sound, after time: TimeInterval = 1.0 / 30) {
        let frames = 30 * min(1, max(0, time)), rise = 1 - pow(0.4, frames), fall = 1 - pow(0.84, frames)
        func step(_ level: inout Double, _ goal: Double) { level += (goal - level) * (goal > level ? rise : fall) }
        for (index, goal) in sound.bands.enumerated() { step(&bands[index], goal) }
        step(&thump, sound.thump)
    }
}
