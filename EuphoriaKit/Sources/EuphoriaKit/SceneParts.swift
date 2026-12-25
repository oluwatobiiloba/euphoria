import CoreGraphics

/// Makes the moving parts that a scene's file describes.
extension PlayerScene {
    func build(_ source: SceneSource, finish: Int, isInOwnRoom: Bool) {
        let artist = SceneArtist(source: source, finish: finish, light: look.light)
        for part in source.file.parts where isInOwnRoom || part.room != true { add(part, artist) }
    }

    private func add(_ part: SceneFile.Part, _ artist: SceneArtist) {
        let depth = part.depth ?? 0, frame = part.frame?.rect ?? .null, at = part.at ?? .init(0, 0, 0), steps = artist.steps(part.draw ?? [])
        let draw: (Pen) -> Void = { artist.draw(steps, $0, nil) }
        let blend: CGBlendMode? = switch part.blend { case .screen: .screen; case .multiply: .multiply; case .normal: .normal; case nil: nil }
        switch part.type {
        case .display:
            display(frame, depth: depth, blend: blend, key: SceneArtist.key(for: steps)) { artist.draw(steps, $0, $1) }
        case .lamp: lamp(frame, depth: depth, blend: blend ?? .screen, draw)
        case .pulse: if let band = part.band { pulse(frame, depth: depth, blend: blend ?? .screen, follows: { $0.bands[band] }, draw) } else { pulse(frame, depth: depth, blend: blend ?? .screen, draw) }
        case .film: film(part.film ?? "", of: artist.source, in: frame)
        case .flare: flare(frame, strength: Float(part.strength ?? 0), draw)
        case .hand: hand(at.x, at.y, at.radius, depth: depth, from: part.from ?? -135, to: part.to ?? 135, draw)
        case .platter: platter(at.x, at.y, at.radius, squash: part.squash ?? 1, depth: depth)
        case .reel: reel(at.x, at.y, at.radius, depth: depth)
        case .cone: cone(at.x, at.y, at.radius, depth: depth)
        case .bar: if let colour = part.colour { bar(frame.applying(PictureSpace.transform(atDepth: depth)), artist.colour(colour)) }
        case .knob: knob(part.turns == .position ? .positionKnob : .volumeKnob, at.x, at.y, at.radius, depth: depth, draw)
        case .slider: slider(frame, distance: part.distance ?? 0, depth: depth, draw)
        case .equaliser: equaliser(frame, bars: part.bars ?? 1, spacing: part.spacing ?? 0, barWidth: part.width ?? 0, depth: depth, blend: blend ?? .screen, draw)
        case .needle: if let pivot = part.pivot { needle(face: frame, pivot: CGPoint(x: pivot.x, y: pivot.y), length: part.length ?? 0, channel: part.channel ?? 0, depth: depth) }
        case .record: record(at.x, at.y, at.radius, depth: depth, edge: part.edge.map { CGPoint(x: $0, y: at.y).applying(PictureSpace.transform(atDepth: part.edgeDepth ?? depth)).x } ?? -.infinity)
        case .label: label(at.x, at.y, at.radius, hole: part.hole ?? 0, depth: depth)
        }
    }
}

/// Draws what a scene's file says, for one finish and light.
struct SceneArtist {
    typealias Drawing = SceneFile.Drawing

    /// A drawing, with everything found that doesn't depend on what is playing.
    struct Step {
        let drawing: Drawing
        let template: SceneFile.Template?
        let picture: CGImage?
        let inner: [Step]
    }

    let source: SceneSource
    let finish: Int
    let light: Light

    func colour(_ colour: SceneFile.Colour) -> CGColor {
        var own: SceneFile.Colour?
        switch source.file.colours?[colour.name] {
        case .finishes(let list): own = list.indices.contains(finish) ? list[finish] : list.first
        case .lights(let list): own = list[light.rawValue]
        case nil: break
        }
        return hex(colour.value ?? own?.value ?? 0, colour.alpha ?? own?.alpha ?? 1)
    }

    func steps(_ drawings: [Drawing]) -> [Step] {
        drawings.map { Step(drawing: $0, template: $0.text.flatMap(SceneFile.Template.init), picture: $0.picture.flatMap(source.picture), inner: steps($0.draw ?? [])) }
    }

    /// What has to change for a display to be drawn again.
    static func key(for steps: [Step]) -> (Moment) -> [String] {
        func all(_ steps: [Step]) -> [Step] { steps.flatMap { [$0] + all($0.inner) } }
        let steps = all(steps), changing = steps.compactMap(\.template).filter(\.changes), hasCover = steps.contains { $0.drawing.cover != nil }
        // Something that only grows is drawn again 200 times in a track. With text next to it, it grows when that changes.
        let grows = changing.isEmpty && !hasCover && steps.contains { $0.drawing.grows == true || $0.drawing.spool != nil }
        return { moment in changing.map { $0.text(at: moment) } + (hasCover ? [moment.track] : []) + (grows ? ["\(Int(moment.progress * 200))"] : []) }
    }

    func draw(_ steps: [Step], _ pen: Pen, _ moment: Moment?) {
        for step in steps { draw(step, pen, moment) }
    }

    private func draw(_ step: Step, _ pen: Pen, _ moment: Moment?) {
        let it = step.drawing, radius = it.round == true ? CGFloat.infinity : it.radius ?? 0
        let colour = it.colour.map(colour) ?? hex(0x000000), stops = (it.stops ?? []).map { (CGFloat($0.at), self.colour($0.colour)) }
        if var area = it.fill?.rect {
            if it.grows == true { area.size.width *= moment?.progress ?? 0 }
            pen.fill(area, radius: radius, colour)
        } else if let circle = it.circle {
            pen.circle(circle.x, circle.y, circle.radius, colour)
        } else if let area = it.gradient {
            pen.gradient(down: area.rect, radius: radius, stops)
        } else if let area = it.glow {
            pen.glow(in: area.rect, radius: radius, centre: it.centre ?? 0.5, stops)
        } else if let area = it.cover {
            guard let cover = moment?.artwork else { return }
            pen.image(it.soft.map(cover.shrunk) ?? cover, in: area.rect, radius: radius)
        } else if let area = it.grid?.rect, let every = it.every, let line = it.line {
            pen.shape(colour) { context in
                if it.down == true { for x in stride(from: area.minX, to: area.maxX, by: every) { context.addRect(CGRect(x: x, y: area.minY, width: line, height: area.height)) } }
                if it.across == true { for y in stride(from: area.minY, to: area.maxY, by: every) { context.addRect(CGRect(x: area.minX, y: y, width: area.width, height: line)) } }
            }
        } else if let place = it.mark {
            let length = it.length ?? 0, width = it.width ?? 2.4, top = place.y - (it.radius ?? 0)
            pen.fill(CGRect(x: place.x - width / 2 - 0.5, y: top, width: width + 1, height: length), radius: width / 2, hex(0xffffff, 0.35))
            pen.fill(CGRect(x: place.x - width / 2, y: top, width: width, height: length), radius: width / 2, it.colour == nil ? hex(0x140c08, 0.85) : colour)
        } else if let place = it.spool {
            let from = it.from ?? 0, to = it.to ?? 0
            pen.glow(in: Pen.box(place.x, place.y, from + (to - from) * (moment?.progress ?? 0)), radius: .infinity, stops)
        } else if let template = step.template, let place = it.at {
            let font: Typeface = switch it.font { case .handwriting: .handwriting; case .print: .print; case .printBold: .printBold; case .display, nil: .display }
            let alignment: Pen.Alignment = switch it.align { case .centre: .centre; case .right: .right; case .left, nil: .left }
            pen.text(template.text(at: moment), place.x, place.y, it.size ?? 16, font, colour, alignment, glowing: it.glowing == true)
        } else if let symbol = it.symbol, let area = it.area {
            pen.symbol(symbol, in: area.rect, colour)
        } else if let area = it.area {
            if let picture = step.picture { pen.image(picture, in: area.rect, radius: radius) }
        } else if let area = it.clip {
            pen.clipped(to: area.rect, radius: radius) { draw(step.inner, pen, moment) }
        } else if let count = it.times, let by = it.by {
            for index in 0..<count {
                pen.context.saveGState()
                pen.context.translateBy(x: CGFloat(index) * by.x, y: CGFloat(index) * by.y)
                draw(step.inner, pen, moment)
                pen.context.restoreGState()
            }
        } else if let blend = it.blend {
            let mode: CGBlendMode = switch blend { case .normal: .normal; case .multiply: .multiply; case .screen: .screen; case .sourceAtop: .sourceAtop }
            pen.context.setBlendMode(mode)
        }
    }
}

private extension Pen {
    /// The signs on the buttons of every player there ever was. They fill `rect`.
    func symbol(_ symbol: SceneFile.Drawing.Symbol, in rect: CGRect, _ colour: CGColor) {
        /// From 0 to 1 across and down.
        func box(_ x: CGFloat, _ width: CGFloat, _ y: CGFloat = 0, _ height: CGFloat = 1) -> CGRect { CGRect(x: rect.minX + x * rect.width, y: rect.minY + y * rect.height, width: width * rect.width, height: height * rect.height) }
        shape(colour) { context in
            func triangle(from start: CGFloat, to end: CGFloat) {
                context.addLines(between: [(start, 0), (end, 0.5), (start, 1)].map { CGPoint(x: rect.minX + $0 * rect.width, y: rect.minY + $1 * rect.height) })
                context.closePath()
            }
            switch symbol {
            case .play: triangle(from: 0.08, to: 1)
            case .pause: context.addRects([box(0.1, 0.28), box(0.62, 0.28)])
            case .playPause:
                triangle(from: 0, to: 0.56)
                context.addRects([box(0.64, 0.12), box(0.88, 0.12)])
            case .next:
                triangle(from: 0, to: 0.46)
                triangle(from: 0.42, to: 0.88)
                context.addRect(box(0.88, 0.12))
            case .previous:
                triangle(from: 1, to: 0.54)
                triangle(from: 0.58, to: 0.12)
                context.addRect(box(0, 0.12))
            case .plus: context.addRects([box(0, 1, 0.41, 0.18), box(0.41, 0.18)])
            case .minus: context.addRect(box(0, 1, 0.41, 0.18))
            }
        }
    }
}

extension CGImage {
    /// A copy this many pixels wide.
    func shrunk(to width: Int) -> CGImage {
        let height = max(1, width * self.height / self.width)
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: sRGB, bitmapInfo: pixelLayout) else { return self }
        context.interpolationQuality = .high
        context.draw(self, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage() ?? self
    }
}
