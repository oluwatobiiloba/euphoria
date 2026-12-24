import CoreGraphics

/// Shelflife's coordinates. Every scene is a photograph covering `bounds`, with y pointing down.
/// The app and the wallpaper both place things through here, so a button's click area always
/// lands on the button in the picture.
public enum PictureSpace {
    public static let bounds = CGRect(x: -120, y: -60, width: 1040, height: 660)
    /// The part that holds everything on a player that moves.
    public static let player = CGRect(x: 0, y: 0, width: 800, height: 600)

    /// Parts that sit in front of or behind the player's face scale about this point,
    /// because the photographs were rendered with a shifted lens.
    private static let vanishing = CGPoint(x: 520, y: -150)
    private static let eyeDistance: CGFloat = 14

    public static func transform(atDepth depth: CGFloat) -> CGAffineTransform {
        let k = eyeDistance / (eyeDistance + depth)
        return CGAffineTransform(a: k, b: 0, c: 0, d: k, tx: vanishing.x * (1 - k), ty: vanishing.y * (1 - k))
    }

    /// The part of the photograph that fills a screen of this size.
    public static func visibleRect(filling screen: CGSize) -> CGRect {
        guard screen.width > 0, screen.height > 0 else { return bounds }
        let aspect = screen.width / screen.height
        let width = min(bounds.width, bounds.height * aspect), height = width / aspect
        // Keep a little more of the table than of the wall when the screen is wide.
        return CGRect(x: bounds.midX - width / 2, y: bounds.minY + (bounds.height - height) * 0.6, width: width, height: height)
    }

    /// Where a rectangle in the picture lands on a screen of this size, measured from its top left.
    public static func onScreen(_ rect: CGRect, screen: CGSize) -> CGRect {
        let visible = visibleRect(filling: screen), k = screen.width / visible.width
        return CGRect(x: (rect.minX - visible.minX) * k, y: (rect.minY - visible.minY) * k, width: rect.width * k, height: rect.height * k)
    }
}
