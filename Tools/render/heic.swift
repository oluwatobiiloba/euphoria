// heic <in.png> <out.heic> [quality]: saves a render as HEIC. Lone bright specks, which path tracing leaves on
// shiny edges, are brought down to the brightest of the pixels around them first.
import Foundation
import ImageIO
let a = CommandLine.arguments, i = CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithURL(URL(filePath: a[1]) as CFURL, nil)!, 0, nil)!
let w = i.width, h = i.height
let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
c.draw(i, in: CGRect(x: 0, y: 0, width: w, height: h))
let to = c.data!.assumingMemoryBound(to: UInt8.self), from = UnsafeMutablePointer<UInt8>.allocate(capacity: w * h * 4)
from.update(from: to, count: w * h * 4)
func light(_ p: Int) -> Int { Int(from[p]) * 3 + Int(from[p + 1]) * 6 + Int(from[p + 2]) }
for y in 1..<h - 1 { for x in 1..<w - 1 {
    let p = (y * w + x) * 4, here = light(p)
    var near = [(light: Int, at: Int)]()
    for dy in -1...1 { for dx in -1...1 where dx != 0 || dy != 0 { let q = p + (dy * w + dx) * 4; near.append((light(q), q)) } }
    near.sort { $0.light < $1.light }
    // Compared with the third brightest, so a speck two pixels wide goes too but lines and lettering stay.
    if here > near[5].light + 120 { for k in 0..<3 { to[p + k] = from[near[5].at + k] } }
} }
let d = CGImageDestinationCreateWithURL(URL(filePath: a[2]) as CFURL, "public.heic" as CFString, 1, nil)!
CGImageDestinationAddImage(d, c.makeImage()!, [kCGImageDestinationLossyCompressionQuality: a.count > 3 ? Double(a[3])! : 0.6] as CFDictionary)
exit(CGImageDestinationFinalize(d) ? 0 : 1)
