import CoreGraphics
import Foundation
import ImageIO

public enum Artwork {
    /// The track's own artwork, or a drawn sleeve if it has none.
    public static func image(for playback: PlaybackState, in folder: URL = SharedState.folder) -> CGImage {
        if let name = playback.artwork, let source = CGImageSourceCreateWithURL(folder.appending(path: name) as CFURL, nil) {
            let options = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 800, kCGImageSourceShouldCacheImmediately: true] as CFDictionary
            if let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options) { return image }
        }
        return sleeve(for: playback.title + playback.artist)
    }

    /// One of 16 simple geometric covers. The same track always gets the same one.
    static func sleeve(for name: String) -> CGImage {
        let hash = name.utf16.reduce(0) { ($0 * 31 + Int($1)) % 9973 }
        let palette: [UInt32] = [[0xf25c3b, 0xffd23f, 0x2a1b4a], [0x1f8a8a, 0xffe7b8, 0xe2476b], [0x2f4bc7, 0xff9f6b, 0xf6efe4], [0xe9b12b, 0x22304f, 0xe5482f]][hash % 4]
        let colours = palette.map { hex($0) }, size = 600
        let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: sRGB, bitmapInfo: pixelLayout)!
        context.concatenate(CGAffineTransform(a: 6, b: 0, c: 0, d: -6, tx: 0, ty: 600)) // 100 units across, y down
        let pen = Pen(context: context, unit: 6)
        pen.fill(CGRect(x: 0, y: 0, width: 100, height: 100), colours[0])
        switch hash >> 2 & 3 {
        case 0:
            pen.circle(50, 58, 30, colours[1])
            for y in [66, 74, 82, 90] { pen.fill(CGRect(x: 0, y: y - 2, width: 100, height: 4), colours[0]) }
            pen.shape(colours[2]) { $0.addLines(between: [CGPoint(x: 0, y: 100), CGPoint(x: 30, y: 62), CGPoint(x: 52, y: 100)]) }
        case 1:
            pen.circle(50, 100, 50, colours[1])
            pen.circle(50, 0, 50, colours[2])
            pen.circle(50, 50, 11, hex(0xffffff))
        case 2:
            for ring in 0..<5 { pen.circle(50, 100, 90 - CGFloat(ring) * 17, colours[(ring + 1) % 3]) }
        default:
            pen.fill(CGRect(x: 0, y: 0, width: 50, height: 50), colours[2])
            pen.fill(CGRect(x: 50, y: 50, width: 50, height: 50), colours[2])
            pen.circle(75, 25, 20, colours[1])
            pen.circle(25, 75, 20, colours[1])
        }
        return context.makeImage()!
    }
}
