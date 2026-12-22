import AVFoundation
import VideoToolbox

/// A short film that repeats without a seam: the fire. The media engine decodes one frame at a time, when a scene
/// asks for it, so a fire nobody can see costs nothing. Like `PlayerScene` it stays clear of Metal.
///
/// Scenes that show the same film share one, and with it each decoded frame. Used from the scenes' queue.
final class Film {
    static let rate = 30.0

    private let samples: [CMSampleBuffer]
    private let format: CMFormatDescription
    private var decoder: VTDecompressionSession?
    private var last: (index: Int, picture: CVPixelBuffer)?

    private struct Weak { weak var film: Film? }
    nonisolated(unsafe) private static var films: [String: Weak] = [:]
    private static let lock = NSLock()

    static func named(_ name: String) -> Film? {
        lock.withLock {
            if let film = films[name]?.film { return film }
            let film = Film(name)
            films[name] = Weak(film: film)
            return film
        }
    }

    private init?(_ name: String) {
        guard let url = Bundle.module.url(forResource: name, withExtension: "mov", subdirectory: "Players") else { return nil }
        let done = DispatchSemaphore(value: 0)
        nonisolated(unsafe) var samples: [CMSampleBuffer] = []
        Task.detached {
            samples = (try? await Self.samples(of: url)) ?? []
            done.signal()
        }
        done.wait()
        guard let format = samples.first?.formatDescription else { return nil }
        self.samples = samples
        self.format = format
    }

    /// The film's frames, still compressed. They are a few megabytes, and the file isn't needed again.
    private static func samples(of url: URL) async throws -> [CMSampleBuffer] {
        let asset = AVURLAsset(url: url), reader = try AVAssetReader(asset: asset)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { return [] }
        let frames = reader.outputProvider(for: AVAssetReaderTrackOutput(track: track, outputSettings: nil))
        try reader.start()
        var samples: [CMSampleBuffer] = []
        while let frame = try await frames.next() {
            frame.withUnsafeSampleBuffer { if CMSampleBufferGetNumSamples($0) == 1 { samples.append($0) } }
        }
        return samples
    }

    deinit { if let decoder { VTDecompressionSessionInvalidate(decoder) } }

    var count: Int { samples.count }

    /// The frame for a moment, or the one before if it can't be decoded.
    func frame(at time: TimeInterval) -> CVPixelBuffer? {
        let index = Int((time * Self.rate).rounded(.down)) % count
        guard index != last?.index else { return last?.picture }
        // Carry on from the last frame, or after a gap from the nearest one that stands on its own.
        let key = (0...index).last { samples[$0].isKey } ?? 0
        let start = last.map { $0.index < index && $0.index >= key ? $0.index + 1 : key } ?? key
        for next in start...index {
            guard let picture = decode(samples[next]) else {
                // The decoder may have been lost while the Mac slept. The next frame starts a new one.
                if let decoder { VTDecompressionSessionInvalidate(decoder) }
                decoder = nil
                last = last.map { (-1, $0.picture) }
                return last?.picture
            }
            last = (next, picture)
        }
        return last?.picture
    }

    private func decode(_ sample: CMSampleBuffer) -> CVPixelBuffer? {
        if decoder == nil {
            let attributes = [kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary] as CFDictionary
            _ = VTDecompressionSessionCreate(allocator: nil, formatDescription: format, decoderSpecification: nil, imageBufferAttributes: attributes, decompressionSessionOut: &decoder)
        }
        guard let decoder else { return nil }
        nonisolated(unsafe) var picture: CVPixelBuffer?
        // Without the asynchronous flag this returns once the handler has run.
        VTDecompressionSessionDecodeFrame(decoder, sampleBuffer: sample, flags: [], infoFlagsOut: nil) { _, _, buffer, _, _ in picture = buffer }
        return picture
    }
}

private extension CMSampleBuffer {
    var isKey: Bool {
        let details = CMSampleBufferGetSampleAttachmentsArray(self, createIfNecessary: false) as? [[CFString: Any]]
        return details?.first?[kCMSampleAttachmentKey_NotSync] as? Bool != true
    }
}
