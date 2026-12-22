// solid <in.png> <out.png>   Closes pinholes and hairlines inside a cut-out: a pixel surrounded by the player belongs to it.
import AppKit
let a = CommandLine.arguments, im = CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithURL(URL(filePath: a[1]) as CFURL, nil)!, 0, nil)!, W = im.width, H = im.height, r = 9
let c = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
c.draw(im, in: CGRect(x: 0, y: 0, width: W, height: H))
let p = c.data!.assumingMemoryBound(to: UInt8.self), was = Array(UnsafeBufferPointer(start: p, count: W * H * 4)); var n = 0, low = 255
let around = (0..<16).map { (Int((cos(Double($0) * .pi / 8) * Double(r)).rounded()), Int((sin(Double($0) * .pi / 8) * Double(r)).rounded())) }
for y in r..<H - r { for x in r..<W - r { let i = (y * W + x) * 4
    // A hairline crosses the ring twice, so a few of the sixteen may be faint too.
    if was[i + 1] < 254, around.reduce(0, { $0 + (was[((y + $1.1) * W + x + $1.0) * 4 + 1] >= 250 ? 1 : 0) }) >= 13 { n += 1; low = min(low, Int(was[i + 1])); for k in 0..<3 { p[i + k] = 255 } }
} }
try! NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!.write(to: URL(filePath: a[2])); print("filled \(n), faintest \(low) of 255")
