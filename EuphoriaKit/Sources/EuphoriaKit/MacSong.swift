import Foundation

/// A song, or anything else with sound, that macOS says an app has. It may be paused.
public struct MacSong: Decodable, Equatable, Sendable {
    /// The app's bundle identifier, and its name.
    public let app, name: String
    public let title, artist, album: String
    public let isPlaying: Bool
    public let duration: TimeInterval
    public var position: TimeInterval

    public static let airPlay = "com.apple.airplay.receiver"
    public static let musicApps: Set = [airPlay, "com.spotify.client", "com.apple.Music"]

    /// The song to show. One that is playing comes first: the app followed last, then the one macOS shows, then any.
    /// With nothing playing, the app followed last stays. Otherwise only music counts, so that a video paused in
    /// some browser tab doesn't turn up.
    public static func best(of songs: [MacSong], last: String?, shown: String?, anyApp: Bool, except answered: Set<String> = []) -> MacSong? {
        let songs = songs.filter { !answered.contains($0.app) && (anyApp || musicApps.contains($0.app)) }
        let playing = songs.filter(\.isPlaying)
        return playing.first { $0.app == last } ?? playing.first { $0.app == shown } ?? playing.first
            ?? songs.first { $0.app == last } ?? songs.filter { musicApps.contains($0.app) }.first { $0.app == shown }
    }
}
