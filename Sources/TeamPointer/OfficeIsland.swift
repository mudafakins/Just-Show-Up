import Foundation

// The office's other look: an original little beach house alone on a tropical island.
// It uses the same floor plan (OfficePlan), so people on either look see each other in
// the same places; only the pictures differ.

/// What the sky is doing at an hour of the day.
struct IslandSky: Equatable {
    var top: Int, bottom: Int, sea: Int
    /// A wash of colour over everything outdoors.
    var tint: Int, tintAmount: Double
    /// 0 by day, 1 at night.
    var night: Double

    private static let hours: [(Double, IslandSky)] = {
        let night = IslandSky(top: 0x22327c, bottom: 0x4d6bb4, sea: 0x2f62a0, tint: 0x0a1038, tintAmount: 0.42, night: 1)
        let morning = IslandSky(top: 0x86c5ee, bottom: 0xffd9b8, sea: 0x53bfd0, tint: 0xffa070, tintAmount: 0.12, night: 0)
        let day = IslandSky(top: 0x55b8f0, bottom: 0xc4eefa, sea: 0x35b9cc, tint: 0xffffff, tintAmount: 0, night: 0)
        let sunset = IslandSky(top: 0x7d5fb0, bottom: 0xffa56b, sea: 0x5a8fb8, tint: 0xff6a3c, tintAmount: 0.17, night: 0.25)
        return [(0, night), (5, night), (6.5, morning), (8.5, day), (16.5, day), (18.5, sunset), (20, night), (24, night)]
    }()

    static func at(hour: Double) -> IslandSky {
        let h = min(24, max(0, hour)), i = max(1, hours.firstIndex { $0.0 >= h } ?? 1)
        let (h0, a) = hours[i - 1], (h1, b) = hours[i], t = (h - h0) / (h1 - h0)
        func m(_ x: Double, _ y: Double) -> Double { x + (y - x) * t }
        return IslandSky(top: Pixmap.mix(a.top, b.top, t), bottom: Pixmap.mix(a.bottom, b.bottom, t), sea: Pixmap.mix(a.sea, b.sea, t),
                         tint: Pixmap.mix(a.tint, b.tint, t), tintAmount: m(a.tintAmount, b.tintAmount), night: m(a.night, b.night))
    }
}

@MainActor
enum IslandScenery {
    /// The picture is bigger than the floor plan: sky above, sea and sand around.
    static let width = 624, height = 432, left = 32, top = 44
    private static let ink = 0x2a1a24
    private static let wood = 0x9a6238, woodDark = 0x6e4228, woodLight = 0xc98f56
    struct Theme { let wall: Int, floor: Int, rug: Int, accent: Int }
    static let themes = [
        Theme(wall: 0xf09a84, floor: 0xd3a06a, rug: 0xd9604f, accent: 0xffb3a1),
        Theme(wall: 0x8fd0b4, floor: 0xcb9a68, rug: 0x3f9c86, accent: 0x9ff0d0),
        Theme(wall: 0xf4d27a, floor: 0xd6a466, rug: 0xe09a3a, accent: 0xffe08a),
    ]

    /// The beach: snow at Christmas, sand otherwise.
    private static let beach = OfficeChristmas.isOn
        ? (ground: 0xe9f1fc, wet: 0xbdd2ea, light: 0xffffff, dark: 0xcfdef1, shade: 0x5f7fb4, words: 0x9db6d6, damp: 0x9fbcdc)
        : (ground: 0xf2d79c, wet: 0xd9b679, light: 0xffedc2, dark: 0xdcbc80, shade: 0x8a5a3a, words: 0xc9a566, damp: 0xc4a068)

    /// Where the sand ends at the bottom, for a column of the picture.
    static func shoreLine(_ x: Int) -> Int { shore(min(width - 1, max(0, x))) }
    private static func shore(_ x: Int) -> Int {
        let d = abs(Double(x) - 312) / 312
        return 408 - Int(50 * pow(d, 14))
    }

    /// Where the sand begins down the sides of the house.
    private static func backShore(_ x: Int) -> Int {
        let edge = Double(min(x, width - 1 - x))
        return 214 - Int(edge * 1.3)
    }

    // MARK: Painted once for each time of day

    /// Sky, sea, sand and the rooms, without the roof.
    static func ground(_ sky: IslandSky) -> Pixmap {
        let m = Pixmap(width, height)
        for y in 0 ..< 74 { m.rect(0, y, width, 1, Pixmap.mix(sky.top, sky.bottom, Double(y) / 74)) }
        for y in 74 ..< height { m.rect(0, y, width, 1, Pixmap.mix(Pixmap.mix(sky.sea, 0x0a3a6a, 0.35), sky.sea, min(1, Double(y - 74) / 130))) }
        m.rect(0, 74, width, 1, Pixmap.mix(sky.bottom, 0xffffff, 0.4))
        // Sun by day, moon by night
        if sky.night < 0.6 {
            m.ellipse(46, 24, 13, 13, 0xfff3c0, 0.35); m.ellipse(46, 24, 9, 9, Pixmap.mix(0xfff0a8, 0xff9a5c, min(1, sky.tintAmount * 5)))
        } else {
            m.ellipse(580, 22, 8, 8, 0xf6f2d8); m.ellipse(577, 20, 2, 2, 0xd9d3b4); m.ellipse(583, 25, 1, 1, 0xd9d3b4)
        }
        // The island
        for x in 0 ..< width {
            let from = x < 34 || x > width - 35 ? backShore(x) : 214, to = shore(x)
            m.rect(x, from, 1, to - from, beach.ground)
            m.rect(x, from, 1, 3, 0xffffff, 0.7)
            m.rect(x, to - 9, 1, 9, beach.wet)
        }
        // Speckles, shells and tufts of grass
        for i in 0 ..< 330 {
            let x = (i * 197 + 31) % width, y = 306 + (i * 89) % 92
            if y < shore(x) - 10 { m.rect(x, y, 2, 1, i % 3 == 0 ? beach.light : beach.dark) }
        }
        if OfficeChristmas.isOn { // drifts
            for (x, y, r) in [(70, 352, 30), (250, 344, 24), (330, 392, 40), (430, 352, 26), (590, 330, 22), (170, 396, 30), (520, 394, 34)] { m.ellipse(x, y + 1, r, 4, beach.dark); m.ellipse(x - 1, y - 1, r - 1, 4, 0xf8fbff) }
        }
        for (x, y) in OfficeChristmas.isOn ? [] : [(150, 388), (424, 380), (268, 394), (560, 372)] { m.soft(x, y, 5, 4, 0xffffff); m.rect(x + 1, y + 1, 1, 2, 0xf2a3a0); m.rect(x + 3, y + 1, 1, 2, 0xf2a3a0) }
        for (x, y) in [(12, 344), (604, 350), (10, 262), (610, 272)] { for k in 0 ..< 4 { m.rect(x + k * 3 - 4, y - 4 - k % 2 * 3, 1, 5 + k % 2 * 3, 0x4f9d55) } }

        m.originX = left; m.originY = top
        // Shade under the eaves and round the house
        m.rect(-2, 262, 564, 5, beach.shade, 0.35)
        for room in 1 ... 3 { paintRoom(m, room, sky) }
        for post in 0 ... 3 {
            let x = post * 185
            m.rect(x, 0, 5, OfficePlan.floorEnd, ink); m.rect(x + 1, 0, 3, OfficePlan.floorEnd, wood); m.rect(x + 1, 0, 1, OfficePlan.floorEnd, woodLight)
        }
        m.text("BEACH", 334, 346, beach.words)
        m.originX = 0; m.originY = 0
        return m
    }

    private static func paintRoom(_ m: Pixmap, _ room: Int, _ sky: IslandSky) {
        let t = themes[room - 1], x = OfficePlan.left(room), w = OfficePlan.roomWidth, wall = OfficePlan.wallHeight
        // Plank floor
        let deep = OfficePlan.floorEnd - wall, seam = Pixmap.mix(t.floor, 0x6a3c22, 0.22)
        for c in 0 ..< 15 {
            let bx = x + c * 12
            m.rect(bx, wall, 12, deep, [t.floor, Pixmap.mix(t.floor, 0x7a4a2a, 0.07), Pixmap.mix(t.floor, 0xfff0d0, 0.1)][(c * 5 + room) % 3])
            m.rect(bx, wall, 1, deep, seam)
            let joint = wall + 30 + (c * 71 + room * 17) % 150
            m.rect(bx, joint, 12, 1, seam); m.rect(bx + 3, joint - 3, 1, 1, seam); m.rect(bx + 9, joint + 3, 1, 1, seam)
            m.rect(bx + 4 + c % 4, wall + (c * 43) % 170, 1, 14, seam, 0.5)
        }
        m.rect(x, wall, w, 6, 0x3a1a10, 0.28); m.rect(x, wall, 3, OfficePlan.floorEnd - wall, 0x3a1a10, 0.2)
        // Round woven rug
        m.ellipse(x + 90, 222, 34, 13, Pixmap.mix(t.rug, 0x3a1a10, 0.35))
        for (i, c) in [t.rug, 0xfff0d0, t.rug, 0xfff0d0].enumerated() { m.ellipse(x + 90, 221, 32 - i * 8, 12 - i * 3, c) }
        // Light through the round window
        for row in 0 ..< 90 {
            let half = 19 + row / 9
            m.rect(x + 40 + row / 3 - half, wall + row, half * 2, 1, 0xfff2c0, 0.16 * (1 - sky.night) * (1 - Double(row) / 90))
        }

        // Painted board wall
        m.rect(x, 0, w, wall, t.wall)
        for i in stride(from: 0, to: w, by: 15) { m.rect(x + i, 4, 1, wall - 9, 0x5a2a20, 0.13); m.rect(x + i + 1, 4, 1, wall - 9, 0xffffff, 0.12) }
        m.rect(x, 0, w, 3, woodDark); m.rect(x, 3, w, 3, 0x5a2a20, 0.2)
        m.rect(x, wall - 6, w, 6, 0xfff4e0); m.rect(x, wall - 1, w, 1, ink)

        // Round window, looking out to sea
        m.ellipse(x + 40, 29, 21, 21, ink); m.ellipse(x + 40, 29, 20, 20, 0xfff4e0); m.ellipse(x + 40, 29, 17, 17, ink)
        for dy in -16 ... 16 {
            let half = Int((16.0 * 16 - Double(dy * dy)).squareRoot())
            let c = dy < 3 ? Pixmap.mix(sky.top, sky.bottom, Double(dy + 16) / 19) : Pixmap.mix(sky.sea, 0x0a3a6a, 0.2 - Double(dy) / 100)
            m.rect(x + 40 - half, 29 + dy, half * 2, 1, c)
        }
        m.rect(x + 28, 36, 7, 1, 0xffffff, 0.6); m.rect(x + 44, 39, 8, 1, 0xffffff, 0.6)
        if room == 2 { m.rect(x + 42, 24, 1, 8, 0xffffff); m.rect(x + 38, 25, 4, 6, 0xffffff); m.rect(x + 37, 32, 10, 2, 0xd9604f) } // a far sail
        else { m.soft(x + 30 + room * 2, 19, 12, 4, 0xffffff, 0.85) }
        m.rect(x + 39, 13, 2, 33, 0xfff4e0); m.rect(x + 24, 28, 33, 2, 0xfff4e0)

        // Driftwood sign on a rope
        m.rect(x + 80, 5, 1, 5, 0xe9d9b0); m.rect(x + 99, 5, 1, 5, 0xe9d9b0)
        m.soft(x + 74, 9, 32, 12, ink); m.soft(x + 75, 10, 30, 10, woodLight); m.rect(x + 76, 18, 28, 1, wood)
        m.text("ROOM \(room)", x + 79, 12, 0x4a2a1c)
        // Old television on a wall shelf (its picture is drawn live)
        m.rect(x + 134, 4, 1, 6, ink); m.rect(x + 148, 4, 1, 6, ink); m.rect(x + 130, 3, 5, 1, ink); m.rect(x + 148, 3, 5, 1, ink)
        m.soft(x + 112, 9, 58, 36, ink); m.soft(x + 113, 10, 56, 34, woodDark); m.rect(x + 114, 10, 54, 2, wood)
        m.soft(x + 115, 13, 42, 28, ink)
        m.ellipse(x + 163, 18, 3, 3, 0xe9d9b0); m.ellipse(x + 163, 26, 3, 3, 0xe9d9b0); for k in 0 ..< 3 { m.rect(x + 160, 33 + k * 3, 6, 1, 0x3a2018) }
        m.rect(x + 108, 45, 66, 3, woodLight); m.rect(x + 108, 48, 66, 1, ink, 0.5)
        if OfficeChristmas.isOn { OfficeChristmas.stockings(m, x) }
    }

    /// Sloped tiles with a round attic window: drawn after the clouds, so they pass behind.
    static func roof(_ sky: IslandSky) -> Pixmap {
        let m = Pixmap(width, 50), tile = 0xc9503f, light = 0xe8745a, dark = 0x96362f
        for y in 14 ..< 47 {
            let inset = 108 - (y - 14) * 90 / 32, row = (y - 14) / 6
            m.rect(inset, y, width - inset * 2, 1, (y - 14) % 6 == 5 ? dark : (y - 14) % 6 == 0 ? light : tile)
            for x in stride(from: inset + 4 + row % 2 * 6, to: width - inset - 2, by: 12) { m.rect(x, y, 1, 1, dark) }
        }
        m.rect(104, 12, width - 208, 4, dark); m.rect(104, 11, width - 208, 2, light)
        if OfficeChristmas.isOn { OfficeChristmas.roofSnow(m) }
        m.rect(16, 45, width - 32, 4, 0xfff4e0); m.rect(16, 48, width - 32, 1, ink)
        // Attic
        for y in 0 ..< 12 { m.rect(312 - 8 - y * 2, 3 + y, 16 + y * 4, 1, y % 4 == 3 ? dark : tile) }
        m.rect(288, 15, 48, 28, ink); m.rect(289, 15, 46, 27, 0xfff4e0); m.rect(286, 14, 52, 2, dark)
        m.ellipse(312, 28, 10, 10, ink); m.ellipse(312, 28, 9, 9, woodLight)
        m.ellipse(312, 28, 7, 7, Pixmap.mix(0x9fdcf0, 0xffd873, sky.night)); m.rect(311, 21, 2, 15, woodLight); m.rect(305, 27, 15, 2, woodLight)
        if OfficeChristmas.isOn { OfficeChristmas.attic(m) }
        // A weather vane shaped like a fish
        m.rect(160, 2, 1, 10, ink); m.soft(154, 1, 10, 5, 0xe9d9b0); m.rect(164, 0, 3, 2, 0xe9d9b0); m.rect(164, 4, 3, 2, 0xe9d9b0); m.rect(156, 2, 1, 1, ink)
        return m.outlined(ink)
    }

    // MARK: Furniture, at the same spots as the office's

    struct Prop {
        let picture: Pixmap; let x: Int, top: Int, y: Int
        /// What it's for, if you can click it.
        var use: Use?
        enum Use: Hashable { case drink(Int), coffee(Int), sofa(Int), bed, lamp(Int), fan(Int), hoop(Int), tree(Int), game(OfficeGame, Int), net(Int), music(Int), arcade, relax(OfficeActivity) }
    }

    static let props: [Prop] = {
        var all: [Prop] = []
        for room in 1 ... 3 {
            let x = OfficePlan.left(room)
            for (i, d) in OfficePlan.desks.enumerated() {
                all.append(Prop(picture: table(room, seed: room * 4 + i), x: x + d.0 - 1, top: d.1 - 5, y: d.1 + OfficePlan.deskSize.h))
                for s in [17, 51] { all.append(Prop(picture: cushion(room, s == 17), x: x + d.0 + s - 10, top: d.1 - 11, y: d.1 - 4)) }
            }
            for wx in [x, x + 106] { all.append(Prop(picture: porch(room), x: wx, top: 243, y: 262)) }
            all.append(Prop(picture: room == 1 ? fishTank : room == 2 ? guitar : OfficePlayArt.arcade, x: x + 3, top: 206, y: 243, use: room == 3 ? .arcade : nil))
            all.append(Prop(picture: OfficePlayArt.boombox, x: x + 77, top: 49, y: 85, use: .music(room)))
            all.append(Prop(picture: OfficeGameArt.stand, x: x + 37, top: 50, y: 77, use: .game(.coin, room)))
            all.append(Prop(picture: OfficeGameArt.court, x: x + 115, top: 126, y: 58, use: .game(.tennis, room)))
            all.append(Prop(picture: OfficeGameArt.net, x: x + 138, top: 124, y: 146, use: .net(room)))
            if room == 1 { all.append(Prop(picture: OfficeGameArt.fourTable, x: x + 28, top: 118, y: 149, use: .game(.four, 1))) }
            if room == 2 { all.append(Prop(picture: OfficeGameArt.darts, x: x + 14, top: 108, y: 148, use: .game(.darts, 2))) }
            all.append(Prop(picture: OfficePlayArt.hoop, x: x + 76, top: 21, y: 57, use: .hoop(room)))
            all.append(Prop(picture: coffeeMachine, x: x + 24, top: 206, y: 243, use: .coffee(room)))
            all.append(Prop(picture: jug, x: x + 37, top: 206, y: 243, use: .drink(room)))
            all.append(Prop(picture: OfficePlayArt.lamp, x: x + 1, top: 35, y: 77, use: .lamp(room)))
            all.append(Prop(picture: OfficePlayArt.fan, x: x + 163, top: 35, y: 77, use: .fan(room)))
            if room == 3 {
                all.append(Prop(picture: hammock, x: x + 128, top: 206, y: 244, use: .bed))
                if OfficeChristmas.isOn { all.append(Prop(picture: OfficeChristmas.tree, x: x + 104, top: 205, y: 243, use: .tree(3))) }
            } else {
                all.append(Prop(picture: shells, x: x + 130, top: 206, y: 243)); all.append(OfficeChristmas.isOn ? Prop(picture: OfficeChristmas.tree, x: x + 154, top: 205, y: 244, use: .tree(room)) : Prop(picture: pot, x: x + 153, top: 206, y: 244))
            }
        }
        for (i, s) in OfficePlan.sofas.enumerated() {
            all.append(Prop(picture: OfficeChristmas.capped(parasol(i), 3), x: s.0 + 5, top: s.1 - 24, y: s.1 + 15))
            all.append(Prop(picture: deckChairs(i), x: s.0 - 3, top: s.1 - 6, y: s.1 + 17, use: .sofa(i)))
        }
        all.append(Prop(picture: OfficeRelaxArt.campfire, x: 263, top: 309, y: 327, use: .relax(.fire)))
        for s in OfficeActivity.fire.spots { all.append(Prop(picture: OfficeRelaxArt.log, x: Int(s.x) - 9, top: Int(s.y) - 1, y: Int(s.y))) }
        all.append(Prop(picture: Pixmap(1, 1), x: 500, top: 340, y: 343, use: .relax(.castle)))
        all.append(Prop(picture: OfficePlayArt.boombox, x: 421, top: 255, y: 291, use: .music(0)))
        all.append(Prop(picture: boards, x: 484, top: 256, y: 293))
        if OfficeChristmas.isOn { all.append(Prop(picture: OfficeChristmas.snowman, x: 114, top: 262, y: 297)) }
        all.append(Prop(picture: OfficeChristmas.capped(drinks, 3), x: 0, top: 252, y: 297, use: .drink(0)))
        all.append(Prop(picture: OfficeChristmas.capped(coolBox, 1), x: 512, top: 262, y: 297))
        all.append(Prop(picture: OfficeChristmas.capped(palm(false), 1), x: -34, top: 74, y: 300))
        all.append(Prop(picture: OfficeChristmas.capped(palm(true), 1), x: 534, top: 88, y: 312))
        return all.sorted { $0.y < $1.y }
    }()

    private static func made(_ w: Int, _ h: Int, _ draw: (Pixmap) -> Void) -> Pixmap {
        let m = Pixmap(w, h)
        draw(m)
        return m.outlined(ink)
    }

    private static func table(_ room: Int, seed: Int) -> Pixmap {
        made(70, 38) { m in
            // Straw mat, short legs, thick top
            m.rect(2, 26, 66, 10, 0xe3c886); m.rect(2, 26, 66, 2, 0xb99a5c); m.rect(2, 34, 66, 2, themes[room - 1].rug)
            for x in stride(from: 6, to: 66, by: 6) { m.rect(x, 28, 1, 6, 0xcdb070) }
            m.rect(6, 21, 5, 9, 0x5f3722); m.rect(59, 21, 5, 9, 0x5f3722)
            m.soft(1, 6, 68, 17, 0xa5673c); m.rect(3, 6, 64, 2, 0xc98a58); m.rect(1, 19, 68, 4, 0x7d4a2b); m.rect(10, 13, 14, 1, 0x935a34); m.rect(40, 10, 18, 1, 0x935a34)
            for (i, x) in [18, 52].enumerated() {
                m.soft(x - 8, 8, 16, 10, 0x3d4263); m.soft(x - 7, 8, 14, 8, 0x8f98c0); m.rect(x - 6, 8, 12, 1, 0xbcc4e4); m.rect(x - 1, 11, 2, 2, 0xffffff)
                m.rect(x - 9, 17, 18, 1, 0x2d3150)
                switch (seed + i * 3) % 5 {
                case 0: m.soft(x + 10, 9, 6, 7, 0x8a5a34); m.rect(x + 11, 9, 4, 2, 0xfff4e0); m.rect(x + 13, 5, 1, 4, 0xe05a4f) // coconut drink
                case 1: m.rect(x - 15, 9, 6, 8, 0xfff6e0); m.rect(x - 14, 11, 4, 1, 0xa9a5b8); m.rect(x - 14, 13, 3, 1, 0xa9a5b8)
                case 2: m.soft(x + 9, 9, 7, 7, 0x58b368); m.rect(x + 10, 11, 5, 3, 0xe8505b); m.rect(x + 11, 12, 1, 1, ink); m.rect(x + 13, 12, 1, 1, ink) // watermelon
                case 3: m.rect(x - 15, 12, 6, 4, 0xffffff); m.soft(x - 15, 9, 6, 4, 0xffb0c4); m.rect(x - 13, 8, 2, 1, 0xe05a4f) // shaved ice
                default: m.ellipse(x + 12, 13, 3, 3, 0xffa63d); m.rect(x + 12, 9, 2, 1, 0x4f9d55)
                }
            }
        }
    }

    private static func cushion(_ room: Int, _ first: Bool) -> Pixmap {
        let c = first ? themes[room - 1].rug : 0x5b86c9
        return made(20, 14) { m in
            m.soft(1, 3, 18, 9, Pixmap.mix(c, 0x201030, 0.25)); m.soft(1, 2, 18, 7, c); m.rect(4, 3, 9, 1, Pixmap.mix(c, 0xffffff, 0.4)); m.rect(9, 5, 2, 1, Pixmap.mix(c, 0x201030, 0.4))
        }
    }

    private static func porch(_ room: Int) -> Pixmap {
        let m = Pixmap(74, 19), c = themes[room - 1].wall
        m.rect(0, 0, 74, 19, ink); m.rect(0, 1, 74, 4, 0xfff4e0); m.rect(0, 6, 74, 12, Pixmap.mix(c, 0x5a2a20, 0.14))
        for x in stride(from: 0, to: 74, by: 9) { m.rect(x, 6, 1, 12, 0x5a2a20, 0.35) }
        m.rect(0, 6, 74, 2, 0x5a2a20, 0.25); m.rect(0, 16, 74, 2, 0x5a2a20, 0.3)
        if OfficeChristmas.isOn { OfficeChristmas.wreath(m, 37, 11, 5, 14) }
        return m
    }

    private static func fronds(_ m: Pixmap, _ cx: Int, _ cy: Int, _ length: Int) {
        for (n, a) in [-2.9, -0.25, -2.35, -0.8, 2.85, 0.3, -1.6].enumerated() {
            for i in 0 ..< length {
                let d = Double(i), x = cx + Int(cos(a) * d), y = cy + Int(sin(a) * d * 0.75 + d * d * 0.55 / Double(length))
                let thick = max(1, 4 - i * 4 / length)
                m.rect(x, y, 2, thick, n % 2 == 0 ? 0x3f9a58 : 0x55b865)
                if i % 4 == 1 { m.rect(x, y + thick, 1, 2, 0x2f7d4a) }
                if i % 3 == 0 { m.rect(x, y, 1, 1, 0x9be08a) }
            }
        }
    }

    private static func palm(_ right: Bool) -> Pixmap {
        let m = made(58, 226) { m in
            for y in 0 ..< 190 {
                let x = 16 + Int(9 * sin(Double(y) / 190 * 1.7))
                m.rect(x, 34 + y, 7 + y / 60, 1, y % 9 < 2 ? 0x8a5a34 : 0xb98050); m.rect(x, 34 + y, 2, 1, 0xd3a06a)
            }
            fronds(m, 20, 30, 27)
            m.ellipse(17, 36, 3, 3, 0x7a4a2a); m.ellipse(24, 37, 3, 3, 0x8a5a34)
        }
        guard right else { return m }
        let flipped = Pixmap(58, 226)
        flipped.blit(m, 0, 0, flipped: true)
        return flipped
    }

    private static let pot = made(24, 40) { m in
        fronds(m, 12, 16, 11); m.rect(11, 16, 2, 13, 0x8a5a34)
        m.rect(6, 27, 12, 10, 0x4b8fbf); m.rect(6, 27, 12, 2, 0x8cc7e8); m.rect(6, 32, 12, 1, 0xfff4e0)
    }

    private static let fishTank = made(24, 39) { m in
        m.rect(2, 25, 20, 12, 0x8a5a34); m.rect(2, 25, 20, 2, 0xc98f56); m.rect(11, 28, 2, 9, 0x6e4228)
        m.rect(2, 10, 20, 15, 0x7fd4e8); m.rect(2, 10, 20, 2, 0xe2f8ff); m.rect(2, 22, 20, 3, 0xf2d79c)
        m.rect(6, 15, 4, 3, 0xff8a3d); m.rect(5, 15, 1, 3, 0xffb46b); m.rect(14, 18, 4, 2, 0xffd84d); m.rect(17, 13, 1, 9, 0x3f9a58); m.rect(8, 19, 1, 3, 0x3f9a58)
    }

    /// A glass water jug with lemon slices, on a stool: 14 × 39, like the coffee machine beside it.
    private static let jug = made(14, 39) { m in
        m.soft(2, 6, 10, 18, 0xd8f3ff); m.rect(3, 11, 8, 12, 0x7fd0f0); m.rect(4, 8, 1, 12, 0xffffff); m.rect(3, 4, 8, 3, 0xc98f56)
        m.soft(6, 12, 4, 4, 0xffe066); m.soft(3, 17, 4, 4, 0xffe066); m.rect(6, 23, 2, 3, 0xc4d2dc)
        m.rect(1, 26, 12, 3, 0xc98f56); m.rect(2, 29, 3, 8, 0x8a5a34); m.rect(9, 29, 3, 8, 0x8a5a34)
    }

    /// Beans on top, a cup under the spout, on a cupboard.
    private static let coffeeMachine = made(14, 39) { m in
        m.rect(3, 2, 8, 5, 0xd8f3ff); m.rect(3, 4, 8, 3, 0x6e4228); m.rect(4, 4, 1, 1, 0x9a6238); m.rect(8, 5, 1, 1, 0x9a6238)
        m.soft(1, 7, 12, 17, 0xd9484f); m.rect(2, 7, 10, 1, 0xff8a86); m.rect(3, 9, 5, 2, 0x22284a); m.rect(10, 9, 1, 2, 0x7dffb0)
        m.rect(3, 13, 8, 9, 0x3a2430); m.rect(6, 13, 2, 3, 0xc4d2dc); m.rect(5, 18, 4, 4, 0xfff4e0); m.rect(1, 22, 12, 2, 0x8c99b8)
        m.rect(1, 25, 12, 12, 0x8a5a34); m.rect(1, 25, 12, 2, 0xc98f56); m.rect(3, 29, 8, 6, 0x6e4228); m.rect(7, 31, 1, 2, 0xe9d9b0)
    }

    /// A small guitar leaning on its stand.
    private static let guitar = made(24, 39) { m in
        m.rect(10, 3, 5, 4, 0x6e4228); m.rect(11, 7, 3, 14, 0x8a5a34); m.ellipse(12, 22, 6, 4, 0xd98a3d); m.ellipse(12, 29, 8, 6, 0xd98a3d); m.ellipse(12, 27, 3, 2, 0x4a2a1c)
        m.rect(12, 7, 1, 25, 0xfff4e0); m.rect(9, 32, 7, 1, 0x4a2a1c); m.rect(5, 35, 3, 2, 0x4a2a1c); m.rect(16, 35, 3, 2, 0x4a2a1c)
    }

    private static let boards = made(24, 39) { m in
        for (x, c, s) in [(2, 0xe8505b, 0xfff4e0), (9, 0x3fb0c8, 0xffe08a), (16, 0xffc24d, 0xe8505b)] {
            m.rect(x + 2, 3, 2, 1, c); m.rect(x + 1, 4, 4, 2, c); m.rect(x, 6, 6, 27, c); m.rect(x + 1, 33, 4, 3, c); m.rect(x + 3, 5, 1, 30, s)
        }
    }

    private static let shells = made(24, 39) { m in
        m.rect(2, 8, 20, 29, 0x8a5a34); m.rect(2, 8, 20, 2, 0xc98f56)
        for y in [12, 20, 28] { m.rect(4, y, 16, 7, 0x5f3722) }
        m.soft(5, 14, 5, 5, 0xffb3a1); m.rect(7, 15, 1, 3, 0xe8745a); m.rect(13, 13, 4, 6, 0xfff4e0); m.rect(14, 12, 2, 1, 0xfff4e0)
        m.rect(5, 23, 3, 4, 0xe8505b); m.rect(9, 22, 3, 5, 0x3fb0c8); m.rect(13, 23, 5, 4, 0xffd873)
        m.soft(6, 30, 6, 5, 0x9ff0d0); m.rect(14, 30, 4, 5, 0xc98f56)
    }

    private static let hammock = made(52, 40) { m in
        m.rect(3, 6, 4, 31, 0x8a5a34); m.rect(45, 6, 4, 31, 0x8a5a34); m.rect(3, 6, 1, 31, 0xc98f56); m.rect(45, 6, 1, 31, 0xc98f56)
        for x in 7 ..< 45 {
            let d = Double(x - 26) / 19, y = 28 - Int(14 * d * d)
            m.rect(x, y - (abs(d) > 0.75 ? 0 : 5), 1, abs(d) > 0.75 ? 1 : 9, x / 4 % 2 == 0 ? 0x3fb0c8 : 0xfff4e0)
        }
        m.soft(13, 16, 9, 6, 0xffd873)
    }

    private static func parasol(_ n: Int) -> Pixmap {
        let a = n == 0 ? 0xe8505b : 0x3fa0c8
        return made(56, 42) { m in
            m.rect(27, 12, 2, 28, 0xe9d9b0)
            for y in 0 ..< 14 {
                let half = Int(26 * (1 - pow(Double(13 - y) / 14, 2)).squareRoot())
                for x in -half ..< half { m.rect(28 + x, 3 + y, 1, 1, (x * 14 / max(1, half) + 14) / 4 % 2 == 0 ? a : 0xfff4e0) }
            }
            m.rect(27, 1, 2, 2, a)
        }
    }

    private static func deckChairs(_ n: Int) -> Pixmap {
        made(72, 30) { m in
            for (i, x) in [5, 27, 49].enumerated() {
                let c = [0xffb347, 0x4fb8a0, 0xf27a86, 0x5b9fd9][(i + n * 2) % 4]
                m.rect(x, 2, 18, 24, 0xb98050)
                for k in 0 ..< 8 { m.rect(x + 2, 3 + k * 2, 14, 2, k % 2 == 0 ? c : 0xfff4e0) }
                m.rect(x + 1, 17, 16, 6, c); m.rect(x + 1, 21, 16, 2, Pixmap.mix(c, 0x201030, 0.25)); m.rect(x, 24, 3, 4, 0x8a5a34); m.rect(x + 15, 24, 3, 4, 0x8a5a34)
            }
        }
    }

    private static let drinks = made(50, 46) { m in
        m.rect(4, 12, 3, 32, 0x8a5a34); m.rect(42, 12, 3, 32, 0x8a5a34)
        m.rect(3, 28, 43, 5, 0xc98f56); m.rect(5, 33, 39, 11, 0x9a6238); for x in stride(from: 8, to: 44, by: 5) { m.rect(x, 33, 1, 11, 0x6e4228) }
        m.rect(10, 21, 4, 7, 0xff8a3d); m.rect(12, 17, 1, 4, 0xffffff); m.soft(18, 20, 7, 8, 0x58b368); m.rect(29, 19, 3, 9, 0x7fd4e8); m.rect(35, 22, 4, 6, 0xffd873)
        // Thatched roof
        for y in 0 ..< 13 { m.rect(12 - y, 2 + y, 25 + y * 2, 1, y % 4 == 3 ? 0xb58c45 : 0xe0bb6a) }
        for x in stride(from: 1, to: 48, by: 3) { m.rect(x, 14, 2, 3, 0xd1a955) }
    }

    private static let coolBox = made(44, 36) { m in
        m.rect(2, 14, 26, 20, 0x3fa0c8); m.rect(2, 14, 26, 6, 0xfff4e0); m.rect(12, 12, 6, 2, 0xc4d2dc); m.rect(4, 23, 22, 2, 0x7fd0ea); m.rect(13, 20, 4, 3, 0xc4d2dc)
        // A bucket and spade
        m.rect(32, 24, 9, 10, 0xffc24d); m.rect(31, 23, 11, 2, 0xe09a3a); m.rect(38, 14, 1, 10, 0xe9d9b0); m.rect(36, 13, 5, 2, 0xe8505b)
    }

    // MARK: Moving things

    static func clouds(_ m: Pixmap, _ sky: IslandSky, _ t: Double) {
        if sky.night > 0.3 {
            for i in 0 ..< 46 {
                let x = (i * 137 + 11) % width, y = (i * 53 + 3) % 62
                if y > 42, x > left - 4, x < width - left + 4 { continue } // not indoors
                m.rect(x, y, 1, 1, 0xffffff, sky.night * (0.55 + 0.45 * sin(t * 1.6 + Double(i))))
            }
        }
        let c = Pixmap.mix(Pixmap.mix(0xffffff, sky.bottom, 0.25), 0x5a6aa8, sky.night * 0.6)
        for (i, y) in [3, 18, 33].enumerated() {
            let x = Int((t * (3 + Double(i)) + Double(i) * 260).truncatingRemainder(dividingBy: Double(width + 80))) - 60
            m.soft(x, y + 4, 44, 6, c); m.soft(x + 8, y, 16, 8, c); m.soft(x + 20, y + 2, 14, 6, c)
        }
    }

    /// Water drawing up the sand and back, with a jetty and a boat.
    /// `swimmers` are drawn in the water, under the jetty and the boat.
    static func sea(_ m: Pixmap, _ sky: IslandSky, _ t: Double, swimmers: () -> Void = {}) {
        for x in stride(from: 0, to: width, by: 2) {
            let d = Double(x), line = shore(x) - 3 + Int(3.5 * sin(t * 0.9 + d * 0.012) + 1.5 * sin(t * 1.7 + d * 0.05))
            m.rect(x, line - 3, 2, 3, beach.damp, 0.6)
            m.rect(x, line, 2, height - line, sky.sea)
            m.rect(x, line, 2, 2, 0xffffff); m.rect(x, line + 6 + Int(1.5 * sin(t + d * 0.04)), 2, 1, 0xffffff, 0.4)
            if (x / 2 * 7 + Int(t * 2)) % 41 < 5 { m.rect(x, 420 + x / 2 % 3, 2, 1, 0xffffff, 0.35) }
        }
        for i in 0 ..< 7 { // glints beside the house
            let y = 92 + i * 17, s = Int(3 * sin(t + Double(i)))
            m.rect(5 + s + i % 3 * 4, y, 9, 1, 0xffffff, 0.45); m.rect(604 + s - i % 3 * 3, y + 6, 9, 1, 0xffffff, 0.45)
        }
        swimmers()
        // Jetty
        for k in 0 ..< 7 { m.rect(452, 398 + k * 5, 26, 5, ink); m.rect(453, 398 + k * 5, 24, 4, k % 2 == 0 ? woodLight : 0xb98050) }
        // Boat, tugging at its rope
        let y = 410 + Int((1.6 * sin(t * 1.3)).rounded()), x = 536 + Int((1.5 * sin(t * 0.5)).rounded())
        m.rect(477, 409, x - 476, 1, 0xe9d9b0)
        m.soft(x, y, 46, 14, ink); m.rect(x + 2, y + 1, 42, 5, 0xfff4e0); m.rect(x + 3, y + 6, 40, 5, 0xe8505b); m.rect(x + 5, y + 2, 36, 3, 0x8a5a34)
        m.rect(x + 14, y + 1, 4, 4, woodLight); m.rect(x + 28, y + 1, 4, 4, woodLight); m.rect(x + 2, y + 12, 42, 1, 0xffffff, 0.6)
    }

    private static let crab = [["#.......#", "##.o.o.##", ".#######.", "..#####..", ".#.#.#.#."], ["##.....##", ".#.o.o.#.", ".#######.", "..#####..", "#.#...#.#"]]
    private static let turtle = ["....gggg.....", "..ggGgGgg....", ".gGggGggGg.ss", ".ggggggggggso", "..ss....ss..."]
    private static let gull = [["#.....#", ".#...#.", "..###.."], ["..###..", ".#...#.", "#.....#"]]

    /// A crab, a turtle: only decoration, so people walk over their path.
    static func beachAnimals(_ m: Pixmap, _ t: Double) {
        func stamp(_ rows: [String], _ x: Int, _ y: Int, _ flipped: Bool, _ colours: [Character: Int]) {
            for (r, row) in rows.enumerated() { for (k, ch) in row.enumerated() { if let c = colours[ch] { m.rect(x + (flipped ? row.count - 1 - k : k), y + r, 1, 1, c) } } }
        }
        // The crab scuttles, stops, and scuttles on: back and forth along the water.
        let lap = t.truncatingRemainder(dividingBy: 60), way = lap < 30 ? lap : 60 - lap
        let dash = (way / 3).rounded(.down) * 3 + min(1.2, way.truncatingRemainder(dividingBy: 3)) * 2.5
        let moving = way.truncatingRemainder(dividingBy: 3) < 1.2
        let cx = 90 + Int(dash * 11)
        m.rect(cx, 345, 9, 1, beach.shade, 0.3)
        stamp(crab[moving ? Int(t * 10) % 2 : 0], cx, 340, false, ["#": 0xe8503f, "o": 0x2a1a24])
        // The turtle takes its time.
        let slow = t.truncatingRemainder(dividingBy: 240), tx = 330 + Int(slow < 120 ? slow * 0.6 : (240 - slow) * 0.6)
        m.rect(tx, 333, 13, 1, beach.shade, 0.3)
        stamp(turtle, tx, 328, slow >= 120, ["g": 0x4f9d55, "G": 0x8fd07a, "s": 0xb9c97a, "o": 0x2a1a24])
    }

    static func gulls(_ m: Pixmap, _ sky: IslandSky, _ t: Double) {
        guard sky.night < 0.7 else { return }
        for i in 0 ..< 3 {
            let at = (t * 26 + Double(i) * 46).truncatingRemainder(dividingBy: 1500), x = Int(at) - 20
            let y = 9 + i * 7 + Int(4 * sin(t * 0.8 + Double(i)))
            for (r, row) in gull[Int(t * 4 + Double(i)) % 2].enumerated() { for (k, ch) in row.enumerated() where ch == "#" { m.rect(x + k * 2, y + r * 2, 2, 2, r == 1 ? 0xffffff : 0xf4fbff) } }
        }
    }
}
