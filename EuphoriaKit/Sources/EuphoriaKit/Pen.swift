import CoreGraphics
import CoreText
import Foundation

let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!
let pixelLayout = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue

func hex(_ value: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat(value >> 16 & 255) / 255, green: CGFloat(value >> 8 & 255) / 255, blue: CGFloat(value & 255) / 255, alpha: alpha)
}

/// The fonts on the players' displays and labels.
enum Typeface: Sendable {
    case display, handwriting, print, printBold

    /// Descriptors never change, so any thread may read them.
    nonisolated(unsafe) private static let files = Dictionary(uniqueKeysWithValues: ["VT323", "Caveat", "FamiljenGrotesk"].compactMap { name -> (String, CTFontDescriptor)? in
        guard let url = Bundle.module.url(forResource: name, withExtension: "ttf", subdirectory: "Fonts"),
              let font = (CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor])?.first else { return nil }
        return (name, font)
    })

    /// Making a font with a chosen weight is slow, and scrolling titles need one several times a second.
    nonisolated(unsafe) private static let made = NSCache<NSString, CTFont>() // safe to use from any thread

    func font(size: CGFloat) -> CTFont {
        let key = "\(self) \(size)" as NSString
        if let font = Self.made.object(forKey: key) { return font }
        let (file, weight): (String, Int?) = switch self {
        case .display: ("VT323", nil)
        case .handwriting: ("Caveat", 600)
        case .print: ("FamiljenGrotesk", 400)
        case .printBold: ("FamiljenGrotesk", 700)
        }
        guard var descriptor = Self.files[file] else { return CTFontCreateUIFontForLanguage(.system, size, nil)! }
        if let weight {
            let axis = 0x7767_6874 // 'wght'
            descriptor = CTFontDescriptorCreateCopyWithVariation(descriptor, axis as CFNumber, CGFloat(weight))
        }
        let font = CTFontCreateWithFontDescriptor(descriptor, size, nil)
        Self.made.setObject(font, forKey: key)
        return font
    }
}

/// Draws in picture coordinates, with y pointing down.
struct Pen {
    enum Alignment: CGFloat { case left = 0, centre = 0.5, right = 1 }

    let context: CGContext
    /// Pixels in one picture unit.
    let unit: CGFloat

    func fill(_ rect: CGRect, radius: CGFloat = 0, _ colour: CGColor) {
        shape(colour) { $0.addPath(Self.rounded(rect, radius)) }
    }

    func circle(_ x: CGFloat, _ y: CGFloat, _ radius: CGFloat, _ colour: CGColor) {
        shape(colour) { $0.addEllipse(in: Self.box(x, y, radius)) }
    }

    func shape(_ colour: CGColor, _ path: (CGContext) -> Void) {
        context.setFillColor(colour)
        context.beginPath()
        path(context)
        context.fillPath()
    }

    func clipped(to rect: CGRect, radius: CGFloat = 0, _ draw: () -> Void) {
        context.saveGState()
        context.addPath(Self.rounded(rect, radius))
        context.clip()
        draw()
        context.restoreGState()
    }

    func gradient(down rect: CGRect, radius: CGFloat = 0, _ stops: [(CGFloat, CGColor)]) {
        clipped(to: rect, radius: radius) {
            context.drawLinearGradient(Self.gradient(stops), start: rect.origin, end: CGPoint(x: rect.minX, y: rect.maxY), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }
    }

    /// A gradient from the middle of `rect` to its edges.
    func glow(in rect: CGRect, radius: CGFloat = 0, centre: CGFloat = 0.5, _ stops: [(CGFloat, CGColor)]) {
        clipped(to: rect, radius: radius) {
            context.translateBy(x: rect.minX, y: rect.minY)
            context.scaleBy(x: rect.width, y: rect.height)
            let middle = CGPoint(x: 0.5, y: centre)
            context.drawRadialGradient(Self.gradient(stops), startCenter: middle, startRadius: 0, endCenter: middle, endRadius: 0.5, options: .drawsAfterEndLocation)
        }
    }

    /// Fills `rect` with the middle of the picture.
    func image(_ image: CGImage, in rect: CGRect, radius: CGFloat = 0) {
        let k = max(rect.width / CGFloat(image.width), rect.height / CGFloat(image.height))
        let size = CGSize(width: CGFloat(image.width) * k, height: CGFloat(image.height) * k)
        clipped(to: rect, radius: radius) {
            context.interpolationQuality = .high
            context.translateBy(x: rect.midX, y: rect.midY)
            context.scaleBy(x: 1, y: -1) // Core Graphics draws pictures with y up
            context.draw(image, in: CGRect(x: -size.width / 2, y: -size.height / 2, width: size.width, height: size.height))
        }
    }

    /// `y` is the line the letters stand on.
    func text(_ text: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat, _ typeface: Typeface, _ colour: CGColor, _ alignment: Alignment = .left, glowing: Bool = false) {
        let attributes = [kCTFontAttributeName: typeface.font(size: size), kCTForegroundColorAttributeName: colour] as CFDictionary
        let line = CTLineCreateWithAttributedString(CFAttributedStringCreate(nil, text as CFString, attributes)!)
        context.saveGState()
        if glowing { context.setShadow(offset: .zero, blur: 6 * unit, color: colour.copy(alpha: 0.7)) }
        context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        context.textPosition = CGPoint(x: x - CTLineGetTypographicBounds(line, nil, nil, nil) * alignment.rawValue, y: y)
        CTLineDraw(line, context)
        context.restoreGState()
    }

    static func box(_ x: CGFloat, _ y: CGFloat, _ radius: CGFloat) -> CGRect {
        CGRect(x: x - radius, y: y - radius, width: 2 * radius, height: 2 * radius)
    }

    private static func rounded(_ rect: CGRect, _ radius: CGFloat) -> CGPath {
        let limit = min(radius, rect.width / 2, rect.height / 2)
        return limit > 0 ? CGPath(roundedRect: rect, cornerWidth: limit, cornerHeight: limit, transform: nil) : CGPath(rect: rect, transform: nil)
    }

    private static func gradient(_ stops: [(CGFloat, CGColor)]) -> CGGradient {
        CGGradient(colorsSpace: sRGB, colors: stops.map(\.1) as CFArray, locations: stops.map(\.0))!
    }
}
