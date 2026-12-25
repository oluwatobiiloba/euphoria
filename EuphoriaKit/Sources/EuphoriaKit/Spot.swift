import CoreGraphics
import Synchronization

/// Where one player stands in a person's own picture, and how the picture lies on the screen for that.
public struct Spot: Codable, Equatable, Sendable {
    /// Where the picture is drawn, in picture units. It covers all of `PictureSpace.bounds`.
    public private(set) var picture: CGRect
    /// How large the player is, 1 being as large as on its own table, and how far it is moved after that.
    public private(set) var size, x, y: Double
    /// Whether earphones, headphones or batteries that lie next to the player are left out, for want of room.
    public private(set) var isAlone: Bool

    public static let sizes = 0.2...1.0
    /// A smaller player is brought closer, up to a point: the picture only has so much detail.
    private static let comfortable = 0.6, closest = 1.9

    /// From places in the player's own scene to where they are now.
    public var placement: CGAffineTransform { CGAffineTransform(a: size, b: 0, c: 0, d: size, tx: x, ty: y) }

    /// `feet` is the point under the middle of the player, from 0 to 1 across and down the picture, and `unit` how much
    /// of the picture's width one unit of the player takes up.
    init(_ player: Player, isAlone: Bool, feet: CGPoint, unit: Double, in size: CGSize) {
        let space = PictureSpace.bounds, body = Body.of(player, isAlone: isAlone).frame, shape = size.height / size.width
        let covering = max(space.width, space.height / shape), least = unit * covering
        let zoom = min(max(1, Self.comfortable / least), Self.closest), width = covering * zoom, height = width * shape
        self.size = min(max(least * zoom, Self.sizes.lowerBound), Self.sizes.upperBound)
        // The player in the middle, as far as the picture reaches.
        let left = min(space.minX, max(space.maxX - width, space.midX - feet.x * width))
        let top = min(space.minY, max(space.maxY - height, space.minY + space.height * 0.52 + body.height * self.size / 2 - feet.y * height))
        picture = CGRect(x: left, y: top, width: width, height: height)
        x = left + feet.x * width - body.midX * self.size
        y = top + feet.y * height - body.maxY * self.size
        self.isAlone = isAlone
    }

    /// The largest size at which a whole unit of the player is no larger than on its own table.
    static func largestUnit(in size: CGSize) -> Double { 1 / max(PictureSpace.bounds.width, PictureSpace.bounds.height * size.width / size.height) }

    /// The spot once the player has been dragged, on a screen of this size.
    public func moved(by drag: CGSize, on screen: CGSize, player: Player) -> Spot {
        let k = PictureSpace.visibleRect(filling: screen).width / screen.width
        var new = self
        new.x += drag.width * k
        new.y += drag.height * k
        return new.onScreen(player)
    }

    /// The player larger or smaller, with its feet where they are.
    public func resized(to size: Double, player: Player) -> Spot {
        let body = Body.of(player, isAlone: isAlone).frame, change = self.size - min(max(size, Self.sizes.lowerBound), Self.sizes.upperBound)
        var new = self
        new.size -= change
        new.x += body.midX * change
        new.y += body.maxY * change
        return new.onScreen(player)
    }

    /// Where the feet are, from 0 to 1 across and down the picture.
    func feet(of player: Player) -> CGPoint {
        let body = Body.of(player, isAlone: isAlone).frame, foot = CGPoint(x: body.midX, y: body.maxY).applying(placement)
        return CGPoint(x: (foot.x - picture.minX) / picture.width, y: (foot.y - picture.minY) / picture.height)
    }

    private func onScreen(_ player: Player) -> Spot {
        let space = PictureSpace.bounds, body = Body.of(player, isAlone: isAlone).frame.applying(placement)
        var new = self
        if body.maxX > space.maxX { new.x = x + space.maxX - body.maxX }
        if body.minX < space.minX { new.x = x + space.minX - body.minX }
        if body.maxY > space.maxY { new.y = y + space.maxY - body.maxY }
        if body.minY < space.minY { new.y = y + space.minY - body.minY }
        return new
    }
}

/// Where the players stand in a person's own picture. One without a spot stands on its own table in front of it.
public struct Stand: Codable, Equatable, Sendable {
    private var spots: [String: Spot] = [:]
    /// The name of a picture of the furniture's outline in Euphoria's folder, which players' shadows fall on.
    public var outline: String?

    public init(_ spots: [Player: Spot] = [:], outline: String? = nil) {
        self.outline = outline
        for (player, spot) in spots { self[player] = spot }
    }

    public subscript(player: Player) -> Spot? {
        get { spots[player.rawValue] }
        set { spots[player.rawValue] = newValue }
    }

    public var isEmpty: Bool { spots.isEmpty }
}

/// The shape of a player without its table, one cell to a picture unit.
struct Body: Sendable {
    static let width = Int(PictureSpace.bounds.width), height = Int(PictureSpace.bounds.height)

    let cells: [Bool]
    /// In picture units.
    let frame: CGRect

    /// Whether this place, in picture units, is part of the player.
    func contains(_ x: Double, _ y: Double) -> Bool {
        let x = Int((x - PictureSpace.bounds.minX).rounded(.down)), y = Int((y - PictureSpace.bounds.minY).rounded(.down))
        return x >= 0 && x < Self.width && y >= 0 && y < Self.height && cells[y * Self.width + x]
    }

    private static let known = Mutex<[String: Body]>([:])

    static func of(_ player: Player, isAlone: Bool) -> Body {
        let source = player.source, name = player.outline(isAlone: isAlone), key = "\(source.stamp) \(name)"
        if let body = known.withLock({ $0[key] }) { return body }
        let body = Body(source.picture(name))
        known.withLock { $0[key] = body }
        return body
    }

    private init(_ outline: CGImage?) {
        let pixels = outline.flatMap { greyscale($0, width: Self.width, height: Self.height) } ?? []
        cells = pixels.map { $0 > 127 }
        var left = Self.width, right = 0, top = Self.height, bottom = 0
        for y in 0..<Self.height { for x in 0..<Self.width where !cells.isEmpty && cells[y * Self.width + x] { (left, right, top, bottom) = (min(left, x), max(right, x + 1), min(top, y), max(bottom, y + 1)) } }
        frame = left < right ? CGRect(x: left, y: top, width: right - left, height: bottom - top).offsetBy(dx: PictureSpace.bounds.minX, dy: PictureSpace.bounds.minY) : PictureSpace.bounds
    }
}

/// The brightness of a picture at this size, from the top left.
func greyscale(_ picture: CGImage, width: Int, height: Int) -> [UInt8]? {
    guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
    context.interpolationQuality = .high
    context.draw(picture, in: CGRect(x: 0, y: 0, width: width, height: height))
    return Array(UnsafeBufferPointer(start: context.data!.assumingMemoryBound(to: UInt8.self), count: width * height))
}

extension Player {
    /// Whether it can stand on something in a picture. The fireside radio brings its mantelpiece and the fire under it, so
    /// it can't, and nor can what stands on the floor.
    public var canChangeTables: Bool { source.file.standsOnFurniture == true }

    /// Whether something lies next to it that can be left out.
    var hasExtras: Bool { source.file.hasExtras == true }

    func outline(isAlone: Bool) -> String { isAlone && hasExtras ? "alone-mask" : "mask" }
    func shadow(isAlone: Bool) -> String { isAlone && hasExtras ? "alone-shadow" : "shadow" }
}
