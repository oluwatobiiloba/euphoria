import Foundation

public struct PlaybackState: Codable, Equatable, Sendable {
    public var title: String
    public var artist: String
    public var duration: TimeInterval
    /// The name of a picture next to the state file, or nil if the track has none.
    public var artwork: String?
    public var isPlaying: Bool
    /// The position at `measuredAt`. While playing, it moves on from there by itself.
    public private(set) var position: TimeInterval
    public private(set) var measuredAt: Date
    /// From 0 to 1.
    public var volume: Double

    public init(title: String, artist: String, duration: TimeInterval, artwork: String? = nil, isPlaying: Bool, position: TimeInterval, measuredAt: Date = .now, volume: Double) {
        self.title = title
        self.artist = artist
        self.duration = duration
        self.artwork = artwork
        self.isPlaying = isPlaying
        self.position = position
        self.measuredAt = measuredAt
        self.volume = volume
    }

    public func position(at date: Date) -> TimeInterval {
        min(duration, max(0, position + (isPlaying ? date.timeIntervalSince(measuredAt) : 0)))
    }

    public mutating func setPosition(_ position: TimeInterval, at date: Date = .now) {
        self.position = position
        measuredAt = date
    }

    public mutating func togglePlaying(at date: Date = .now) {
        setPosition(position(at: date), at: date)
        isPlaying.toggle()
    }

    public static let nothing = PlaybackState(title: "Nothing playing", artist: "", duration: 0, isPlaying: false, position: 0, volume: 0.7)
}

/// What the wallpaper should show. The app writes it to a small file and posts a system-wide
/// notification; the wallpaper, in its own sandboxed process, reads it again.
public struct SharedState: Codable, Equatable, Sendable {
    public var playback: PlaybackState
    public var look: Look
    /// The player to show as the screen saver, or nil for the one on the desktop.
    public var screenSaver: Player?
    public var isScreenSaverOn = false
    /// The displays that have a player of their own, by the number macOS gives each while it is connected.
    public var displays: [Int: Player]?
    /// Whether the app writes how the music really sounds. See `SharedSound`.
    public var hasRealSound: Bool?
    /// Whether to draw less often, because the Mac runs on its battery, saves power, or is hot.
    public var savesPower: Bool?
    /// The displays where nobody can see the player, by the same numbers as `displays`. Nothing has to move there.
    public var unseen: Set<Int>?
    /// Whether what moves fast stands still, because the Mac is in Low Power Mode. Title, time and progress go on.
    public var rests: Bool?
    /// Whether a fire has died down: there has been no music for a while, and the Mac is short of power.
    public var fireIsDown: Bool?
    /// The displays where the app draws the player's parts itself, in a window over the wallpaper, where a frame costs
    /// a third of what it costs in a wallpaper. The wallpaper only shows the photograph there, and changes nothing,
    /// while the app shows signs of life (see `AppPulse`).
    public var drawnByApp: Set<Int>?

    public init(playback: PlaybackState = .nothing, look: Look = Look()) {
        self.playback = playback
        self.look = look
    }

    /// Any player has the finish it had when it was last the main one.
    public func look(on display: Int? = nil, forScreenSaver: Bool) -> Look {
        var look = look
        if let display, let own = displays?[display] { look.player = own }
        if forScreenSaver, let screenSaver { look.player = screenSaver }
        look.player = look.player.orFallback // its scene may have been removed
        return look
    }

    /// Whether the fast parts stand still now. A screen saver always moves.
    public var isResting: Bool { rests == true && !isScreenSaverOn }
    /// Whether a fire shows only its embers now.
    public var isFireDown: Bool { (fireIsDown == true || rests == true) && !isScreenSaverOn }

    public static let changed = "com.novacaneapp.Euphoria.state-changed"

    /// Holds the state and the artwork. This is in the real home folder: inside the wallpaper's
    /// sandbox, FileManager would answer with its container.
    public static let folder: URL = {
        let home = getpwuid(getuid()).flatMap { String(validatingCString: $0.pointee.pw_dir) } ?? NSHomeDirectory()
        return URL(filePath: home).appending(path: "Library/Application Support/Euphoria")
    }()

    public static func read(from folder: URL = folder) -> SharedState? {
        (try? Data(contentsOf: folder.appending(path: "state.json"))).flatMap { try? JSONDecoder().decode(SharedState.self, from: $0) }
    }

    public func write(to folder: URL = folder) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try JSONEncoder().encode(self).write(to: folder.appending(path: "state.json"), options: .atomic)
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), CFNotificationName(Self.changed as CFString), nil, nil, true)
    }
}
