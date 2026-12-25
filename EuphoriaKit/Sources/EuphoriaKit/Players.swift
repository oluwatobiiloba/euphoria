import CoreGraphics

/// Where the moving parts sit. The numbers follow the models in `Tools/render/scene.js`; those for the first six
/// players come from Shelflife, the sample that Euphoria grew from.
extension PlayerScene {
    func build() {
        switch look.player {
        case .phone: phone()
        case .dial: jogPlayer()
        case .tape: cassettePlayer()
        case .radio: radio()
        case .boom: boombox()
        case .hifi: hiFi()
        case .hearth: firesideRadio()
        case .reel: mainframe()
        case .torch: torchRadio()
        case .trans: transistor()
        case .tele: parlourTelevision()
        case .gram: radiogram()
        }
    }

    private func phone() {
        let screen = CGRect(x: 311, y: 57, width: 178, height: 202)
        func pixels(_ pen: Pen) {
            pen.shape(hex(0x000000, 0.35)) { context in
                for x in stride(from: screen.minX, to: screen.maxX, by: 1.5) { context.addRect(CGRect(x: x, y: screen.minY, width: 0.2, height: screen.height)) }
                for y in stride(from: screen.minY, to: screen.maxY, by: 1.5) { context.addRect(CGRect(x: screen.minX, y: y, width: screen.width, height: 0.2)) }
            }
        }
        display(screen, blend: .screen, key: { [$0.track] }) { pen, now in
            pen.clipped(to: screen, radius: 5) {
                pen.gradient(down: screen, [(0, hex(0x123d5c)), (1, hex(0x0a1f38))])
                pen.fill(CGRect(x: 311, y: 57, width: 178, height: 17), hex(0x1f6d94))
                pen.text("Music", 318, 70, 15, .display, hex(0xe8fbff))
                for bar in 0..<3 { pen.fill(CGRect(x: 462 + bar * 5, y: 65 - bar * 3, width: 3, height: 4 + bar * 3), hex(0xe8fbff)) }
                pen.image(now.artwork, in: CGRect(x: 352, y: 81, width: 96, height: 96), radius: 1)
                pen.fill(CGRect(x: 324, y: 222, width: 152, height: 6), radius: 3, hex(0x2b5d7a))
                pixels(pen)
            }
        }
        display(CGRect(x: 316, y: 180, width: 168, height: 70), key: { [$0.title(19), $0.artist(24), $0.elapsed, $0.remaining] }) { pen, now in
            pen.text(now.title(19), 400, 197, 20, .display, hex(0xffffff), .centre)
            pen.text(now.artist(24), 400, 213, 16, .display, hex(0x8fd3e8), .centre)
            pen.fill(CGRect(x: 324, y: 222, width: 152 * now.progress, height: 6), radius: 3, hex(0xffb35c))
            pen.text(now.elapsed, 324, 245, 16, .display, hex(0xcfeaf5))
            pen.text(now.remaining, 476, 245, 16, .display, hex(0xcfeaf5), .right)
            pen.context.setBlendMode(.sourceAtop) // only over the letters
            pixels(pen)
        }
    }

    private func jogPlayer() {
        let screen = CGRect(x: 179, y: 187, width: 212, height: 212)
        display(screen, blend: .screen, key: { [$0.track] }) { pen, now in
            pen.clipped(to: screen, radius: 27) {
                pen.image(now.artwork, in: screen)
                pen.gradient(down: CGRect(x: 179, y: 290, width: 212, height: 109), [(0, hex(0x000000, 0)), (1, hex(0x000000, 0.85))])
                pen.fill(CGRect(x: 196, y: 388, width: 150, height: 3), radius: 1.5, hex(0x777777))
            }
        }
        display(CGRect(x: 194, y: 340, width: 194, height: 44), key: { [$0.title(18), $0.artist(26)] }) { pen, now in
            pen.text(now.title(18), 196, 360, 21, .printBold, hex(0xffffff))
            pen.text(now.artist(26), 196, 379, 15, .print, hex(0xe9e2da))
        }
        bar(CGRect(x: 196, y: 388, width: 150, height: 3), hex(0xffffff))
        knob(.positionKnob, 545, 292, 84, depth: -0.18) { pen in
            pen.glow(in: Pen.box(545, 216, 6.5), radius: 6.5, centre: 0.35, [(0, hex(0x0b0908)), (0.7, hex(0x3b3734)), (1, hex(0xf4efe8))])
        }
    }

    private func cassettePlayer() {
        cassette(268, 128, 264, depth: 0.1)
        knob(.volumeKnob, 532, 405, 18, depth: -0.16) { $0.knobMark(532, 405, 13, 8, width: 2) }
        lamp(Pen.box(248, 404, 17), depth: -0.02) { $0.glow(in: Pen.box(248, 404, 17), Self.red) }
    }

    private func radio() {
        let poster = CGRect(x: 152, y: 2, width: 216, height: 216).applying(PictureSpace.transform(atDepth: 2.6))
        // Hangs on the wall behind the radio, a little out of focus.
        display(poster.intersection(CGRect(x: -120, y: -60, width: 1040, height: 149)), blend: .multiply, key: { [$0.track] }) { pen, now in
            pen.image(now.artwork.shrunk(to: 90), in: poster)
        }
        let dial = CGRect(x: 446, y: 164, width: 242, height: 148)
        lamp(dial, depth: 0.158) { $0.glow(in: dial, radius: 12, Self.amber) }
        display(CGRect(x: 460, y: 232, width: 214, height: 50), depth: 0.158, key: { [$0.title(21), $0.artist(27)] }) { pen, now in
            pen.text(now.title(21), 567, 252, 21, .printBold, hex(0x3a1406), .centre)
            pen.text(now.artist(27), 567, 274, 16, .print, hex(0x5e2a10), .centre)
        }
        slider(CGRect(x: 462, y: 168, width: 8, height: 138), distance: 206, depth: 0.1) { pen in
            pen.fill(CGRect(x: 466, y: 170, width: 3, height: 136), radius: 1, hex(0x3a2008, 0.35))
            pen.fill(CGRect(x: 463, y: 168, width: 2.6, height: 138), radius: 1.3, hex(0xd4211c))
            pen.fill(CGRect(x: 463.4, y: 168, width: 0.8, height: 138), radius: 0.4, hex(0xff8a7a))
        }
        knob(.volumeKnob, 497, 364, 38, depth: -0.35) { $0.knobMark(497, 364, 24, 11) }
        knob(.positionKnob, 637, 364, 38, depth: -0.35) { $0.knobMark(637, 364, 24, 11) }
        lamp(Pen.box(567, 350, 26), depth: -0.02) { $0.glow(in: Pen.box(567, 350, 26), Self.green) }
    }

    private func boombox() {
        display(CGRect(x: 76, y: 156, width: 266, height: 62), depth: -0.02, key: { [$0.title(24), $0.artist(30)] }) { pen, now in
            pen.text(now.title(24), 84, 183, 29, .display, hex(0xff6a8e), glowing: true)
            pen.text(now.artist(30), 84, 209, 22, .display, hex(0xffd9e2), glowing: true)
        }
        display(CGRect(x: 346, y: 156, width: 84, height: 34), depth: -0.02, key: { [$0.elapsed] }) { pen, now in
            pen.text(now.elapsed, 424, 183, 29, .display, hex(0xff6a8e), .right, glowing: true)
        }
        equaliser(CGRect(x: 444, y: 162, width: 275, height: 52), bars: 14, spacing: 20, barWidth: 15, depth: -0.02) { pen in
            for bar in 0..<14 {
                pen.gradient(down: CGRect(x: 444 + CGFloat(bar) * 20, y: 162, width: 15, height: 52), [(0, hex(0xff4a3a)), (0.35, hex(0xffd23f)), (1, hex(0x3fe07a))])
            }
            for line in 0..<9 { pen.fill(CGRect(x: 440, y: 162 + CGFloat(line) * 6, width: 286, height: 1.8), hex(0x000000)) }
        }
        cone(172, 360, 100, depth: 0.02)
        cone(628, 360, 100, depth: 0.02)
        cassette(306, 262, 188, depth: 0.08)
        knob(.volumeKnob, 90, 256, 20, depth: -0.25) { $0.knobMark(90, 256, 14, 8, width: 2) }
        knob(.positionKnob, 710, 256, 20, depth: -0.25) { $0.knobMark(710, 256, 14, 8, width: 2) }
        bar(CGRect(x: 290, y: 466, width: 220, height: 5), hex(0xff3f6e))
    }

    private func hiFi() {
        for x: CGFloat in [114, 686] {
            cone(x, 140, 28, depth: -0.01)
            cone(x, 246, 50, depth: -0.01)
            cone(x, 396, 64, depth: -0.01)
        }
        record(458, 131, 29.3, depth: 0.69, edge: CGPoint(x: 440, y: 131).applying(PictureSpace.transform(atDepth: 0.6)).x)
        let sleeve = CGRect(x: 263, y: 43, width: 176, height: 176)
        display(sleeve, depth: 0.6, blend: .multiply, key: { [$0.track] }) { $0.image($1.artwork, in: sleeve) }
        for (channel, x) in [236.0, 346.0].enumerated() {
            let face = CGRect(x: x, y: 238, width: 102, height: 68)
            lamp(face, depth: -0.014) { $0.glow(in: face, radius: 4, Self.amber) }
            needle(face: face, pivot: CGPoint(x: x + 51, y: 318), length: 65, channel: channel, depth: -0.014)
        }
        knob(.volumeKnob, 514, 268, 40, depth: -0.37) { $0.knobMark(514, 268, 28, 13) }
        display(CGRect(x: 240, y: 340, width: 220, height: 54), depth: -0.02, key: { [$0.title(20), $0.artist(24)] }) { pen, now in
            pen.text(now.title(20), 248, 365, 27, .display, hex(0x6ff5e4), glowing: true)
            pen.text(now.artist(24), 248, 387, 21, .display, hex(0x3fb8ac), glowing: true)
        }
        display(CGRect(x: 500, y: 371, width: 58, height: 22), depth: -0.02, key: { [$0.elapsed] }) { pen, now in
            pen.text(now.elapsed, 552, 387, 21, .display, hex(0x3fb8ac), .right, glowing: true)
        }
        equaliser(CGRect(x: 472, y: 346, width: 78, height: 24), bars: 9, spacing: 9, barWidth: 6, depth: -0.02) { pen in
            pen.fill(CGRect(x: 472, y: 346, width: 78, height: 24), hex(0x6ff5e4))
        }
        bar(CGRect(x: 240, y: 429, width: 320, height: 5), hex(0xd4312c))
    }

    private func firesideRadio() {
        film("hearth-fire", in: CGRect(x: 120, y: 372, width: 560, height: 228))
        flare(CGRect(x: 180, y: 384, width: 440, height: 216), strength: 0.22) { pen in
            pen.glow(in: CGRect(x: 180, y: 384, width: 440, height: 216), radius: .infinity, [(0, hex(0xffa040, 0.9)), (0.4, hex(0xff7a1a, 0.4)), (1, hex(0xff5a00, 0))])
        }
        let picture = CGRect(x: 77, y: 151, width: 142, height: 142), dial = CGRect(x: 299, y: 199, width: 202, height: 42)
        display(picture, depth: 1.135, blend: .multiply, key: { [$0.track] }) { $0.image($1.artwork, in: picture) }
        lamp(dial, depth: 0.08) { $0.glow(in: dial.insetBy(dx: -30, dy: -20), Self.amber) }
        display(CGRect(x: 306, y: 214, width: 188, height: 27), depth: 0.075, key: { [$0.title(25), $0.artist(32)] }) { pen, now in
            pen.text(now.title(25), 400, 228, 12.5, .printBold, hex(0x3a1406), .centre)
            pen.text(now.artist(32), 400, 238.5, 9.5, .print, hex(0x5e2a10), .centre)
        }
        slider(CGRect(x: 308, y: 200, width: 6, height: 40), distance: 180, depth: 0.06) { pen in
            pen.fill(CGRect(x: 311, y: 201, width: 1.8, height: 39), radius: 0.9, hex(0x3a2008, 0.35))
            pen.fill(CGRect(x: 309.5, y: 200, width: 1.8, height: 40), radius: 0.9, hex(0xd4211c))
        }
        knob(.volumeKnob, 298, 268, 12, depth: -0.17) { $0.knobMark(298, 268, 9.5, 6, width: 1.8) }
        knob(.positionKnob, 502, 268, 12, depth: -0.17) { $0.knobMark(502, 268, 9.5, 6, width: 1.8) }
    }

    private func mainframe() {
        // The artwork is the label of the left-hand reel. On the right the hub turns, with its three-cornered nut.
        label(246, 334, 50, hole: 12, depth: 0.172)
        reel(538, 334, 37, depth: 0.145)
        // The first lamp is on while music plays. The others follow the sound, from the bass up.
        let lamps: [(CGFloat, UInt32)] = [(326, 0xfff3d0), (352, 0x4dffe0), (378, 0xff6a4a), (404, 0x4dffe0), (430, 0xff6a4a), (456, 0xff4a3a)]
        for (index, (x, colour)) in lamps.enumerated() {
            let face = CGRect(x: x - 10.5, y: 68, width: 21, height: 16), around = face.insetBy(dx: -8, dy: -8)
            let lit: (Pen) -> Void = { pen in
                pen.glow(in: around, radius: 10, [(0, hex(colour, 0.5)), (1, hex(colour, 0))])
                pen.fill(face, radius: 2.4, hex(colour, 0.8))
            }
            if index == 0 { lamp(around, depth: 0.44, lit) } else { pulse(around, depth: 0.44, follows: { $0.bands[index * 3 - 2] }, lit) }
        }
        let play = CGRect(x: 341.5, y: 115.3, width: 21, height: 15.8)
        lamp(play.insetBy(dx: -7, dy: -7), depth: 0.39) { pen in
            pen.glow(in: play.insetBy(dx: -7, dy: -7), radius: 9, [(0, hex(0x5dff9a, 0.45)), (1, hex(0x5dff9a, 0))])
            pen.fill(play, radius: 2.2, hex(0x5dff9a, 0.5))
        }
        pulse(Pen.box(267, 70, 34), depth: 0.45) { pen in // the jewel
            pen.glow(in: Pen.box(267, 70, 34), radius: 34, [(0, hex(0xffd0b0)), (0.3, hex(0xff3a1a)), (0.56, hex(0xff2000, 0.5)), (1, hex(0xff2000, 0))])
        }
        // Minutes on the two dark wheels of the counter, seconds on the two light ones. White paint is only as bright as the room.
        let paint: UInt32 = [.day: 0xf2efe6, .dusk: 0xd6b596, .night: 0x8f7d63][look.light] ?? 0xf2efe6
        display(CGRect(x: 500, y: 62, width: 48, height: 25), depth: 0.462, key: { [$0.elapsed] }) { pen, now in
            let whole = max(0, Int(now.position)), digits = [whole / 600 % 10, whole / 60 % 10, whole % 60 / 10, whole % 10]
            for (index, digit) in digits.enumerated() {
                pen.text("\(digit)", 507 + CGFloat(index) * 11, 80.2, 15, .printBold, index < 2 ? hex(paint) : hex(0x17171a), .centre)
            }
        }
        // The card in its holder, as a line printer would fill it in.
        display(CGRect(x: 282, y: 475, width: 234, height: 33), depth: -0.034, key: { [$0.title(26), $0.artist(34)] }) { pen, now in
            pen.text(now.title(26), 285, 492, 21, .display, hex(0x1f2126))
            pen.text(now.artist(34), 285, 505.5, 15, .display, hex(0x1f2126, 0.75))
        }
        bar(CGRect(x: 284, y: 509.3, width: 230, height: 2.4).applying(PictureSpace.transform(atDepth: -0.035)), hex(0xd4312c))
    }

    private func torchRadio() {
        calendarPicture()
        let ring: UInt32 = [0x39c6ff, 0xff4fa3, 0x4dff9a, 0xff5a2a][look.finish]
        pulse(Pen.box(258, 308, 118), depth: -0.09) { pen in
            pen.glow(in: Pen.box(258, 308, 118), radius: 118, [(0, hex(ring, 0)), (0.7, hex(ring, 0.05)), (0.79, hex(ring, 0.5)), (0.808, hex(0xffffff, 0.95)), (0.83, hex(ring, 0.6)), (1, hex(ring, 0))])
        }
        cone(258, 308, 34, depth: -0.24)
        display(CGRect(x: 424, y: 203, width: 222, height: 58), depth: -0.11, key: { [$0.title(17), $0.artist(16), $0.elapsed] }) { pen, now in
            pen.text(now.title(17), 432, 229, 28, .display, hex(0xff5140), glowing: true)
            pen.text(now.artist(16), 432, 252, 20, .display, hex(0xff8d7a), glowing: true)
            pen.text(now.elapsed, 640, 252, 20, .display, hex(0xff5140), .right, glowing: true)
        }
        slider(CGRect(x: 428, y: 269, width: 8, height: 42), distance: 207, depth: -0.08) { pen in
            pen.fill(CGRect(x: 432.5, y: 271, width: 3, height: 40), radius: 1, hex(0x2a1408, 0.35))
            pen.fill(CGRect(x: 430.2, y: 270, width: 3, height: 40), radius: 1.5, hex(0xe0261c))
        }
        knob(.volumeKnob, 627, 418, 18, depth: -0.22) { $0.knobMark(627, 418, 15, 8, width: 2.4) }
        lamp(Pen.box(577, 418, 34), depth: -0.07) { $0.glow(in: Pen.box(577, 418, 34), radius: 34, [(0, hex(0xffffff)), (0.36, hex(0xf4fbff)), (0.5, hex(0xcfeaff, 0.45)), (1, hex(0xbfe2ff, 0))]) }
    }

    private func transistor() {
        let isNight = look.light == .night // when these knobs are almost black
        calendarPicture()
        display(CGRect(x: 180, y: 391, width: 206, height: 54), key: { [$0.title(24), $0.artist(28)] }) { pen, now in
            pen.text(now.title(24), 188, 415, 24, .handwriting, hex(0x1d2350))
            pen.text(now.artist(28), 188, 436, 18, .handwriting, hex(0x1d2350, 0.85))
        }
        hand(524, 280, 82, depth: -0.12) { pen in
            pen.fill(CGRect(x: 523.8, y: 203, width: 3, height: 44), radius: 1.5, hex(0x2a1408, 0.3))
            pen.fill(CGRect(x: 522.5, y: 202, width: 3, height: 44), radius: 1.5, hex(0xd4211c))
        }
        knob(.positionKnob, 524, 280, 26, depth: -0.32) { $0.knobMark(524, 280, 23, 11, isLight: isNight) }
        knob(.volumeKnob, 602, 378, 17, depth: -0.21) { $0.knobMark(602, 378, 14, 8, width: 2.2, isLight: isNight) }
        lamp(Pen.box(442, 378, 20), depth: -0.09) { $0.glow(in: Pen.box(442, 378, 20), Self.red) }
    }

    private func parlourTelevision() {
        let isNight = look.light == .night // when these knobs are almost black
        let screen = CGRect(x: 199, y: 98, width: 318, height: 242)
        display(screen, depth: 0.3, blend: .screen, key: { [$0.track] }) { pen, now in
            pen.clipped(to: screen, radius: 30) {
                pen.image(now.artwork, in: screen)
                pen.context.setBlendMode(.normal)
                pen.fill(CGRect(x: 199, y: 262, width: 318, height: 66), hex(0x07070c, 0.72))
                pen.fill(CGRect(x: 218, y: 316, width: 280, height: 4), radius: 2, hex(0x5a5a64))
                // Scan lines, and corners a little darker than the middle.
                pen.shape(hex(0x000000, 0.2)) { context in for y in stride(from: screen.minY, to: screen.maxY, by: 2) { context.addRect(CGRect(x: screen.minX, y: y, width: screen.width, height: 0.8)) } }
                pen.glow(in: screen.insetBy(dx: -60, dy: -50), radius: .infinity, [(0, hex(0x000000, 0)), (0.6, hex(0x000000, 0)), (1, hex(0x000000, 0.6))])
            }
        }
        display(CGRect(x: 214, y: 262, width: 212, height: 50), depth: 0.28, key: { [$0.title(21), $0.artist(28)] }) { pen, now in
            pen.text(now.title(21), 218, 286, 20, .printBold, hex(0xffffff))
            pen.text(now.artist(28), 218, 305, 14, .print, hex(0xffd45a))
        }
        equaliser(CGRect(x: 432, y: 272, width: 66, height: 34), bars: 8, spacing: 8.5, barWidth: 6, depth: 0.28) { pen in
            pen.gradient(down: CGRect(x: 432, y: 272, width: 66, height: 34), [(0, hex(0xff5a3a)), (0.5, hex(0xffd23f)), (1, hex(0x4be38a))])
        }
        bar(CGRect(x: 218, y: 316, width: 280, height: 4).applying(PictureSpace.transform(atDepth: 0.3)), hex(0xffd45a))
        display(CGRect(x: 352, y: 416, width: 144, height: 38), depth: -0.12, key: { [$0.elapsed] }) { pen, now in
            pen.text(now.elapsed, 362, 445, 33, .display, hex(0x4be3ff), glowing: true)
            pen.text("VCD", 488, 443, 19, .display, hex(0x4be3ff, 0.8), .right, glowing: true)
        }
        knob(.positionKnob, 590, 104, 24, depth: -0.1) { $0.knobMark(590, 104, 19, 10, isLight: isNight) }
        knob(.volumeKnob, 590, 182, 24, depth: -0.1) { $0.knobMark(590, 182, 19, 10, isLight: isNight) }
    }

    private func radiogram() {
        let sleeve = CGRect(x: 128.5, y: 9, width: 193, height: 193), dial = CGRect(x: 298, y: 229, width: 204, height: 74)
        display(sleeve, depth: 1.77, blend: .multiply, key: { [$0.track] }) { $0.image($1.artwork, in: sleeve) }
        platter(520, 188, 34, squash: 0.224, depth: 1.1)
        lamp(dial, depth: 0.105) { $0.glow(in: dial.insetBy(dx: -30, dy: -20), Self.amber) }
        display(CGRect(x: 302, y: 265, width: 170, height: 36), depth: 0.1, key: { [$0.title(20), $0.artist(26)] }) { pen, now in
            pen.text(now.title(20), 390, 281, 16, .printBold, hex(0x3a1406), .centre)
            pen.text(now.artist(26), 390, 296, 12, .print, hex(0x5e2a10), .centre)
        }
        pulse(Pen.box(486.7, 283, 11), depth: 0.1) { pen in // the magic eye that old radios tune by
            pen.glow(in: Pen.box(486.7, 283, 10), radius: 10, [(0, hex(0xd8ffe0)), (0.4, hex(0x4dff8a)), (1, hex(0x0c8a3a))])
        }
        slider(CGRect(x: 301, y: 230, width: 8, height: 34), distance: 190, depth: 0.08) { pen in
            pen.fill(CGRect(x: 305, y: 231, width: 2.4, height: 32), radius: 1, hex(0x3a2008, 0.35))
            pen.fill(CGRect(x: 303, y: 230, width: 2.4, height: 33), radius: 1.2, hex(0xd4211c))
        }
        knob(.volumeKnob, 316, 358, 20, depth: -0.07) { $0.knobMark(316, 358, 16, 9) }
        knob(.positionKnob, 484, 358, 20, depth: -0.07) { $0.knobMark(484, 358, 16, 9) }
    }

    /// The artwork on the calendar on the parlour wall, a little out of focus.
    private func calendarPicture() {
        guard look.background == nil else { return }
        let picture = CGRect(x: 738.5, y: -13.5, width: 207, height: 165)
        display(picture, depth: 3.16, blend: .multiply, key: { [$0.track] }) { $0.image($1.artwork.shrunk(to: 110), in: picture) }
    }

    /// The tape: a handwritten label, two spools that empty and fill, and their hubs.
    private func cassette(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, depth: CGFloat) {
        let height = width * 0.63, left = x + width * 0.3, right = x + width * 0.7, middle = y + height * 0.55
        display(CGRect(x: x + width * 0.05, y: y + height * 0.07, width: width * 0.9, height: height * 0.32), depth: depth, blend: .multiply, key: { [$0.track] }) { pen, now in
            for line in [0.19, 0.32] { pen.fill(CGRect(x: x + width * 0.24, y: y + height * line - 0.4, width: width * 0.66, height: 0.8), hex(0x6b86a8, 0.7)) }
            pen.image(now.artwork, in: CGRect(x: x + width * 0.075, y: y + height * 0.105, width: height * 0.235, height: height * 0.235), radius: 1)
        }
        display(CGRect(x: x + width * 0.24, y: y + height * 0.07, width: width * 0.68, height: height * 0.32), depth: depth, key: { [$0.title(21), $0.artist(26)] }) { pen, now in
            pen.text(now.title(21), x + width * 0.25, y + height * 0.175, width * 0.075, .handwriting, hex(0x1d2350))
            pen.text(now.artist(26), x + width * 0.25, y + height * 0.305, width * 0.06, .handwriting, hex(0x1d2350))
        }
        let window = CGRect(x: x + width * 0.17, y: middle - height * 0.15, width: width * 0.66, height: height * 0.3)
        display(window, depth: depth + 0.1, blend: .multiply, key: { ["\(Int($0.progress * 200))"] }) { pen, now in
            pen.clipped(to: window, radius: height * 0.15) {
                pen.glow(in: Pen.box(left, middle, width * (0.2 - 0.11 * now.progress)), radius: .infinity, Self.tape)
                pen.glow(in: Pen.box(right, middle, width * (0.09 + 0.11 * now.progress)), radius: .infinity, Self.tape)
            }
        }
        // Photographed at a slightly different depth from the window they show through.
        reel(left, middle, width * 0.055 * 1.02, depth: depth + 0.03)
        reel(right, middle, width * 0.055 * 1.02, depth: depth + 0.03)
    }

    private static let tape: [(CGFloat, CGColor)] = [(0, hex(0x2a1c15)), (0.45, hex(0x4a3327)), (0.7, hex(0x2c1d16)), (1, hex(0x3b281f))]
    private static let green: [(CGFloat, CGColor)] = [(0, hex(0xd8ffe0)), (0.25, hex(0x4dff7a)), (1, hex(0x00ff40, 0))]
    private static let red: [(CGFloat, CGColor)] = [(0, hex(0xffe0d0)), (0.25, hex(0xff3a1a)), (1, hex(0xff2000, 0))]
    private static let amber: [(CGFloat, CGColor)] = [(0, hex(0xff9d2e, 0.55)), (1, hex(0xff7a00, 0))]
}

private extension Pen {
    /// The line on a knob that shows where it points.
    func knobMark(_ x: CGFloat, _ y: CGFloat, _ radius: CGFloat, _ length: CGFloat, width: CGFloat = 2.4, isLight: Bool = false) {
        fill(CGRect(x: x - width / 2 - 0.5, y: y - radius, width: width + 1, height: length), radius: width / 2, hex(0xffffff, 0.35))
        fill(CGRect(x: x - width / 2, y: y - radius, width: width, height: length), radius: width / 2, isLight ? hex(0xf6e3c0, 0.9) : hex(0x140c08, 0.85))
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
