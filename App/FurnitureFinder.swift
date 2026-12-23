import CoreGraphics
import CoreML
import EuphoriaKit
import Vision

/// Finds what a player can stand on in a picture. All of it happens on this Mac, once for each picture and never in the wallpaper.
///
/// A small model by Apple names what is where, roughly. From macOS 27, Vision can cut out precisely what is at a point,
/// but not say what it is. Without that there is no telling where an edge is, so players stand right where someone clicks.
actor FurnitureFinder {
    struct Find: Sendable {
        /// What the labeller calls it.
        let name: String
        let outline: Outline
        /// Nil if there is no telling where its front edge is.
        let furniture: Furniture?
        /// Whether both ways of looking mean the same thing, so that no one has to be asked.
        let isSure: Bool

        fileprivate var score: Double { furniture?.score ?? 0 }
    }

    /// What is where someone clicked.
    enum Place: Sendable {
        case furniture(Furniture)
        /// Something with this share of the picture's width, of which only the point is known.
        case point(width: Double)
        /// The floor, or something like it.
        case ground
    }

    private static let usable: Set = ["dining table", "table", "cabinet", "counter", "shelf", "bench"]
    /// Chairs are called benches, and shelves are often full, so someone has to say that they want those.
    private static let doubtful: Set = ["shelf", "bench"]
    /// What a player can stand on without there being an edge to look for.
    private static let ground: Set = ["floor", "floor-wood", "rug", "carpet", "grass", "dirt", "sand", "road", "pavement", "gravel", "ground", "platform", "snow"]
    private static let side = 448

    private let picture: CGImage
    private let height: Int
    private var canCutOut: Bool
    private var labels: (names: [String], map: [Int])?
    private var finds: [Find]?

    /// Without `cutsOut` it does what it does before macOS 27, for tests.
    init(_ picture: CGImage, cutsOut: Bool = true) {
        self.picture = picture
        if #available(macOS 27, *) { canCutOut = cutsOut } else { canCutOut = false }
        height = Outline.height(of: CGSize(width: picture.width, height: picture.height))
    }

    /// Gets what macOS needs to cut things out, which it does once for all apps. `isFetching` is called if that takes a
    /// download. macOS says that it isn't ready before each first use, so only the time it takes tells.
    func prepare(isFetching: @escaping @Sendable () async -> Void) async {
        guard #available(macOS 27, *), canCutOut else { return }
        let request = GenerateIterativeSegmentationRequest(seedPoint: NormalizedPoint(x: 0.5, y: 0.5))
        guard await request.assetStatus != .ready else { return }
        let notice = Task {
            try await Task.sleep(for: .seconds(1.5))
            await isFetching()
        }
        do { try await request.downloadAssets() } catch {
            log.error("could not get what cuts out furniture: \(error, privacy: .public)")
            canCutOut = false
        }
        notice.cancel()
    }

    /// All the furniture, the best place for a player first.
    func all() async -> [Find] {
        if let finds { return finds }
        var found: [Find] = []
        for piece in pieces() where !Task.isCancelled {
            let find = await look(at: piece)
            guard !found.contains(where: { $0.outline.agreement(with: find.outline) > 0.7 }) else { continue }
            found.append(find)
        }
        found.sort { ($0.isSure ? 1 : 0, $0.score) > ($1.isSure ? 1 : 0, $1.score) }
        if !Task.isCancelled { finds = found }
        return found
    }

    /// What is at the point someone clicked, from 0 to 1 across and down the picture.
    func place(at point: CGPoint) async -> Place {
        if Self.ground.contains(name(at: point)) { return .ground }
        // Whoever clicks the television on a cabinet means the cabinet.
        let known = await all()
        if let under = known.first(where: { $0.furniture?.holds(point) == true }) ?? known.first(where: { $0.outline.contains(point) }) { return under.furniture.map(Place.furniture) ?? .point(width: under.outline.share) }
        guard let outline = await cutOut(point) else { return .point(width: 1) }
        guard var furniture = Furniture(outline), furniture.isLevel else { return .point(width: outline.share) }
        await furniture.findThings { await self.cutOut($0) }
        return .furniture(furniture)
    }

    // MARK: What the labeller sees

    private struct Piece {
        let name: String
        let outline: Outline
        /// Points well inside it, the first one farthest from its edges.
        let points: [CGPoint]
    }

    private func map() -> (names: [String], map: [Int])? {
        if let labels { return labels }
        do {
            guard let place = Bundle.main.url(forResource: "DETRResnet50SemanticSegmentationF16P6", withExtension: "mlmodelc") else { throw CocoaError(.fileNoSuchFile) }
            let model = try MLModel(contentsOf: place), about = model.modelDescription.metadata[.creatorDefinedKey] as? [String: String]
            guard let preview = about?["com.apple.coreml.model.preview.params"], let facts = try JSONSerialization.jsonObject(with: Data(preview.utf8)) as? [String: Any], let names = facts["labels"] as? [String] else { throw CocoaError(.fileReadCorruptFile) }
            let input = try MLFeatureValue(cgImage: picture, pixelsWide: Self.side, pixelsHigh: Self.side, pixelFormatType: kCVPixelFormatType_32BGRA, options: [.cropAndScale: VNImageCropAndScaleOption.scaleFill.rawValue])
            guard let out = try model.prediction(from: MLDictionaryFeatureProvider(dictionary: ["image": input])).featureValue(for: "semanticPredictions")?.multiArrayValue, out.count == Self.side * Self.side else { throw CocoaError(.fileReadCorruptFile) }
            let numbers = (0..<Self.side).flatMap { y in (0..<Self.side).map { out[[y, $0] as [NSNumber]].intValue } }
            labels = (names, numbers)
        } catch {
            log.error("could not look for furniture: \(error, privacy: .public)")
        }
        return labels
    }

    private func name(at point: CGPoint) -> String {
        guard let (names, map) = map() else { return "" }
        let label = map[cell(point)]
        return names.indices.contains(label) ? names[label] : ""
    }

    private func cell(_ point: CGPoint) -> Int {
        min(Self.side - 1, max(0, Int(point.y * Double(Self.side)))) * Self.side + min(Self.side - 1, max(0, Int(point.x * Double(Self.side))))
    }

    private func point(_ cell: Int) -> CGPoint { CGPoint(x: (Double(cell % Self.side) + 0.5) / Double(Self.side), y: (Double(cell / Self.side) + 0.5) / Double(Self.side)) }

    private func neighbours(_ cell: Int) -> [Int] {
        let x = cell % Self.side, y = cell / Self.side
        return [(x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)].filter { (0..<Self.side).contains($0.0) && (0..<Self.side).contains($0.1) }.map { $0.1 * Self.side + $0.0 }
    }

    /// The cells with the same label that hang together with this one.
    private func patch(_ start: Int, _ map: [Int]) -> Set<Int> {
        var patch: Set = [start], next = [start]
        while let cell = next.popLast() { for other in neighbours(cell) where map[other] == map[start] && patch.insert(other).inserted { next.append(other) } }
        return patch
    }

    private func outline(_ patch: Set<Int>) -> Outline {
        Outline(height: height) { patch.contains($1 * Self.side / height * Self.side + $0 * Self.side / Outline.width) }
    }

    private func pieces() -> [Piece] {
        guard let (names, map) = map() else { return [] }
        var seen: Set<Int> = [], pieces: [Piece] = []
        for cell in map.indices where names.indices.contains(map[cell]) && Self.usable.contains(names[map[cell]]) && !seen.contains(cell) {
            let patch = patch(cell, map)
            seen.formUnion(patch)
            guard patch.count > 400 else { continue } // 0.2 % of the picture
            // How far each cell is from the edge of the piece, from the edge inwards.
            var rings: [[Int]] = [patch.filter { let around = neighbours($0); return around.count < 4 || !around.allSatisfy(patch.contains) }], reached = Set(rings[0])
            while let last = rings.last, !last.isEmpty { rings.append(last.flatMap(neighbours).filter { patch.contains($0) && reached.insert($0).inserted }) }
            rings.removeLast()
            // One point can mean a drawer. More, spread over the whole piece, are there for when it does.
            var spread = [rings.last!.min()!], inside: [Int] = []
            for ring in rings.reversed() where inside.count <= patch.count / 4 { inside += ring }
            func distance(_ a: Int, _ b: Int) -> Double { hypot(Double(a % Self.side - b % Self.side), Double(a / Self.side - b / Self.side)) }
            for _ in 0..<5 { if let far = inside.max(by: { a, b in spread.map { distance($0, a) }.min()! < spread.map { distance($0, b) }.min()! }) { spread.append(far) } }
            pieces.append(Piece(name: names[map[cell]], outline: outline(patch), points: spread.map(point)))
        }
        return pieces
    }

    private func look(at piece: Piece) async -> Find {
        let rough = Find(name: piece.name, outline: piece.outline, furniture: nil, isSure: false)
        guard let first = await cutOut(piece.points[0]) else { return rough }
        var best = (outline: first, agreement: first.agreement(with: piece.outline))
        if best.agreement < 0.6, let second = await cutOut(piece.points[0], and: Array(piece.points.dropFirst())), second.agreement(with: piece.outline) > best.agreement { best = (second, second.agreement(with: piece.outline)) }
        guard best.agreement > 0.45, var furniture = Furniture(best.outline), furniture.isLevel else { return rough }
        await furniture.findThings { await self.cutOut($0) }
        return Find(name: piece.name, outline: best.outline, furniture: furniture, isSure: best.agreement > 0.6 && furniture.score > 0.08 && !Self.doubtful.contains(piece.name))
    }

    // MARK: Cutting out

    /// The shape of whatever is at a point, and at others too if they are given. Nil if that can't be told.
    private func cutOut(_ point: CGPoint, and others: [CGPoint] = []) async -> Outline? {
        guard #available(macOS 27, *), canCutOut, (0...1).contains(point.x), (0...1).contains(point.y) else { return nil }
        func place(_ point: CGPoint) -> NormalizedPoint { NormalizedPoint(x: point.x, y: 1 - point.y) }
        do {
            let handler = ImageRequestHandler(picture), request = GenerateIterativeSegmentationRequest(seedPoint: place(point))
            var result = try await handler.perform(request)
            for other in others { // only once it has seen the first, and one at a time
                try request.addIncludedPoint(place(other))
                result = try await handler.perform(request)
            }
            return try result.flatMap { Outline(try $0.cgImage, of: CGSize(width: picture.width, height: picture.height)) }
        } catch {
            log.error("could not cut out furniture: \(error, privacy: .public)")
            return nil
        }
    }
}
