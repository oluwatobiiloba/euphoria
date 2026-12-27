// piece <render.png> <outline.png> <out.heic> <x> <y> <width> <height>
// Cuts a part that was rendered by itself out of its dark background, for a scene that moves it, and puts a soft shadow
// under it. The place is in picture units, as the photograph shows it: from x -120 to 920 and y -60 to 600.
import CoreImage
import Foundation
import ImageIO
let a = CommandLine.arguments, n = a[4...7].map { Double($0)! }, space = CGColorSpace(name: CGColorSpace.sRGB)!
func pixels(_ path: String) -> (CGContext, Int, Int) {
    let whole = CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithURL(URL(filePath: path) as CFURL, nil)!, 0, nil)!, k = Double(whole.width) / 1040
    let i = whole.cropping(to: CGRect(x: (n[0] + 120) * k, y: (n[1] + 60) * k, width: n[2] * k, height: n[3] * k).integral)!
    let c = CGContext(data: nil, width: i.width, height: i.height, bitsPerComponent: 8, bytesPerRow: i.width * 4, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.draw(i, in: CGRect(x: 0, y: 0, width: i.width, height: i.height))
    return (c, i.width, i.height)
}
let (colour, w, h) = pixels(a[1]), (outline, _, _) = pixels(a[2])
let p = colour.data!.assumingMemoryBound(to: UInt8.self), q = outline.data!.assumingMemoryBound(to: UInt8.self)
let back = (0..<3).map { Double(p[$0]) } // the corner is background
for i in 0..<w * h {
    let cover = Double(q[i * 4 + 1]) / 255
    // What the background added at the edges is taken off again. The colours are kept multiplied by the cover.
    for k in 0..<3 { p[i * 4 + k] = UInt8(min(cover * 255, max(0, Double(p[i * 4 + k]) - back[k] * (1 - cover)))) }
    p[i * 4 + 3] = q[i * 4 + 1]
}
let part = CIImage(cgImage: colour.makeImage()!), unit = Double(w) / n[2], area = part.extent
let shadow = part.applyingFilter("CIColorMatrix", parameters: ["inputRVector": CIVector(x: 0, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 0, y: 0, z: 0, w: 0), "inputBVector": CIVector(x: 0, y: 0, z: 0, w: 0), "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 0.42)])
    .transformed(by: CGAffineTransform(translationX: 8 * unit, y: -9 * unit)).applyingGaussianBlur(sigma: 2.6 * unit)
let done = CIContext().createCGImage(part.composited(over: shadow).cropped(to: area), from: area, format: .RGBA8, colorSpace: space)!
let d = CGImageDestinationCreateWithURL(URL(filePath: a[3]) as CFURL, "public.heic" as CFString, 1, nil)!
CGImageDestinationAddImage(d, done, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
exit(CGImageDestinationFinalize(d) ? 0 : 1)
