import EuphoriaKit
import Foundation

/// Follows and controls whatever plays on this Mac: a browser, a podcast app, or another device over AirPlay.
/// macOS only tells its own programs about that, so this has one of those, perl, load a small library that asks
/// (`NowPlaying/nowplaying.m`). If a macOS update puts an end to it, Euphoria carries on with the music apps.
@MainActor
final class MacNowPlaying {
    enum Command {
        case toggle, next, previous, seek(TimeInterval), artwork

        var line: String {
            switch self {
            case .toggle: "toggle"
            case .next: "next"
            case .previous: "previous"
            case .seek(let position): "seek \(position)"
            case .artwork: "artwork"
            }
        }
    }

    /// A line from the helper: every app's song and the app macOS shows itself, or the artwork of one song.
    private struct Message: Decodable {
        let songs: [MacSong]?
        let shown: String?
        let song: String?
        let artwork: Data?
    }

    private var songs: [MacSong] = []
    private var shown: String?
    private var received = Date.now
    private var artwork: (song: String, picture: Data)?
    private var input: FileHandle?
    private let changed: @MainActor () -> Void

    init(changed: @escaping @MainActor () -> Void) {
        self.changed = changed
        Task { [weak self] in
            // It isn't meant to end. If it keeps ending at once, it can't work on this Mac.
            var failures = 0
            while failures < 3 {
                let started = Date.now
                await self?.follow()
                guard self != nil else { return }
                failures = started.timeIntervalSinceNow < -60 ? 1 : failures + 1
                try? await Task.sleep(for: .seconds(5))
            }
            log.error("Now Playing can't be followed on this Mac")
        }
    }

    /// The song to show, with its position brought up to now.
    func song(last: String?, anyApp: Bool, except answered: Set<String>) -> NowPlaying? {
        guard var song = MacSong.best(of: songs, last: last, shown: shown, anyApp: anyApp, except: answered) else { return nil }
        if song.isPlaying { song.position += Date.now.timeIntervalSince(received) }
        return NowPlaying(source: .mac(app: song.app, name: song.name), title: song.title, artist: song.artist, album: song.album,
                          isPlaying: song.isPlaying, duration: song.duration, position: song.position, volume: nil, artworkURL: nil)
    }

    /// Whether macOS can be asked at the moment.
    var isFollowing: Bool { input != nil }

    /// Nil until it has arrived. It is only sent when asked for. The song may also be one a music app told about itself.
    func artwork(for song: NowPlaying) -> Data? {
        let app = song.source.bundleIdentifier
        if artwork?.song == [app, song.title, song.artist, song.album].joined(separator: "\n") { return artwork?.picture }
        send(.artwork, to: app)
        return nil
    }

    /// The app is named, so that a button never reaches one that has started playing since.
    func send(_ command: Command, to app: String) {
        do { try input?.write(contentsOf: Data("\(app) \(command.line)\n".utf8)) }
        catch { log.error("the command could not be sent: \(error, privacy: .public)") }
    }

    private func follow() async {
        guard let library = Bundle.main.privateFrameworksURL?.appending(path: "EuphoriaNowPlaying.dylib") else { return }
        let process = Process(), output = Pipe(), commands = Pipe()
        process.executableURL = URL(filePath: "/usr/bin/perl")
        process.arguments = ["-MDynaLoader", "-e", """
            my $library = DynaLoader::dl_load_file($ARGV[0], 0) or die DynaLoader::dl_error();
            my $start = DynaLoader::dl_find_symbol($library, "euphoria_now_playing") or die "nothing to start";
            DynaLoader::dl_install_xsub("main::start", $start);
            start();
            """, library.path]
        process.standardOutput = output
        process.standardInput = commands
        do { try process.run() } catch { return log.error("could not start following Now Playing: \(error, privacy: .public)") }
        log.notice("following Now Playing, pid \(process.processIdentifier, privacy: .public)")
        // Writing to a helper that has ended should fail, not end Euphoria too.
        _ = fcntl(commands.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        input = commands.fileHandleForWriting
        do {
            for try await line in output.fileHandleForReading.bytes.lines { take(line) }
        } catch {
            log.error("lost Now Playing: \(error, privacy: .public)")
        }
        input = nil
        if !songs.isEmpty {
            songs = []
            changed()
        }
    }

    private func take(_ line: String) {
        guard let message = try? JSONDecoder().decode(Message.self, from: Data(line.utf8)) else { return log.error("could not read what macOS says is playing") }
        if let song = message.song, let picture = message.artwork { artwork = (song, picture) }
        guard let new = message.songs else { return }
        let hadSongs = !songs.isEmpty
        songs = new
        shown = message.shown
        received = .now
        if hadSongs || !new.isEmpty { changed() }
    }
}
