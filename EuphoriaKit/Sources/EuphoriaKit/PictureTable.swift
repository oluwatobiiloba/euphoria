import CoreGraphics

/// The table in a person's own picture, for a player to stand on.
public struct PictureTable: Codable, Equatable, Sendable {
    /// How far down the picture the front edge of the table is, and how far across the middle of it, from 0 to 1.
    public private(set) var edge, middle: Double
    /// How much larger the picture is shown than it has to be.
    public private(set) var zoom: Double

    public static let zooms = 1.0...2.5

    public init(edge: Double, middle: Double, zoom: Double = 1) {
        // Nearer to a side, the picture would have to be enlarged too much to fill the screen.
        self.edge = min(max(edge, 0.35), 0.95)
        self.middle = min(max(middle, 0.25), 0.75)
        self.zoom = min(max(zoom, Self.zooms.lowerBound), Self.zooms.upperBound)
    }

    /// Where a table usually is, for a picture in which none is found.
    public static let usual = PictureTable(edge: 0.85, middle: 0.5)

    /// Where to draw a picture of this size, in picture units, so that the player's feet are on the table.
    func frame(of picture: CGSize, for player: Player) -> CGRect {
        let space = PictureSpace.bounds, front = player.tableFront, centre = space.midX
        let height = max((front - space.minY) / edge, (space.maxY - front) / (1 - edge)), width = max((centre - space.minX) / middle, (space.maxX - centre) / (1 - middle))
        let k = max(height / picture.height, width / picture.width) * zoom, size = CGSize(width: picture.width * k, height: picture.height * k)
        return CGRect(x: centre - middle * size.width, y: front - edge * size.height, width: size.width, height: size.height)
    }

    /// The table once the picture has been dragged, on a screen of this size.
    public func moved(by drag: CGSize, on screen: CGSize, picture: CGSize, player: Player) -> PictureTable {
        let frame = frame(of: picture, for: player), k = screen.width / PictureSpace.visibleRect(filling: screen).width
        return PictureTable(edge: edge - drag.height / k / frame.height, middle: middle - drag.width / k / frame.width, zoom: zoom)
    }

    public func zoomed(to zoom: Double) -> PictureTable { PictureTable(edge: edge, middle: middle, zoom: zoom) }

    /// Looks for the front edge of a table: a long, almost level line across the middle of the lower part of the picture.
    /// Below it there is often another, where the front of the tabletop ends, and above it the back edge.
    public static func find(in picture: CGImage) -> PictureTable? {
        let width = 480, height = Int((480 * Double(picture.height) / Double(picture.width)).rounded()), margin = 14 // room for a tilted line
        guard height > 80, height < 2000, let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        context.interpolationQuality = .high
        context.draw(picture, in: CGRect(x: 0, y: 0, width: width, height: height))
        let pixels = context.data!.assumingMemoryBound(to: UInt8.self)
        /// 1 where it gets darker downwards, -1 where it gets lighter, 0 where there is no edge.
        func step(_ x: Int, _ y: Int) -> Int {
            let above = Int(pixels[(y - 2) * width + x]) + Int(pixels[(y - 1) * width + x]), below = Int(pixels[(y + 1) * width + x]) + Int(pixels[(y + 2) * width + x])
            return abs(above - below) < 16 ? 0 : (above - below).signum()
        }
        func row(_ y: Int, _ slope: Double, _ x: Int) -> Int { y + Int((slope * Double(x - width / 2)).rounded()) }

        var lines: [(y: Int, slope: Double, share: Double)] = []
        let across = width / 5..<width * 4 / 5
        for y in height * 35 / 100..<height - margin {
            let best = stride(from: -0.05, through: 0.05, by: 0.01).map { slope in
                (y: y, slope: slope, share: Double(abs(across.reduce(0) { $0 + step($1, row(y, slope, $1)) })) / Double(across.count))
            }.max { $0.share < $1.share }!
            lines.append(best)
        }
        guard let strongest = lines.map(\.share).max(), strongest > 0.7 else { return nil }
        // From the lowest strong line, up past others that are close enough to be the same tabletop's.
        let strong = lines.filter { $0.share > strongest * 0.9 }
        var front = strong.last!
        for line in strong.reversed() where front.y - line.y < height / 10 { front = line }
        // It ends where the line does.
        func end(_ way: Int) -> Int {
            var x = width / 2, last = x
            while (4..<width - 4).contains(x), abs(x - last) < width / 25 {
                if (-1...1).contains(where: { step(x, row(front.y, front.slope, x) + $0) != 0 }) { last = x }
                x += way
            }
            return last
        }
        return PictureTable(edge: Double(front.y) / Double(height), middle: Double(end(-1) + end(1)) / 2 / Double(width))
    }
}

extension Player {
    /// The lowest part of the player that touches its table, or what lies next to it, in picture units.
    var foot: CGFloat {
        switch self {
        case .phone: 572
        case .tape: 566
        case .trans: 545
        case .dial: 502
        case .hifi: 488
        case .gram: 484
        case .boom: 479
        case .tele: 478
        case .radio: 477
        case .torch: 471
        case .hearth: PictureSpace.bounds.maxY // it stands on its own mantelpiece
        }
    }

    /// Where the front edge of a table has to be: a little nearer than anything on it, and still on the screen.
    var tableFront: CGFloat { min(max(foot + 24, 540), 592) }

    /// Whether it can stand on a table in a picture. The fireside radio brings its mantelpiece and the fire under it.
    public var canChangeTables: Bool { self != .hearth }
}
