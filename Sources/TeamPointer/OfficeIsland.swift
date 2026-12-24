import Foundation

// How the office looks: an original little beach house on an island, with a graphic design
// studio in it. Room 1 is for working and Room 2 for meeting and relaxing, both in big
// blocks of colour; Room 3 is the beach. Where everything stands is in OfficePlan.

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
    static let width = 624, height = 480, left = 32, top = 44
    private static let ink = 0x2a1a24
    private static let wood = 0x9a6238, woodDark = 0x6e4228, woodLight = 0xc98f56
    struct Theme { let wall: Int, floor: Int, rug: Int, accent: Int }
    static let themes = (OfficeChristmas.isOn ? OfficeCabin.themes : [
        Theme(wall: 0xf7f2e9, floor: 0xe8d5b7, rug: 0xf3ede1, accent: 0x9db592),
        Theme(wall: 0xf7f2e9, floor: 0xe8d5b7, rug: 0xf3ede1, accent: 0xd99a78),
    ]) + [
        Theme(wall: 0xf4d27a, floor: 0xe9f1fc, rug: 0xe09a3a, accent: 0xffe08a),
    ]
    // The rooms: warm white, oak and oatmeal, with sage touches in the studio and clay in the lounge.
    private static let line = 0x5c4a3c, oak = 0xd6b588, oakDark = 0xab8659, oakLight = 0xebd4ae, linen = 0xf3ecdf, oat = 0xddd0b9, stone = 0xbfb9ae, char = 0x4a433d
    private static let sage = 0x93ab87, sageDark = 0x6c8562, clay = 0xcc8765, clayDark = 0xa5644a
    // The boat's and the beach's colours.
    private static let coral = 0xf2543d, cobalt = 0x2f55d4, sun = 0xffc53d, cream = 0xfff4e0, night = 0x1c1a3a

    /// The beach: snow at Christmas, sand otherwise.
    private static let beach = OfficeChristmas.isOn
        ? (ground: 0xe9f1fc, wet: 0xbdd2ea, light: 0xffffff, dark: 0xcfdef1, shade: 0x5f7fb4, words: 0x9db6d6, damp: 0x9fbcdc)
        : (ground: 0xf2d79c, wet: 0xd9b679, light: 0xffedc2, dark: 0xdcbc80, shade: 0x8a5a3a, words: 0xc9a566, damp: 0xc4a068)

    /// Where the sand ends at the bottom, for a column of the picture.
    private static func shore(_ x: Int) -> Int { Int(OfficePlan.shore(Double(x - left))) + top }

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
            let x = (i * 197 + 31) % width, y = 300 + (i * 89) % 118
            if y < shore(x) - 10 { m.rect(x, y, 2, 1, i % 3 == 0 ? beach.light : beach.dark) }
        }
        if OfficeChristmas.isOn { // drifts
            for (x, y, r) in [(60, 346, 26), (196, 312, 22), (150, 404, 34), (440, 372, 26), (590, 320, 20), (326, 412, 40), (556, 366, 22), (400, 396, 20)] { m.ellipse(x, y + 1, r, 4, beach.dark); m.ellipse(x - 1, y - 1, r - 1, 4, 0xf8fbff) }
        }
        for (x, y) in OfficeChristmas.isOn ? [] : [(150, 408), (424, 370), (268, 412), (560, 352)] { m.soft(x, y, 5, 4, 0xffffff); m.rect(x + 1, y + 1, 1, 2, 0xf2a3a0); m.rect(x + 3, y + 1, 1, 2, 0xf2a3a0) }
        for (x, y) in [(12, 344), (604, 330), (10, 262), (610, 272)] { for k in 0 ..< 4 { m.rect(x + k * 3 - 4, y - 4 - k % 2 * 3, 1, 5 + k % 2 * 3, 0x4f9d55) } }

        m.originX = left; m.originY = top
        // Shade under the eaves and round the house
        m.rect(-2, OfficePlan.floorEnd, 564, 5, beach.shade, 0.35)
        for room in OfficePlan.indoors { paintRoom(m, room, sky) }
        // The outer walls, and the one between the rooms with its archway
        func post(_ x: Int, _ w: Int, _ from: Int, _ to: Int) { m.rect(x, from, w, to - from, ink); m.rect(x + 1, from, w - 2, to - from, wood); m.rect(x + 1, from, 1, to - from, woodLight) }
        post(0, 5, 0, OfficePlan.floorEnd); post(555, 5, 0, OfficePlan.floorEnd)
        let arch = OfficePlan.archway
        m.rect(277, arch.from, 6, arch.to - arch.from, Pixmap.mix(themes[0].floor, 0x6a3c22, 0.18))
        post(277, 6, 0, OfficePlan.archway.from); post(277, 6, OfficePlan.archway.to, OfficePlan.floorEnd)
        for y in [OfficePlan.archway.from - 3, OfficePlan.archway.to] { m.soft(274, y, 12, 4, ink); m.rect(275, y + 1, 10, 2, woodLight) }
        paintCourt(m)
        m.originX = 0; m.originY = 0
        return m
    }

    /// Upright oak slats, for one wall in each room.
    private static func slats(_ m: Pixmap, _ x: Int, _ w: Int) {
        m.rect(x, 0, w, OfficePlan.wallHeight, oakDark)
        for i in stride(from: 0, to: w, by: 4) { m.rect(x + i, 0, min(3, w - i), OfficePlan.wallHeight, i % 12 == 0 ? Pixmap.mix(oak, oakLight, 0.35) : oak); m.rect(x + i, 0, 1, OfficePlan.wallHeight, oakLight, 0.6) }
    }

    /// A round paper lantern on a cord: 17 wide.
    private static func lantern(_ m: Pixmap, _ x: Int) {
        m.rect(x, 0, 1, 12, line); m.ellipse(x, 20, 9, 8, line); m.ellipse(x, 20, 8, 7, 0xfff6e0)
        for (dy, half) in [(-4, 6), (0, 7), (4, 6)] { m.rect(x - half, 20 + dy, half * 2, 1, 0xe8d9ba) }
        m.ellipse(x - 1, 19, 3, 2, 0xffffff); m.rect(x - 2, 12, 5, 1, oakDark); m.rect(x - 2, 27, 5, 1, oakDark)
    }

    private static func paintRoom(_ m: Pixmap, _ room: Int, _ sky: IslandSky) {
        if OfficeChristmas.isOn { return OfficeCabin.paint(m, room, sky) }
        let t = themes[room - 1], x = OfficePlan.left(room), w = OfficePlan.roomWidth, wall = OfficePlan.wallHeight, deep = OfficePlan.floorEnd - wall
        // Pale boards
        let seam = Pixmap.mix(t.floor, 0x6a3c22, 0.13)
        for r in 0 ... deep / 12 {
            let y = wall + r * 12, h = min(12, OfficePlan.floorEnd - y)
            m.rect(x, y, w, h, [t.floor, Pixmap.mix(t.floor, 0x7a4a2a, 0.04), Pixmap.mix(t.floor, 0xffffff, 0.14)][(r * 5 + room) % 3])
            m.rect(x, y, w, 1, seam)
            for k in 0 ..< 4 { m.rect(x + (r * 47 + k * 71 + room * 13) % w, y, 1, h, seam) }
        }
        m.rect(x, wall, w, 5, 0x3a1a10, 0.2); m.rect(x, wall, 3, deep, 0x3a1a10, 0.14)
        if room == 1 { studioRug(m, x) } else { loungeRug(m, x) }
        // Light through the window
        let glass = room == 1 ? (from: x + 22, wide: 40) : (from: x + 80, wide: 28)
        for row in 0 ..< 80 { m.rect(glass.from + row / 3, wall + row, glass.wide, 1, 0xfff2c0, 0.2 * (1 - sky.night) * (1 - Double(row) / 80)) }

        // The wall: warm white, with oak slats behind the board (studio) or the dartboard (lounge)
        m.rect(x, 0, w, wall, t.wall); m.rect(x, 0, w, 3, line, 0.25)
        if room == 1 { slats(m, x + 152, 120) } else { slats(m, x, 74) }
        m.rect(x, wall - 5, w, 5, linen); m.rect(x, wall - 5, w, 1, oat); m.rect(x, wall - 1, w, 1, line)
        if room == 1 { studioWall(m, x, sky) } else { loungeWall(m, x, sky) }
        lantern(m, x + (room == 1 ? 261 : 257))

        // The room's name, on a hanging sign
        let sx = x + (room == 1 ? 73 : 77)
        m.rect(sx + 6, 4, 1, 6, line); m.rect(sx + 27, 4, 1, 6, line)
        m.soft(sx, 10, 34, 13, line); m.soft(sx + 1, 11, 32, 11, oakLight)
        m.text("ROOM \(room)", sx + 6, 14, char)

        // The board, framed; what's on it is drawn live
        let b = OfficePlan.board(room)
        m.soft(b.x - 3, b.y - 3, b.w + 6, b.h + 6, line); m.rect(b.x - 2, b.y - 2, b.w + 4, b.h + 4, room == 1 ? linen : oak)
        if room == 2 { m.rect(b.x + 30, b.y + b.h + 2, 34, 3, line); for (i, c) in [clay, linen, stone].enumerated() { m.rect(b.x + 34 + i * 9, b.y + b.h + 1, 6, 2, c) } }
    }

    /// The view: sky and sea, in whatever shape the window is.
    static func view(_ sky: IslandSky, _ y: Int, _ from: Int, _ to: Int) -> Int {
        let line = from + (to - from) * 6 / 10
        return y < line ? Pixmap.mix(sky.top, sky.bottom, Double(y - from) / Double(line - from)) : Pixmap.mix(sky.sea, 0x0a3a6a, 0.25 * Double(to - y) / Double(to - line))
    }

    private static func studioWall(_ m: Pixmap, _ x: Int, _ sky: IslandSky) {
        // A big studio window in oak
        m.rect(x + 18, 10, 48, 44, line); m.rect(x + 19, 11, 46, 42, oak)
        for y in 13 ..< 51 { m.rect(x + 21, y, 42, 1, view(sky, y, 13, 51)) }
        m.soft(x + 26, 18, 13, 4, 0xffffff, 0.85); m.rect(x + 48, 34, 1, 5, 0xffffff); m.rect(x + 45, 35, 3, 3, 0xffffff); m.rect(x + 44, 39, 8, 1, coral) // a far sail
        m.rect(x + 41, 11, 2, 42, oak); m.rect(x + 19, 27, 46, 2, oak); m.rect(x + 16, 53, 52, 3, line); m.rect(x + 17, 53, 50, 2, oakLight)
        // One quiet print: a sun over hills, in a few lines
        m.rect(x + 125, 24, 22, 29, line); m.rect(x + 126, 25, 20, 27, oak); m.rect(x + 127, 26, 18, 25, 0xfffcf5)
        m.ellipse(x + 138, 34, 3, 3, sage)
        for i in 0 ..< 14 { let up = Int(3 * sin(Double(i) / 13 * .pi)); m.rect(x + 129 + i, 43 - up, 1, 1, char); m.rect(x + 129 + i, 46 - up / 2, 1, 1, stone) }
    }

    private static func loungeWall(_ m: Pixmap, _ x: Int, _ sky: IslandSky) {
        // A round window in oak
        m.ellipse(x + 94, 43, 17, 17, line); m.ellipse(x + 94, 43, 16, 16, oak)
        for dy in -13 ... 13 { let half = Int((13.0 * 13 - Double(dy * dy)).squareRoot()); m.rect(x + 94 - half, 43 + dy, half * 2, 1, view(sky, 43 + dy, 30, 57)) }
        m.rect(x + 93, 29, 2, 28, oak); m.rect(x + 80, 42, 28, 2, oak)
    }

    /// Room 1: plain oatmeal with a thin border and a short fringe.
    private static func studioRug(_ m: Pixmap, _ x: Int) {
        let c = themes[0].rug
        m.rect(x + 32, 118, 208, 82, 0x3a1a10, 0.14); m.rect(x + 32, 116, 208, 82, c)
        for y in stride(from: 118, to: 197, by: 3) { m.rect(x + 33, y, 206, 1, oat, 0.45) }
        for (dx, dy, w, h) in [(36, 120, 200, 1), (36, 193, 200, 1), (36, 120, 1, 74), (235, 120, 1, 74)] { m.rect(x + dx, dy, w, h, sage) }
        for i in stride(from: 0, to: 80, by: 4) { m.rect(x + 29, 117 + i, 3, 2, linen); m.rect(x + 240, 117 + i, 3, 2, linen) }
    }

    /// Room 2: the same, round.
    private static func loungeRug(_ m: Pixmap, _ x: Int) {
        m.ellipse(x + 136, 162, 104, 46, 0x3a1a10, 0.14)
        for (rx, ry, c) in [(104, 46, oat), (102, 45, themes[1].rug), (96, 41, clay), (95, 40, themes[1].rug), (60, 25, oat), (59, 24, themes[1].rug)] { m.ellipse(x + 136, 160, rx, ry, c) }
    }

    /// Swept clear of snow, seen from the near end.
    private static func paintCourt(_ m: Pixmap) {
        let from = 272, to = 358, line = 0xffffff
        func half(_ y: Int) -> Int { 42 + (y - from) * 20 / (to - from) }
        for y in from - 6 ..< to + 7 { let h = half(y) + 14; m.rect(280 - h, y, h * 2, 1, Pixmap.mix(beach.dark, 0x4a8f9a, 0.35)) }
        for y in from ..< to { let h = half(y); m.rect(280 - h, y, h * 2, 1, (y - from) / 11 % 2 == 0 ? 0x2f9c8a : 0x37a895); m.rect(280 - h, y, 2, 1, line); m.rect(278 + h, y, 2, 1, line); m.rect(280 - h * 3 / 4, y, 1, 1, line); m.rect(279 + h * 3 / 4, y, 1, 1, line) }
        for y in [from, to - 2] { m.rect(280 - half(y), y, half(y) * 2, y == from ? 1 : 2, line) }
        for y in [290, 332] { m.rect(280 - half(y) * 3 / 4, y, half(y) * 3 / 2, 1, line) }
        m.rect(279, 290, 1, 42, line)
        if OfficeChristmas.isOn { for i in 0 ..< 26 { let y = from - 5 + i * 37 % 97, side = i % 2 == 0 ? 1 : -1; m.ellipse(280 + side * (half(y) + 14 + i % 3), y, 5, 2, 0xf8fbff) } }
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
        enum Use: Hashable { case drink(Int), coffee(Int), sofa(Int), bed, lamp(Int), fan(Int), hoop(Int), tree(Int), game(OfficeGame, Int), net, music(Int), arcade, relax(OfficeActivity), boat, train, hearth, shelf, lowTable }
    }

    static let props: [Prop] = {
        var all: [Prop] = []
        let cabin = OfficeChristmas.isOn
        let floor = OfficePlan.floorEnd, front = floor - 18
        for room in OfficePlan.indoors {
            let x = OfficePlan.left(room)
            for wx in [x, x + 152] { all.append(Prop(picture: cabin ? OfficeCabin.frontWall : frontWall(room), x: wx, top: floor - 19, y: floor)) }
            all.append(Prop(picture: cabin ? OfficeCabin.lamp : OfficePlayArt.lamp, x: x + 1, top: 52, y: 94, use: .lamp(room)))
            all.append(Prop(picture: OfficePlayArt.fan, x: x + 255, top: 52, y: 94, use: .fan(room)))
            all.append(Prop(picture: coffeeMachine, x: x + 3, top: front - 38, y: front, use: .coffee(room)))
            all.append(Prop(picture: jug, x: x + 17, top: front - 38, y: front, use: .drink(room)))
            all.append(Prop(picture: cabin ? OfficeCabin.shelf(room) : shelf(room), x: x + (room == 1 ? 196 : 184), top: front - 38, y: front, use: cabin ? .shelf : nil))
        }
        let x1 = OfficePlan.left(1), x2 = OfficePlan.left(2)
        // Room 1
        all.append(Prop(picture: OfficePlayArt.hoop, x: x1 + 76, top: 38, y: 73, use: .hoop(1)))
        all.append(Prop(picture: cabin ? OfficeCabin.printer : plotter, x: x1 + 20, top: 60, y: 97))
        all.append(Prop(picture: cabin ? OfficeCabin.drawers : cabinets, x: x1 + 138, top: 70, y: 99, use: cabin ? .train : nil))
        all.append(Prop(picture: cabin ? OfficeCabin.sack : olive, x: x1 + 235, top: cabin ? 67 : 57, y: 98))
        let desk = OfficePlan.table
        all.append(Prop(picture: cabin ? OfficeCabin.desk : bigTable, x: x1 + desk.x - 1, top: desk.y - 5, y: desk.y + desk.h))
        for (i, s) in OfficePlan.tableSeats.enumerated() {
            all.append(Prop(picture: cabin ? OfficeCabin.stool(i, back: false) : stool(i % 2 == 0 ? 0xeee5d5 : 0xcfc9be, back: false), x: x1 + s - 10, top: desk.y - 13, y: desk.y - 5))
            all.append(Prop(picture: cabin ? OfficeCabin.stool(i + 1, back: true) : stool(i % 2 == 0 ? 0xcfc9be : 0xeee5d5, back: true), x: x1 + s - 10, top: 171, y: 182))
        }
        all.append(Prop(picture: OfficeGameArt.stand, x: x1 + 61, top: front - 28, y: front - 1, use: .game(.coin, 1)))
        // Room 2
        all.append(Prop(picture: OfficeGameArt.darts, x: x2 + 20, top: 9, y: 73, use: .game(.darts, 2)))
        all.append(Prop(picture: OfficePlayArt.arcade, x: x2 + 74, top: 58, y: 98, use: .arcade))
        for (i, s) in OfficePlan.couches.enumerated() {
            all.append(Prop(picture: cabin ? OfficeCabin.couch(i == 1) : couch(i == 1), x: x2 + s.x - 1, top: s.y - 14, y: s.y + 4))
            all.append(Prop(picture: cabin ? OfficeCabin.couchArm : couchArm(i == 1), x: x2 + s.x - 1, top: s.y + 49, y: s.y + 61))
        }
        for (i, p) in OfficePlan.poufs.enumerated() { all.append(Prop(picture: cabin ? OfficeCabin.pouf(i) : pouf(i == 0 ? 0xeee5d5 : 0xdcb79f), x: x2 + p - 10, top: 131, y: 133)) }
        all.append(Prop(picture: cabin ? OfficeCabin.lowTable : lowTable, x: x2 + OfficePlan.lowTable.x - 1, top: 145, y: 172, use: cabin ? .lowTable : nil))
        if cabin { let f = OfficePlan.hearth; all.append(Prop(picture: OfficeCabin.fireplace, x: x2 + f.x - 2, top: 65, y: 100, use: .hearth)) }
        all.append(Prop(picture: OfficeGameArt.fourTable, x: x2 + 66, top: front - 44, y: front - 1, use: .game(.four, 2)))
        // Room 3
        for (i, s) in OfficePlan.sofas.enumerated() {
            all.append(Prop(picture: OfficeChristmas.capped(parasol(i), 3), x: s.0 + 5, top: s.1 - 24, y: s.1 + 15))
            all.append(Prop(picture: deckChairs(i), x: s.0 - 3, top: s.1 - 6, y: s.1 + 17, use: .sofa(i)))
        }
        let fire = OfficeActivity.fireplace, castle = OfficeActivity.castlePlace
        all.append(Prop(picture: OfficeRelaxArt.campfire, x: Int(fire.x) - 17, top: Int(fire.y) - 17, y: Int(fire.y) + 1, use: .relax(.fire)))
        for s in OfficeActivity.fire.spots { all.append(Prop(picture: OfficeRelaxArt.log, x: Int(s.x) - 9, top: Int(s.y) - 1, y: Int(s.y))) }
        all.append(Prop(picture: Pixmap(1, 1), x: Int(castle.x) - 1, top: Int(castle.y) - 2, y: Int(castle.y) + 1, use: .relax(.castle)))
        all.append(Prop(picture: OfficePlayArt.boombox, x: 350, top: 294, y: 330, use: .music(3)))
        all.append(Prop(picture: OfficeGameArt.net, x: 224, top: 298, y: 309, use: .net))
        all.append(Prop(picture: OfficeChristmas.capped(signpost, 1), x: 350, top: 262, y: 297))
        all.append(Prop(picture: hammock, x: 506, top: 262, y: 300, use: .bed))
        if OfficeChristmas.isOn {
            all.append(Prop(picture: OfficeChristmas.snowman, x: 82, top: 250, y: 285))
            for room in 1 ... 3 { let at = OfficePlan.tree(room); all.append(Prop(picture: room == 3 ? OfficeChristmas.tree : OfficeCabin.tree, x: at.x, top: at.y, y: at.y + (room == 3 ? 39 : 61), use: .tree(room))) }
        }
        all.append(Prop(picture: OfficeChristmas.capped(drinks, 3), x: 0, top: 240, y: 285, use: .drink(3)))
        all.append(Prop(picture: OfficeChristmas.capped(palm(false), 1), x: -34, top: 62, y: 288))
        all.append(Prop(picture: OfficeChristmas.capped(palm(true), 1), x: 534, top: 76, y: 300))
        // The boat: what's behind the people in it, and the side in front of them.
        all.append(Prop(picture: boatInside, x: OfficePlan.boat.x, top: 372, y: 376, use: .boat))
        all.append(Prop(picture: boatSide, x: OfficePlan.boat.x, top: 394, y: 412, use: .boat))
        return all.sorted { $0.y < $1.y }
    }()

    private static func made(_ w: Int, _ h: Int, _ draw: (Pixmap) -> Void) -> Pixmap {
        let m = Pixmap(w, h)
        draw(m)
        return m.outlined(ink)
    }
    /// For what's in the rooms: a softer outline.
    private static func gentle(_ w: Int, _ h: Int, _ draw: (Pixmap) -> Void) -> Pixmap {
        let m = Pixmap(w, h)
        draw(m)
        return m.outlined(line)
    }

    /// Room 1's table for eight, 174 × 46: light oak, with a little work on it.
    private static let bigTable = gentle(174, 46) { m in
        for x in [8, 60, 110, 161] { m.rect(x, 28, 5, 14, oakDark); m.rect(x, 28, 2, 14, oak) }
        m.rect(4, 40, 166, 3, 0x3a1a10, 0.18)
        m.soft(1, 6, 172, 25, oakLight); m.rect(1, 27, 172, 4, oakDark); m.rect(4, 6, 166, 1, 0xfbeacb)
        for (y, from, wide) in [(12, 24, 40), (19, 88, 52), (24, 30, 70), (10, 130, 28)] { m.rect(from, y, wide, 1, oak, 0.7) } // the grain
        for (i, s) in OfficePlan.tableSeats.enumerated() { // an open laptop, seen from behind
            let x = s - OfficePlan.table.x + 1
            m.soft(x - 9, 8, 18, 11, line); m.soft(x - 8, 8, 16, 9, [0xe3e0da, 0xc6c2ba][i % 2]); m.ellipse(x, 12, 1, 1, 0xffffff); m.rect(x - 10, 18, 20, 1, line)
            m.rect(x - 7, 23, 14, 3, 0xfffcf5); m.rect(x - 6, 24, 9, 1, i == 1 ? sage : stone) // a sheet for whoever sits opposite
        }
        // Between them: swatches, a pot of pencils, a sketchbook, a mug and a plant
        for (i, c) in [sageDark, sage, 0xc3d2b9, linen].enumerated() { m.rect(40 + i * 2, 10 + i % 2, 3, 9, c) }
        m.rect(3, 12, 7, 8, stone); for i in 0 ..< 3 { m.rect(4 + i * 2, 7 + i % 2, 1, 5, [oakDark, char, sageDark][i]) }
        m.rect(79, 10, 13, 10, char); m.rect(80, 11, 11, 8, 0xfffcf5); m.rect(82, 13, 7, 1, stone); m.rect(82, 15, 5, 1, stone)
        m.rect(119, 13, 5, 6, sage); m.rect(124, 14, 2, 3, sage); m.rect(120, 13, 3, 1, 0x6e4228)
        m.rect(161, 14, 8, 6, linen); m.rect(161, 18, 8, 2, oat); m.ellipse(165, 11, 4, 4, sageDark); m.rect(164, 7, 1, 4, 0xa9c59a); m.rect(162, 10, 2, 1, 0xa9c59a)
    }

    /// 20 × 16, in cloth on oak legs; seen from behind it has a backrest.
    private static func stool(_ c: Int, back: Bool) -> Pixmap {
        gentle(20, 16) { m in
            let deep = Pixmap.mix(c, 0x6a5444, 0.3)
            if back { m.rect(4, 11, 2, 4, oakDark); m.rect(14, 11, 2, 4, oakDark); m.soft(2, 2, 16, 10, c); m.rect(4, 3, 12, 1, 0xffffff, 0.5); m.rect(2, 10, 16, 2, deep) }
            else { m.soft(1, 2, 18, 11, deep); m.soft(1, 1, 18, 9, c); m.rect(4, 2, 12, 1, 0xffffff, 0.5) }
        }
    }

    /// Cream over pale oak boards.
    private static func frontWall(_ room: Int) -> Pixmap {
        let m = Pixmap(120, 19)
        m.rect(0, 0, 120, 19, line); m.rect(0, 1, 120, 4, linen); m.rect(0, 6, 120, 12, oak)
        for x in stride(from: 0, to: 120, by: 6) { m.rect(x, 7, 1, 11, oakDark, 0.55); m.rect(x + 1, 7, 1, 11, oakLight, 0.6) }
        m.rect(0, 6, 120, 1, line, 0.35); m.rect(0, 5, 120, 1, room == 1 ? sage : clay)
        return m
    }

    /// An olive tree in a pale pot: 20 × 42.
    private static let olive = gentle(20, 42) { m in
        m.rect(9, 18, 2, 15, oakDark); m.rect(7, 20, 2, 1, oakDark); m.rect(11, 16, 2, 1, oakDark)
        for (x, y, rx, ry) in [(10, 8, 6, 5), (5, 13, 4, 4), (14, 14, 4, 4), (9, 16, 4, 3)] { m.ellipse(x, y, rx, ry, sageDark) }
        for i in 0 ..< 26 { let x = 2 + i * 7 % 16, y = 4 + i * 5 % 14; if hypot(Double(x) - 10, Double(y) - 11) < 7 { m.rect(x, y, 2, 1, i % 3 == 0 ? 0xc3d2b9 : sage) } }
        m.rect(4, 31, 12, 2, 0xfffaf0); m.soft(5, 33, 10, 8, linen); m.rect(12, 33, 2, 7, oat)
    }

    /// Room 1's large printer, a poster coming out of it: 52 × 38.
    private static let plotter = gentle(52, 38) { m in
        for x in [5, 44] { m.rect(x, 18, 3, 18, oak); m.rect(x, 18, 1, 18, oakLight) }
        m.rect(3, 34, 8, 2, oakDark); m.rect(41, 34, 8, 2, oakDark)
        m.soft(1, 4, 50, 14, 0xfdfbf6); m.rect(1, 14, 50, 4, 0xd8d2c7); m.rect(3, 7, 34, 3, char); m.rect(41, 8, 6, 2, sage); m.rect(3, 1, 44, 3, 0xe9e3d8); m.rect(10, 1, 30, 1, 0xffffff)
        m.rect(10, 16, 32, 19, 0xfffcf5); m.ellipse(26, 25, 6, 6, 0xc3d2b9); m.rect(17, 28, 18, 1, char); m.rect(19, 31, 14, 1, stone); m.rect(10, 34, 32, 1, oat)
    }

    /// Oak drawers for large paper, with rolls and a cutting mat on top: 96 × 29.
    private static let cabinets = gentle(96, 29) { m in
        for i in 0 ..< 3 {
            let x = 1 + i * 31
            m.rect(x, 7, 32, 20, oakDark)
            for k in 0 ..< 4 { m.rect(x + 1, 8 + k * 5 - k / 3, 30, 4, oak); m.rect(x + 1, 8 + k * 5 - k / 3, 30, 1, oakLight); m.rect(x + 13, 10 + k * 5 - k / 3, 6, 1, line) }
        }
        m.rect(1, 5, 94, 3, oakLight); m.rect(3, 26, 4, 2, line); m.rect(89, 26, 4, 2, line)
        m.rect(6, 2, 24, 3, 0xffffff); m.rect(6, 4, 24, 1, oat); m.ellipse(30, 3, 1, 1, stone); m.rect(62, 3, 22, 2, sageDark); m.rect(64, 3, 18, 1, sage)
    }

    /// Books and boxes, in the front corner of a room: 42 × 39.
    private static func shelf(_ room: Int) -> Pixmap {
        gentle(42, 39) { m in
            let accent = room == 1 ? [sage, sageDark] : [clay, clayDark], books = [linen, stone, accent[0], 0xfffcf5, oat, accent[1], char]
            m.rect(1, 3, 40, 34, oak); m.rect(1, 3, 40, 2, oakLight)
            for (r, y) in [6, 16, 26].enumerated() {
                m.rect(3, y, 36, 9, 0x8a6d4c)
                var x = 4, i = r * 5 + room
                while x < 34 {
                    if i % 6 == 4 { m.ellipse(x + 3, y + 5, 3, 3, books[(i + 2) % 7]); x += 9 }
                    else { let w = 2 + i % 3, h = 6 + i % 3; m.rect(x, y + 9 - h, w, h, books[i % 7]); x += w + 1 }
                    i += 1
                }
            }
            m.rect(6, 1, 5, 2, sage); m.rect(28, 0, 7, 3, linen)
        }
    }

    /// A linen sofa from the side, its seat to the right (or left): 32 × 78, without its front arm.
    private static func couch(_ mirrored: Bool) -> Pixmap {
        let c = mirrored ? 0xcfc9be : 0xeee5d5, deep = Pixmap.mix(c, 0x6a5444, 0.32), light = Pixmap.mix(c, 0xffffff, 0.4)
        let m = gentle(32, 78) { m in
            m.soft(1, 1, 30, 14, deep); m.soft(1, 1, 30, 11, c); m.rect(4, 2, 24, 1, light) // the far arm
            m.rect(1, 10, 11, 62, deep); m.soft(1, 6, 10, 62, c); m.rect(3, 8, 2, 56, light) // the back
            for y in [16, 42] { m.soft(10, y, 21, 26, deep); m.soft(10, y, 21, 23, light); m.rect(12, y + 1, 17, 1, 0xffffff, 0.6) }
            m.soft(9, 20, 6, 13, mirrored ? linen : clay); m.rect(10, 26, 4, 1, mirrored ? clay : linen)
            if mirrored { m.rect(1, 48, 12, 14, clay); for x in stride(from: 1, to: 13, by: 3) { m.rect(x, 48, 1, 14, 0xe3b195) }; for x in stride(from: 2, to: 13, by: 2) { m.rect(x, 62, 1, 2, clay) } } // a throw
        }
        guard mirrored else { return m }
        let out = Pixmap(32, 78)
        out.blit(m, 0, 0, flipped: true)
        return out
    }
    private static func couchArm(_ mirrored: Bool) -> Pixmap {
        let c = mirrored ? 0xcfc9be : 0xeee5d5
        return gentle(32, 14) { m in
            m.soft(1, 1, 30, 12, Pixmap.mix(c, 0x6a5444, 0.32)); m.soft(1, 1, 30, 10, c); m.rect(4, 2, 24, 1, 0xffffff, 0.6); m.rect(3, 11, 4, 2, oakDark); m.rect(25, 11, 4, 2, oakDark)
        }
    }

    private static func pouf(_ c: Int) -> Pixmap {
        gentle(20, 17) { m in
            m.soft(1, 3, 18, 12, Pixmap.mix(c, 0x6a5444, 0.3)); m.soft(1, 1, 18, 11, c)
            for x in [5, 10, 14] { m.rect(x, 2, 1, 11, Pixmap.mix(c, 0x6a5444, 0.18)) }
            m.rect(5, 2, 9, 1, 0xffffff, 0.5)
        }
    }

    /// 50 × 28: a round oak table with a bonsai, a book and a candle.
    private static let lowTable = gentle(50, 28) { m in
        for x in [10, 24, 37] { m.rect(x, 16, 3, 10, oakDark) }
        m.ellipse(25, 13, 24, 10, oakDark); m.ellipse(25, 11, 24, 10, oakLight); m.rect(12, 16, 22, 1, oak, 0.7)
        m.rect(8, 9, 13, 8, stone); m.rect(8, 9, 12, 7, 0xfffcf5); m.rect(10, 11, 7, 1, clay); m.rect(10, 13, 5, 1, stone)
        m.rect(30, 13, 12, 3, char); m.rect(31, 13, 10, 1, 0x6a5444); m.rect(35, 8, 2, 5, 0x7a5a3c); m.rect(33, 8, 2, 1, 0x7a5a3c)
        m.ellipse(37, 5, 5, 3, sageDark); m.ellipse(31, 7, 3, 2, sageDark); m.rect(34, 3, 5, 1, sage); m.rect(29, 6, 3, 1, sage)
        m.rect(24, 5, 3, 7, linen); m.rect(25, 3, 1, 2, sun)
    }

    private static let signpost = made(38, 36) { m in
        m.rect(17, 14, 4, 21, wood); m.rect(17, 14, 1, 21, woodLight)
        m.soft(1, 3, 35, 13, woodLight); m.rect(2, 13, 33, 2, wood); m.text("ROOM 3", 7, 6, 0x4a2a1c)
    }

    /// The boat's far side, its benches and its mast with lights: 156 × 34. The people sit in front of it.
    private static let boatInside = made(156, 34) { m in
        for x in 0 ..< 154 { let q = abs(Double(x) - 77) / 77, up = Int(7 * q * q * q); m.rect(1 + x, 9 - up, 1, 24 + up - Int(6 * q), 0x6e4228); m.rect(1 + x, 9 - up, 1, 3, cream) }
        m.rect(8, 16, 138, 5, woodLight); m.rect(8, 20, 138, 1, wood)
        m.rect(18, 27, 118, 4, woodLight)
    }
    /// Its near side, striped, with a string of lights: 156 × 27.
    private static let boatSide = made(156, 27) { m in
        for x in 0 ..< 154 {
            let q = abs(Double(x) - 77) / 77, up = Int(9 * q * q * q), low = Int(9 * q * q * q * q)
            for y in 9 - up ..< 26 - low { m.rect(1 + x, y, 1, 1, y < 12 - up ? cream : y < 19 - up / 2 ? coral : cobalt) }
        }
        for i in 0 ..< 4 { m.ellipse(38 + i * 27, 16, 3, 3, cream); m.ellipse(38 + i * 27, 16, 2, 2, i % 2 == 0 ? sun : night) }
        if OfficeChristmas.isOn { for i in 0 ..< 17 { m.rect(8 + i * 9 - 1, 10 + (i % 2) * 2 - (i < 2 || i > 14 ? 3 : 0), 2, 2, OfficeChristmas.bulbColours[i % 4]) } }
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

    /// A glass water jug with lemon slices, on a stool: 14 × 39, like the coffee machine beside it.
    private static let jug = gentle(14, 39) { m in
        m.soft(2, 6, 10, 18, 0xd8f3ff); m.rect(3, 11, 8, 12, 0x7fd0f0); m.rect(4, 8, 1, 12, 0xffffff); m.rect(3, 4, 8, 3, oak)
        m.soft(6, 12, 4, 4, 0xffe066); m.soft(3, 17, 4, 4, 0xffe066); m.rect(6, 23, 2, 3, 0xc4d2dc)
        m.rect(1, 26, 12, 3, oakLight); m.rect(2, 29, 3, 8, oakDark); m.rect(9, 29, 3, 8, oakDark)
    }

    /// Beans on top, a cup under the spout, on a cupboard.
    private static let coffeeMachine = gentle(14, 39) { m in
        m.rect(3, 2, 8, 5, 0xd8f3ff); m.rect(3, 4, 8, 3, 0x6e4228); m.rect(4, 4, 1, 1, 0x9a6238); m.rect(8, 5, 1, 1, 0x9a6238)
        m.soft(1, 7, 12, 17, 0xf3ecdf); m.rect(2, 7, 10, 1, 0xffffff); m.rect(3, 9, 5, 2, char); m.rect(10, 9, 1, 2, 0x7dffb0)
        m.rect(3, 13, 8, 9, 0x3a2430); m.rect(6, 13, 2, 3, 0xc4d2dc); m.rect(5, 18, 4, 4, 0xfff4e0); m.rect(1, 22, 12, 2, 0x8c99b8)
        m.rect(1, 25, 12, 12, oak); m.rect(1, 25, 12, 2, oakLight); m.rect(3, 29, 8, 6, oakDark); m.rect(7, 31, 1, 2, linen)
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

    /// Water drawing up the sand and back, with a pier.
    /// `swimmers` are drawn in the water, under the pier.
    static func sea(_ m: Pixmap, _ sky: IslandSky, _ t: Double, swimmers: () -> Void = {}) {
        for x in stride(from: 0, to: width, by: 2) {
            let d = Double(x), line = shore(x) - 3 + Int(3.5 * sin(t * 0.9 + d * 0.012) + 1.5 * sin(t * 1.7 + d * 0.05))
            m.rect(x, line - 3, 2, 3, beach.damp, 0.6)
            m.rect(x, line, 2, height - line, sky.sea)
            m.rect(x, line, 2, 2, 0xffffff); m.rect(x, line + 6 + Int(1.5 * sin(t + d * 0.04)), 2, 1, 0xffffff, 0.4)
            if (x / 2 * 7 + Int(t * 2)) % 41 < 5 { m.rect(x, 464 + x / 2 % 3, 2, 1, 0xffffff, 0.35) }
        }
        for i in 0 ..< 7 { // glints beside the house
            let y = 92 + i * 17, s = Int(3 * sin(t + Double(i)))
            m.rect(5 + s + i % 3 * 4, y, 9, 1, 0xffffff, 0.45); m.rect(604 + s - i % 3 * 3, y + 6, 9, 1, 0xffffff, 0.45)
        }
        swimmers()
        // Pier
        let pier = OfficePlan.pier, px = pier.x + left, py = pier.y + top
        for x in [px - 2, px + pier.w - 2] { for y in stride(from: py + 14, to: py + 52, by: 18) { m.rect(x, y, 4, 9, woodDark); m.rect(x, y, 4, 2, OfficeChristmas.isOn ? 0xffffff : woodLight) } }
        for k in 0 ..< 10 { m.rect(px, py + k * 5, pier.w, 5, ink); m.rect(px + 1, py + k * 5, pier.w - 2, 4, k % 2 == 0 ? woodLight : 0xb98050) }
        // The boat's rope
        let by = OfficePlan.boat.y + top + 48 + OfficeStore.bob(t)
        for i in 0 ... 22 { m.rect(px + pier.w - 1 + i, py + 40 + Int(3 * sin(Double(i) / 22 * .pi)) + (by - py - 40) * i / 22, 1, 1, 0xe9d9b0) }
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
        let cx = 40 + Int(dash * 5)
        m.rect(cx, 366, 9, 1, beach.shade, 0.3)
        stamp(crab[moving ? Int(t * 10) % 2 : 0], cx, 361, false, ["#": 0xe8503f, "o": 0x2a1a24])
        // The turtle takes its time.
        let slow = t.truncatingRemainder(dividingBy: 240), tx = 410 + Int(slow < 120 ? slow * 0.6 : (240 - slow) * 0.6)
        m.rect(tx, 331, 13, 1, beach.shade, 0.3)
        stamp(turtle, tx, 326, slow >= 120, ["g": 0x4f9d55, "G": 0x8fd07a, "s": 0xb9c97a, "o": 0x2a1a24])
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
