import Accelerate
import AVFAudio
import CoreAudio
import EuphoriaKit
import MusicUnderstanding

/// Moves the meters with the real sound of the app that plays.
///
/// It listens to a song once. When the song ends, only an outline of it is kept (see `HeardSong`), and on macOS 27
/// Apple's MusicUnderstanding finds the drums and the bass in it. When the song comes back, it listens for the few
/// seconds it takes to find its place, and then moves the meters from memory. The sound itself is never saved.
final class SoundFollower: @unchecked Sendable { // everything happens on `queue`
    struct Song: Sendable {
        let app, name: String
        /// A podcast or a video isn't worth remembering.
        let isMusic: Bool
        let playback: PlaybackState

        func continues(_ other: Song) -> Bool {
            let now = Date.now
            return app == other.app && name == other.name && abs(playback.position(at: now) - other.playback.position(at: now)) < 1
        }
    }

    private let queue = DispatchQueue(label: "com.novacaneapp.Euphoria.sound", qos: .userInteractive)
    enum Hearing {
        case fine
        /// It makes sound, but gives silence, as it does until the person agrees.
        case silence
        /// The music plays on another speaker.
        case elsewhere
    }

    private let tell: @MainActor (Hearing) -> Void
    /// Whether anyone can see the meters. If not, it only listens to a song it can still learn.
    private var isSeen = true
    private var isResting = false
    private lazy var shared = SharedSound(writes: true)

    private var song: Song?
    private var known: (name: String, heard: HeardSong)?

    // While listening.
    private var sound: AppSound?
    private var meter: SoundMeter?
    private var heard: HeardSong?
    private var samples: [Int16] = []
    private var isOddFrame = false
    private var began = Date.distantPast
    private var lastSound: Date?
    private var lastBuffer = Date.distantPast
    private var triesInSilence = 0
    private var hearing = Hearing.fine

    // While moving from memory.
    private var memory: DispatchSourceTimer?
    /// When the song that it knows would have begun, once it has found its place in it.
    private var beginning: Date?

    init(tell: @escaping @MainActor (Hearing) -> Void) {
        self.tell = tell
        var processes = AppSound.address(kAudioHardwarePropertyProcessObjectList), output = AppSound.address(kAudioHardwarePropertyDefaultOutputDevice)
        let system = AudioObjectID(kAudioObjectSystemObject)
        AudioObjectAddPropertyListenerBlock(system, &processes, queue) { [weak self] _, _ in self?.checkProcesses() }
        AudioObjectAddPropertyListenerBlock(system, &output, queue) { [weak self] _, _ in
            guard let self, sound != nil else { return }
            listen()
        }
    }

    /// The song to follow, or nil to stop. Called whenever anything about it may have changed.
    func follow(_ new: Song?, isSeen: Bool = true) {
        queue.async { [self] in
            let old = song
            song = new
            self.isSeen = isSeen
            guard let new else {
                if let old { finish(old) }
                return stop()
            }
            if let old, new.continues(old) {
                if beginning != nil { return moveFromMemory() }
                guard isNeeded(for: new) else { return rest() }
                return isResting ? listen() : checkListening()
            }
            if let old { finish(old) }
            memory?.cancel()
            memory = nil
            beginning = nil
            heard = nil
            if known?.name != new.name { known = new.isMusic ? HeardSong.read(new.name).map { (new.name, $0) } : nil }
            guard isNeeded(for: new) else { return rest() }
            if sound == nil || old?.app != new.app { listen() }
        }
    }

    /// A song can only be learned from its beginning.
    private func isNeeded(for song: Song) -> Bool {
        isSeen || song.isMusic && known == nil && (heard?.start ?? song.playback.position(at: .now)) < 5
    }

    /// Stops listening until someone can see the meters again.
    private func rest() {
        guard !isResting else { return }
        isResting = true
        sound?.stop()
        sound = nil
        heard = nil
        samples = []
        log.notice("nobody can see the meters, stopped listening")
    }

    // MARK: Listening

    private func listen() {
        isResting = false
        sound?.stop()
        sound = nil
        heard = nil
        samples = []
        lastSound = nil
        began = .now
        guard let song else { return }
        let processes = AppSound.processes(of: song.app)
        guard !processes.isEmpty else { return log.notice("\(song.app, privacy: .public) has no sound yet") }
        sound = AppSound(of: processes, on: queue) { [weak self] in self?.hear($0) }
        meter = sound.map { SoundMeter(sampleRate: $0.sampleRate) }
        began = .now // macOS may have asked the person in the meantime
        if sound != nil { log.notice("listening to \(song.app, privacy: .public), \(processes.count, privacy: .public) processes") }
    }

    private func hear(_ new: UnsafeBufferPointer<Float>) {
        guard let song, let meter, beginning == nil else { return }
        // AirPlay speakers take seconds to fill up, and nothing arrives meanwhile. What comes after isn't what comes next.
        if Date.now.timeIntervalSince(lastBuffer) > 0.3 { heard = nil }
        lastBuffer = .now
        if vDSP.maximumMagnitude(new) > 0 {
            lastSound = .now
            triesInSilence = 0
            set(.fine)
        }
        let sounds = meter.hear(new)
        guard lastSound != nil else { return }
        if heard == nil {
            heard = HeardSong(start: song.playback.position(at: .now))
            samples = []
        }
        if isWorthLearning(song) { samples.append(contentsOf: vDSP.floatingPointToInteger(vDSP.multiply(32767, vDSP.clip(new, to: -1...1)), integerType: Int16.self, rounding: .towardZero)) }
        for sound in sounds {
            shared?.write(sound)
            isOddFrame.toggle()
            if isOddFrame { heard?.append(sound) }
        }
        findPlace()
    }

    /// Apple's analysis takes the whole song, so its sound stays in memory until the end.
    private func isWorthLearning(_ song: Song) -> Bool {
        guard #available(macOS 27, *), let heard else { return false }
        return song.isMusic && known == nil && heard.start < 5 && (30...600).contains(song.playback.duration)
    }

    private func checkProcesses() {
        guard let song, beginning == nil, !isResting, AppSound.processes(of: song.app) != sound?.processes ?? [] else { return }
        listen()
    }

    /// Something may have gone quiet that shouldn't have: the person hasn't agreed yet, or macOS has lost the tap.
    private func checkListening() {
        guard beginning == nil else { return }
        let silence = Date.now.timeIntervalSince(max(lastSound ?? began, began))
        if silence > 6 { set(AppSound.areMakingSound(sound?.processes ?? []) ? .silence : .elsewhere) }
        if silence > 20, triesInSilence < 5 {
            triesInSilence += 1
            listen()
        }
    }

    private func set(_ new: Hearing) {
        guard new != hearing else { return }
        hearing = new
        log.notice("hearing: \(String(describing: new), privacy: .public)")
        Task { @MainActor [self] in tell(new) }
    }

    private func stop() {
        sound?.stop()
        sound = nil
        heard = nil
        samples = []
        memory?.cancel()
        memory = nil
        beginning = nil
        isResting = false
        triesInSilence = 0
        set(.fine)
    }

    // MARK: Moving from memory

    /// Tries once a second, for half a minute. After that it is probably another version of the song, which will be
    /// learned the next time.
    private func findPlace() {
        guard let known, let heard, heard.count % HeardSong.rate == 0 else { return }
        guard let place = known.heard.place(of: heard) else {
            if heard.count > 30 * HeardSong.rate {
                log.notice("this isn't the song it knows")
                HeardSong.forget(known.name)
                self.known = nil
                self.heard = nil // what is kept has to be from the beginning
            }
            return
        }
        beginning = .now - Double(place) / Double(HeardSong.rate)
        log.notice("knows this song, stopped listening after \(heard.count / HeardSong.rate, privacy: .public) s")
        sound?.stop()
        sound = nil
        self.heard = nil
        moveFromMemory()
    }

    /// Only while someone can see it. It keeps its place in the song meanwhile.
    private func moveFromMemory() {
        guard isSeen, let known, let beginning else {
            memory?.cancel()
            memory = nil
            return
        }
        guard memory == nil else { return }
        let timer = DispatchSource.makeTimerSource(queue: queue), interval = 1 / Double(HeardSong.rate)
        timer.schedule(deadline: .now(), repeating: interval, leeway: .milliseconds(5))
        timer.setEventHandler { [self] in
            if let sound = known.heard.sound(at: Date.now.timeIntervalSince(beginning) / interval) { shared?.write(sound) }
        }
        memory = timer
        timer.resume()
    }

    /// Remembers a song that was heard from beginning to end.
    private func finish(_ song: Song) {
        let duration = song.playback.duration
        guard song.isMusic, known?.name != song.name, var heard, heard.start < 5, heard.end > duration - 8, (30...600).contains(duration), let rate = sound?.sampleRate else { return }
        heard.trim(to: duration)
        let samples = samples.prefix(Int(Double(heard.count) / Double(HeardSong.rate) * rate)), outline = heard
        self.heard = nil
        self.samples = []
        Task.detached(priority: .utility) {
            var heard = outline
            do {
                if #available(macOS 27, *), !samples.isEmpty {
                    let parts = try await Self.parts(of: samples, sampleRate: rate)
                    heard.setParts(drums: parts.drums, bass: parts.bass)
                }
            } catch {
                log.error("could not find the drums: \(error, privacy: .public)")
            }
            do {
                try heard.save(as: song.name)
                log.notice("remembers a song of \(Int(duration), privacy: .public) s")
            } catch {
                log.error("could not remember a song: \(error, privacy: .public)")
            }
        }
    }

    /// How much of the drums and the bass there is, 20 times a second.
    @available(macOS 27, *)
    static func parts(of samples: ArraySlice<Int16>, sampleRate: Double) async throws -> (drums: [Float], bass: [Float]) {
        let (sound, feed) = AsyncStream.makeStream(of: AVReadOnlyAudioPCMBuffer.self)
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1) else { return ([], []) }
        for start in stride(from: samples.startIndex, to: samples.endIndex, by: Int(sampleRate)) {
            let second = samples[start..<min(samples.endIndex, start + Int(sampleRate))]
            guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(second.count)), let channel = buffer.floatChannelData?[0] else { break }
            for (index, sample) in second.enumerated() { channel[index] = Float(sample) / 32767 }
            buffer.frameLength = AVAudioFrameCount(second.count)
            feed.yield(AVReadOnlyAudioPCMBuffer(copying: buffer))
        }
        feed.finish()
        let activity = try await MusicUnderstandingSession(audioProvider: sound).analyze(for: [.instrumentActivity]).instrumentActivity?.activity
        return (activity?[.drum]?.map { Float($0.value) } ?? [], activity?[.bass]?.map { Float($0.value) } ?? [])
    }
}
