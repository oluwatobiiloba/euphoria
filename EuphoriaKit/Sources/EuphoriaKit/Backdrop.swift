import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Puts a person's own picture behind a player, in place of the room it was photographed in.
public enum Backdrop {
    /// Keeps a copy of a picture for the wallpaper, which can only read Euphoria's own folder. Returns its name.
    public static func save(_ picture: URL, to folder: URL = SharedState.folder) throws -> String {
        // As large as a 5K screen needs, turned the right way up.
        let options = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 5120] as CFDictionary
        let name = "background-\(UUID().uuidString).heic", new = folder.appending(path: name)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        guard let source = CGImageSourceCreateWithURL(picture as CFURL, nil), let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options),
              let file = CGImageDestinationCreateWithURL(new as CFURL, UTType.heic.identifier as CFString, 1, nil) else { throw CocoaError(.fileReadCorruptFile) }
        CGImageDestinationAddImage(file, image, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        guard CGImageDestinationFinalize(file) else { throw CocoaError(.fileWriteUnknown) }
        return name
    }

    /// Removes saved pictures other than `name`.
    public static func removeAll(except name: String?, in folder: URL = SharedState.folder) {
        let files = FileManager.default
        for old in (try? files.contentsOfDirectory(atPath: folder.path)) ?? [] where old.hasPrefix("background-") && old != name {
            try? files.removeItem(at: folder.appending(path: old))
        }
    }

    /// `photo` with everything but the player replaced, or nil if the picture can't be read.
    static func place(_ photo: CGImage, of look: Look, on name: String, in folder: URL = SharedState.folder) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(folder.appending(path: name) as CFURL, nil), let picture = CGImageSourceCreateImageAtIndex(source, 0, nil),
              let outline = PlayerScene.picture(named: "\(look.player.rawValue)-mask")?.greyscale else { return nil }
        // The player's own photograph sets the size, unless the picture has more detail to show.
        let space = PictureSpace.bounds, width = min(3640, max(photo.width, picture.width)), height = Int((CGFloat(width) * space.height / space.width).rounded())
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: sRGB, bitmapInfo: pixelLayout) else { return nil }
        let k = CGFloat(width) / space.width
        context.concatenate(CGAffineTransform(a: k, b: 0, c: 0, d: -k, tx: -space.minX * k, ty: CGFloat(height) + space.minY * k))
        let pen = Pen(context: context, unit: k)
        pen.image(picture, in: space)
        context.setBlendMode(.multiply)
        if let light = look.light.onBackdrop { pen.fill(space, light) }
        if let shadow = PlayerScene.picture(named: "\(look.player.rawValue)-shadow") { pen.image(shadow, in: space) }
        context.setBlendMode(.normal)
        // Pictures, and masks with them, are drawn with y up.
        context.translateBy(x: 0, y: space.minY + space.maxY)
        context.scaleBy(x: 1, y: -1)
        context.clip(to: space, mask: outline)
        context.interpolationQuality = .high
        context.draw(photo, in: space)
        return context.makeImage()
    }
}

private extension Light {
    /// Brings a daylight picture closer to the light on the player.
    var onBackdrop: CGColor? {
        switch self {
        case .day: nil
        case .dusk: hex(0xf2c6a0)
        case .night: hex(0x8a7466)
        }
    }
}

private extension CGImage {
    var greyscale: CGImage? {
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
        context?.draw(self, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context?.makeImage()
    }
}
