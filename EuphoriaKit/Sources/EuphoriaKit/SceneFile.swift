import CoreGraphics
import Foundation

/// What a scene is made of, as its `scene.json` says it: a player's name, finishes, buttons, sounds and moving parts. The
/// pictures lie next to it. It only ever describes, and holds nothing that runs, so a scene can come from anywhere.
///
/// All places are in `PictureSpace`, at a depth: 0 is the player's face, and further back is positive.
/// `Tools/scenes.md` explains the format to whoever makes one.
public struct SceneFile: Codable, Equatable, Sendable {
    /// The newest format this Euphoria can show. A scene that uses anything added later has to ask for a higher one.
    public static let newestFormat = 1

    public var format: Int
    public var id: String
    public var name: String
    public var author: String?
    /// Goes up when the scene is improved, so that people who have it are offered the new one.
    public var version: Int
    /// The heading it is listed under, or nil for the first list.
    public var collection: String?
    public var finishes: [String]
    public var sounds: Sounds?
    /// Whether it can stand on furniture in a person's own picture. It needs an outline and a shadow for that.
    public var standsOnFurniture: Bool?
    /// Whether something lies next to it that can be left out. It needs an outline and a shadow without that.
    public var hasExtras: Bool?
    /// Whether it stands on the floor, so that a person's own picture shows on both sides of it all the way down.
    public var standsOnFloor: Bool?
    /// Colours that depend on the finish or the light, by a name of the scene's own.
    public var colours: [String: Tint]?
    public var buttons: [Button]
    public var parts: [Part]

    public init(id: String, name: String, author: String? = nil, version: Int = 1, finishes: [String] = ["Original"], buttons: [Button] = [], parts: [Part] = []) {
        format = Self.newestFormat
        self.id = id
        self.name = name
        self.author = author
        self.version = version
        self.finishes = finishes
        self.buttons = buttons
        self.parts = parts
    }

    // MARK: Buttons and sounds

    public struct Button: Codable, Equatable, Sendable {
        public enum Action: String, Codable, Sendable { case playPause, next, previous, volumeUp, volumeDown, jump, seek, volumeKnob, positionKnob }

        public var does: Action
        /// Either this or `round`.
        public var area: Area?
        public var round: Round?
        /// How round the corners of `area` are.
        public var radius: Double?
        public var depth: Double?
        /// The share of the track that `jump` goes to.
        public var to: Double?
        /// Buttons and parts with the same number belong together, and move together when someone changes the scene.
        public var piece: Int?

        public init(_ does: Action, area: Area? = nil, round: Round? = nil, radius: Double? = nil, depth: Double? = nil, to: Double? = nil) {
            (self.does, self.area, self.round, self.radius, self.depth, self.to) = (does, area, round, radius, depth, to)
        }
    }

    /// The noises the buttons make.
    public struct Sounds: Codable, Equatable, Sendable {
        public enum Noise: String, Codable, Sendable { case key, button, wind, station, needleDown, needleUp }

        /// Any button that has nothing of its own below.
        public var press: Noise
        public var play, pause, skip, jump: [Noise]?
        /// When the position knob is let go.
        public var tune: [Noise]?
    }

    // MARK: Parts

    /// Something on the player that moves or changes. Which of the other values it needs depends on its kind: see `check`.
    public struct Part: Codable, Equatable, Sendable {
        public enum Kind: String, Codable, Sendable, CaseIterable {
            case display, lamp, pulse, film, flare, hand, platter, reel, cone, bar, knob, slider, equaliser, needle, record, label
        }

        /// How it lies on the photograph. A display lies over it without one. What shines, lights it up (`screen`) without
        /// one, which can't be seen where the photograph is bright: there, `normal` is better.
        public enum Blend: String, Codable, Sendable { case screen, multiply, normal }
        public enum Turn: String, Codable, Sendable { case volume, position }

        public var type: Kind
        public var frame: Area?
        public var at: Round?
        public var depth: Double?
        public var blend: Blend?
        /// Whether it belongs to the player's room, and goes when a person's own picture takes the room's place.
        public var room: Bool?
        public var draw: [Drawing]?
        /// The band of the sound, from the bass up, that a `pulse` follows. Without one it follows the drums and the bass.
        public var band: Int?
        /// The film's name: there is a file for each light, such as `fire-day.mov`.
        public var film: String?
        public var strength, squash: Double?
        public var colour: Colour?
        public var turns: Turn?
        /// How far a `slider` goes.
        public var distance: Double?
        public var bars: Int?
        public var spacing, width: Double?
        public var pivot: Place?
        public var length: Double?
        public var channel: Int?
        /// What hides a `record` on its left, and how deep that is.
        public var edge, edgeDepth: Double?
        public var hole: Double?
        /// Where a `hand` points at the start and at the end of the track, in degrees from the top.
        public var from, to: Double?
        /// See `Button.piece`.
        public var piece: Int?

        public init(_ type: Kind, frame: Area? = nil, at: Round? = nil, depth: Double? = nil, blend: Blend? = nil, draw: [Drawing]? = nil) {
            (self.type, self.frame, self.at, self.depth, self.blend, self.draw) = (type, frame, at, depth, blend, draw)
        }
    }

    /// One step in drawing a part. Exactly one of the first group says what it is, and the rest say how.
    public struct Drawing: Codable, Equatable, Sendable {
        public var fill, gradient, glow, cover, grid, clip: Area?
        public var circle: Round?
        /// The line on a knob that shows where it points, above the middle of the knob.
        public var mark: Place?
        /// Tape round a hub, from the radius `from` at the start of the track to `to` at its end.
        public var spool: Place?
        /// May hold `{title:20}` and `{artist:20}`, with how many letters there is room for, `{elapsed}`, `{remaining}`,
        /// `{volume}`, and the digits of a counter: `{minuteTens}`, `{minuteOnes}`, `{secondTens}`, `{secondOnes}`.
        public var text: String?
        /// The name of a picture in the scene, drawn into `area`.
        public var picture: String?
        /// A sign for a button, drawn into `area`.
        public var symbol: Symbol?
        /// Draws `draw` this many times, each moved on by `by`.
        public var times: Int?
        /// How everything after this in the same list lies over what is there.
        public var blend: Blend?

        public enum Blend: String, Codable, Sendable { case normal, multiply, screen, sourceAtop }
        public enum Symbol: String, Codable, Sendable, CaseIterable { case play, pause, playPause, next, previous, plus, minus }
        public enum Font: String, Codable, Sendable, CaseIterable { case display, handwriting, print, printBold }
        public enum Alignment: String, Codable, Sendable { case left, centre, right }

        public var colour: Colour?
        public var stops: [Stop]?
        public var radius: Double?
        /// Whether the corners are as round as they can be.
        public var round: Bool?
        /// How far down the middle of a `glow` is, from 0 to 1.
        public var centre: Double?
        /// Whether a `fill` is only as wide as the share of the track that has played.
        public var grows: Bool?
        /// Draws the cover this many pixels wide, and so out of focus.
        public var soft: Int?
        public var at: Place?
        public var size: Double?
        public var font: Font?
        public var align: Alignment?
        public var glowing: Bool?
        public var every, line: Double?
        public var across, down: Bool?
        public var length, width: Double?
        public var from, to: Double?
        public var area: Area?
        public var by: Place?
        public var draw: [Drawing]?

        public init() {}
    }

    // MARK: Small values

    /// `[x, y, width, height]`
    public struct Area: Codable, Equatable, Sendable {
        public var x, y, width, height: Double

        public init(_ x: Double, _ y: Double, _ width: Double, _ height: Double) { (self.x, self.y, self.width, self.height) = (x, y, width, height) }
        public init(_ rect: CGRect) { self.init(rect.minX, rect.minY, rect.width, rect.height) }
        public init(from decoder: any Decoder) throws {
            let all = try numbers(4, from: decoder)
            self.init(all[0], all[1], all[2], all[3])
        }
        public func encode(to encoder: any Encoder) throws { try write([x, y, width, height], to: encoder) }
        public var rect: CGRect { CGRect(x: x, y: y, width: width, height: height) }
    }

    /// `[x, y, radius]`
    public struct Round: Codable, Equatable, Sendable {
        public var x, y, radius: Double

        public init(_ x: Double, _ y: Double, _ radius: Double) { (self.x, self.y, self.radius) = (x, y, radius) }
        public init(from decoder: any Decoder) throws {
            let all = try numbers(3, from: decoder)
            self.init(all[0], all[1], all[2])
        }
        public func encode(to encoder: any Encoder) throws { try write([x, y, radius], to: encoder) }
        public var rect: CGRect { Pen.box(x, y, radius) }
    }

    /// `[x, y]`
    public struct Place: Codable, Equatable, Sendable {
        public var x, y: Double

        public init(_ x: Double, _ y: Double) { (self.x, self.y) = (x, y) }
        public init(from decoder: any Decoder) throws {
            let all = try numbers(2, from: decoder)
            self.init(all[0], all[1])
        }
        public func encode(to encoder: any Encoder) throws { try write([x, y], to: encoder) }
    }

    /// `"#ff8800"`, `"#ff8800@0.5"` to let half of what is under it through, or the name of one of the scene's `colours`,
    /// also with or without an amount.
    public struct Colour: Codable, Equatable, Sendable {
        /// Six hexadecimal digits, or a name.
        let name: String
        let value: UInt32?
        let alpha: Double?

        public init?(_ text: String) {
            let halves = text.split(separator: "@", omittingEmptySubsequences: false)
            guard (1...2).contains(halves.count), let first = halves.first, !first.isEmpty else { return nil }
            if halves.count == 2 {
                guard let amount = Double(halves[1]), (0...1).contains(amount) else { return nil }
                alpha = amount
            } else {
                alpha = nil
            }
            if first.hasPrefix("#") {
                guard first.count == 7, first.dropFirst().allSatisfy(\.isHexDigit), let number = UInt32(first.dropFirst(), radix: 16) else { return nil }
                value = number
            } else {
                value = nil
            }
            name = String(first)
        }

        public init(from decoder: any Decoder) throws {
            let text = try decoder.singleValueContainer().decode(String.self)
            guard let colour = Self(text) else { throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "“\(text.prefix(40))” is not a colour")) }
            self = colour
        }

        public func encode(to encoder: any Encoder) throws {
            var container = encoder.singleValueContainer()
            try container.encode(name + (alpha.map { "@\($0)" } ?? ""))
        }
    }

    /// A colour for each finish, `["#…", "#…"]`, or for each light, `{"day": "#…", "dusk": "#…", "night": "#…"}`.
    public enum Tint: Codable, Equatable, Sendable {
        case finishes([Colour]), lights([String: Colour])

        public init(from decoder: any Decoder) throws {
            let container = try decoder.singleValueContainer()
            if let list = try? container.decode([Colour].self) { self = .finishes(list) } else { self = .lights(try container.decode([String: Colour].self)) }
        }

        public func encode(to encoder: any Encoder) throws {
            var container = encoder.singleValueContainer()
            switch self {
            case .finishes(let list): try container.encode(list)
            case .lights(let list): try container.encode(list)
            }
        }
    }

    /// `[0.4, "#ff7a1a"]`: a colour, and how far along a gradient it is.
    public struct Stop: Codable, Equatable, Sendable {
        public var at: Double
        public var colour: Colour

        public init(_ at: Double, _ colour: Colour) { (self.at, self.colour) = (at, colour) }

        public init(from decoder: any Decoder) throws {
            var container = try decoder.unkeyedContainer()
            at = try container.decode(Double.self)
            colour = try container.decode(Colour.self)
        }

        public func encode(to encoder: any Encoder) throws {
            var container = encoder.unkeyedContainer()
            try container.encode(at)
            try container.encode(colour)
        }
    }
}

private func numbers(_ count: Int, from decoder: any Decoder) throws -> [Double] {
    let all = try decoder.singleValueContainer().decode([Double].self)
    guard all.count == count else { throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "\(count) numbers are needed here, not \(all.count)")) }
    return all
}

private func write(_ numbers: [Double], to encoder: any Encoder) throws {
    var container = encoder.singleValueContainer()
    try container.encode(numbers)
}

// MARK: - Text that changes

extension SceneFile {
    /// Text with what is playing in it, taken apart once so that it can be put together many times a second.
    struct Template: Sendable {
        enum Piece: Equatable, Sendable {
            case plain(String), title(Int), artist(Int), elapsed, remaining, volume, digit(Int)
        }

        let pieces: [Piece]

        /// Nil if something in braces is not known.
        init?(_ text: String) {
            var pieces: [Piece] = [], rest = text[...]
            while let open = rest.firstIndex(of: "{") {
                guard let close = rest[open...].firstIndex(of: "}") else { return nil }
                if open > rest.startIndex { pieces.append(.plain(String(rest[..<open]))) }
                let words = rest[rest.index(after: open)..<close].split(separator: ":", omittingEmptySubsequences: false)
                switch (words.first, words.count) {
                case ("elapsed", 1): pieces.append(.elapsed)
                case ("remaining", 1): pieces.append(.remaining)
                case ("volume", 1): pieces.append(.volume)
                case ("minuteTens", 1): pieces.append(.digit(600))
                case ("minuteOnes", 1): pieces.append(.digit(60))
                case ("secondTens", 1): pieces.append(.digit(10))
                case ("secondOnes", 1): pieces.append(.digit(1))
                case ("title", 2), ("artist", 2):
                    guard let letters = Int(words[1]), (1...80).contains(letters) else { return nil }
                    pieces.append(words[0] == "title" ? .title(letters) : .artist(letters))
                default: return nil
                }
                rest = rest[rest.index(after: close)...]
            }
            if !rest.isEmpty { pieces.append(.plain(String(rest))) }
            self.pieces = pieces
        }

        var changes: Bool { pieces.contains { if case .plain = $0 { false } else { true } } }

        func text(at moment: Moment?) -> String {
            pieces.map { piece in
                if case .plain(let text) = piece { return text }
                guard let moment else { return "" }
                switch piece {
                case .plain(let text): return text
                case .title(let letters): return moment.title(letters)
                case .artist(let letters): return moment.artist(letters)
                case .elapsed: return moment.elapsed
                case .remaining: return moment.remaining
                case .volume: return "\(Int((moment.playback.volume * 100).rounded()))"
                case .digit(let unit):
                    let whole = max(0, Int(moment.position))
                    return "\(unit == 10 ? whole % 60 / 10 : whole / unit % 10)"
                }
            }.joined()
        }
    }
}
