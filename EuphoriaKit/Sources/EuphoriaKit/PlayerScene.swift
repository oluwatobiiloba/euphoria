import CoreVideo
import ImageIO
import IOSurface
import QuartzCore
import VideoToolbox

/// A player on its table, for one size of screen. The photograph is the bottom layer and every moving or
/// changing part is a small layer above it.
///
/// Parts that are printed on or shine through the photograph are blended with it here, in Core Graphics,
/// because the window server ignores layer blend modes in a wallpaper. Nothing uses Metal: on macOS 27 it
/// holds a file lock that gets a suspended wallpaper extension killed.
///
/// Not thread-safe. The wallpaper uses it from one queue.
public final class PlayerScene: @unchecked Sendable {
    /// What a scene draws.
    public enum Layers: Sendable {
        /// The photograph and every part on it.
        case all
        /// Every part, and no photograph. The app shows these in a window of its own over the wallpaper, where a frame
        /// costs a third of what macOS makes it cost in a wallpaper.
        case parts
    }

    public let root = CALayer()
    public private(set) var look: Look
    /// Whether it has something that moves with the sound.
    public var followsSound: Bool { hasSoundParts && !hidesParts }
    /// Whether it has a record or reels that turn while music plays. Without these or anything that follows the sound,
    /// it only needs a new `Moment` every `Moment.stepDuration`.
    public var turns: Bool { hasTurningParts && !hidesParts }
    /// Whether something in it moves even without music: a fire, unless it has died down.
    public var neverRests: Bool { hasFilm && !hidesParts && !isFireOut }
    /// Whether the app draws the parts itself, over this scene. Then only the photograph is left here, and nothing
    /// changes until they come back with the next `show`.
    public var hidesParts = false {
        didSet {
            body.isHidden = hidesParts
            if oldValue, !hidesParts { isBack = true }
        }
    }
    /// Where the parts are that need many frames a second, in `root`. If nobody can see any of these places, a frame
    /// every `Moment.stepDuration` will do.
    public private(set) var fastAreas: [CGRect] = []
    /// As a screen saver it doesn't stand still when the music does. Takes effect with the next `show`.
    public var isScreenSaver = false
    /// Whether it needs new `Moment`s without music, 20 times a second, because it is a screen saver.
    public private(set) var isWandering = false

    private let world = CALayer()
    /// Holds the parts of the player, and moves with it.
    private let body = CALayer()
    /// Nil once a scene of parts has cut its pieces from it.
    private var photo: CGImage?
    private let drawing: Layers
    private var hasSoundParts = false, hasTurningParts = false, hasFilm = false
    /// Whether a fire has finished dying down.
    private var isFireOut = false
    /// Whether the parts have just come back into sight. They are then as they should be by now, at once: a lamp that
    /// went out meanwhile doesn't fade first.
    private var isBack = false
    /// From the player's own scene to where it stands in the photograph.
    private var placement = CGAffineTransform.identity
    private let photoLayer = CALayer()
    private let folder: URL
    /// Made when the picture is first moved, which only happens in the app.
    private var parts: Backdrop.Parts?
    private let scale: CGFloat
    /// Pixels in one unit of the player, which are smaller than those of the scene if it stands farther away in a picture.
    private let density: CGFloat
    /// Pixels across the photograph that there is a use for.
    private let width: Int
    private var updates: [(Moment) -> Void] = []
    /// For what isn't a part of the player: the screen saver's light.
    private var ownUpdates: [(Moment) -> Void] = []
    /// Layers that show a frame of a film, which Core Graphics can't draw.
    private var films: [CALayer] = []

    public static func picture(for look: Look) -> CGImage? { look.player.source.photograph(finish: look.finish, light: look.light) }

    /// `source` is a scene that isn't in the library, or not yet, and `finish` one that only it may have.
    public init?(look: Look, size: CGSize, scale: CGFloat, folder: URL = SharedState.folder, drawing: Layers = .all, source: SceneSource? = nil, finish: Int? = nil) {
        let source = source ?? look.player.source, finish = finish ?? look.finish
        guard let original = source.photograph(finish: finish, light: look.light), size.width > 0, size.height > 0 else { return nil }
        let space = PictureSpace.bounds, visible = PictureSpace.visibleRect(filling: size), zoom = size.width / visible.width
        let width = Int((space.width * zoom * scale).rounded(.up))
        let placed = look.background.flatMap { Backdrop.place(original, of: look, on: $0, in: folder, width: width) }, photo = placed ?? original
        self.width = width
        self.look = look
        self.photo = photo
        self.drawing = drawing
        self.folder = folder
        self.scale = scale
        placement = placed == nil ? .identity : look.spot?.placement ?? .identity
        density = zoom * scale * placement.a
        root.isGeometryFlipped = true
        root.masksToBounds = true
        root.frame = CGRect(origin: .zero, size: size)
        world.anchorPoint = .zero
        world.bounds = space
        world.setAffineTransform(CGAffineTransform(scaleX: zoom, y: zoom))
        world.position = CGPoint(x: (space.minX - visible.minX) * zoom, y: (space.minY - visible.minY) * zoom)
        root.addSublayer(world)
        if drawing == .all {
            photoLayer.contents = photo
            photoLayer.frame = space
            world.addSublayer(photoLayer)
        }
        body.anchorPoint = .zero
        body.setAffineTransform(placement)
        world.addSublayer(body)
        build(source, finish: finish, isInOwnRoom: look.background == nil || !source.canChangeRoom)
        if drawing == .parts { self.photo = nil } // every piece has been cut by now
        if !hasFilm { wanderingLight() }
    }

    /// Moves a player that stands in a picture, or changes its size. Its parts stay as they were drawn, so this is quick
    /// but not quite sharp, and is only for while someone is moving it. Returns whether it could be done.
    public func move(to spot: Spot) -> Bool {
        guard drawing == .all, let now = look.spot, now.isAlone == spot.isAlone, let name = look.background else { return false }
        if parts == nil, let original = Self.picture(for: look) { parts = Backdrop.Parts(original, of: look, on: name, in: folder, width: width)?.reduced() }
        guard let new = parts?.together(spot) else { return false }
        let player = look.player // read before `look` is changed: doing both at once is not allowed
        look.stand?[player] = spot
        photo = new
        photoLayer.contents = new
        placement = spot.placement
        body.setAffineTransform(placement)
        return true
    }

    public func show(_ moment: Moment) {
        if !hidesParts {
            for update in updates { update(moment) }
            isBack = false
        }
        for update in ownUpdates { update(moment) }
    }

    /// A still of the scene as it is now, in the form macOS takes pictures from a wallpaper. It shows the whole player
    /// even while the app draws the parts: as they are at `moment` then, since they haven't changed here meanwhile.
    public func snapshot(at moment: Moment? = nil) -> IOSurface? {
        if hidesParts, let moment { for update in updates { update(moment) } }
        let width = Int((root.bounds.width * scale).rounded()), height = Int((root.bounds.height * scale).rounded())
        guard let surface = IOSurface(properties: [.width: width, .height: height, .bytesPerElement: 4, .pixelFormat: kCVPixelFormatType_32BGRA]) else { return nil }
        surface.lock(options: [], seed: nil)
        defer { surface.unlock(options: [], seed: nil) }
        guard let bitmap = CGContext(data: surface.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: surface.bytesPerRow, space: sRGB, bitmapInfo: pixelLayout) else { return nil }
        draw(in: bitmap)
        if let name = sRGB.copyPropertyList() { IOSurfaceSetValue(surface, kIOSurfaceColorSpace, name) }
        return surface
    }

    /// A small picture of a player, to choose it by.
    public static func still(of look: Look, playing playback: PlaybackState, size: CGSize, scale: CGFloat) -> CGImage? {
        PlayerScene(look: look, size: size, scale: scale)?.still(at: Moment(playback, levels: Levels(), artwork: Artwork.image(for: playback)))
    }

    /// A picture of the scene at a moment.
    func still(at moment: Moment) -> CGImage? {
        guard let bitmap = CGContext(data: nil, width: Int((root.bounds.width * scale).rounded()), height: Int((root.bounds.height * scale).rounded()), bitsPerComponent: 8, bytesPerRow: 0, space: sRGB, bitmapInfo: pixelLayout) else { return nil }
        show(moment)
        draw(in: bitmap)
        return bitmap.makeImage()
    }

    private func draw(in bitmap: CGContext) {
        // The scene's y points down and the bitmap's up.
        bitmap.concatenate(CGAffineTransform(a: scale, b: 0, c: 0, d: -scale, tx: 0, ty: CGFloat(bitmap.height)))
        let frames = films.map(\.contents)
        for layer in films { layer.contents = layer.contents.flatMap(Self.still) }
        if hidesParts { body.isHidden = false }
        root.render(in: bitmap)
        if hidesParts { body.isHidden = true }
        for (layer, frame) in zip(films, frames) { layer.contents = frame }
    }

    private static func still(_ frame: Any) -> CGImage? {
        guard CFGetTypeID(frame as CFTypeRef) == CVPixelBufferGetTypeID() else { return nil }
        var picture: CGImage?
        VTCreateCGImageFromCVPixelBuffer(frame as! CVPixelBuffer, options: nil, imageOut: &picture)
        return picture
    }
}

// MARK: - The kinds of part a player is made of

/// All positions are in `PictureSpace`, at the part's depth: 0 is the player's face, and further back is positive.
/// `SceneParts.swift` makes these from what a scene's file says.
extension PlayerScene {
    /// Something drawn again whenever `key` changes. Text that scrolls is kept apart from pictures and has no
    /// blend mode, so moving it along by a letter doesn't redraw what is under it.
    func display(_ rect: CGRect, depth: CGFloat = 0, blend: CGBlendMode? = nil, key: @escaping (Moment) -> [String], _ draw: @escaping (Pen, Moment) -> Void) {
        let layer = CALayer(), frame = rect.applying(PictureSpace.transform(atDepth: depth))
        layer.frame = frame
        add(layer)
        // A scene of parts lets go of the photograph, so it keeps what is under this.
        let under = drawing == .parts && blend != nil ? copied(piece(of: frame)) : nil
        var shown: [String]?
        updates.append { [unowned self] moment in
            let key = key(moment)
            guard key != shown else { return }
            shown = key
            layer.contents = bitmap(frame, depth, blend, under: under) { draw($0, moment) }
        }
    }

    /// A lamp that comes on while music plays. At night it never goes out completely.
    func lamp(_ rect: CGRect, depth: CGFloat, blend: CGBlendMode, _ draw: (Pen) -> Void) {
        let lamp = layer(rect, depth, blend, draw), rest: Float = look.light == .night ? 0.25 : 0
        lamp.opacity = rest
        add(lamp)
        updates.append { [unowned self] moment in
            let goal = moment.playback.isPlaying ? 1 : rest
            guard goal != lamp.opacity else { return }
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = lamp.presentation()?.opacity ?? lamp.opacity
            fade.duration = 0.6
            lamp.opacity = goal
            if isBack { lamp.removeAnimation(forKey: "fade") } else { lamp.add(fade, forKey: "fade") }
        }
    }

    /// A light that swells with the bass while music plays, or with another part of the sound.
    func pulse(_ rect: CGRect, depth: CGFloat, blend: CGBlendMode, follows level: @escaping (Levels) -> Double = \.thump, _ draw: (Pen) -> Void) {
        let light = layer(rect, depth, blend, draw)
        hasSoundParts = true
        addFast(light)
        updates.append { moment in
            let level = Float(level(moment.levels))
            light.opacity = level < 0.004 ? 0 : 0.3 + 0.7 * level // 0 once the sound has died away
        }
    }

    /// A part of the photograph that is a film: there is one for each light, taken from the same place.
    func film(_ name: String, of source: SceneSource, in rect: CGRect) {
        guard let film = Film.named("\(name)-\(look.light.rawValue)", of: source) else { return }
        let layer = CALayer()
        layer.frame = rect
        hasFilm = true
        films.append(layer)
        addFast(layer)
        // A fire that dies down goes on burning while it fades, and leaves the embers in the photograph.
        var downSince: TimeInterval?, hasShown = false
        updates.append { [unowned self] moment in
            if moment.fireIsDown != (downSince != nil) {
                let isSudden = !hasShown || isBack // it died down, or flared up, while nobody saw it here
                downSince = moment.fireIsDown ? (isSudden ? -.infinity : moment.time) : nil
                if isSudden {
                    layer.removeAnimation(forKey: "fade")
                } else {
                    let fade = CABasicAnimation(keyPath: "opacity")
                    fade.fromValue = layer.presentation()?.opacity ?? layer.opacity
                    fade.duration = moment.fireIsDown ? Self.fireFade : 0.8
                    layer.add(fade, forKey: "fade")
                }
                layer.opacity = moment.fireIsDown ? 0 : 1
            }
            hasShown = true
            isFireOut = downSince.map { moment.time - $0 >= Self.fireFade } ?? false
            guard !isFireOut, let frame = film.frame(at: moment.time) else { return }
            layer.contents = frame
        }
    }

    /// How long a fire takes to die down, in seconds.
    static let fireFade = 4.0

    /// A glow over a film that swells with the bass. It can't be blended with what is under it, so it stays faint.
    func flare(_ rect: CGRect, strength: Float, _ draw: (Pen) -> Void) {
        let light = layer(rect, 0, nil, draw)
        hasSoundParts = true
        addFast(light)
        updates.append { light.opacity = strength * Float($0.levels.thump) }
    }

    /// The hand of a round dial, which goes from one direction to another over the length of the track. They are in degrees
    /// from the top, and mostly three quarters of the way round apart.
    func hand(_ x: CGFloat, _ y: CGFloat, _ radius: CGFloat, depth: CGFloat, from: Double, to: Double, _ draw: (Pen) -> Void) {
        let hand = layer(Pen.box(x, y, radius), depth, nil, draw)
        add(hand)
        updates.append { hand.setAffineTransform(CGAffineTransform(rotationAngle: ((to - from) * $0.progress + from) * .pi / 180)) }
    }

    /// The label of a record lying flat, seen from the front, with the artwork on it. `squash` is its height over its width.
    func platter(_ x: CGFloat, _ y: CGFloat, _ radius: CGFloat, squash: CGFloat, depth: CGFloat) {
        let frame = Pen.box(x, y, radius).applying(PictureSpace.transform(atDepth: depth)), flat = CALayer(), disc = CALayer()
        let tint = averageColour(of: frame.insetBy(dx: frame.width * 0.1, dy: frame.height * (1 - squash * 0.6) / 2))
        flat.frame = frame
        disc.frame = flat.bounds
        flat.addSublayer(disc)
        flat.setAffineTransform(CGAffineTransform(scaleX: 1, y: squash))
        addFast(flat)
        var shown: String?
        updates.append { [unowned self] moment in
            guard moment.track != shown else { return }
            shown = moment.track
            disc.contents = bitmap(frame, depth, nil) { pen in
                pen.image(moment.artwork, in: Pen.box(x, y, radius), radius: radius)
                pen.circle(x, y, radius * 0.09, hex(0x111111))
                pen.context.setBlendMode(.multiply)
                pen.circle(x, y, radius, tint)
            }
        }
        turnWithMusic(disc)
    }

    /// A round piece of the photograph that turns while music plays.
    func reel(_ x: CGFloat, _ y: CGFloat, _ radius: CGFloat, depth: CGFloat) {
        turnWithMusic(roundPiece(x, y, radius, depth))
    }

    /// A speaker cone: a round piece of the photograph that moves with the bass.
    func cone(_ x: CGFloat, _ y: CGFloat, _ radius: CGFloat, depth: CGFloat) {
        let cone = roundPiece(x, y, radius * 0.79, depth, grows: 0.022)
        hasSoundParts = true
        updates.append { cone.setAffineTransform(CGAffineTransform(scaleX: 1 + 0.022 * $0.levels.thump, y: 1 + 0.022 * $0.levels.thump)) }
    }

    /// A progress bar that fills from the left.
    func bar(_ rect: CGRect, _ colour: CGColor) {
        let bar = CALayer()
        bar.backgroundColor = colour
        bar.cornerRadius = rect.height / 2
        add(bar)
        updates.append { bar.frame = CGRect(x: rect.minX, y: rect.minY, width: rect.width * $0.progress, height: rect.height) }
    }

    /// The mark on a knob. The volume knob turns through 270°, the position knob three times round per track.
    func knob(_ kind: Control.Kind, _ x: CGFloat, _ y: CGFloat, _ radius: CGFloat, depth: CGFloat, _ draw: (Pen) -> Void) {
        let knob = layer(Pen.box(x, y, radius), depth, nil, draw)
        add(knob)
        updates.append { moment in
            let degrees = kind == .volumeKnob ? 270 * moment.playback.volume - 135 : 1080 * moment.progress
            knob.setAffineTransform(CGAffineTransform(rotationAngle: degrees * .pi / 180))
        }
    }

    /// Something that slides right by `distance` over the length of the track.
    func slider(_ rect: CGRect, distance: CGFloat, depth: CGFloat, _ draw: (Pen) -> Void) {
        let slider = layer(rect, depth, nil, draw), distance = distance * PictureSpace.transform(atDepth: depth).a
        add(slider)
        updates.append { slider.setAffineTransform(CGAffineTransform(translationX: distance * $0.progress, y: 0)) }
    }

    /// A row of bars that grow upwards. `draw` draws them all at full height, and each shows part of that.
    func equaliser(_ rect: CGRect, bars: Int, spacing: CGFloat, barWidth: CGFloat, depth: CGFloat, blend: CGBlendMode, _ draw: (Pen) -> Void) {
        let place = PictureSpace.transform(atDepth: depth), whole = rect.applying(place), full = bitmap(whole, depth, blend, draw)
        hasSoundParts = true
        for index in 0..<bars {
            let window = CALayer(), content = CALayer()
            let frame = CGRect(x: rect.minX + CGFloat(index) * spacing, y: rect.minY, width: barWidth, height: rect.height).applying(place)
            // The window grows from its foot over a picture that stays put, so each frame changes one property.
            window.masksToBounds = true
            window.anchorPoint = CGPoint(x: 0, y: 1)
            window.position = CGPoint(x: frame.minX, y: frame.maxY)
            content.contents = full
            content.frame = whole.offsetBy(dx: -frame.minX, dy: -frame.minY)
            window.addSublayer(content)
            addFast(window, area: index == 0 ? whole : .null)
            updates.append { moment in
                let height = max(2 * place.a, frame.height * moment.levels.bands[index])
                window.bounds = CGRect(x: 0, y: frame.height - height, width: frame.width, height: height)
            }
        }
    }

    /// A meter needle that swings about the bottom middle of `face`.
    func needle(face: CGRect, pivot: CGPoint, length: CGFloat, channel: Int, depth: CGFloat) {
        let place = PictureSpace.transform(atDepth: depth), window = CALayer(), frame = face.applying(place), centre = pivot.applying(place)
        window.frame = frame
        window.masksToBounds = true
        window.cornerRadius = 4 * place.a
        let needle = layer(CGRect(x: pivot.x - 6, y: pivot.y - length, width: 12, height: length), depth, nil) { pen in
            pen.fill(CGRect(x: pivot.x + 2, y: pivot.y - length + 1, width: 2, height: length), hex(0x3a2408, 0.35))
            pen.fill(CGRect(x: pivot.x - 0.75, y: pivot.y - length, width: 1.5, height: length), hex(0x120a06))
        }
        needle.anchorPoint = CGPoint(x: 0.5, y: 1)
        needle.position = CGPoint(x: centre.x - frame.minX, y: centre.y - frame.minY)
        window.addSublayer(needle)
        addFast(window)
        hasSoundParts = true
        updates.append { moment in
            let bands = moment.levels.bands, level = bands[1 + channel] * 0.55 + bands[5 + channel * 2] * 0.45
            needle.setAffineTransform(CGAffineTransform(rotationAngle: (88 * level - 46) * .pi / 180))
        }
    }

    /// A record label showing the artwork, turning behind an edge that hides everything left of `edge`.
    func record(_ x: CGFloat, _ y: CGFloat, _ radius: CGFloat, depth: CGFloat, edge: CGFloat) {
        let place = PictureSpace.transform(atDepth: depth), frame = Pen.box(x, y, radius).applying(place)
        let window = CALayer(), disc = CALayer(), left = max(edge, frame.minX), tint = averageColour(of: frame)
        window.frame = CGRect(x: left, y: frame.minY, width: frame.maxX - left, height: frame.height)
        window.masksToBounds = true
        disc.frame = frame.offsetBy(dx: -left, dy: -frame.minY)
        window.addSublayer(disc)
        addFast(window)
        var shown: String?
        updates.append { [unowned self] moment in
            guard moment.track != shown else { return }
            shown = moment.track
            disc.contents = bitmap(frame, depth, nil) { pen in
                pen.image(moment.artwork, in: Pen.box(x, y, radius), radius: radius)
                pen.circle(x, y, 14, hex(0xffffff, 0.85))
                pen.circle(x, y, 2.4, hex(0x111111))
                pen.context.setBlendMode(.multiply) // the light in the room
                pen.circle(x, y, radius, tint)
            }
        }
        turnWithMusic(disc)
    }

    /// A round paper label that shows the artwork and turns while music plays. What it turns on shows through `hole`.
    func label(_ x: CGFloat, _ y: CGFloat, _ radius: CGFloat, hole: CGFloat, depth: CGFloat) {
        let frame = Pen.box(x, y, radius).applying(PictureSpace.transform(atDepth: depth)), disc = CALayer()
        // The paper above the hole, which nothing else is in.
        let tint = averageColour(of: CGRect(x: x - radius * 0.5, y: y - radius * 0.85, width: radius, height: radius * 0.5).applying(PictureSpace.transform(atDepth: depth)))
        disc.frame = frame
        disc.cornerRadius = frame.width / 2 // nothing is cut off by this: it says that the part is round
        addFast(disc)
        var shown: String?
        updates.append { [unowned self] moment in
            guard moment.track != shown else { return }
            shown = moment.track
            disc.contents = bitmap(frame, depth, nil) { pen in
                pen.context.addEllipse(in: Pen.box(x, y, radius))
                pen.context.addEllipse(in: Pen.box(x, y, hole))
                pen.context.clip(using: .evenOdd)
                pen.image(moment.artwork, in: Pen.box(x, y, radius))
                pen.context.setBlendMode(.multiply) // the light in the room
                pen.circle(x, y, radius, tint)
            }
        }
        turnWithMusic(disc)
    }

    /// A pool of light that wanders over the screen saver while no music plays. It is made of the shade around it,
    /// because plain black darkens what is under it as real shade would, without a blend mode. An animation would
    /// have the window server draw the whole screen again at the display's full rate, so it is moved from here.
    private func wanderingLight() {
        guard drawing == .all else { return }
        let screen = root.bounds, shade = CALayer()
        shade.contents = Self.shade
        shade.bounds = CGRect(x: 0, y: 0, width: screen.width * 2.4, height: screen.height * 2.4)
        shade.position = CGPoint(x: screen.midX, y: screen.midY)
        shade.opacity = 0
        root.addSublayer(shade)
        ownUpdates.append { [unowned self] moment in
            isWandering = isScreenSaver && !moment.playback.isPlaying
            if isWandering { // two times that don't fit into each other, so the path takes long to repeat
                shade.position = CGPoint(x: screen.midX + screen.width * 0.3 * sin(moment.time * 2 * .pi / 31),
                                         y: screen.midY + screen.height * 0.22 * sin(moment.time * 2 * .pi / 19))
            }
            let goal: Float = isWandering ? 1 : 0
            guard goal != shade.opacity else { return }
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = shade.presentation()?.opacity ?? shade.opacity
            fade.duration = isWandering ? 3 : 0.8
            shade.opacity = goal
            shade.add(fade, forKey: "fade")
        }
    }

    /// Clear in the middle and darker outwards. It is soft enough to be drawn small.
    private static let shade: CGImage? = {
        let width = 480, height = 316, clear = 0.0, dark = 0.5
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: sRGB, bitmapInfo: pixelLayout) else { return nil }
        let steps = (0...16).map { CGFloat($0) / 16 }
        let colours = steps.map { step in hex(0x000000, clear + (dark - clear) * step * step * (3 - 2 * step)) }
        guard let gradient = CGGradient(colorsSpace: sRGB, colors: colours as CFArray, locations: steps) else { return nil }
        let middle = CGPoint(x: width / 2, y: height / 2)
        context.drawRadialGradient(gradient, startCenter: middle, startRadius: 20, endCenter: middle, endRadius: 150, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        return context.makeImage()
    }()

    // MARK: Building blocks

    private func add(_ layer: CALayer) { body.addSublayer(layer) }

    /// Adds a part that needs a new picture many times a second. `area` is all the room it ever takes, if that is more
    /// than its frame, or nothing if another part has said so already.
    private func addFast(_ layer: CALayer, area: CGRect? = nil) {
        body.addSublayer(layer)
        let area = area ?? layer.frame
        if !area.isNull { fastAreas.append(body.convert(area, to: root).intersection(root.bounds)) }
    }

    private func layer(_ rect: CGRect, _ depth: CGFloat, _ blend: CGBlendMode?, _ draw: (Pen) -> Void) -> CALayer {
        let layer = CALayer()
        layer.frame = rect.applying(PictureSpace.transform(atDepth: depth))
        layer.contents = bitmap(layer.frame, depth, blend, draw)
        return layer
    }

    /// `grows` is by how much of its size it ever gets larger.
    private func roundPiece(_ x: CGFloat, _ y: CGFloat, _ radius: CGFloat, _ depth: CGFloat, grows: CGFloat = 0) -> CALayer {
        let piece = layer(Pen.box(x, y, radius), depth, .normal) { _ in }
        piece.cornerRadius = piece.bounds.width / 2
        piece.masksToBounds = true
        addFast(piece, area: piece.frame.insetBy(dx: -piece.frame.width * grows / 2, dy: -piece.frame.height * grows / 2))
        return piece
    }

    /// Draws one part. With a blend mode, the drawing goes onto a copy of the photograph under it.
    private func bitmap(_ frame: CGRect, _ depth: CGFloat, _ blend: CGBlendMode?, under: (CGImage?, CGRect)? = nil, _ draw: (Pen) -> Void) -> CGImage? {
        let width = Int((frame.width * density).rounded(.up)), height = Int((frame.height * density).rounded(.up))
        guard width > 0, height > 0, let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: sRGB, bitmapInfo: pixelLayout) else { return nil }
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: CGFloat(width) / frame.width, y: -CGFloat(height) / frame.height)
        context.translateBy(x: -frame.minX, y: -frame.minY)
        let place = PictureSpace.transform(atDepth: depth), pen = Pen(context: context, unit: density * place.a)
        if let blend {
            let (piece, area) = under ?? piece(of: frame)
            if let piece { pen.image(piece, in: area) }
            context.setBlendMode(blend)
            context.beginTransparencyLayer(auxiliaryInfo: nil)
        }
        context.concatenate(place)
        draw(pen)
        if blend != nil { context.endTransparencyLayer() }
        return context.makeImage()
    }

    /// The photograph under `rect`, widened to whole pixels.
    private func piece(of rect: CGRect) -> (CGImage?, CGRect) {
        guard let photo else { return (nil, rect) }
        let space = PictureSpace.bounds, k = CGFloat(photo.width) / space.width
        let pixels = rect.applying(placement).offsetBy(dx: -space.minX, dy: -space.minY).applying(CGAffineTransform(scaleX: k, y: k)).insetBy(dx: -2, dy: -2).integral
            .intersection(CGRect(x: 0, y: 0, width: photo.width, height: photo.height))
        return (photo.cropping(to: pixels), pixels.applying(CGAffineTransform(scaleX: 1 / k, y: 1 / k)).offsetBy(dx: space.minX, dy: space.minY).applying(placement.inverted()))
    }

    /// A piece that no longer needs the photograph it was cut from.
    private func copied(_ piece: (CGImage?, CGRect)) -> (CGImage?, CGRect) {
        guard let image = piece.0, let context = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0, space: sRGB, bitmapInfo: pixelLayout) else { return piece }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return (context.makeImage(), piece.1)
    }

    private func averageColour(of rect: CGRect) -> CGColor {
        guard let piece = piece(of: rect).0, let context = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: sRGB, bitmapInfo: pixelLayout) else { return hex(0xffffff) }
        context.interpolationQuality = .medium
        context.draw(piece, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        let pixel = context.data!.assumingMemoryBound(to: UInt8.self)
        return hex(UInt32(pixel[2]) << 16 | UInt32(pixel[1]) << 8 | UInt32(pixel[0]))
    }

    /// Turns once in 2.4 seconds while music plays, from wherever it stopped. This moves with everything else and isn't
    /// an animation, because the window server would run that at the display's full rate, up to 120 times a second,
    /// which costs several times as much power as all the meters.
    private func turnWithMusic(_ layer: CALayer) {
        hasTurningParts = true
        var turned = 0.0, last: TimeInterval?
        updates.append { moment in
            let turns = moment.playback.isPlaying && !moment.rests
            if turns, let last {
                turned = (turned + (moment.time - last) / 2.4).truncatingRemainder(dividingBy: 1)
                layer.setAffineTransform(CGAffineTransform(rotationAngle: turned * 2 * .pi))
            }
            last = turns ? moment.time : nil
        }
    }
}
