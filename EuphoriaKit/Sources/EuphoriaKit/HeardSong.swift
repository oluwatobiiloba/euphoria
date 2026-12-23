import Accelerate
import CryptoKit
import Foundation

/// What is remembered of a song that was heard to the end: how loud each band was, 20 times a second, and where the
/// drums and the bass were. It can't be turned back into the song. With it, the meters move without listening.
public struct HeardSong: Codable, Equatable, Sendable {
    public static let rate = 20

    /// A row of bands for each frame, from 0 to 255.
    private(set) var bands = Data()
    private(set) var thumps = Data()
    /// The position in the song of the first frame.
    public let start: TimeInterval

    public init(start: TimeInterval) { self.start = start }

    public var count: Int { thumps.count }
    public var end: TimeInterval { start + Double(count) / Double(Self.rate) }

    public mutating func append(_ sound: Sound) {
        bands.append(contentsOf: sound.bands.map { UInt8($0 * 255) })
        thumps.append(UInt8(sound.thump * 255))
    }

    /// Leaves out what came after the song's end, before anyone noticed that it was over.
    public mutating func trim(to duration: TimeInterval) {
        let frames = max(0, min(count, Int((duration - start) * Double(Self.rate))))
        bands = Data(bands.prefix(frames * Sound.bandCount))
        thumps = Data(thumps.prefix(frames))
    }

    /// Lets the cones follow the drums and the bass themselves, and not everything that is low.
    public mutating func setParts(drums: [Float], bass: [Float]) {
        let both = zip(drums, bass).map { max(0, $0) + 0.25 * max(0, $1) }
        guard abs(both.count - count) <= Self.rate, let top = both.max(), top > 0.1 else { return }
        thumps = Data((0..<count).map { UInt8(255 * min(1, ($0 < both.count ? both[$0] : 0) / top)) })
    }

    /// The sound `frame` frames in, or nil outside the song.
    public func sound(at frame: Double) -> Sound? {
        guard frame >= 0, Int(frame) + 1 < count else { return nil }
        let index = Int(frame), part = frame - Double(index)
        func level(_ data: Data, _ first: Int, _ second: Int) -> Double { (Double(data[first]) * (1 - part) + Double(data[second]) * part) / 255 }
        return Sound(bands: (0..<Sound.bandCount).map { level(bands, index * Sound.bandCount + $0, (index + 1) * Sound.bandCount + $0) },
                     thump: level(thumps, index, index + 1))
    }

    /// Finds the last seconds of `heard` in this song, near where the music app says it is. Returns the frame that
    /// was heard last, or nil if this doesn't sound like the same song. Music apps can be off by more than the eye
    /// forgives, so their word alone won't do.
    public func place(of heard: HeardSong) -> Int? {
        let length = 6 * Self.rate, reach = 6 * Self.rate, width = Sound.bandCount
        guard heard.count >= length else { return nil }
        let sample = Self.levelled(heard.bands.suffix(length * width)), expected = Int((heard.end - start) * Double(Self.rate)) - length
        let first = max(0, expected - reach), last = min(count - length, expected + reach)
        guard first <= last, let sample else { return nil }
        let scores = (first...last).map { offset in
            Self.levelled(bands[(offset * width)..<((offset + length) * width)]).map { vDSP.dot($0, sample) } ?? 0
        }
        guard let best = scores.indices.max(by: { scores[$0] < scores[$1] }), scores[best] > 0.85 else { return nil }
        return first + best + length - 1
    }

    /// Each band without its average, all of it scaled so that a perfect match has a product of 1. Nil for silence.
    private static func levelled(_ rows: Data) -> [Float]? {
        let width = Sound.bandCount, frames = rows.count / width
        var values = vDSP.integerToFloatingPoint(Array(rows), floatingPointType: Float.self)
        for band in 0..<width {
            var sum: Float = 0
            for frame in 0..<frames { sum += values[frame * width + band] }
            for frame in 0..<frames { values[frame * width + band] -= sum / Float(frames) }
        }
        let size = sqrt(vDSP.sumOfSquares(values))
        return size > 100 ? vDSP.divide(values, size) : nil
    }

    // MARK: Files

    static let folder = SharedState.folder.appending(path: "Heard")
    /// About 100 KB each.
    private static let most = 300

    /// The song's name can't be read from the file's.
    private static func file(for song: String, in folder: URL) -> URL {
        folder.appending(path: SHA256.hash(data: Data(song.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined())
    }

    public static func read(_ song: String, from folder: URL? = nil) -> HeardSong? {
        guard let data = try? Data(contentsOf: file(for: song, in: folder ?? Self.folder)),
              let heard = try? PropertyListDecoder().decode(HeardSong.self, from: data), heard.bands.count == heard.count * Sound.bandCount else { return nil }
        return heard
    }

    /// The oldest make room.
    public func save(as song: String, to folder: URL? = nil) throws {
        let folder = folder ?? Self.folder, files = FileManager.default, encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        try encoder.encode(self).write(to: Self.file(for: song, in: folder), options: .atomic)
        let age = { (file: URL) in (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast }
        let all = try files.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])
        guard all.count > Self.most else { return }
        for file in all.sorted(by: { age($0) < age($1) }).prefix(all.count - Self.most) { try files.removeItem(at: file) }
    }

    public static func forget(_ song: String, in folder: URL? = nil) { try? FileManager.default.removeItem(at: file(for: song, in: folder ?? Self.folder)) }

    public static func forgetAll() { try? FileManager.default.removeItem(at: folder) }
}
