import Accelerate
import Foundation

/// How the music sounds at one instant. Everything is from 0 to 1.
public struct Sound: Equatable, Sendable {
    /// From bass to treble.
    public var bands: [Double]
    /// What pushes the speaker cones: the drums and the bass.
    public var thump: Double

    public static let bandCount = 16
    public static let silence = Sound(bands: [Double](repeating: 0, count: bandCount), thump: 0)

    public init(bands: [Double], thump: Double) {
        self.bands = bands
        self.thump = thump
    }

    /// Shelflife's stand-in for real sound: a steady beat with some life in it.
    public static func simulated(at time: TimeInterval) -> Sound {
        let beat = exp(-(time * 1.9).truncatingRemainder(dividingBy: 1) * 3.2)
        let bands = (0..<bandCount).map { band in
            let i = Double(band)
            return min(1, 0.2 + 0.5 * beat * (1 - i / 22) + 0.3 * abs(sin(time * (2.1 + i * 0.77) + i * 1.9) * sin(time * 1.3 + i)))
        }
        return Sound(bands: bands, thump: bands[1])
    }
}

/// Turns sound into what the meters show, 40 times for each second of it.
public final class SoundMeter {
    public static let rate = 40

    private let sampleRate: Double
    private let size: Int
    private var steps = 0
    private let ranges: [ClosedRange<Int>]
    private let window: [Float]
    private let fft: vDSP.FFT<DSPSplitComplex>
    private var recent: [Float]
    private var waiting: [Float] = []
    /// The loudest each band has been lately, in decibels. The meters follow the music and not the volume.
    private var tops = [Double](repeating: SoundMeter.quietest, count: Sound.bandCount)

    /// Anything below this is silence.
    private static let quietest = -75.0

    public init(sampleRate: Double) {
        // Each look takes in about a 25th of a second.
        let power = vDSP_Length(log2(sampleRate / 25).rounded()), size = 1 << Int(power)
        self.size = size
        self.sampleRate = sampleRate
        window = vDSP.window(ofType: Float.self, usingSequence: .hanningDenormalized, count: size, isHalfWindow: false)
        fft = vDSP.FFT(log2n: power, radix: .radix2, ofType: DSPSplitComplex.self)!
        recent = [Float](repeating: 0, count: size)
        let low = 40.0, high = 14000.0, binWidth = sampleRate / Double(size)
        ranges = (0..<Sound.bandCount).map { band in
            let edge = { (index: Int) in low * pow(high / low, Double(index) / Double(Sound.bandCount)) }
            let first = min(size / 2 - 1, max(1, Int((edge(band) / binWidth).rounded()))), last = Int((edge(band + 1) / binWidth).rounded()) - 1
            return first...min(size / 2 - 1, max(first, last))
        }
    }

    public func hear(_ samples: UnsafeBufferPointer<Float>) -> [Sound] {
        waiting.append(contentsOf: samples)
        var sounds: [Sound] = []
        // 44,100 can't be divided by 40. Rounding each step the same way would add up over a song.
        func sample(at step: Int) -> Int { Int(Double(step) * sampleRate / Double(Self.rate)) }
        while case let hop = sample(at: steps + 1) - sample(at: steps), waiting.count >= hop {
            steps = (steps + 1) % Self.rate
            recent.removeFirst(hop)
            recent.append(contentsOf: waiting[..<hop])
            waiting.removeFirst(hop)
            sounds.append(measure())
        }
        return sounds
    }

    private func measure() -> Sound {
        let half = size / 2, windowed = vDSP.multiply(recent, window)
        var real = [Float](repeating: 0, count: half), imaginary = real, power = real
        real.withUnsafeMutableBufferPointer { real in
            imaginary.withUnsafeMutableBufferPointer { imaginary in
                var split = DSPSplitComplex(realp: real.baseAddress!, imagp: imaginary.baseAddress!)
                windowed.withUnsafeBytes { vDSP_ctoz($0.bindMemory(to: DSPComplex.self).baseAddress!, 2, &split, 1, vDSP_Length(half)) }
                fft.forward(input: split, output: &split)
                vDSP.squareMagnitudes(split, result: &power)
            }
        }
        // Music has less and less power towards the treble. The meters would lean to the left without the tilt.
        let decibels = ranges.enumerated().map { band, range in
            10 * log10(Double(vDSP.sum(power[range])) / Double(half * half) + 1e-12) + 1.2 * Double(band)
        }
        for band in tops.indices { tops[band] = max(decibels[band], tops[band] - 1 / Double(Self.rate), Self.quietest) }
        let loudest = tops.max()!
        guard loudest > Self.quietest + 6 else { return .silence }
        // Each band moves within its own range, but one that is hardly there stays low.
        let bands = zip(decibels, tops).map { level, top in
            pow(min(1, max(0, 1 - (max(top, loudest - 27) - level) / 26)), 1.4)
        }
        return Sound(bands: bands, thump: bands[...3].max()!)
    }
}

/// The sound as it is right now, which the app writes and the wallpaper reads 30 times a second. Both have the same
/// small file in memory, so nothing is sent.
public final class SharedSound: @unchecked Sendable { // one writes, others read, and a half-new frame does no harm
    private static let count = 2 + Sound.bandCount
    private let values: UnsafeMutablePointer<Double>

    public static let file = SharedState.folder.appending(path: "sound")

    /// Nil if the file isn't there, or can't be used.
    public init?(_ file: URL = file, writes: Bool = false) {
        let size = Self.count * MemoryLayout<Double>.size, descriptor = open(file.path, writes ? O_RDWR | O_CREAT : O_RDONLY, 0o600)
        guard descriptor >= 0 else { return nil }
        defer { close(descriptor) }
        if writes, ftruncate(descriptor, off_t(size)) != 0 { return nil }
        var information = stat()
        guard fstat(descriptor, &information) == 0, information.st_size >= size, // reading past the end would crash
              let memory = mmap(nil, size, writes ? PROT_READ | PROT_WRITE : PROT_READ, MAP_SHARED, descriptor, 0), memory != MAP_FAILED else { return nil }
        values = memory.bindMemory(to: Double.self, capacity: Self.count)
    }

    deinit { munmap(values, Self.count * MemoryLayout<Double>.size) }

    public func write(_ sound: Sound, at date: Date = .now) {
        for (index, level) in sound.bands.prefix(Sound.bandCount).enumerated() { values[2 + index] = level }
        values[1] = sound.thump
        values[0] = date.timeIntervalSinceReferenceDate
    }

    /// Nil if nobody has written for a moment.
    public func read(at date: Date = .now) -> Sound? {
        guard abs(date.timeIntervalSinceReferenceDate - values[0]) < 0.4 else { return nil }
        let level = { (index: Int) in self.values[index].isFinite ? min(1, max(0, self.values[index])) : 0 }
        return Sound(bands: (0..<Sound.bandCount).map { level(2 + $0) }, thump: level(1))
    }
}

/// A sign of life from the app, which the wallpaper needs while the app draws a player's parts for it: if the app
/// is gone, the wallpaper has to draw them again. Both have the same small file in memory, so nothing is sent.
public final class AppPulse: @unchecked Sendable { // one writes, others read
    private let stamp: UnsafeMutablePointer<Double>

    public static let file = SharedState.folder.appending(path: "pulse")
    /// The app beats at least this often while it draws for the wallpaper, in seconds.
    public static let interval = 8.0

    /// Nil if the file isn't there, or can't be used.
    public init?(_ file: URL = file, writes: Bool = false) {
        // The app may beat before it has ever written its state.
        if writes { try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true) }
        let size = MemoryLayout<Double>.size, descriptor = open(file.path, writes ? O_RDWR | O_CREAT : O_RDONLY, 0o600)
        guard descriptor >= 0 else { return nil }
        defer { close(descriptor) }
        if writes, ftruncate(descriptor, off_t(size)) != 0 { return nil }
        var information = stat()
        guard fstat(descriptor, &information) == 0, information.st_size >= size, // reading past the end would crash
              let memory = mmap(nil, size, writes ? PROT_READ | PROT_WRITE : PROT_READ, MAP_SHARED, descriptor, 0), memory != MAP_FAILED else { return nil }
        stamp = memory.bindMemory(to: Double.self, capacity: 1)
    }

    deinit { munmap(stamp, MemoryLayout<Double>.size) }

    public func beat(at date: Date = .now) { stamp.pointee = date.timeIntervalSinceReferenceDate }

    /// Whether the app has beaten lately.
    public func isAlive(at date: Date = .now) -> Bool {
        abs(date.timeIntervalSinceReferenceDate - stamp.pointee) < Self.interval * 1.5
    }
}

/// What the meters show, for the app's preview and the wallpaper.
public struct SoundSource {
    private var shared: SharedSound?

    public init() {}

    /// The real sound if the app hears it or knows it by heart, and a made-up beat otherwise.
    public mutating func sound(for state: SharedState, at date: Date = .now) -> Sound {
        guard state.playback.isPlaying, !state.isResting else { return .silence }
        if state.hasRealSound == true {
            if shared == nil { shared = SharedSound() }
            if let sound = shared?.read(at: date) { return sound }
        } else {
            shared = nil
        }
        return .simulated(at: state.playback.position(at: date))
    }
}
