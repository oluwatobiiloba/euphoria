import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Changing a scene by hand. What can be moved is a piece: one part or button, or some that belong together, such as a
/// button and the sign on it.
extension SceneFile {
    /// What people can put on their picture.
    public enum Addition: String, CaseIterable, Identifiable, Sendable {
        case cover, title, artist, time, progress, meters, light, record, spinner, speaker, playPause, previous, next, volume

        public var id: Self { self }

        public var name: String {
            switch self {
            case .cover: "Cover"
            case .title: "Title"
            case .artist: "Artist"
            case .time: "Time"
            case .progress: "Progress Bar"
            case .meters: "Meters"
            case .light: "Light"
            case .record: "Turning Cover"
            case .spinner: "Turning Circle"
            case .speaker: "Speaker"
            case .playPause: "Play Button"
            case .previous: "Previous Button"
            case .next: "Next Button"
            case .volume: "Volume Knob"
            }
        }

        public var help: String {
            switch self {
            case .spinner: "A round part of your picture that turns while music plays, such as a record in it"
            case .speaker: "A round part of your picture that moves with the drums and the bass, such as a speaker in it"
            case .light: "Glows with the drums and the bass"
            case .record: "The cover as a record that turns while music plays"
            case .progress: "Fills as the track plays. Click it to jump"
            case .volume: "Drag it round to change the volume"
            case .cover, .title, .artist, .time, .meters, .playPause, .previous, .next: name
            }
        }
    }

    /// Where pieces may be: what every screen shows, whatever its shape, and where Euphoria looks whether anyone sees them.
    public static let room = CGRect(x: 0, y: 0, width: 800, height: 565)

    /// The numbers of the pieces, from the one at the back.
    public var pieces: [Int] {
        var seen: Set<Int> = []
        return (parts.compactMap(\.piece) + buttons.compactMap(\.piece)).filter { seen.insert($0).inserted }
    }

    /// Gives a number to whatever has none, so that all of it can be moved.
    public mutating func numberPieces() {
        var next = (pieces.max() ?? 0) + 1
        for index in parts.indices where parts[index].piece == nil { parts[index].piece = next; next += 1 }
        for index in buttons.indices where buttons[index].piece == nil { buttons[index].piece = next; next += 1 }
    }

    /// What lies behind signs and bars, so that they show on any picture.
    private static let shade = Colour("#000000@0.45")!

    /// Puts something on the picture, and returns its piece.
    @discardableResult
    public mutating func add(_ addition: Addition) -> Int {
        let piece = (pieces.max() ?? 0) + 1, white = Colour("#ffffff")!, shade = Self.shade
        var new: [Part] = [], button: Button?
        func display(_ area: Area, _ drawings: Drawing...) -> Part { Part(.display, frame: area, draw: drawings) }
        func text(_ text: String, _ x: Double, _ y: Double, _ size: Double, _ font: Drawing.Font) -> Drawing { .make { ($0.text, $0.at, $0.size, $0.font, $0.colour) = (text, Place(x, y), size, font, white) } }
        /// A round button with a sign on it.
        func round(_ action: Button.Action, _ symbol: Drawing.Symbol, _ x: Double, _ radius: Double) {
            let high = radius * 0.62, wide = high * 1.25
            new = [display(Area(x - radius, 490 - radius, 2 * radius, 2 * radius), .make { ($0.circle, $0.colour) = (Round(x, 490, radius), shade) },
                           .make { ($0.symbol, $0.area, $0.colour) = (symbol, Area(x - wide / 2, 490 - high / 2, wide, high), white) })]
            button = Button(action, round: Round(x, 490, radius))
        }
        switch addition {
        case .cover: new = [display(Area(300, 120, 200, 200), .make { ($0.cover, $0.radius) = (Area(300, 120, 200, 200), 6) })]
        case .title: new = [display(Area(200, 344, 400, 38), text("{title:28}", 400, 372, 28, .printBold).with { $0.align = .centre })]
        case .artist: new = [display(Area(200, 384, 400, 28), text("{artist:36}", 400, 404, 19, .print).with { $0.align = .centre })]
        case .time: new = [display(Area(365, 416, 70, 24), text("{elapsed}", 400, 434, 18, .print).with { $0.align = .centre })]
        case .progress:
            var bar = Part(.bar, frame: Area(200, 446, 400, 5))
            bar.colour = white
            new = [display(Area(200, 446, 400, 5), .make { ($0.fill, $0.radius, $0.colour) = (Area(200, 446, 400, 5), 2.5, shade) }), bar]
            button = Button(.seek, area: Area(200, 436, 400, 25))
        case .meters:
            var meters = Part(.equaliser, frame: Area(303, 60, 195, 44), blend: .normal, draw: [.make { ($0.fill, $0.colour) = (Area(303, 60, 195, 44), white) }])
            (meters.bars, meters.spacing, meters.width) = (13, 15, 10)
            new = [meters]
        case .light: new = [Part(.pulse, frame: Area(640, 60, 60, 60), draw: [.make { ($0.glow, $0.round, $0.stops) = (Area(640, 60, 60, 60), true, [Stop(0, white), Stop(0.4, Colour("#ffffff@0.6")!), Stop(1, Colour("#ffffff@0")!)]) }])]
        case .record:
            var record = Part(.label, at: Round(400, 220, 100))
            record.hole = 8
            new = [record]
        case .spinner: new = [Part(.reel, at: Round(400, 250, 80))]
        case .speaker: new = [Part(.cone, at: Round(400, 250, 80))]
        case .playPause: round(.playPause, .playPause, 400, 32)
        case .previous: round(.previous, .previous, 318, 24)
        case .next: round(.next, .next, 482, 24)
        case .volume:
            var knob = Part(.knob, at: Round(560, 490, 24), draw: [.make { ($0.mark, $0.radius, $0.length, $0.width, $0.colour) = (Place(560, 490), 19, 9, 3, white) }])
            knob.turns = .volume
            new = [display(Area(536, 466, 48, 48), .make { ($0.circle, $0.colour) = (Round(560, 490, 24), shade) }), knob]
            button = Button(.volumeKnob, round: Round(560, 490, 24))
        }
        parts += new.map { part in var part = part; part.piece = piece; return part }
        if var button { button.piece = piece; buttons.append(button) }
        return piece
    }

    /// What a scene starts with: enough to see what is playing and to control it.
    public static func beginning(id: String, name: String) -> SceneFile {
        var file = SceneFile(id: id, name: name)
        file.sounds = Sounds(press: .button)
        for addition in [Addition.cover, .title, .artist, .progress, .previous, .playPause, .next] { file.add(addition) }
        return file
    }

    /// What a piece is called: by what was added, as far as that can still be told.
    public func name(of piece: Int) -> String {
        if let button = buttons.first(where: { $0.piece == piece }) {
            switch button.does {
            case .playPause: return Addition.playPause.name
            case .next: return Addition.next.name
            case .previous: return Addition.previous.name
            case .seek: return Addition.progress.name
            case .volumeKnob: return Addition.volume.name
            case .volumeUp: return "Louder Button"
            case .volumeDown: return "Quieter Button"
            case .jump: return "Jump Button"
            case .positionKnob: return "Position Knob"
            }
        }
        guard let part = parts.first(where: { $0.piece == piece }) else { return "" }
        switch part.type {
        case .display:
            func all(_ drawings: [Drawing]?) -> [Drawing] { (drawings ?? []).flatMap { [$0] + all($0.draw) } }
            let drawings = all(part.draw), text = drawings.compactMap(\.text).joined()
            if text.contains("{title") { return Addition.title.name }
            if text.contains("{artist") { return Addition.artist.name }
            if text.contains("{elapsed") || text.contains("{remaining") { return Addition.time.name }
            return drawings.contains { $0.cover != nil } ? Addition.cover.name : "Drawing"
        case .equaliser, .needle: return Addition.meters.name
        case .lamp, .pulse, .flare: return Addition.light.name
        case .record, .label, .platter: return Addition.record.name
        case .reel: return Addition.spinner.name
        case .cone: return Addition.speaker.name
        case .bar: return Addition.progress.name
        case .knob, .slider, .hand: return "Pointer"
        case .film: return "Film"
        }
    }

    // MARK: Moving and sizing

    /// All the room a piece takes up, in picture units.
    public func frame(of piece: Int) -> CGRect {
        let frames = parts.filter { $0.piece == piece }.compactMap { part in (part.frame?.rect ?? part.at?.rect)?.applying(PictureSpace.transform(atDepth: part.depth ?? 0)) }
        let places = buttons.filter { $0.piece == piece }.compactMap { Control($0)?.area }
        return (frames.isEmpty ? places : frames).reduce(.null) { $0.union($1) }
    }

    /// Moves a piece, as far as there is room.
    public mutating func move(_ piece: Int, by distance: CGSize) {
        let frame = frame(of: piece), room = Self.room
        guard !frame.isNull else { return }
        func inside(_ now: Double, _ width: Double, _ by: Double, _ low: Double, _ high: Double) -> Double { min(max(now + by, low), max(low, high - width)) - now }
        change(piece, Change(scale: 1, x: inside(frame.minX, frame.width, distance.width, room.minX, room.maxX), y: inside(frame.minY, frame.height, distance.height, room.minY, room.maxY)))
    }

    /// Makes a piece larger or smaller about its middle, and moves it if it would no longer fit.
    public mutating func resize(_ piece: Int, by factor: Double) {
        let frame = frame(of: piece), room = Self.room
        guard !frame.isNull, factor > 0 else { return }
        // No smaller than can be seen, clicked and read.
        let letters = parts.filter { $0.piece == piece }.flatMap { $0.draw ?? [] }.compactMap(\.size).min() ?? .infinity
        let largest = min(room.width / frame.width, room.height / frame.height), smallest = min(1, max(16 / max(frame.width, frame.height), 2 / min(frame.width, frame.height), 8 / letters))
        let factor = min(max(factor, smallest), max(largest, 0.01))
        change(piece, Change(scale: factor, x: frame.midX * (1 - factor), y: frame.midY * (1 - factor)))
        move(piece, by: .zero)
    }

    public mutating func remove(_ piece: Int) {
        parts.removeAll { $0.piece == piece }
        buttons.removeAll { $0.piece == piece }
    }

    private mutating func change(_ piece: Int, _ change: Change) {
        for index in parts.indices where parts[index].piece == piece { parts[index] = change.applied(to: parts[index]) }
        for index in buttons.indices where buttons[index].piece == piece {
            if let area = buttons[index].area { buttons[index].area = change(area) }
            if let round = buttons[index].round { buttons[index].round = change(round) }
            if let radius = buttons[index].radius { buttons[index].radius = radius * change.scale }
        }
    }

    /// Makes everything `scale` times as large, and moves it after that.
    private struct Change {
        let scale, x, y: Double

        func callAsFunction(_ area: Area) -> Area { Area(area.x * scale + x, area.y * scale + y, area.width * scale, area.height * scale) }
        func callAsFunction(_ round: Round) -> Round { Round(round.x * scale + x, round.y * scale + y, round.radius * scale) }
        func callAsFunction(_ place: Place) -> Place { Place(place.x * scale + x, place.y * scale + y) }

        func applied(to part: Part) -> Part {
            var part = part
            part.frame = part.frame.map { self($0) }
            part.at = part.at.map { self($0) }
            part.pivot = part.pivot.map { self($0) }
            part.edge = part.edge.map { $0 * scale + x }
            for path in [\Part.distance, \.spacing, \.width, \.length, \.hole] { part[keyPath: path] = part[keyPath: path].map { $0 * scale } }
            part.draw = part.draw.map { $0.map(applied) }
            return part
        }

        private func applied(to drawing: Drawing) -> Drawing {
            var drawing = drawing
            for path in [\Drawing.fill, \.gradient, \.glow, \.cover, \.grid, \.clip, \.area] { drawing[keyPath: path] = drawing[keyPath: path].map { self($0) } }
            drawing.circle = drawing.circle.map { self($0) }
            for path in [\Drawing.mark, \.spool, \.at] { drawing[keyPath: path] = drawing[keyPath: path].map { self($0) } }
            drawing.by = drawing.by.map { Place($0.x * scale, $0.y * scale) }
            for path in [\Drawing.radius, \.size, \.every, \.line, \.length, \.width, \.from, \.to] { drawing[keyPath: path] = drawing[keyPath: path].map { $0 * scale } }
            drawing.draw = drawing.draw.map { $0.map(applied) }
            return drawing
        }
    }

    // MARK: Colours and letters

    /// The colour of a piece: that of its letters, sign, bar or light, and not of the shade behind them.
    public func colour(of piece: Int) -> UInt32? {
        for part in parts.reversed() where part.piece == piece {
            if let colour = part.colour?.value { return colour }
            for drawing in (part.draw ?? []).reversed() { if let colour = drawing.colour?.value ?? drawing.stops?.first?.colour.value { return colour } }
        }
        return nil
    }

    public mutating func paint(_ piece: Int, _ value: UInt32) {
        guard let old = colour(of: piece) else { return }
        // The shade behind something keeps its colour, also if that something is black.
        func painted(_ colour: Colour) -> Colour { colour.value == old && colour != Self.shade ? Colour(value, colour.alpha) : colour }
        for index in parts.indices where parts[index].piece == piece {
            var part = parts[index]
            part.colour = part.colour.map(painted)
            part.draw = part.draw.map { drawings in
                drawings.map { drawing in drawing.with { ($0.colour, $0.stops) = (drawing.colour.map(painted), drawing.stops.map { $0.map { Stop($0.at, painted($0.colour)) } }) } }
            }
            parts[index] = part
        }
    }

    public func font(of piece: Int) -> Drawing.Font? { parts.filter { $0.piece == piece }.flatMap { $0.draw ?? [] }.compactMap(\.font).first }

    public mutating func setFont(_ piece: Int, _ font: Drawing.Font) {
        for index in parts.indices where parts[index].piece == piece {
            for step in (parts[index].draw ?? []).indices where parts[index].draw?[step].text != nil { parts[index].draw?[step].font = font }
        }
    }
}

private extension SceneFile.Drawing {
    static func make(_ change: (inout SceneFile.Drawing) -> Void) -> SceneFile.Drawing { SceneFile.Drawing().with(change) }

    func with(_ change: (inout SceneFile.Drawing) -> Void) -> SceneFile.Drawing {
        var new = self
        change(&new)
        return new
    }
}

extension SceneFile.Colour {
    init(_ value: UInt32, _ alpha: Double?) {
        self.init("#" + String(format: "%06x", value & 0xffffff) + (alpha.map { "@\($0)" } ?? ""))!
    }
}

// MARK: - A scene that is being made

extension SceneSource {
    /// `photograph` is a smaller copy to draw with, so that everything can be drawn again while something is moved.
    public init(making file: SceneFile, in folder: URL, photograph: CGImage?) {
        self.init(file: file, folder: folder, prefix: "", stamp: "making \(folder.path)", photograph: photograph)
    }
}

extension ScenePack {
    /// Puts someone's own picture in a scene's folder: the middle of it, in the shape of a scene, and without anything the
    /// camera wrote in it, such as the place it was taken.
    public static func savePhotograph(_ picture: URL, finish: Int = 0, light: Light, in folder: URL) throws {
        let shape = PictureSpace.bounds.size, widest = 3640
        // Large enough that the middle is as wide as is useful, whatever the picture's shape, and the right way up.
        let options = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 5200] as CFDictionary
        guard let source = CGImageSourceCreateWithURL(picture as CFURL, nil), let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options), image.width >= 100, image.height >= 100 else { throw CocoaError(.fileReadCorruptFile) }
        let whole = CGSize(width: image.width, height: image.height), k = max(shape.width / whole.width, shape.height / whole.height)
        let width = min(widest, max(1040, Int((shape.width / k).rounded()))), height = Int((Double(width) * shape.height / shape.width).rounded()), scale = Double(width) / shape.width * k
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: sRGB, bitmapInfo: pixelLayout) else { throw CocoaError(.fileReadUnknown) }
        context.interpolationQuality = .high
        context.setFillColor(hex(0x000000)) // under a picture that can be seen through
        context.fill([CGRect(x: 0, y: 0, width: width, height: height)])
        context.draw(image, in: CGRect(x: (Double(width) - whole.width * scale) / 2, y: (Double(height) - whole.height * scale) / 2, width: whole.width * scale, height: whole.height * scale))
        guard let result = context.makeImage(), let file = CGImageDestinationCreateWithURL(folder.appending(path: "\(finish)-\(light.rawValue).heic") as CFURL, UTType.heic.identifier as CFString, 1, nil) else { throw CocoaError(.fileWriteUnknown) }
        CGImageDestinationAddImage(file, result, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        guard CGImageDestinationFinalize(file) else { throw CocoaError(.fileWriteUnknown) }
    }

    /// Writes down what a scene that is being made looks like, and packs it.
    public static func pack(_ file: SceneFile, in folder: URL) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(file).write(to: folder.appending(path: "scene.json"), options: .atomic)
        return try pack(folder)
    }

    /// Copies the files of a scene that was added, to go on working on it.
    public static func copy(_ player: Player, to folder: URL) throws -> SceneFile {
        guard player.isOwn, let source = SceneLibrary.source(of: player) else { throw Problem.damaged }
        for name in try FileManager.default.contentsOfDirectory(atPath: source.folder.path) where isAllowed(name) { try FileManager.default.copyItem(at: source.folder.appending(path: name), to: folder.appending(path: name)) }
        var file = source.file
        file.numberPieces()
        return file
    }

    /// The pack of a scene that was added.
    public static func pack(_ player: Player) throws -> Data {
        guard let source = SceneLibrary.source(of: player), !Player.builtIn.contains(player) else { throw Problem.damaged }
        return try pack(source.folder)
    }

    /// What is in a pack that came from somewhere else, for the person to look at before it is added.
    public static func preview(_ pack: Data, size: CGSize) throws -> (file: SceneFile, picture: CGImage) {
        let folder = FileManager.default.temporaryDirectory.appending(path: "euphoria-look-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try unpack(pack, into: folder)
        let source = try read(folder)
        guard source.file.id.hasPrefix(SceneLibrary.ownPrefix) else { throw Problem.notFromAFile }
        try tryOut(source)
        guard let picture = still(of: source, size: size, scale: 2) else { throw Problem.cannotDraw }
        return (source.file, picture)
    }
}
