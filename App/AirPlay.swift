import Foundation

/// Follows and controls music that another device is playing on this Mac over AirPlay. None of this Mac's
/// apps play that music, so only macOS knows about it, and it only tells its own programs. This has one of those,
/// perl, load a small library that asks (`AirPlay/airplay.m`). If a macOS update puts an end to that, Euphoria
/// carries on without AirPlay.
@MainActor
final class AirPlay {
    enum Command {
        case toggle, next, previous, seek(TimeInterval)

        var line: String {
            switch self {
            case .toggle: "toggle\n"
            case .next: "next\n"
            case .previous: "previous\n"
            case .seek(let position): "seek \(position)\n"
            }
        }
    }

    /// A line from the helper: a song, a song's artwork, or neither when there is nothing.
    private struct Message: Decodable {
        let item, title, artist, album: String?
        let isPlaying: Bool?
        let duration, position: TimeInterval?
        let artwork: Data?
    }

    private(set) var playing: NowPlaying?
    private var received = Date.now
    private var artwork: (track: String, picture: Data)?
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
            log.error("AirPlay can't be followed on this Mac")
        }
    }

    /// The song with its position brought up to now.
    var now: NowPlaying? {
        guard var song = playing else { return nil }
        if song.isPlaying { song.position += Date.now.timeIntervalSince(received) }
        return song
    }

    func artwork(for song: NowPlaying) -> Data? { artwork?.track == song.track ? artwork?.picture : nil }

    func send(_ command: Command) {
        do { try input?.write(contentsOf: Data(command.line.utf8)) }
        catch { log.error("AirPlay did not take the command: \(error, privacy: .public)") }
    }

    private func follow() async {
        guard let library = Bundle.main.privateFrameworksURL?.appending(path: "EuphoriaAirPlay.dylib") else { return }
        let process = Process(), output = Pipe(), commands = Pipe()
        process.executableURL = URL(filePath: "/usr/bin/perl")
        process.arguments = ["-MDynaLoader", "-e", """
            my $library = DynaLoader::dl_load_file($ARGV[0], 0) or die DynaLoader::dl_error();
            my $start = DynaLoader::dl_find_symbol($library, "euphoria_airplay") or die "nothing to start";
            DynaLoader::dl_install_xsub("main::start", $start);
            start();
            """, library.path]
        process.standardOutput = output
        process.standardInput = commands
        do { try process.run() } catch { return log.error("could not start following AirPlay: \(error, privacy: .public)") }
        log.notice("following AirPlay, pid \(process.processIdentifier, privacy: .public)")
        // Writing to a helper that has ended should fail, not end Euphoria too.
        _ = fcntl(commands.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        input = commands.fileHandleForWriting
        do {
            for try await line in output.fileHandleForReading.bytes.lines { take(line) }
        } catch {
            log.error("lost AirPlay: \(error, privacy: .public)")
        }
        input = nil
        if playing != nil {
            playing = nil
            changed()
        }
    }

    private func take(_ line: String) {
        guard let message = try? JSONDecoder().decode(Message.self, from: Data(line.utf8)) else { return }
        if let picture = message.artwork {
            guard let playing, message.item == Self.item(playing) else { return }
            artwork = (playing.track, picture)
            return
        }
        let old = playing
        playing = message.title.map {
            NowPlaying(source: .airPlay, title: $0, artist: message.artist ?? "", album: message.album ?? "", isPlaying: message.isPlaying ?? false,
                       duration: message.duration ?? 0, position: message.position ?? 0, volume: nil, artworkURL: nil)
        }
        received = .now
        if playing != nil || old != nil { changed() }
    }

    /// The helper's name for a song.
    private static func item(_ song: NowPlaying) -> String { [song.title, song.artist, song.album].joined(separator: "\n") }
}
