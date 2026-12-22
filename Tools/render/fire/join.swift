// join <whole.png> <piece.png> <x> <y> <out.png>   Lays a piece onto a picture at x, y (in its pixels), with soft edges, except where it reaches the picture's own edge.
import AppKit
let a = CommandLine.arguments, sp = CGColorSpace(name: CGColorSpace.sRGB)!
func read(_ p: String) -> (b: [UInt8], w: Int, h: Int) { let im = CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithURL(URL(filePath: p) as CFURL, nil)!, 0, nil)!; var b = [UInt8](repeating: 0, count: im.width * im.height * 4); CGContext(data: &b, width: im.width, height: im.height, bitsPerComponent: 8, bytesPerRow: im.width * 4, space: sp, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!.draw(im, in: CGRect(x: 0, y: 0, width: im.width, height: im.height)); return (b, im.width, im.height) }
var w = read(a[1]); let p = read(a[2]), X = Int(a[3])!, Y = Int(a[4])!; var edge = 0.0, n = 0.0
let far = 1000, left = X <= 0, right = X + p.w >= w.w, top = Y <= 0, bottom = Y + p.h >= w.h
for y in 0..<p.h where y + Y < w.h { for x in 0..<p.w where x + X < w.w { let d = Double(min(left ? far : x, right ? far : p.w - 1 - x, top ? far : y, bottom ? far : p.h - 1 - y)) / 56, k = d >= 1 ? 1 : d * d * (3 - 2 * d), i = (y * p.w + x) * 4, j = ((y + Y) * w.w + x + X) * 4
  for c in 0..<3 { if d < 1 { edge += abs(Double(w.b[j + c]) - Double(p.b[i + c])); n += 1 }; w.b[j + c] = UInt8(Double(w.b[j + c]) * (1 - k) + Double(p.b[i + c]) * k + 0.5) } } }
let im = CGContext(data: &w.b, width: w.w, height: w.h, bitsPerComponent: 8, bytesPerRow: w.w * 4, space: sp, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!.makeImage()!
try! NSBitmapImageRep(cgImage: im).representation(using: .png, properties: [:])!.write(to: URL(filePath: a[5])); print(String(format: "where they meet they differ by %.2f of 255", edge / n))
