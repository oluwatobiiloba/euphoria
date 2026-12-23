// shadow <empty.png> <with.png> <out.heic>: how much darker the table gets, smoothed
import AppKit
import CoreImage
let a = CommandLine.arguments
func grey(_ p: String) -> ([Float], Int, Int) {
    let i = CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithURL(URL(filePath: p) as CFURL, nil)!, 0, nil)!, w = i.width, h = i.height
    let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpace(name: CGColorSpace.genericGrayGamma2_2)!, bitmapInfo: 0)!
    c.draw(i, in: CGRect(x: 0, y: 0, width: w, height: h)); let d = c.data!.assumingMemoryBound(to: UInt8.self)
    return ((0..<w * h).map { Float(d[$0]) }, w, h)
}
func blur(_ v: [Float], _ w: Int, _ h: Int, _ r: Int) -> [Float] { // twice in each direction
    var v = v
    for _ in 0..<2 { for (dx, dy) in [(1, 0), (0, 1)] { var o = v
        for y in 0..<h { for x in 0..<w { var s: Float = 0; for k in -r...r { s += v[min(h - 1, max(0, y + dy * k)) * w + min(w - 1, max(0, x + dx * k))] }; o[y * w + x] = s / Float(2 * r + 1) } }; v = o } }
    return v
}
let (e, w, h) = grey(a[1]), (p, _, _) = grey(a[2]), be = blur(e, w, h, 5), bp = blur(p, w, h, 2)
// Only on the table: a picture's wall may be miles away. The table starts at y = 371 in picture units.
var out = (0..<w * h).map { i -> UInt8 in
    let y = Float(i / w) / Float(h) * 660 - 60, t = min(1, max(0, (y - 385) / 65)), onTable = t * t * (3 - 2 * t)
    let light = min(1, bp[i] / max(1, be[i]) * 1.03)
    // Nothing is left of it at the sides and the bottom, or it would end in a visible line on a table in a picture.
    let x = Float(i % w) / Float(w) * 1040, side = min(1, min(x, 1040 - x) / 130), low = min(1, max(0, (600 - y) / 45)), fade = side * side * (3 - 2 * side) * low * low * (3 - 2 * low)
    return UInt8(255 * (1 - onTable * fade * (1 - pow(light, 2.4))))
}
let c = CGContext(data: &out, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpace(name: CGColorSpace.genericGrayGamma2_2)!, bitmapInfo: 0)!
let rgb = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
rgb.draw(c.makeImage()!, in: CGRect(x: 0, y: 0, width: w, height: h))
let d = CGImageDestinationCreateWithURL(URL(filePath: a[3]) as CFURL, "public.heic" as CFString, 1, nil)!
CGImageDestinationAddImage(d, rgb.makeImage()!, [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary); print(a[3].split(separator: "/").last!, CGImageDestinationFinalize(d))
