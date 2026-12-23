import Accelerate
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Puts a person's own picture behind a player, in place of the wall or the whole room it was photographed in.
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

    /// The table in a saved picture, or nil if none is found.
    public static func table(in name: String, folder: URL = SharedState.folder) -> PictureTable? {
        guard let source = CGImageSourceCreateWithURL(folder.appending(path: name) as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil).flatMap(PictureTable.find)
    }

    /// The width and height of a saved picture.
    public static func size(of name: String, folder: URL = SharedState.folder) -> CGSize? {
        guard let source = CGImageSourceCreateWithURL(folder.appending(path: name) as CFURL, nil), let facts = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = facts[kCGImagePropertyPixelWidth] as? Int, let height = facts[kCGImagePropertyPixelHeight] as? Int, width > 0, height > 0 else { return nil }
        return CGSize(width: width, height: height)
    }

    /// `photo` with the wall replaced, or everything but the player if it stands on a table in the picture.
    /// Nil if the picture can't be read. `width` is how many pixels across there is a use for.
    static func place(_ photo: CGImage, of look: Look, on name: String, in folder: URL = SharedState.folder, width: Int = 3640) -> CGImage? {
        Parts(photo, of: look, on: name, in: folder, width: width)?.together(look.pictureTable)
    }

    /// What a player and a picture are put together from.
    struct Parts {
        private var picture, photo: CGImage
        /// Where the photograph shows, or nil if that is all there is in `photo`.
        private var mask: CGImage?
        /// The player's shadow on a table in the picture. On its own, its shadow is in the photograph.
        private var shadow: CGImage?
        private let look: Look
        private let width: Int

        init?(_ photo: CGImage, of look: Look, on name: String, in folder: URL, width: Int) {
            guard let source = CGImageSourceCreateWithURL(folder.appending(path: name) as CFURL, nil), let picture = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
            let player = look.player.rawValue, usesPicture = look.pictureTable != nil && look.player.canChangeTables
            guard let outline = (usesPicture ? nil : PlayerScene.picture(named: "\(player)-table")) ?? PlayerScene.picture(named: "\(player)-mask"), let mask = outline.greyscale else { return nil }
            self.picture = picture
            self.photo = photo
            self.mask = mask
            self.look = look
            shadow = usesPicture ? PlayerScene.picture(named: "\(player)-shadow") : nil
            // The player's own photograph sets the size, unless the picture has more detail to show.
            self.width = min(3640, width, max(photo.width, picture.width))
        }

        func together(_ table: PictureTable?) -> CGImage? {
            drawn { context, upright in
                if let table, look.player.canChangeTables {
                    context.draw(picture, in: upright(table.frame(of: CGSize(width: picture.width, height: picture.height), for: look.player)))
                } else if let distant = distant(picture) {
                    context.draw(distant, in: upright(wall))
                }
                context.setBlendMode(.multiply)
                if let light = look.light.onBackdrop {
                    context.setFillColor(light)
                    context.fill([upright(PictureSpace.bounds)])
                }
                if let shadow { context.draw(shadow, in: upright(PictureSpace.bounds)) }
                context.setBlendMode(.normal)
                drawPlayer(context, upright(PictureSpace.bounds))
            }
        }

        /// The same, no larger than needed, so that it can be put together many times a second.
        func reduced() -> Parts {
            var small = self
            if let player = drawn({ drawPlayer($0, $1(PictureSpace.bounds)) }) { (small.photo, small.mask) = (player, nil) }
            if let shadow { small.shadow = drawn { $0.draw(shadow, in: $1(PictureSpace.bounds)) } }
            let k = min(1, CGFloat(width) * 1.5 / CGFloat(picture.width)), size = CGSize(width: (CGFloat(picture.width) * k).rounded(), height: (CGFloat(picture.height) * k).rounded())
            if let context = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0, space: sRGB, bitmapInfo: pixelLayout) {
                context.interpolationQuality = .high
                context.draw(picture, in: CGRect(origin: .zero, size: size))
                small.picture = context.makeImage() ?? picture
            }
            return small
        }

        private func drawPlayer(_ context: CGContext, _ all: CGRect) {
            context.saveGState()
            if let mask { context.clip(to: all, mask: mask) }
            context.draw(photo, in: all)
            context.restoreGState()
        }

        /// Pictures, and masks with them, are drawn with y up, so `draw` is given what turns a place in the scene into one in the bitmap.
        private func drawn(_ draw: (CGContext, (CGRect) -> CGRect) -> Void) -> CGImage? {
            let space = PictureSpace.bounds, k = CGFloat(width) / space.width, height = Int((space.height * k).rounded())
            guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: sRGB, bitmapInfo: pixelLayout) else { return nil }
            context.interpolationQuality = .high
            draw(context) { CGRect(x: ($0.minX - space.minX) * k, y: (space.maxY - $0.maxY) * k, width: $0.width * k, height: $0.height * k) }
            return context.makeImage()
        }
    }

    /// What can be seen behind a player on its own table, and a little more. The tables end 371 down.
    private static let wall = CGRect(x: PictureSpace.bounds.minX, y: PictureSpace.bounds.minY, width: PictureSpace.bounds.width, height: 520)

    /// The part of a picture that goes on the wall, as much out of focus as the players' own walls are. This is done
    /// without Core Image, which would use Metal: see `PlayerScene`.
    private static func distant(_ picture: CGImage) -> CGImage? {
        let width = 1560, height = Int(CGFloat(width) * wall.height / wall.width)
        guard let sharp = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: sRGB, bitmapInfo: pixelLayout),
              let soft = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: sRGB, bitmapInfo: pixelLayout) else { return nil }
        let k = max(CGFloat(width) / CGFloat(picture.width), CGFloat(height) / CGFloat(picture.height)), size = CGSize(width: CGFloat(picture.width) * k, height: CGFloat(picture.height) * k)
        sharp.interpolationQuality = .high
        sharp.draw(picture, in: CGRect(x: (CGFloat(width) - size.width) / 2, y: (CGFloat(height) - size.height) / 2, width: size.width, height: size.height))
        var from = vImage_Buffer(data: sharp.data, height: vImagePixelCount(height), width: vImagePixelCount(width), rowBytes: sharp.bytesPerRow)
        var to = vImage_Buffer(data: soft.data, height: vImagePixelCount(height), width: vImagePixelCount(width), rowBytes: soft.bytesPerRow)
        guard vImageTentConvolve_ARGB8888(&from, &to, nil, 0, 0, 23, 23, nil, vImage_Flags(kvImageEdgeExtend)) == kvImageNoError else { return sharp.makeImage() }
        return soft.makeImage()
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
