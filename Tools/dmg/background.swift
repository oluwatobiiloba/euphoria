// background <folder>   Draws the picture behind the icons in the disk image's window, at normal and Retina size.
// Its colour is a middle tone, because Finder writes the icons' names in black or white depending on the Mac's appearance.
import AppKit
let size = CGSize(width: 640, height: 400)
for scale in [1, 2] {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width) * scale, pixelsHigh: Int(size.height) * scale, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = size
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSGradient(starting: NSColor(srgbRed: 0.80, green: 0.55, blue: 0.40, alpha: 1), ending: NSColor(srgbRed: 0.66, green: 0.40, blue: 0.28, alpha: 1))!.draw(in: CGRect(origin: .zero, size: size), angle: -90)
    let cream = NSColor(srgbRed: 1, green: 0.96, blue: 0.88, alpha: 1), middle = NSMutableParagraphStyle()
    middle.alignment = .center
    func write(_ text: String, _ y: CGFloat, _ font: NSFont) { text.draw(in: CGRect(x: 20, y: y, width: size.width - 40, height: 40), withAttributes: [.font: font, .foregroundColor: cream, .paragraphStyle: middle]) }
    write("Drag Euphoria into Applications", 324, .systemFont(ofSize: 24, weight: .bold))
    write("Then open it from there.", 34, .systemFont(ofSize: 15, weight: .medium))
    let arrow = NSBezierPath()
    arrow.move(to: CGPoint(x: 276, y: 205)); arrow.line(to: CGPoint(x: 362, y: 205))
    arrow.move(to: CGPoint(x: 340, y: 227)); arrow.line(to: CGPoint(x: 363, y: 205)); arrow.line(to: CGPoint(x: 340, y: 183))
    arrow.lineWidth = 9; arrow.lineCapStyle = .round; arrow.lineJoinStyle = .round
    cream.setStroke(); arrow.stroke()
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(filePath: CommandLine.arguments[1]).appending(path: scale == 1 ? "background.png" : "background@2x.png"))
}
