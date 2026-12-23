import AppKit
import EuphoriaKit

/// The music apps Euphoria can follow.
enum MusicApp: String, CaseIterable, Sendable {
    case spotify = "com.spotify.client", music = "com.apple.Music"

    var name: String { self == .spotify ? "Spotify" : "Apple Music" }
    var isRunning: Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: rawValue).isEmpty }
    var isInstalled: Bool { NSWorkspace.shared.urlForApplication(withBundleIdentifier: rawValue) != nil }
    /// Posted by the app whenever its track or playback changes.
    var notification: String { self == .spotify ? "com.spotify.client.PlaybackStateChanged" : "com.apple.Music.playerInfo" }
}

enum MusicSource: Equatable, Sendable {
    /// One that is asked directly, which tells more, such as its volume.
    case app(MusicApp)
    /// One that macOS tells about, by its bundle identifier.
    case mac(app: String, name: String)

    var macApp: String? { if case .mac(let app, _) = self { app } else { nil } }

    /// The bundle identifier of the app, whoever tells about it.
    var bundleIdentifier: String {
        switch self {
        case .app(let app): app.rawValue
        case .mac(let app, _): app
        }
    }

    var name: String {
        switch self {
        case .app(let app): app.name
        case .mac(MacSong.airPlay, _): "AirPlay"
        case .mac(let app, let name): name.isEmpty ? app : name
        }
    }
}

struct NowPlaying: Sendable {
    let source: MusicSource
    let title, artist, album: String
    let isPlaying: Bool
    let duration: TimeInterval
    var position: TimeInterval
    /// Nil if it isn't known.
    var volume: Double?
    let artworkURL: URL?
    /// Whether Apple Music plays it without it being in the person's library.
    var isStreamed = false

    var track: String { [source.name, title, artist, album].joined(separator: "\n") }
}

enum MusicCommand: Sendable {
    case playPause, next, previous
    case seek(TimeInterval)
    case setVolume(Double)
}

enum MusicError: Error {
    case notAllowed, failed(String)
    /// macOS is asking the person whether Euphoria may control the app.
    case waitingForAnswer
}

/// Reads and controls the music apps with AppleScript, as Shelflife does. Scripts wait for the other app to
/// answer, so they run on their own queue.
final class MusicRemote: @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.novacaneapp.Euphoria.music", qos: .userInitiated)
    private var compiled: [String: NSAppleScript] = [:] // only used on `queue`
    private var asking: Set<MusicApp> = [] // only used on `queue`
    /// Called when the person has answered macOS's question about an app.
    private let answered: @Sendable () -> Void

    init(answered: @escaping @Sendable () -> Void) { self.answered = answered }

    /// What the app is playing, or nil if it has nothing loaded. The app must already be running: asking opens it.
    func nowPlaying(in app: MusicApp) async throws -> NowPlaying? {
        let extra = app == .spotify ? "set coverAddress to artwork url of current track" : "set isStreamed to class of current track is URL track"
        let answer = try await run("""
            if player state is stopped then return {}
            set coverAddress to ""
            set isStreamed to false
            try
                \(extra)
            end try
            return {player state is playing, name of current track, artist of current track, album of current track, ¬
                duration of current track, player position, sound volume, coverAddress, isStreamed}
            """, in: app)
        guard answer.count == 9, let title = answer[1].stringValue else { return nil }
        return NowPlaying(source: .app(app), title: title, artist: answer[2].stringValue ?? "", album: answer[3].stringValue ?? "", isPlaying: answer[0].booleanValue,
                          duration: answer[4].doubleValue / (app == .spotify ? 1000 : 1), position: answer[5].doubleValue, volume: answer[6].doubleValue / 100,
                          artworkURL: answer[7].stringValue.flatMap(URL.init), isStreamed: answer[8].booleanValue)
    }

    /// Opens the app first if it isn't running.
    func send(_ command: MusicCommand, to app: MusicApp) async throws {
        let script = switch command {
        case .playPause: "playpause"
        case .next: "next track"
        case .previous: "previous track"
        case .seek(let position): "set player position to \(Int(position))"
        case .setVolume(let volume): "set sound volume to \(Int((volume * 100).rounded()))"
        }
        if !app.isRunning, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.rawValue) {
            let quietly = NSWorkspace.OpenConfiguration()
            quietly.activates = false
            _ = try? await NSWorkspace.shared.openApplication(at: url, configuration: quietly)
        }
        _ = try await run(script, in: app, keep: false)
    }

    /// A script gives up after a few seconds, and macOS takes its question away with it, so one who reads it first
    /// could never answer in time. This asks without a limit, before any script runs.
    private func askIfNeeded(for app: MusicApp) throws {
        guard !asking.contains(app) else { throw MusicError.waitingForAnswer }
        switch Self.permission(for: app, asking: false) {
        case OSStatus(errAEEventNotPermitted): throw MusicError.notAllowed
        case OSStatus(errAEEventWouldRequireUserConsent):
            asking.insert(app)
            DispatchQueue.global(qos: .userInitiated).async { [self] in
                _ = Self.permission(for: app, asking: true)
                queue.async { self.asking.remove(app) }
                answered()
            }
            throw MusicError.waitingForAnswer
        default: break
        }
    }

    private static func permission(for app: MusicApp, asking: Bool) -> OSStatus {
        let target = NSAppleEventDescriptor(bundleIdentifier: app.rawValue)
        return AEDeterminePermissionToAutomateTarget(target.aeDesc, typeWildCard, typeWildCard, asking)
    }

    /// How loud this Mac is, from 0 to 1. Nil if its speakers can't say, as with some displays.
    func macVolume() async -> Double? {
        guard let answer = try? await run("return {output volume of (get volume settings)}", in: nil).first, answer.descriptorType != typeType else { return nil }
        return answer.doubleValue / 100
    }

    func setMacVolume(_ volume: Double) async throws {
        _ = try await run("set volume output volume \(Int((volume * 100).rounded()))", in: nil, keep: false)
    }

    func artwork(for track: NowPlaying) async -> Data? {
        if track.source == .app(.music) {
            do {
                // Some songs only give their artwork in the second form.
                return try await run("""
                    if (count of artworks of current track) is 0 then return {}
                    try
                        return {raw data of artwork 1 of current track}
                    on error
                        return {data of artwork 1 of current track}
                    end try
                    """, in: .music).first?.data
            } catch {
                log.notice("Apple Music gave no artwork: \(error, privacy: .public)")
                return nil
            }
        }
        // Spotify's own picture server, and nowhere else.
        guard let url = track.artworkURL, url.scheme == "https", url.host() == "i.scdn.co",
              let (data, response) = try? await URLSession.shared.data(from: url), (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return data
    }

    private struct Answer: @unchecked Sendable { let items: [NSAppleEventDescriptor] }

    /// Without an app, this asks nothing of anyone else and needs no permission.
    private func run(_ body: String, in app: MusicApp?, keep: Bool = true) async throws -> [NSAppleEventDescriptor] {
        let source = app.map { "with timeout of 5 seconds\ntell application id \"\($0.rawValue)\"\n\(body)\nend tell\nend timeout" } ?? body
        let answer: Answer = try await withCheckedThrowingContinuation { continuation in
            queue.async { [self] in
                do { if let app { try askIfNeeded(for: app) } } catch { return continuation.resume(throwing: error) }
                guard let script = compiled[source] ?? NSAppleScript(source: source) else { return continuation.resume(throwing: MusicError.failed("no script")) }
                if keep { compiled[source] = script }
                var problem: NSDictionary?
                let result = script.executeAndReturnError(&problem)
                if let problem {
                    let number = problem[NSAppleScript.errorNumber] as? Int
                    // -1743: the person, or a setting, does not allow it.
                    return continuation.resume(throwing: number == -1743 ? MusicError.notAllowed : .failed("\(problem[NSAppleScript.errorMessage] ?? number ?? 0)"))
                }
                continuation.resume(returning: Answer(items: (0..<max(0, result.numberOfItems)).compactMap { result.atIndex($0 + 1) }))
            }
        }
        return answer.items
    }
}
