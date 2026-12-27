// glow <out.heic>   The light of the Jukebox's tube, in white on black, for its scene to colour: 480 by 600 units from (160, 0).
import CoreImage
import Foundation
import ImageIO
let k = 2.0, w = Int(480 * k), h = Int(600 * k), space = CGColorSpace(name: CGColorSpace.sRGB)!
func tube(_ width: Double, _ light: Double, _ blur: Double) -> CIImage {
    let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.scaleBy(x: k, y: k)
    c.setStrokeColor(CGColor(colorSpace: space, components: [light, light, light, 1])!)
    c.setLineWidth(width)
    // The middle of the tube, as scene.js has it. Here y points up.
    c.move(to: CGPoint(x: 240 - 195.5, y: -60)); c.addLine(to: CGPoint(x: 240 - 195.5, y: 600 - 262))
    c.addArc(center: CGPoint(x: 240, y: 600 - 262), radius: 195.5, startAngle: .pi, endAngle: 0, clockwise: true)
    c.addLine(to: CGPoint(x: 240 + 195.5, y: -60)); c.strokePath()
    return CIImage(cgImage: c.makeImage()!).clampedToExtent().applyingGaussianBlur(sigma: blur * k)
}
let area = CGRect(x: 0, y: 0, width: w, height: h)
let sum = [tube(26, 0.42, 12), tube(24, 0.3, 3), tube(9, 0.45, 3)].reduce(CIImage(color: .black).cropped(to: area)) { $1.applyingFilter("CIAdditionCompositing", parameters: [kCIInputBackgroundImageKey: $0]) }
let d = CGImageDestinationCreateWithURL(URL(filePath: CommandLine.arguments[1]) as CFURL, "public.heic" as CFString, 1, nil)!
CGImageDestinationAddImage(d, CIContext().createCGImage(sum.cropped(to: area), from: area, format: .RGBA8, colorSpace: space)!, [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary)
exit(CGImageDestinationFinalize(d) ? 0 : 1)
