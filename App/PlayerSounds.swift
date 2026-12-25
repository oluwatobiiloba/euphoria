import AVFAudio
import EuphoriaKit

/// The noises the players themselves make: keys, a needle, the static between stations. They are worked out here,
/// from the way such things ring and rattle, so there are no recordings to carry or to license.
@MainActor
final class PlayerSounds {
    private var ready: [Sound: AVAudioPlayer] = [:]

    func play(for control: Control.Kind, on player: Player, wasPlaying: Bool) {
        for sound in Sound.of(control, on: player, wasPlaying: wasPlaying) { play(sound) }
    }

    private func play(_ sound: Sound) {
        do {
            let player = try ready[sound] ?? AVAudioPlayer(data: sound.recording)
            ready[sound] = player
            player.currentTime = 0
            player.play()
        } catch {
            log.error("could not play a sound: \(error, privacy: .public)")
        }
    }
}

enum Sound: Hashable {
    /// A piano key that latches a cassette deck or an old radio.
    case key
    /// A small push button.
    case button
    /// The motor and the tape running fast.
    case wind
    /// Between two stations.
    case station
    case needleDown, needleUp
    /// A number key on a phone.
    case tone(Int)

    static func of(_ control: Control.Kind, on player: Player, wasPlaying: Bool) -> [Sound] {
        let press: Sound = switch player {
        case .tape, .boom, .radio, .trans, .hearth, .gram, .reel: .key
        case .phone, .dial, .hifi, .torch, .tele: .button
        }
        switch (control, player) {
        case (.jump, .reel): return [.key, .wind] // its reset key winds the tape back
        case (.jump(let share), _): return [.tone(Int((share * 10).rounded()))]
        case (.playPause, .gram): return [.key, wasPlaying ? .needleUp : .needleDown]
        case (.next, .tape), (.previous, .tape), (.next, .boom), (.previous, .boom), (.next, .reel), (.previous, .reel): return [.key, .wind]
        case (.next, .radio), (.previous, .radio), (.next, .trans), (.previous, .trans), (.next, .hearth), (.previous, .hearth): return [.key, .station]
        case (.positionKnob, .radio), (.positionKnob, .trans), (.positionKnob, .hearth): return [.station]
        case (.playPause, _), (.next, _), (.previous, _), (.volumeUp, _), (.volumeDown, _): return [press]
        case (.seek, _), (.volumeKnob, _), (.positionKnob, _): return []
        }
    }

    /// A WAV file in memory.
    var recording: Data {
        var maker = Workshop()
        let samples = maker.make(self)
        var file = Data()
        func add(_ text: String) { file.append(contentsOf: text.utf8) }
        func add<Number: FixedWidthInteger>(_ number: Number) { withUnsafeBytes(of: number.littleEndian) { file.append(contentsOf: $0) } }
        let size = UInt32(samples.count * 2), rate = UInt32(Workshop.rate)
        add("RIFF"); add(36 + size); add("WAVEfmt "); add(UInt32(16)); add(UInt16(1)); add(UInt16(1))
        add(rate); add(rate * 2); add(UInt16(2)); add(UInt16(16)); add("data"); add(size)
        for sample in samples { add(Int16((min(1, max(-1, sample)) * 32767).rounded())) }
        return file
    }
}

/// Makes sounds from noise and ringing tones. The same sound comes out the same every time.
private struct Workshop {
    static let rate = 44100.0
    private var samples: [Double] = []
    private var dice = Dice(seed: 7)

    mutating func make(_ sound: Sound) -> [Double] {
        switch sound {
        case .key: // the finger's push, then the latch, both dull and wooden
            tap(at: 0, loudness: 0.35, tones: [(310, 0.018, 0.5), (780, 0.010, 0.3)], noise: 0.004)
            tap(at: 0.045, loudness: 0.8, tones: [(145, 0.045, 0.9), (420, 0.022, 0.6), (1130, 0.010, 0.35), (2650, 0.005, 0.2)], noise: 0.006)
            tap(at: 0.062, loudness: 0.25, tones: [(1900, 0.008, 0.4), (3300, 0.005, 0.3)], noise: 0.003)
            return finish(at: 0.45)
        case .button:
            tap(at: 0, loudness: 0.5, tones: [(950, 0.007, 0.5), (2300, 0.004, 0.5), (4100, 0.002, 0.3)], noise: 0.0018)
            tap(at: 0.055, loudness: 0.28, tones: [(1250, 0.006, 0.5), (2900, 0.003, 0.4)], noise: 0.0015)
            return finish(at: 0.28)
        case .wind:
            hiss(from: 0.08, lasting: 0.75, loudness: 0.16, low: 700, high: 4200) { time in
                let run = min(1, time / 0.22) // the reels gather speed, flutter, and stop
                return run * (0.72 + 0.28 * sin(2 * .pi * (11 + 17 * run) * time)) * min(1, (0.75 - time) / 0.09)
            }
            whirr(from: 0.08, lasting: 0.75, loudness: 0.05, from: 180, to: 520)
            tap(at: 0.84, loudness: 0.4, tones: [(210, 0.03, 0.7), (640, 0.012, 0.5)], noise: 0.004)
            return finish(at: 0.4)
        case .station:
            hiss(from: 0.03, lasting: 0.9, loudness: 0.3, low: 350, high: 3200) { time in
                min(1, time / 0.05) * min(1, (0.9 - time) / 0.3) * (0.7 + 0.3 * sin(2 * .pi * 3.1 * time + 1) * sin(2 * .pi * 7.7 * time))
            }
            whistle(from: 0.12, lasting: 0.5, loudness: 0.045) // the whine when a station is almost tuned in
            return finish(at: 0.3)
        case .needleDown:
            tap(at: 0.12, loudness: 0.7, tones: [(62, 0.09, 1), (128, 0.05, 0.5), (900, 0.004, 0.25)], noise: 0.004)
            crackle(from: 0.13, lasting: 2.6)
            return finish(at: 0.4)
        case .needleUp:
            crackle(from: 0, lasting: 0.12)
            tap(at: 0.12, loudness: 0.45, tones: [(85, 0.05, 0.8), (1300, 0.004, 0.4)], noise: 0.005)
            tap(at: 0.5, loudness: 0.28, tones: [(260, 0.02, 0.6), (1050, 0.007, 0.4)], noise: 0.003) // the arm on its rest
            return finish(at: 0.3)
        case .tone(let digit): // the two notes real phones send for a number
            let rows = [697.0, 770, 852, 941], columns = [1209.0, 1336, 1477]
            let place = digit == 0 ? (row: 3, column: 1) : (row: (digit - 1) / 3, column: (digit - 1) % 3)
            for note in [rows[place.row], columns[place.column]] {
                add(from: 0, lasting: 0.16) { min(1, $0 / 0.004) * min(1, (0.16 - $0) / 0.012) * 0.13 * sin(2 * .pi * note * $0) }
            }
            return finish(at: 0.16)
        }
    }

    private mutating func add(from start: Double, lasting: Double, _ wave: (Double) -> Double) {
        let first = Int(start * Self.rate), count = Int(lasting * Self.rate)
        if samples.count < first + count { samples += Array(repeating: 0, count: first + count - samples.count) }
        for index in 0..<count { samples[first + index] += wave(Double(index) / Self.rate) }
    }

    /// Something struck once. Each tone has a pitch, how many seconds it takes to fade to a third, and a loudness.
    private mutating func tap(at start: Double, loudness: Double, tones: [(pitch: Double, fade: Double, loudness: Double)], noise: Double) {
        for tone in tones {
            add(from: start, lasting: tone.fade * 7) { min(1, $0 / 0.0004) * loudness * tone.loudness * exp(-$0 / tone.fade) * sin(2 * .pi * tone.pitch * $0) }
        }
        var burst = (0..<Int(noise * 7 * Self.rate)).map { _ in dice.next() }
        for index in burst.indices.dropFirst() { burst[index] = burst[index - 1] * 0.35 + burst[index] * 0.65 }
        add(from: start, lasting: noise * 7) { loudness * 0.45 * exp(-$0 / noise) * burst[min(burst.count - 1, Int($0 * Self.rate))] }
    }

    /// Noise between two pitches.
    private mutating func hiss(from start: Double, lasting: Double, loudness: Double, low: Double, high: Double, shape: (Double) -> Double) {
        let up = 1 - exp(-2 * .pi * high / Self.rate), down = 1 - exp(-2 * .pi * low / Self.rate)
        var first = 0.0, second = 0.0, floor = 0.0
        let noise = (0..<Int(lasting * Self.rate) + 1).map { _ in
            first += (dice.next() - first) * up
            second += (first - second) * up
            floor += (second - floor) * down
            return second - floor
        }
        add(from: start, lasting: lasting) { loudness * 2.2 * shape($0) * noise[Int($0 * Self.rate)] }
    }

    /// A small motor that speeds up.
    private mutating func whirr(from start: Double, lasting: Double, loudness: Double, from low: Double, to high: Double) {
        var turn = 0.0
        add(from: start, lasting: lasting) { time in
            turn += (low + (high - low) * min(1, time / 0.3)) / Self.rate
            return loudness * min(1, time / 0.05) * min(1, (lasting - time) / 0.09) * (sin(2 * .pi * turn) + 0.5 * sin(4 * .pi * turn) + 0.3 * sin(10 * .pi * turn))
        }
    }

    private mutating func whistle(from start: Double, lasting: Double, loudness: Double) {
        var turn = 0.0
        add(from: start, lasting: lasting) { time in
            let share = time / lasting
            turn += (2100 - 1750 * sin(.pi * share)) / Self.rate // down through silence and up again
            return loudness * sin(.pi * share) * sin(2 * .pi * turn)
        }
    }

    /// A record before the music: a low rumble, and dust in the groove that comes round again with each turn.
    private mutating func crackle(from start: Double, lasting: Double) {
        hiss(from: start, lasting: lasting, loudness: 0.05, low: 900, high: 6500) { min(1, $0 / 0.05) * min(1, (lasting - $0) / 0.6) }
        var time = 0.0
        while time < lasting - 0.02 {
            let size = abs(dice.next()), fade = min(1, (lasting - time) / 0.8)
            tap(at: start + time, loudness: 0.05 + 0.22 * size * size * size * fade, tones: [(1500 + 2600 * size, 0.0006, 0.8)], noise: 0.0003)
            time += 0.012 + 0.09 * abs(dice.next())
        }
        for turn in stride(from: 0.3, to: lasting - 0.1, by: 60 / 33.33) {
            tap(at: start + turn, loudness: 0.2, tones: [(1100, 0.0012, 0.8), (240, 0.004, 0.4)], noise: 0.0006)
        }
    }

    /// Evens out how loud the sounds are, so that none stands out over the music.
    private func finish(at peak: Double) -> [Double] {
        let top = samples.map(abs).max() ?? 1
        return samples.map { $0 / max(top, 0.0001) * peak }
    }
}

/// Noise from -1 to 1 that is the same every time.
private struct Dice {
    private var state: UInt64
    init(seed: UInt64) { state = seed }

    mutating func next() -> Double {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return Double(state >> 33) / Double(1 << 30) - 1
    }
}
