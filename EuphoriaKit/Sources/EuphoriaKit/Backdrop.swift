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

    /// Keeps the outline of furniture in a picture, for the shadows on it. Returns its name.
    public static func save(_ outline: Outline, to folder: URL = SharedState.folder) throws -> String {
        let name = "background-\(UUID().uuidString)-furniture.png"
        guard let picture = outline.picture, let file = CGImageDestinationCreateWithURL(folder.appending(path: name) as CFURL, UTType.png.identifier as CFString, 1, nil) else { throw CocoaError(.fileWriteUnknown) }
        CGImageDestinationAddImage(file, picture, nil)
        guard CGImageDestinationFinalize(file) else { throw CocoaError(.fileWriteUnknown) }
        return name
    }

    /// Removes saved pictures and outlines other than `names`.
    public static func removeAll(except names: Set<String>, in folder: URL = SharedState.folder) {
        let files = FileManager.default
        for old in (try? files.contentsOfDirectory(atPath: folder.path)) ?? [] where old.hasPrefix("background-") && !names.contains(old) {
            try? files.removeItem(at: folder.appending(path: old))
        }
    }

    /// A saved picture.
    public static func picture(named name: String, in folder: URL = SharedState.folder) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(folder.appending(path: name) as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    /// `photo` with the wall replaced, or everything but the player if it stands on something in the picture.
    /// Nil if the picture can't be read. `width` is how many pixels across there is a use for.
    static func place(_ photo: CGImage, of look: Look, on name: String, in folder: URL = SharedState.folder, width: Int = 3640) -> CGImage? {
        Parts(photo, of: look, on: name, in: folder, width: width)?.together(look.spot)
    }

    /// What a player and a picture are put together from.
    struct Parts {
        private var picture, photo: CGImage
        /// Where the photograph shows, or nil if that is all there is in `photo`.
        private var mask: CGImage?
        /// The player's shadow on something in the picture. On its own table, its shadow is in the photograph.
        private var shadow: CGImage?
        /// The furniture in the picture that the shadow falls on.
        private let furniture: CGImage?
        private let look: Look
        private let width: Int

        init?(_ photo: CGImage, of look: Look, on name: String, in folder: URL, width: Int) {
            guard let picture = Backdrop.picture(named: name, in: folder) else { return nil }
            let player = look.player, spot = look.spot
            guard let outline = (spot == nil ? PlayerScene.picture(named: "\(player.rawValue)-table") : nil) ?? PlayerScene.picture(named: player.outline(isAlone: spot?.isAlone == true)), let mask = outline.greyscale else { return nil }
            self.picture = picture
            self.photo = photo
            self.mask = mask
            self.look = look
            shadow = spot.flatMap { PlayerScene.picture(named: player.shadow(isAlone: $0.isAlone)) }
            furniture = spot == nil ? nil : look.stand?.outline.flatMap { Backdrop.picture(named: $0, in: folder)?.greyscale }
            // The player's own photograph sets the size, unless the picture has more detail to show.
            self.width = min(3640, width, max(photo.width, picture.width))
        }

        func together(_ spot: Spot?) -> CGImage? {
            drawn { context, upright in
                let all = upright(PictureSpace.bounds.applying(spot?.placement ?? .identity))
                if let spot {
                    context.draw(picture, in: upright(spot.picture))
                } else if let distant = distant(picture, filling: look.player.backdrop) {
                    context.draw(distant, in: upright(look.player.backdrop))
                }
                context.setBlendMode(.multiply)
                if let light = look.light.onBackdrop {
                    context.setFillColor(light)
                    context.fill([upright(PictureSpace.bounds)])
                }
                if let shadow, let spot {
                    context.saveGState()
                    // It falls on the furniture and not on the wall behind, unless someone put the player elsewhere.
                    if let furniture, furniture.isWhite(at: spot.feet(of: look.player)) { context.clip(to: upright(spot.picture), mask: furniture) }
                    context.draw(shadow, in: all)
                    context.restoreGState()
                }
                context.setBlendMode(.normal)
                drawPlayer(context, all)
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

    /// The part of a picture that goes on the wall, as much out of focus as the players' own walls are. This is done
    /// without Core Image, which would use Metal: see `PlayerScene`.
    private static func distant(_ picture: CGImage, filling wall: CGRect) -> CGImage? {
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

private extension Player {
    /// What can be seen behind it on its own table, and a little more. The tables end 371 down. The mainframe has no
    /// table: it stands on the floor, and the picture shows on both sides of it all the way down.
    var backdrop: CGRect {
        let all = PictureSpace.bounds
        return self == .reel ? all : CGRect(x: all.minX, y: all.minY, width: all.width, height: 520)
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
    /// Whether a mask shows what is at this point, or just above it, from 0 to 1 across and down.
    func isWhite(at point: CGPoint) -> Bool {
        let area = CGRect(x: point.x * CGFloat(width) - 2, y: (point.y - 0.015) * CGFloat(height), width: 4, height: max(1, 0.015 * CGFloat(height))).integral.intersection(CGRect(x: 0, y: 0, width: width, height: height))
        guard !area.isEmpty, let piece = cropping(to: area), let pixel = EuphoriaKit.greyscale(piece, width: 1, height: 1)?.first else { return false }
        return pixel > 100
    }

    var greyscale: CGImage? {
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
        context?.draw(self, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context?.makeImage()
    }
}
