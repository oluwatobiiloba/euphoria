import CoreGraphics
import Foundation

/// What is wrong with a scene. Drawing trusts a scene that has been through here: numbers that would crash it, stall it or
/// take up all the memory never get that far.
extension SceneFile {
    /// Every problem found, in words for whoever made the scene. Empty if there are none.
    public func check() -> [String] {
        var problems = Problems()
        if format < 1 || format > Self.newestFormat { problems.add("it needs format \(format), and this Euphoria knows up to \(Self.newestFormat)") }
        if !Self.isName(id) { problems.add("“\(id.prefix(60))” can't be an id: use up to 40 small letters, digits and hyphens") }
        problems.text(name, "the name", upTo: 40)
        if let author { problems.text(author, "the author", upTo: 60) }
        if let collection { problems.text(collection, "the collection", upTo: 40) }
        if !(1...100_000).contains(version) { problems.add("the version has to be 1 or more") }
        if !(1...12).contains(finishes.count) { problems.add("there have to be 1 to 12 finishes") }
        for finish in finishes { problems.text(finish, "a finish", upTo: 30) }
        if standsOnFurniture == true, standsOnFloor == true { problems.add("what stands on the floor can't stand on furniture") }
        for (name, tint) in colours ?? [:] {
            if !Self.isWord(name) { problems.add("“\(name.prefix(40))” can't be the name of a colour") }
            switch tint {
            case .finishes(let list): if list.count != finishes.count { problems.add("the colour “\(name.prefix(40))” needs one for each finish") }
            case .lights(let list): if Set(list.keys) != Set(Light.allCases.map(\.rawValue)) { problems.add("the colour “\(name.prefix(40))” needs day, dusk and night") }
            }
        }
        // A colour of the scene's own is one that is written out, and not another name.
        for tint in (colours ?? [:]).values {
            let list = switch tint { case .finishes(let list): list; case .lights(let list): Array(list.values) }
            if list.contains(where: { $0.value == nil }) { problems.add("the scene's own colours have to be written like #ff8800") }
        }
        for noises in [sounds?.play, sounds?.pause, sounds?.skip, sounds?.jump, sounds?.tune] where (noises?.count ?? 0) > 3 { problems.add("a button can make 3 sounds at most") }

        if buttons.count > 40 { problems.add("there can be 40 buttons at most") }
        if !buttons.contains(where: { $0.does == .playPause }) { problems.add("it needs a button that plays and pauses") }
        for button in buttons {
            let what = "the button \(button.does.rawValue)"
            if (button.area == nil) == (button.round == nil) { problems.add("\(what) needs either an area or a round place") }
            if let area = button.area { problems.area(area, what) }
            if let round = button.round { problems.round(round, what) }
            problems.range(button.radius, 0...400, "\(what): radius")
            problems.depth(button.depth, what)
            if button.does == .jump { if button.to == nil { problems.add("\(what) needs “to”") } }
            problems.range(button.to, 0...1, "\(what): to")
        }

        if parts.count > 80 { problems.add("there can be 80 parts at most") }
        var steps = 0
        for (index, part) in parts.enumerated() { check(part, "part \(index + 1), a \(part.type.rawValue),", &problems, &steps) }
        if steps > 4000 { problems.add("its parts take \(steps) steps to draw, and 4000 is the most") }
        return problems.all
    }

    /// The names of the films and pictures its parts show, without endings.
    var films: Set<String> { Set(parts.compactMap(\.film)) }
    var pictures: Set<String> {
        func names(_ drawings: [Drawing]?) -> [String] { (drawings ?? []).flatMap { [$0.picture].compactMap { $0 } + names($0.draw) } }
        return Set(parts.flatMap { names($0.draw) })
    }

    /// Up to 40 small letters, digits and hyphens. These become names of files and folders.
    static func isName(_ text: String) -> Bool {
        (1...40).contains(text.utf8.count) && text.utf8.allSatisfy { ($0 >= 97 && $0 <= 122) || ($0 >= 48 && $0 <= 57) || $0 == 45 } && text.utf8.first != 45
    }

    private static func isWord(_ text: String) -> Bool {
        (1...40).contains(text.utf8.count) && text.utf8.allSatisfy { ($0 | 32) >= 97 && ($0 | 32) <= 122 }
    }

    // MARK: Parts

    private func check(_ part: Part, _ what: String, _ problems: inout Problems, _ steps: inout Int) {
        func need(_ isThere: Bool, _ name: String) { if !isThere { problems.add("\(what) needs “\(name)”") } }
        if let frame = part.frame { problems.area(frame, what) }
        if let at = part.at { problems.round(at, what) }
        problems.depth(part.depth, what)
        problems.depth(part.edgeDepth, what)
        problems.range(part.strength, 0...1, "\(what) strength")
        problems.range(part.squash, 0.05...1, "\(what) squash")
        problems.range(part.distance, -1200...1200, "\(what) distance")
        problems.range(part.spacing, 0.5...400, "\(what) spacing")
        problems.range(part.width, 0.5...400, "\(what) width")
        problems.range(part.length, 1...800, "\(what) length")
        problems.range(part.edge, -200...1000, "\(what) edge")
        problems.range(part.from, -3600...3600, "\(what) from")
        problems.range(part.to, -3600...3600, "\(what) to")
        if let pivot = part.pivot { problems.place(pivot, what) }
        if let band = part.band, !(0..<Sound.bandCount).contains(band) { problems.add("\(what) band has to be from 0 to \(Sound.bandCount - 1)") }
        if let bars = part.bars, !(1...Sound.bandCount).contains(bars) { problems.add("\(what) can have 1 to \(Sound.bandCount) bars") }
        if let channel = part.channel, !(0...1).contains(channel) { problems.add("\(what) channel has to be 0 or 1") }
        if let film = part.film, !Self.isName(film) { problems.add("\(what) “\(film.prefix(40))” can't be the name of a film") }
        if let colour = part.colour { check(colour, what, &problems) }
        switch part.type {
        case .display, .lamp, .pulse: need(part.frame != nil, "frame"); need(part.draw != nil, "draw")
        case .film: need(part.frame != nil, "frame"); need(part.film != nil, "film")
        case .flare: need(part.frame != nil, "frame"); need(part.draw != nil, "draw"); need(part.strength != nil, "strength")
        case .hand: need(part.at != nil, "at"); need(part.draw != nil, "draw")
        case .platter: need(part.at != nil, "at"); need(part.squash != nil, "squash")
        case .reel, .cone: need(part.at != nil, "at")
        case .bar: need(part.frame != nil, "frame"); need(part.colour != nil, "colour")
        case .knob: need(part.at != nil, "at"); need(part.turns != nil, "turns"); need(part.draw != nil, "draw")
        case .slider: need(part.frame != nil, "frame"); need(part.distance != nil, "distance"); need(part.draw != nil, "draw")
        case .equaliser:
            for (value, name) in [(part.frame != nil, "frame"), (part.bars != nil, "bars"), (part.spacing != nil, "spacing"), (part.width != nil, "width"), (part.draw != nil, "draw")] { need(value, name) }
        case .needle: need(part.frame != nil, "frame"); need(part.pivot != nil, "pivot"); need(part.length != nil, "length"); need(part.channel != nil, "channel")
        case .record: need(part.at != nil, "at")
        case .label:
            need(part.at != nil, "at"); need(part.hole != nil, "hole")
            if let hole = part.hole, let at = part.at, !(hole >= 0 && hole < at.radius) { problems.add("\(what) hole has to be smaller than the label") }
        }
        check(part.draw ?? [], of: part, what, depth: 0, times: 1, &problems, &steps)
    }

    private func check(_ drawings: [Drawing], of part: Part, _ what: String, depth: Int, times: Int, _ problems: inout Problems, _ steps: inout Int) {
        guard depth < 5 else { return problems.add("\(what) has drawings inside drawings too many times over") }
        for drawing in drawings {
            steps = min(1_000_000, steps + times)
            let areas = [drawing.fill, drawing.gradient, drawing.glow, drawing.cover, drawing.grid, drawing.clip]
            let kinds = areas.count { $0 != nil } + [drawing.circle != nil, drawing.mark != nil, drawing.spool != nil, drawing.text != nil, drawing.picture != nil, drawing.symbol != nil, drawing.times != nil, drawing.blend != nil].count { $0 }
            guard kinds == 1 else { problems.add("\(what) has a drawing that is \(kinds == 0 ? "nothing" : "several things at once")"); continue }
            for area in areas + [drawing.area] { if let area { problems.area(area, what) } }
            if let circle = drawing.circle { problems.round(circle, what) }
            for place in [drawing.mark, drawing.spool, drawing.at, drawing.by] { if let place { problems.place(place, what) } }
            problems.range(drawing.radius, 0...800, "\(what) radius")
            problems.range(drawing.centre, 0...1, "\(what) centre")
            problems.range(drawing.size, 2...300, "\(what) size")
            problems.range(drawing.length, 0.1...800, "\(what) length")
            problems.range(drawing.width, 0.1...800, "\(what) width")
            problems.range(drawing.from, 0.1...800, "\(what) from")
            problems.range(drawing.to, 0.1...800, "\(what) to")
            if let colour = drawing.colour { check(colour, what, &problems) }
            if let stops = drawing.stops {
                if !(2...16).contains(stops.count) || stops.contains(where: { !(0...1).contains($0.at) }) || zip(stops, stops.dropFirst()).contains(where: { $0.at > $1.at }) { problems.add("\(what) needs 2 to 16 stops from 0 to 1, in order") }
                for stop in stops { check(stop.colour, what, &problems) }
            }
            if let soft = drawing.soft, !(8...1000).contains(soft) { problems.add("\(what) soft has to be from 8 to 1000") }
            func need(_ isThere: Bool, _ name: String) { if !isThere { problems.add("\(what) has a drawing that needs “\(name)”") } }
            if drawing.fill != nil || drawing.circle != nil { need(drawing.colour != nil, "colour") }
            if drawing.gradient != nil || drawing.glow != nil { need(drawing.stops != nil, "stops") }
            if let grid = drawing.grid {
                need(drawing.colour != nil, "colour"); need(drawing.every != nil, "every"); need(drawing.line != nil, "line")
                problems.range(drawing.every, 0.25...800, "\(what) every")
                problems.range(drawing.line, 0.05...800, "\(what) line")
                if let every = drawing.every, every >= 0.25 { steps = min(1_000_000, steps + times * Int((abs(grid.width) + abs(grid.height)) / every / 10)) }
            }
            if drawing.mark != nil { need(drawing.radius != nil, "radius"); need(drawing.length != nil, "length") }
            if drawing.spool != nil { need(drawing.from != nil, "from"); need(drawing.to != nil, "to"); need(drawing.stops != nil, "stops") }
            if let picture = drawing.picture {
                need(drawing.area != nil, "area")
                if !Self.isName(picture) { problems.add("\(what) “\(picture.prefix(40))” can't be the name of a picture") }
            }
            if drawing.symbol != nil { need(drawing.area != nil, "area"); need(drawing.colour != nil, "colour") }
            if let text = drawing.text {
                need(drawing.at != nil, "at"); need(drawing.size != nil, "size"); need(drawing.font != nil, "font"); need(drawing.colour != nil, "colour")
                if text.count > 200 { problems.add("\(what) has more than 200 letters") }
                if let template = Template(text) {
                    if template.changes, part.type != .display { problems.add("\(what) can't show what is playing: only a display can") }
                } else {
                    problems.add("\(what) “\(text.prefix(60))” has something in braces that isn't known")
                }
            }
            if part.type != .display, drawing.cover != nil || drawing.spool != nil || drawing.grows == true { problems.add("\(what) can't follow what is playing: only a display can") }
            if let count = drawing.times {
                need(drawing.by != nil, "by"); need(drawing.draw != nil, "draw")
                if !(1...100).contains(count) { problems.add("\(what) can draw something 1 to 100 times") }
            }
            if drawing.clip != nil { need(drawing.draw != nil, "draw") }
            if let inner = drawing.draw { check(inner, of: part, what, depth: depth + 1, times: min(1_000_000, times * min(100, max(1, drawing.times ?? 1))), &problems, &steps) }
        }
    }

    private func check(_ colour: Colour, _ what: String, _ problems: inout Problems) {
        if colour.value == nil, colours?[colour.name] == nil { problems.add("\(what) uses the colour “\(colour.name.prefix(40))”, which the scene doesn't have") }
    }

    private struct Problems {
        var all: [String] = []

        mutating func add(_ problem: String) { if all.count < 30, !all.contains(problem) { all.append(problem) } }

        mutating func text(_ text: String, _ what: String, upTo limit: Int) {
            if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { add("\(what) is empty") }
            else if text.count > limit || text.utf8.count > limit * 8 || text.contains(where: \.isNewline) { add("\(what) has to be one line of up to \(limit) letters") }
        }

        mutating func range(_ value: Double?, _ range: ClosedRange<Double>, _ what: String) {
            if let value, !range.contains(value) { add("\(what) has to be from \(range.lowerBound.formatted()) to \(range.upperBound.formatted())") }
        }

        mutating func depth(_ value: Double?, _ what: String) { range(value, -6...30, "\(what) depth") }

        mutating func place(_ place: Place, _ what: String) {
            range(place.x, -1500...1500, "\(what) x")
            range(place.y, -1500...1500, "\(what) y")
        }

        mutating func area(_ area: Area, _ what: String) {
            place(Place(area.x, area.y), what)
            range(area.width, 0.1...1600, "\(what) width")
            range(area.height, 0.1...1600, "\(what) height")
        }

        mutating func round(_ round: Round, _ what: String) {
            place(Place(round.x, round.y), what)
            range(round.radius, 0.1...800, "\(what) radius")
        }
    }
}
