import CoreGraphics
import Foundation

/// The shape of something in a picture, `width` cells across whatever the size of the picture, from the top left.
public struct Outline: Sendable {
    public static let width = 1000

    public let height: Int
    fileprivate var cells: [Bool]

    public init(height: Int, contains: (Int, Int) -> Bool) {
        self.height = height
        cells = (0..<height * Self.width).map { contains($0 % Self.width, $0 / Self.width) }
    }

    /// The bright part of a mask, for a picture of this size.
    public init?(_ mask: CGImage, of picture: CGSize) {
        height = Self.height(of: picture)
        guard let pixels = greyscale(mask, width: Self.width, height: height) else { return nil }
        cells = pixels.map { $0 > 127 }
    }

    public static func height(of picture: CGSize) -> Int { max(1, Int((Double(width) * picture.height / picture.width).rounded())) }

    public func contains(_ x: Int, _ y: Int) -> Bool { x >= 0 && x < Self.width && y >= 0 && y < height && cells[y * Self.width + x] }

    /// Whether it is at this point, from 0 to 1 across and down the picture.
    public func contains(_ point: CGPoint) -> Bool { contains(Int(point.x * Double(Self.width)), Int(point.y * Double(height))) }

    var area: Int { cells.reduce(0) { $0 + ($1 ? 1 : 0) } }

    /// How much two shapes are the same, from 0 to 1.
    public func agreement(with other: Outline) -> Double {
        var both = 0, either = 0
        for (a, b) in zip(cells, other.cells) { both += a && b ? 1 : 0; either += a || b ? 1 : 0 }
        return Double(both) / Double(max(1, either))
    }

    fileprivate func overlap(with other: Outline) -> Int { zip(cells, other.cells).reduce(0) { $0 + ($1.0 && $1.1 ? 1 : 0) } }

    /// The first cell from the top in a column.
    fileprivate func top(_ x: Int) -> Int? { (0..<height).first { cells[$0 * Self.width + x] } }

    /// The columns it covers, not counting stray cells.
    fileprivate var columns: ClosedRange<Int>? {
        var counts = [Int](repeating: 0, count: Self.width)
        for i in cells.indices where cells[i] { counts[i % Self.width] += 1 }
        guard let first = counts.firstIndex(where: { $0 > 3 }), let last = counts.lastIndex(where: { $0 > 3 }) else { return nil }
        return first...last
    }

    /// The point halfway across it, near its top, from 0 to 1 across and down the picture.
    public var middle: CGPoint {
        guard let columns, let top = top((columns.lowerBound + columns.upperBound) / 2) else { return CGPoint(x: 0.5, y: 0.5) }
        return CGPoint(x: Double(columns.lowerBound + columns.upperBound) / 2 / Double(Self.width), y: Double(top + 3) / Double(height))
    }

    /// How much of the picture's width it takes up.
    public var share: Double { Double(columns?.count ?? 0) / Double(Self.width) }

    fileprivate var bottom: Int? { cells.lastIndex(of: true).map { $0 / Self.width } }

    fileprivate mutating func add(_ other: Outline) { for i in cells.indices where other.cells[i] { cells[i] = true } }

    /// White where it is and clear elsewhere.
    public var picture: CGImage? {
        guard let context = CGContext(data: nil, width: Self.width, height: height, bitsPerComponent: 8, bytesPerRow: Self.width * 4, space: sRGB, bitmapInfo: pixelLayout) else { return nil }
        let pixels = context.data!.assumingMemoryBound(to: UInt32.self)
        for i in cells.indices { pixels[i] = cells[i] ? 0xffffffff : 0 }
        return context.makeImage()
    }
}

/// Something in a picture that a player can stand on, and what stands on it already.
public struct Furniture: Sendable {
    /// With everything on it.
    public private(set) var outline: Outline
    /// The ends of the front edge of its top, in cells.
    let left, right: CGPoint
    /// How far down the picture its top reaches, from the back edge to the front, in cells.
    let depth: Double
    private let bare: Outline
    private var things: [Outline] = []

    /// Nil if the shape has no top to stand on. It has to be precise: the corners tell where the edge is.
    public init?(_ outline: Outline) {
        guard let columns = outline.columns, columns.count > 20 else { return nil }
        let x0 = columns.lowerBound, x1 = columns.upperBound, height = outline.height
        // Nearer is wider, so the front corners are where the shape is widest.
        func corner(_ x: Int, _ inwards: Int) -> Int? { [outline.top(x), outline.top(x + inwards)].compactMap { $0 }.min() }
        guard var yl = corner(x0, 1), var yr = corner(x1, -1) else { return nil }
        let back = (0..<height).first { y in columns.reduce(0) { $0 + (outline.contains($1, y) ? 1 : 0) } > columns.count / 12 }
        guard let back else { return nil }
        // Where the picture cuts it off there is no corner.
        if x0 < 4, x1 < Outline.width - 4 { yl = yr } else if x1 > Outline.width - 5, x0 > 3 { yr = yl }
        self.outline = outline
        bare = outline
        left = CGPoint(x: x0, y: yl)
        right = CGPoint(x: x1, y: yr)
        depth = max(0.004 * Double(height), Double(yl + yr) / 2 - Double(back))
    }

    /// How far from level the front edge is. A lot means that it is no edge: the corners may be the feet of splayed legs.
    private var tilt: Double { abs(left.y - right.y) / (right.x - left.x) }
    public var isLevel: Bool { tilt < 0.3 }

    /// How good a place it seems for a player: long, level, near the middle and not too high up.
    public var score: Double {
        let width = Double(Outline.width), length = (right.x - left.x) / width, middle = (left.x + right.x) / 2 / width
        guard (left.y + right.y) / 2 > Double(outline.height) * 0.25 else { return 0 }
        return length * (1 - min(1, 2.5 * tilt)) * (1 - 0.8 * abs(middle - 0.5))
    }

    /// Whether something that stands on it is at this point, from 0 to 1 across and down the picture.
    public func holds(_ point: CGPoint) -> Bool { things.contains { $0.contains(point) } }

    /// A point on it, from 0 to 1 across and down the picture.
    public var middle: CGPoint { CGPoint(x: (left.x + right.x) / 2 / Double(Outline.width), y: (front((left.x + right.x) / 2) + 2) / Double(outline.height)) }

    private func front(_ x: Double) -> Double { left.y + (right.y - left.y) * (x - left.x) / (right.x - left.x) }

    /// Finds what stands on it: wherever its far edge is hidden, something is in front of it. `cutOut` gives the shape of whatever is at a point.
    public mutating func findThings(isolation: isolated (any Actor)? = #isolation, _ cutOut: (CGPoint) async -> Outline?) async {
        let x0 = Int(left.x), x1 = Int(right.x), height = Double(bare.height)
        var free = [Bool](repeating: true, count: Outline.width)
        for x in x0...x1 { if let top = bare.top(x), Double(top) > front(Double(x)) - depth * 0.5 { free[x] = false } }
        for x in x0...x1 where x - x0 <= 12 || x1 - x <= 12 { free[x] = true } // the corners are nearer
        for _ in 0..<8 {
            var hidden = 0..<0, start = x0
            for x in x0...x1 + 1 where x > x1 || free[x] {
                if x - start > hidden.count { hidden = start..<x }
                start = x + 1
            }
            guard hidden.count > 14 else { break }
            let middle = (hidden.lowerBound + hidden.upperBound) / 2
            var covered = [hidden]
            if let top = bare.top(middle), let thing = await cutOut(CGPoint(x: Double(middle) / Double(Outline.width), y: Double(top) / height - 0.018)), let columns = thing.columns {
                let area = thing.area
                if area > 60, area < Outline.width * bare.height / 5, thing.overlap(with: bare) < area / 3, columns.count < (x1 - x0) * 4 / 5, columns.lowerBound + columns.upperBound > 2 * x0, columns.lowerBound + columns.upperBound < 2 * x1 {
                    let thing = await whole(thing, cutOut)
                    things.append(thing)
                    outline.add(thing)
                    covered.append(columns.lowerBound..<columns.upperBound + 1)
                }
            }
            for x in covered.joined() { free[x] = true }
        }
    }

    /// If something is very flat, only its foot may have been cut out. What is right above it, and not much wider, belongs to it.
    private func whole(_ part: Outline, isolation: isolated (any Actor)? = #isolation, _ cutOut: (CGPoint) async -> Outline?) async -> Outline {
        var whole = part
        for _ in 0..<3 {
            guard let columns = whole.columns, let top = whole.top((columns.lowerBound + columns.upperBound) / 2), let foot = whole.bottom, foot - top < columns.count / 5 else { break }
            let above = CGPoint(x: Double(columns.lowerBound + columns.upperBound) / 2 / Double(Outline.width), y: Double(top) / Double(whole.height) - 0.018), margin = columns.count * 35 / 100 + 8
            guard above.y > 0, let more = await cutOut(above), let wider = more.columns, wider.lowerBound >= columns.lowerBound - margin, wider.upperBound <= columns.upperBound + margin,
                  more.area < Outline.width * whole.height / 5, let bottom = more.bottom, bottom >= top - 4, more.overlap(with: bare) < more.area / 3 else { break }
            whole.add(more)
        }
        return whole
    }

    /// The largest a player can stand on it, hiding what is there already or leaving it alone. Nil if it doesn't fit.
    /// It stands as near as it can to the middle, or to `x` from 0 to 1 across the picture.
    public func spot(for player: Player, near x: Double? = nil, in size: CGSize) -> Spot? {
        guard player.canChangeTables else { return nil }
        let bodies = (whole: Body.of(player, isAlone: false), alone: Body.of(player, isAlone: true))
        let height = Double(outline.height), length = right.x - left.x, goal = x.map { $0 * Double(Outline.width) } ?? (left.x + right.x) / 2
        let largest = Spot.largestUnit(in: size) * Double(Outline.width) // cells to a unit of the player
        // The cells of each thing, but not all of them: this many are looked at many times.
        let things = things.map { thing in
            (cells: stride(from: 0, to: thing.height, by: 3).flatMap { y in stride(from: max(0, Int(left.x) - 40), to: min(Outline.width, Int(right.x) + 40), by: 3).compactMap { thing.contains($0, y) ? (x: Double($0), y: Double(y)) : nil } },
             feet: thing.bottom.map { y in (y: Double(y), columns: (0..<Outline.width).filter { thing.contains($0, max(0, y - 2)) }) })
        }.filter { !$0.cells.isEmpty }

        for unit in stride(from: min(largest, 0.94 * length / bodies.alone.frame.width), to: largest * 0.12, by: -largest * 0.02) {
            // With everything, if the top is deep enough for what lies in front.
            let isAlone = player.hasExtras && !((bodies.whole.frame.maxY - bodies.alone.frame.maxY) * unit < depth * 0.55 && bodies.whole.frame.width * unit < 0.94 * length)
            let body = isAlone ? bodies.alone : bodies.whole, half = body.frame.width * unit / 2
            var best: (x: Double, feet: Double)?
            for centre in stride(from: left.x + half + 0.02 * length, through: right.x - half - 0.02 * length, by: 4) where best.map({ abs(centre - goal) < abs($0.x - goal) }) ?? true {
                // In front of what it hides, or else a little behind the edge.
                let edge = front(centre), behind = things.compactMap(\.feet).filter { feet in feet.columns.contains { abs(Double($0) - centre) <= half } }.map { $0.y + 1.5 }.max() ?? 0
                let feet = max(edge - min(depth * 0.35, 40 * unit), min(behind, edge + 0.02 * height))
                guard feet - body.frame.height * unit > 0.02 * height else { continue }
                let fits = things.allSatisfy { thing in
                    let hidden = Double(thing.cells.count { body.contains(($0.x - centre) / unit + body.frame.midX, ($0.y - feet) / unit + body.frame.maxY) }) / Double(thing.cells.count)
                    return hidden > 0.92 || hidden < 0.12
                }
                if fits { best = (centre, feet) }
            }
            if let best {
                return Spot(player, isAlone: isAlone, feet: CGPoint(x: best.x / Double(Outline.width), y: best.feet / height), unit: unit / Double(Outline.width), in: size)
            }
        }
        return nil
    }
}

extension Furniture {
    /// On its edge at `x`, even if there is no room, for someone who wants the player there all the same.
    public func spotAnyway(for player: Player, near x: Double, in size: CGSize) -> Spot {
        let width = Double(Outline.width), x = min(max(x * width, left.x), right.x)
        return .byHand(player, at: CGPoint(x: x / width, y: front(x) / Double(outline.height)), width: (right.x - left.x) * 0.94 / width, in: size)
    }
}

extension Spot {
    /// Right where someone pointed, from 0 to 1 across and down the picture. `width` is how much of the picture's width there is for it.
    public static func byHand(_ player: Player, at point: CGPoint, width: Double = 1, in size: CGSize) -> Spot {
        let body = Body.of(player, isAlone: true).frame, headroom = point.y * size.height / size.width
        let unit = min(largestUnit(in: size), min(max(width, 0.12), 0.34) / body.width, max(0.1, headroom * 0.94) / body.height)
        return Spot(player, isAlone: true, feet: point, unit: unit, in: size).moved(by: .zero, on: PictureSpace.bounds.size, player: player)
    }
}
