// mend <in.png> <out.png> <x> <y> <width> <height>   Removes lines a few pixels high from one part of a picture.
import AppKit
let a = CommandLine.arguments, im = CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithURL(URL(filePath: a[1]) as CFURL, nil)!, 0, nil)!, W = im.width, H = im.height, n = a[3...].map { Int($0)! }
let c = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
c.draw(im, in: CGRect(x: 0, y: 0, width: W, height: H))
let p = c.data!.assumingMemoryBound(to: UInt8.self), was = Array(UnsafeBufferPointer(start: p, count: W * H * 4))
for x in n[0]..<min(W, n[0] + n[2]) { for y in n[1]..<n[1] + n[3] {
    let i = (y * W + x) * 4, near = (-7...7).map { (y + $0) * W * 4 + x * 4 }.sorted { was[$0 + 1] < was[$1 + 1] }
    if Int(was[i + 1]) > Int(was[near[7] + 1]) + 14 { for k in 0..<3 { p[i + k] = was[near[8] + k] } }
} }
try! NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!.write(to: URL(filePath: a[2]))
