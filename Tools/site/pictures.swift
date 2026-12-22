// pictures <Resources/Players> <site/pictures>   Makes the website's pictures from the kit's: every scene as AVIF in
// two widths, and each player cut out of its room for the row of players. The website needs nothing else from here.
import Foundation
import ImageIO

let from = URL(filePath: CommandLine.arguments[1]), to = URL(filePath: CommandLine.arguments[2])
let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!
try! FileManager.default.createDirectory(at: to, withIntermediateDirectories: true)

func read(_ name: String) -> CGImage {
    CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithURL(from.appending(path: name + ".heic") as CFURL, nil)!, 0, nil)!
}

func write(_ image: CGImage, _ name: String, quality: Double) {
    let file = CGImageDestinationCreateWithURL(to.appending(path: name) as CFURL, "public.avif" as CFString, 1, nil)!
    CGImageDestinationAddImage(file, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
    guard CGImageDestinationFinalize(file) else { fatalError("couldn't write \(name)") }
}

func canvas(_ width: Int, _ height: Int, clear: Bool = false) -> CGContext {
    let layout: CGImageAlphaInfo = clear ? .premultipliedLast : .noneSkipLast
    let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: sRGB, bitmapInfo: layout.rawValue)!
    context.interpolationQuality = .high
    return context
}

func grey(_ image: CGImage) -> CGContext {
    let context = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
    context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    return context
}

let names = try! FileManager.default.contentsOfDirectory(atPath: from.path).filter { $0.hasSuffix(".heic") }.map { String($0.dropLast(5)) }.sorted()
let scenes = names.filter { !$0.hasSuffix("-mask") && !$0.hasSuffix("-shadow") }
DispatchQueue.concurrentPerform(iterations: scenes.count) { index in
    autoreleasepool {
        let name = scenes[index], picture = read(name)
        // Sides must be even: Chrome loads an AVIF with an odd one, but then draws nothing of it on a canvas.
        for (width, quality) in [(2600, 0.6), (1248, 0.6)] {
            let height = Int((Double(width) * 660 / 1040).rounded()), context = canvas(width, height)
            context.draw(picture, in: CGRect(x: 0, y: 0, width: width, height: height))
            write(context.makeImage()!, "\(name)-\(width).avif", quality: quality)
        }
    }
}

// The cut-outs. Their sizes are printed, for the page to lay them out before they load.
let players = names.filter { $0.hasSuffix("-mask") }.map { String($0.dropLast(5)) }
let lock = NSLock()
DispatchQueue.concurrentPerform(iterations: players.count) { index in
    autoreleasepool {
        let player = players[index], finish = player == "boom" ? 1 : 0
        let photo = read("\(player)-\(finish)-day"), outline = grey(read("\(player)-mask"))
        let W = outline.width, H = outline.height, pixels = outline.data!.assumingMemoryBound(to: UInt8.self)
        var left = W, right = 0, top = H, bottom = 0
        for y in 0..<H { for x in 0..<W where pixels[y * W + x] > 40 { left = min(left, x); right = max(right, x); top = min(top, y); bottom = max(bottom, y) } }
        let box = CGRect(x: left, y: top, width: right - left + 1, height: bottom - top + 1)
        let height = 300, width = Int((box.width / box.height * Double(height) / 2).rounded()) * 2
        let whole = CGRect(x: 0, y: 0, width: W, height: H), context = canvas(W, H, clear: true)
        context.clip(to: whole, mask: outline.makeImage()!)
        context.draw(photo, in: whole)
        let small = canvas(width, height, clear: true)
        small.draw(context.makeImage()!.cropping(to: box)!, in: CGRect(x: 0, y: 0, width: width, height: height))
        write(small.makeImage()!, "\(player)-cutout.avif", quality: 0.7)
        lock.withLock { print("\(player): \(width) x \(height)") }
    }
}
