import SwiftUI

// The rooms at Christmas: a snowed-in log cabin. Room 1 wraps presents, with a toy train on the
// drawers; Room 2 has a stone fireplace. Only pictures, in the same places as the furniture they
// stand in for, so everything works as it does the rest of the year (see `OfficeChristmas.isOn`).

@MainActor
enum OfficeCabin {
    nonisolated private static let line = 0x3e2a20
    private static let log = 0xb06c38, logLight = 0xd08e50, logDark = 0x7e4826, beam = 0x7a4a2c
    private static let oak = 0xcf9f66, oakLight = 0xe8c48c, oakDark = 0x9a6a3e
    static let red = 0xa8323a, redLight = 0xcf5550, redDark = 0x7a2230, green = 0x2f6b47, greenLight = 0x5a9a68, greenDark = 0x1f4b35
    private static let cream = 0xfbf1df, wool = 0xf0e4cd, gold = 0xe8b84a, stone = 0x9c948c, stoneLight = 0xbbb2a8, stoneDark = 0x716a66, iron = 0x35302f, glow = 0xffd98a
    static let themes = [
        IslandScenery.Theme(wall: log, floor: 0xdca868, rug: green, accent: 0x86c08f),
        IslandScenery.Theme(wall: log, floor: 0xdca868, rug: red, accent: 0xe08a78),
    ]

    private static func made(_ w: Int, _ h: Int, _ draw: (Pixmap) -> Void) -> Pixmap {
        let m = Pixmap(w, h)
        draw(m)
        return m.outlined(line)
    }

    // MARK: Painted with the house

    /// Logs lying on top of each other.
    private static func logs(_ m: Pixmap, _ x: Int, _ y: Int, _ w: Int, _ h: Int, each: Int, seed: Int) {
        for (i, top) in stride(from: y, to: y + h, by: each).enumerated() {
            let tall = min(each, y + h - top), c = [log, Pixmap.mix(log, logDark, 0.16), Pixmap.mix(log, logLight, 0.22)][(i * 2 + seed) % 3]
            m.rect(x, top, w, tall, c); m.rect(x, top + 1, w, 1, logLight, 0.75); m.rect(x, top + tall - 2, w, 1, logDark, 0.55); m.rect(x, top + tall - 1, w, 1, 0x4e2f1e)
            for k in 0 ..< w / 40 {
                let at = x + (i * 53 + k * 47 + seed * 19) % max(1, w - 12)
                m.rect(at, top + 3, 9, 1, logDark, 0.5)
                if (i + k) % 4 == 0 { m.rect(at + 3, top + 3, 3, 2, logDark); m.rect(at + 4, top + 3, 1, 1, 0x4e2f1e) }
            }
        }
    }

    /// Woven tartan: how one thread is coloured, `k` threads in.
    private static func thread(_ k: Int, _ base: Int, _ dark: Int, _ other: Int) -> Int {
        switch (k + 480) % 24 { case 0 ..< 7: dark; case 11: gold; case 15, 16: other; case 19: cream; default: base }
    }
    private static func tartan(_ x: Int, _ y: Int, _ base: Int, _ dark: Int, _ other: Int) -> Int { Pixmap.mix(thread(x, base, dark, other), thread(y, base, dark, other), 0.5) }

    /// Room 1's rug, and Room 2's, which is round.
    private static func rug(_ m: Pixmap, _ x: Int, _ room: Int) {
        if room == 1 {
            m.rect(x + 32, 118, 208, 82, 0x3a1a10, 0.22)
            for dy in 0 ..< 82 { for dx in 0 ..< 208 { m.rect(x + 32 + dx, 116 + dy, 1, 1, tartan(dx, dy, green, greenDark, red)) } }
            for (dx, dy, w, h) in [(34, 118, 204, 1), (34, 195, 204, 1), (34, 118, 1, 78), (237, 118, 1, 78)] { m.rect(x + dx, dy, w, h, cream, 0.7) }
            for i in stride(from: 0, to: 80, by: 4) { m.rect(x + 29, 117 + i, 3, 2, cream); m.rect(x + 240, 117 + i, 3, 2, cream) }
        } else {
            let cx = x + 209, cy = 152
            m.ellipse(cx, cy + 2, 60, 42, 0x3a1a10, 0.22); m.ellipse(cx, cy, 60, 42, wool); m.ellipse(cx, cy, 57, 40, redDark)
            for dy in -38 ... 38 {
                let half = Int(55 * (1 - pow(Double(dy) / 38.5, 2)).squareRoot())
                for dx in -half ..< half { m.rect(cx + dx, cy + dy, 1, 1, tartan(dx, dy, red, redDark, green)) }
            }
        }
    }

    static func paint(_ m: Pixmap, _ room: Int, _ sky: IslandSky) {
        let x = OfficePlan.left(room), w = OfficePlan.roomWidth, wall = OfficePlan.wallHeight, deep = OfficePlan.floorEnd - wall, floor = themes[room - 1].floor
        // Honey boards
        for r in 0 ... deep / 12 {
            let y = wall + r * 12, h = min(12, OfficePlan.floorEnd - y)
            m.rect(x, y, w, h, [floor, Pixmap.mix(floor, 0xb07038, 0.14), Pixmap.mix(floor, 0xffe2b0, 0.25)][(r * 5 + room) % 3])
            m.rect(x, y, w, 1, 0xb98750)
            for k in 0 ..< 4 { m.rect(x + (r * 47 + k * 71 + room * 13) % w, y, 1, h, 0xb98750) }
        }
        m.rect(x, wall, w, 5, 0x3a1a10, 0.28); m.rect(x, wall, 3, deep, 0x3a1a10, 0.18)
        rug(m, x, room)
        let glass = room == 1 ? (from: x + 22, wide: 40) : (from: x + 80, wide: 28)
        for row in 0 ..< 80 { m.rect(glass.from + row / 3, wall + row, glass.wide, 1, 0xfff2c0, 0.2 * (1 - sky.night) * (1 - Double(row) / 80)) }

        // Log walls, a beam in each corner
        logs(m, x, 0, w, wall, each: 9, seed: room)
        m.rect(x, wall - 1, w, 1, line)
        for bx in [x, x + w - 5] { m.rect(bx, 0, 5, wall, beam); m.rect(bx + 1, 0, 1, wall, logLight, 0.6); m.rect(bx + (bx == x ? 5 : -1), 0, 1, wall, line, 0.6) }

        if room == 1 {
            window(m, x + 18, 10, 48, 44) { IslandScenery.view(sky, $0, 13, 51) }
            m.rect(x + 48, 34, 1, 5, 0xffffff); m.rect(x + 45, 35, 3, 3, 0xffffff); m.rect(x + 44, 39, 8, 1, 0xf2543d) // a far sail
            m.rect(x + 41, 12, 2, 40, oak); m.rect(x + 20, 27, 44, 2, oak)
            // A big wreath
            OfficeChristmas.wreath(m, x + 137, 38, 8, 26)
        } else {
            m.ellipse(x + 94, 43, 17, 17, line); m.ellipse(x + 94, 43, 16, 16, oak)
            for dy in -13 ... 13 { let half = Int((13.0 * 13 - Double(dy * dy)).squareRoot()); m.rect(x + 94 - half, 43 + dy, half * 2, 1, IslandScenery.view(sky, 43 + dy, 30, 57)) }
            m.rect(x + 93, 29, 2, 28, oak); m.rect(x + 80, 42, 28, 2, oak)
            for (dx, dy, n) in [(82, 48, 5), (83, 50, 7), (85, 52, 10), (100, 51, 5), (87, 54, 14)] { m.rect(x + dx, dy, n, 1, 0xffffff, 0.9) } // snow in the round
            for (dx, dy) in [(84, 36), (86, 34), (88, 32), (101, 32), (103, 34), (104, 37)] { m.rect(x + dx, dy, 2, 1, 0xf2fbff, 0.85) }
        }

        // The sign, a lantern and the board
        let sx = x + (room == 1 ? 73 : 77)
        m.rect(sx + 6, 4, 1, 6, line); m.rect(sx + 27, 4, 1, 6, line)
        m.soft(sx, 10, 34, 13, line); m.soft(sx + 1, 11, 32, 11, oakLight); m.rect(sx + 2, 10, 30, 1, 0xffffff); m.rect(sx + 5, 11, 7, 1, 0xffffff); m.rect(sx + 20, 11, 9, 1, 0xffffff)
        m.text("ROOM \(room)", sx + 6, 14, line)
        lantern(m, x + (room == 1 ? 259 : 254))
        let b = OfficePlan.board(room)
        m.soft(b.x - 3, b.y - 3, b.w + 6, b.h + 6, line); m.rect(b.x - 2, b.y - 2, b.w + 4, b.h + 4, oak); m.rect(b.x - 2, b.y - 2, b.w + 4, 1, oakLight)
        OfficeChristmas.garland(m, x + 2, w - 4)
    }

    private static func window(_ m: Pixmap, _ x: Int, _ y: Int, _ w: Int, _ h: Int, _ view: (Int) -> Int) {
        m.rect(x, y, w, h, line); m.rect(x + 1, y + 1, w - 2, h - 2, oak); m.rect(x + 1, y + 1, w - 2, 1, oakLight)
        for row in y + 3 ..< y + h - 3 { m.rect(x + 3, row, w - 6, 1, view(row)) }
        m.soft(x + 8, y + 8, 13, 4, 0xffffff, 0.85)
        for i in 0 ..< 7 { // frost in the corners
            m.rect(x + 3, y + 3 + i, 7 - i, 1, 0xf2fbff, 0.75); m.rect(x + w - 10 + i, y + 3 + i, 7 - i, 1, 0xf2fbff, 0.75)
            m.rect(x + 3, y + h - 4 - i, 9 - i, 1, 0xffffff, 0.95); m.rect(x + w - 12 + i, y + h - 4 - i, 9 - i, 1, 0xffffff, 0.95)
        }
        m.rect(x + 3, y + h - 5, w - 6, 2, 0xffffff)
        m.rect(x - 2, y + h - 1, w + 4, 3, line); m.rect(x - 1, y + h - 1, w + 2, 2, oakLight)
    }

    /// An iron lantern on a chain; its flame is always lit.
    private static func lantern(_ m: Pixmap, _ x: Int) {
        m.rect(x, 0, 1, 14, iron); m.rect(x - 2, 13, 5, 2, iron); m.rect(x - 4, 15, 9, 2, iron); m.rect(x - 4, 17, 9, 11, iron); m.rect(x - 3, 17, 7, 10, glow); m.rect(x, 17, 1, 10, 0xb07a3a, 0.5)
        m.rect(x - 1, 20, 3, 5, 0xfff6d8); m.rect(x - 5, 27, 11, 2, iron)
    }

    // MARK: Things standing about

    static let lamp = made(14, 42) { m in
        m.rect(6, 13, 2, 25, iron); m.rect(3, 38, 8, 3, iron)
        m.rect(5, 1, 4, 2, iron); m.rect(3, 3, 8, 2, iron); m.rect(2, 5, 10, 9, iron); m.rect(3, 5, 8, 8, 0xb9a88a); m.rect(6, 5, 2, 8, 0x8c7c62)
    }
    static func lampLight(_ m: Pixmap, _ x: Int, _ top: Int) { m.rect(x + 3, top + 5, 8, 8, glow); m.rect(x + 5, top + 6, 4, 7, 0xfff6d8) }

    static let frontWall: Pixmap = {
        let m = Pixmap(120, 19)
        m.rect(0, 0, 120, 19, line); m.rect(0, 1, 120, 4, oak); m.rect(0, 1, 120, 1, oakLight)
        logs(m, 0, 5, 120, 14, each: 7, seed: 1)
        for (x, w) in [(3, 13), (24, 8), (74, 17), (103, 11)] { m.rect(x, 0, w, 2, 0xffffff); m.rect(x + 2, 2, w - 5, 1, 0xffffff) }
        OfficeChristmas.wreath(m, 60, 10, 5, 14)
        return m
    }()

    /// The big printer, with a Christmas card coming out: 52 × 38.
    static let printer = made(52, 38) { m in
        for x in [5, 44] { m.rect(x, 18, 3, 18, oakDark); m.rect(x, 18, 1, 18, oak) }
        m.rect(3, 34, 8, 2, line); m.rect(41, 34, 8, 2, line)
        m.soft(1, 4, 50, 14, cream); m.rect(1, 14, 50, 4, 0xd9c9ae); m.rect(3, 7, 34, 3, iron); m.rect(41, 8, 6, 2, greenLight); m.rect(3, 1, 44, 3, red); for x in stride(from: 6, to: 46, by: 6) { m.rect(x, 1, 3, 3, cream) }
        m.rect(10, 16, 32, 19, red); m.rect(11, 17, 30, 17, redLight, 0.35)
        for i in 0 ..< 10 { m.rect(26 - i / 2, 20 + i, 1 + i / 2 * 2, 1, i % 3 == 2 ? greenLight : 0x3f9160) }
        m.rect(25, 30, 3, 2, 0x7a4a2c); m.rect(26, 18, 1, 2, gold); for (x, y) in [(14, 20), (18, 26), (35, 21), (38, 28), (15, 31), (33, 30)] { m.rect(x, y, 1, 1, 0xffffff) }
    }

    /// Drawers in green and red, clear on top for the train: 96 × 29.
    static let drawers = made(96, 29) { m in
        for i in 0 ..< 3 {
            let x = 1 + i * 31, c = i == 1 ? green : red
            m.rect(x, 7, 32, 20, oakDark)
            for k in 0 ..< 4 { let y = 8 + k * 5 - k / 3; m.rect(x + 1, y, 30, 4, c); m.rect(x + 1, y, 30, 1, 0xffffff, 0.25); m.rect(x + 14, y + 2, 4, 1, gold) }
        }
        m.rect(1, 5, 94, 3, oakLight); m.rect(3, 26, 4, 2, line); m.rect(89, 26, 4, 2, line)
        m.rect(2, 4, 92, 1, stoneDark); for x in stride(from: 3, to: 93, by: 4) { m.rect(x, 5, 2, 1, oakDark) } // the track
    }

    private static let engine = made(16, 11) { m in
        m.rect(3, 4, 9, 4, red); m.rect(3, 4, 9, 1, redLight); m.rect(1, 1, 5, 7, green); m.rect(2, 2, 3, 2, glow); m.rect(9, 1, 2, 3, iron); m.rect(12, 5, 2, 3, gold)
        for x in [3, 7, 11] { m.rect(x - 1, 8, 3, 2, iron); m.rect(x, 8, 1, 1, stoneLight) }
    }
    private static let wagons = [made(12, 11) { m in
        m.rect(1, 5, 10, 3, green); m.rect(1, 5, 10, 1, greenLight); m.rect(2, 2, 4, 3, gold); m.rect(4, 2, 1, 3, red); m.rect(7, 1, 3, 4, redLight); m.rect(8, 1, 1, 4, cream)
        for x in [3, 8] { m.rect(x - 1, 8, 3, 2, iron) }
    }, made(12, 11) { m in
        m.rect(1, 5, 10, 3, red); m.rect(1, 5, 10, 1, redLight); m.rect(2, 1, 3, 4, 0x5f9ed8); m.rect(3, 1, 1, 4, cream); m.rect(6, 2, 4, 3, cream); m.rect(8, 2, 1, 3, green)
        for x in [3, 8] { m.rect(x - 1, 8, 3, 2, iron) }
    }]
    private static let enginesLeft = flipped(engine), wagonsLeft = wagons.map(flipped)
    private static func flipped(_ p: Pixmap) -> Pixmap { let m = Pixmap(p.width, p.height); m.blit(p, 0, 0, flipped: true); return m }

    /// The toy train goes to and fro along the drawers, resting at each end.
    static func train(_ m: Pixmap, _ x: Int, _ top: Int, _ t: Double) {
        let way = 56.0, rest = 3.0, half = way / 7 + rest, at = t.truncatingRemainder(dividingBy: half * 2)
        let back = at >= half, along = min(way, (back ? at - half : at) * 7), moving = along < way
        let px = x + 1 + Int(back ? way - along : along), y = top - 5
        for i in 0 ..< 2 { m.blit(back ? wagonsLeft[i] : wagons[i], back ? px + 15 + i * 11 : px + 11 - i * 11, y) }
        m.blit(back ? enginesLeft : engine, back ? px : px + 22, y)
        let chimney = back ? px + 5 : px + 32
        for i in 0 ..< 3 { // steam
            let q = (t * (moving ? 0.9 : 0.35) + Double(i) / 3).truncatingRemainder(dividingBy: 1), r = 1 + Int(q * 2)
            m.ellipse(chimney + Int(q * (back ? 10 : -10) * (moving ? 1 : 0.2)), y - Int(q * 9), r, r, 0xffffff, 0.75 * (1 - q))
        }
    }

    /// A sack full of presents, beside the drawers: 20 × 32.
    static let sack = made(20, 32) { m in
        m.rect(3, 5, 6, 8, green); m.rect(5, 5, 1, 8, gold); m.rect(10, 3, 7, 9, cream); m.rect(13, 3, 1, 9, redLight); m.rect(10, 7, 7, 1, redLight); m.rect(7, 1, 2, 9, cream); m.rect(5, 1, 3, 1, cream); m.rect(7, 3, 2, 1, redLight); m.rect(7, 6, 2, 1, redLight)
        m.soft(1, 12, 18, 19, red); m.rect(3, 15, 2, 13, redLight, 0.7); m.rect(14, 15, 3, 14, redDark, 0.6); m.soft(1, 10, 18, 4, wool); m.rect(6, 14, 7, 1, gold)
    }

    /// Room 1's table for eight, 174 × 46, in the middle of wrapping presents.
    static let desk = made(174, 46) { m in
        for x in [8, 60, 110, 161] { m.rect(x, 28, 5, 14, oakDark); m.rect(x, 28, 2, 14, oak) }
        m.rect(4, 40, 166, 3, 0x3a1a10, 0.2)
        m.soft(1, 6, 172, 25, oakLight); m.rect(1, 27, 172, 4, oakDark); m.rect(4, 6, 166, 1, 0xf8deb0)
        m.rect(1, 19, 172, 7, red); m.rect(1, 19, 172, 1, gold); m.rect(1, 25, 172, 1, gold) // a runner, over both ends
        for x in stride(from: 4, to: 170, by: 8) { m.rect(x, 22, 2, 1, cream); m.rect(x + 4, 23, 1, 1, cream) }
        for (i, s) in OfficePlan.tableSeats.enumerated() { // an open laptop, seen from behind
            let x = s - OfficePlan.table.x + 1
            m.soft(x - 9, 8, 18, 11, line); m.soft(x - 8, 8, 16, 9, [0xe9e2d6, 0xc9c0b2][i % 2]); m.ellipse(x, 12, 1, 1, i % 2 == 0 ? red : green); m.rect(x - 10, 18, 20, 1, line)
        }
        func gift(_ x: Int, _ y: Int, _ w: Int, _ h: Int, _ c: Int, _ ribbon: Int) { m.rect(x - 1, y - 1, w + 2, h + 2, line); m.rect(x, y, w, h, c); m.rect(x + w / 2, y, 2, h, ribbon); m.rect(x + w / 2 - 2, y - 2, 2, 2, ribbon); m.rect(x + w / 2 + 2, y - 2, 2, 2, ribbon) }
        m.rect(3, 12, 7, 8, green); m.rect(3, 14, 7, 1, gold); for x in [4, 8] { m.rect(x, 7, 1, 5, cream); m.rect(x, 9, 1, 1, redLight); m.rect(x - 1, 6, 2, 1, redLight) } // candy canes
        gift(39, 13, 10, 9, green, gold)
        m.rect(77, 16, 18, 4, line); m.rect(78, 16, 16, 3, cream); for x in stride(from: 79, to: 93, by: 4) { m.rect(x, 16, 2, 3, redLight) }; m.rect(80, 9, 12, 6, 0x3f9160); m.rect(80, 9, 12, 1, greenLight); m.rect(85, 11, 2, 2, gold) // paper on the roll, and a sheet cut off
        gift(119, 14, 7, 7, cream, redLight); gift(128, 11, 0 + 6, 10, redLight, cream)
        m.rect(161, 14, 8, 6, gold); m.ellipse(165, 11, 5, 4, green); for (x, y) in [(162, 10), (165, 8), (167, 11), (164, 12)] { m.rect(x, y, 2, 2, 0xe0404a) } // a poinsettia
    }

    /// A stool with a wool cover: 20 × 16; seen from behind it has a backrest.
    static func stool(_ i: Int, back: Bool) -> Pixmap {
        let c = i % 2 == 0 ? red : green, deep = i % 2 == 0 ? redDark : greenDark
        return made(20, 16) { m in
            if back { m.rect(4, 11, 2, 4, oakDark); m.rect(14, 11, 2, 4, oakDark); m.soft(2, 2, 16, 10, c); m.rect(2, 10, 16, 2, deep); m.rect(3, 5, 14, 1, cream); for x in stride(from: 4, to: 16, by: 3) { m.rect(x, 7, 1, 1, cream) } }
            else { m.soft(1, 2, 18, 11, deep); m.soft(1, 1, 18, 9, c); m.rect(2, 3, 16, 1, cream) }
        }
    }

    /// Books, tins and stars in the front corner, stockings over them: 42 × 39.
    static func shelf(_ room: Int) -> Pixmap {
        made(42, 39) { m in
            let books = [red, cream, green, gold, redLight, greenLight, 0x5f86a8]
            m.rect(1, 3, 40, 34, oak); m.rect(1, 3, 40, 2, oakLight)
            for (r, y) in [6, 16, 26].enumerated() {
                m.rect(3, y, 36, 9, 0x6b4326)
                var x = 4, i = r * 5 + room
                while x < 34 {
                    if i % 6 == 4 { m.rect(x, y + 3, 6, 6, books[(i + 2) % 7]); m.rect(x + 3, y + 3, 1, 6, cream); m.rect(x + 1, y + 1, 4, 2, gold); x += 9 }
                    else { let w = 2 + i % 3, h = 6 + i % 3; m.rect(x, y + 9 - h, w, h, books[i % 7]); x += w + 1 }
                    i += 1
                }
            }
            m.rect(5, 0, 6, 3, green); m.rect(29, 0, 5, 3, red); m.rect(3, 2, 36, 1, 0xffffff)
            OfficeChristmas.stockings(m, 6, 25)
        }
    }

    /// Room 2's fireplace, under the board: 68 × 38. The fire is drawn live.
    static let fireplace = made(68, 38) { m in
        m.rect(5, 6, 58, 27, stone)
        for r in 0 ..< 5 { for c in 0 ..< 7 { let x = 5 + c * 9 - r % 2 * 4, w = min(8, 63 - x); if x >= 5, w > 0 { m.rect(x, 6 + r * 6, w, 5, [stone, stoneLight, 0xa89c90, 0x8c8580][(r * 3 + c * 5) % 4]); m.rect(x, 6 + r * 6, w, 1, 0xffffff, 0.2) } } }
        m.rect(20, 13, 28, 20, line); m.rect(21, 14, 26, 19, 0x1f1614); m.rect(19, 12, 30, 2, stoneDark)
        m.rect(23, 30, 22, 2, 0x5a3520); m.rect(25, 28, 18, 2, 0x7a4a2c); m.rect(25, 28, 2, 2, oakLight) // logs
        m.rect(1, 32, 66, 5, stoneDark); m.rect(1, 32, 66, 2, stoneLight) // the hearth
        m.rect(1, 2, 66, 5, beam); m.rect(1, 2, 66, 1, logLight) // the mantel
        for x in 3 ..< 65 { let sag = Int(2 * abs(sin(Double(x) / 10))); m.rect(x, 5 + sag, 1, 3, x % 3 == 0 ? greenLight : x % 3 == 1 ? green : greenDark); if x % 9 == 4 { m.rect(x, 7 + sag, 2, 2, x % 2 == 0 ? 0xe0404a : gold) } }
        for (i, x) in [7, 14, 51, 58].enumerated() { let c = i % 2 == 0 ? 0xc23a44 : 0x3f9160; m.rect(x - 1, 10, 5, 11, line); m.rect(x + 3, 16, 3, 5, line); m.rect(x, 10, 3, 3, 0xffffff); m.rect(x, 13, 3, 7, c); m.rect(x + 3, 17, 2, 3, c) }
        for x in [4, 32, 62] { m.rect(x, 0, 2, 3, cream) } // candles
    }

    static func fire(_ m: Pixmap, _ x: Int, _ top: Int, _ t: Double) {
        let cx = x + 34, foot = top + 30
        m.ellipse(cx, top + 24, 12, 8, 0xff8a3a, 0.28 + 0.08 * sin(t * 9))
        for i in 0 ..< 9 {
            let k = Double(i), h = Int(6 + 5 * abs(sin(t * (3.1 + k * 0.37) + k * 1.9)) - abs(k - 4) * 0.9), fx = cx - 9 + i * 2
            m.rect(fx, foot - h, 2, h, 0xf2622e); m.rect(fx, foot - h * 2 / 3, 2, h * 2 / 3, 0xffa63a); if i > 1, i < 7 { m.rect(fx, foot - h / 3, 2, h / 3, 0xffe58a) }
        }
        for i in 0 ..< 3 { let q = (t * 0.8 + Double(i) / 3).truncatingRemainder(dividingBy: 1); m.rect(cx - 6 + i * 6 + Int(2 * sin(t * 3 + Double(i))), foot - 6 - Int(q * 11), 1, 1, 0xffd060, 1 - q) }
        m.ellipse(cx, top + 41, 34, 7, 0xffa040, 0.13 + 0.03 * sin(t * 7)) // light on the floor
        for c in [4, 32, 62] { flame(m, x + c, top, t + Double(c)) }
    }

    /// A candle's flame, just above (x, y); two pixels wide.
    static func flame(_ m: Pixmap, _ x: Int, _ y: Int, _ t: Double) {
        let tall = 3 + (sin(t * 6) + sin(t * 11) > 0.6 ? 1 : 0)
        m.ellipse(x + 1, y - 2, 4, 4, 0xffc860, 0.2 + 0.05 * sin(t * 5))
        m.rect(x, y - tall, 2, tall, 0xffb03a); m.rect(x, y - 2, 1, 2, 0xfff0a8)
    }

    /// A deep red sofa from the side, a knitted throw over it: 32 × 78, without its front arm.
    static func couch(_ mirrored: Bool) -> Pixmap {
        let m = made(32, 78) { m in
            m.soft(1, 1, 30, 14, redDark); m.soft(1, 1, 30, 11, red); m.rect(4, 2, 24, 1, redLight)
            m.rect(1, 10, 11, 62, redDark); m.soft(1, 6, 10, 62, red); m.rect(3, 8, 2, 56, redLight)
            for y in [16, 42] { m.soft(10, y, 21, 26, redDark); m.soft(10, y, 21, 23, Pixmap.mix(red, redLight, 0.45)); m.rect(12, y + 1, 17, 1, 0xffffff, 0.35) }
            for dy in 0 ..< 13 { for dx in 0 ..< 7 { m.rect(9 + dx, 20 + dy, 1, 1, tartan(dx * 2 + 9, dy * 2, green, greenDark, cream)) } }
            m.rect(1, 46, 13, 17, wool); for y in stride(from: 47, to: 62, by: 3) { for x in stride(from: 2 + y % 2, to: 13, by: 3) { m.rect(x, y, 1, 2, 0xcdbb9c) } }
            for x in stride(from: 1, to: 14, by: 2) { m.rect(x, 63, 1, 2, wool) }
        }
        return mirrored ? flipped(m) : m
    }
    static let couchArm = made(32, 14) { m in m.soft(1, 1, 30, 12, redDark); m.soft(1, 1, 30, 10, red); m.rect(4, 2, 24, 1, redLight); m.rect(3, 11, 4, 2, oakDark); m.rect(25, 11, 4, 2, oakDark) }

    static func pouf(_ i: Int) -> Pixmap {
        let c = i == 0 ? wool : 0x4a855c, deep = i == 0 ? 0xc4b192 : greenDark
        return made(20, 17) { m in
            m.soft(1, 3, 18, 12, deep); m.soft(1, 1, 18, 11, c)
            for y in stride(from: 3, to: 11, by: 3) { for x in stride(from: 3 + y % 2 * 2, to: 17, by: 4) { m.rect(x, y, 2, 1, deep, 0.7) } }
        }
    }

    /// 50 × 28: cocoa, cookies and a candle.
    static let lowTable = made(50, 28) { m in
        for x in [10, 24, 37] { m.rect(x, 16, 3, 10, oakDark) }
        m.ellipse(25, 13, 24, 10, oakDark); m.ellipse(25, 11, 24, 10, oakLight); m.rect(12, 18, 24, 1, oak, 0.7)
        for (x, y, c) in [(8, 9, 0xc23a44), (36, 7, 0x3f9160)] { m.rect(x - 1, y - 2, 8, 9, line); m.rect(x, y, 6, 6, c); m.rect(x, y - 1, 6, 1, 0x6e4228); m.rect(x + 1, y - 1, 2, 1, 0xffffff); m.rect(x + 7, y + 1, 1, 3, line); m.rect(x, y + 2, 6, 1, cream) }
        m.ellipse(27, 15, 8, 3, 0xcdbb9c); m.ellipse(27, 14, 8, 3, 0xffffff); for x in [21, 26, 31] { m.rect(x, 12, 4, 3, 0xc98a4a); m.rect(x + 1, 13, 1, 1, 0xe0404a); m.rect(x + 3, 12, 1, 1, 0x3f9160) }
        m.rect(24, 5, 3, 6, cream); m.rect(23, 10, 5, 1, gold)
    }

    /// The rooms' tree, with a pile of presents: 38 × 62.
    static let tree = made(38, 62) { m in
        m.rect(17, 48, 5, 10, 0x6b4326)
        for (top, tall, wide) in [(6, 12, 7), (14, 14, 11), (24, 15, 14), (35, 16, 17)] {
            for y in 0 ..< tall {
                let half = 1 + y * wide / tall, edge = y >= tall - 2
                m.rect(19 - half, top + y, half * 2, 1, edge ? 0x1f5a3c : 0x2f8f56)
                m.rect(19 - half, top + y, max(1, half / 2), 1, edge ? 0x2f8f56 : 0x58b878)
                if y == tall - 1 { for k in stride(from: 19 - half + 1, to: 19 + half - 1, by: 5) { m.rect(k, top + y - 1, 3, 1, 0xf2fbff) } }
            }
        }
        for (y, half) in [(17, 5), (28, 9), (39, 12)] { for x in -half ..< half { m.rect(19 + x, y + (x + half) / 5, 1, 1, gold) } } // tinsel
        m.rect(18, 1, 3, 7, 0xffd84d); m.rect(15, 3, 9, 2, 0xffd84d); m.rect(18, 3, 1, 2, 0xffffff)
        func gift(_ x: Int, _ y: Int, _ w: Int, _ h: Int, _ c: Int, _ ribbon: Int) { m.rect(x - 1, y - 1, w + 2, h + 2, line); m.rect(x, y, w, h, c); m.rect(x + w / 2 - 1, y, 2, h, ribbon); m.rect(x, y + 3, w, 1, ribbon); m.rect(x + w / 2 - 3, y - 2, 2, 2, ribbon); m.rect(x + w / 2 + 1, y - 2, 2, 2, ribbon) }
        gift(20, 45, 9, 8, gold, 0xe0404a); gift(2, 50, 11, 10, 0xe0404a, 0xffffff); gift(26, 51, 10, 9, 0x4b8fe0, 0xffd84d); gift(14, 53, 11, 7, cream, 0x3f9160)
    }
    static func treeLights(_ m: Pixmap, _ x: Int, _ top: Int, _ t: Double) {
        for (i, p) in [(18, 11), (14, 17), (22, 20), (12, 24), (19, 26), (26, 28), (10, 33), (17, 35), (24, 37), (30, 41), (6, 45), (13, 43), (20, 42), (32, 48)].enumerated() {
            let lit = (Int(t * 1.5) + i) % 3 != 0, c = OfficeChristmas.bulbColours[i % 4]
            if lit { m.ellipse(x + p.0 + 1, top + p.1 + 1, 3, 3, c, 0.25) }
            m.rect(x + p.0, top + p.1, 2, 2, lit ? c : Pixmap.mix(c, 0x20303a, 0.5))
        }
    }

    // MARK: Lights, drawn live

    /// Where warm light comes from in a room, on the floor plan: how far it reaches and how strong it is.
    static func pools(_ room: Int, lamp: Bool) -> [(at: CGPoint, reach: Double, flat: Double, strength: Double)] {
        let x = Double(OfficePlan.left(room)), tree = OfficePlan.tree(room)
        func p(_ dx: Double, _ y: Double, _ r: Double, _ flat: Double, _ s: Double) -> (at: CGPoint, reach: Double, flat: Double, strength: Double) { (CGPoint(x: x + dx, y: y), r, flat, s) }
        return (lamp ? [p(8, 62, 62, 0.9, 0.42), p(20, 108, 50, 0.5, 0.2)] : [])
            + [p(room == 1 ? 259 : 254, 24, 46, 0.9, 0.36), p(Double(tree.x + 19) - x, Double(tree.y + 36), 58, 0.85, 0.34), p(35, 196, 56, 0.6, 0.2)] // lantern, tree, pantry
            + (room == 1 ? [p(41, 50, 44, 0.8, 0.26), p(136, 146, 118, 0.42, 0.3), p(186, 72, 60, 0.6, 0.16)] : [p(208, 150, 70, 0.6, 0.3), p(100, 158, 74, 0.55, 0.24), p(44, 34, 46, 0.9, 0.2)])
    }

    /// Warm fairy lights along the garland and round the board, and a candle at the window.
    static func lights(_ m: Pixmap, _ room: Int, _ t: Double) {
        let x = OfficePlan.left(room), b = OfficePlan.board(room)
        var i = 0
        func bulb(_ px: Int, _ py: Int) {
            let on = 0.5 + 0.5 * sin(t * 1.7 + Double(i) * 2.4); i += 1
            m.rect(px - 1, py - 1, 3, 3, 0xffc860, 0.35 * on); m.rect(px, py, 1, 1, Pixmap.mix(0xc98a3a, 0xfff3c0, on))
        }
        for px in stride(from: x + 8, to: x + OfficePlan.roomWidth - 4, by: 9) { bulb(px, 9 + Int(3 * abs(sin(Double(px - x) / 21)))) }
        for y in stride(from: b.y + 5, to: b.y + b.h, by: 9) { bulb(b.x - 2, y); bulb(b.x + b.w + 1, y) }
        for px in stride(from: b.x + 4, to: b.x + b.w, by: 9) { bulb(px, b.y + b.h + 1) }
        if room == 1 {
            for (cx, tall) in [(26, 6), (55, 5)] { m.rect(x + cx - 1, 53 - tall, 4, tall, line); m.rect(x + cx, 53 - tall, 2, tall, cream); flame(m, x + cx, 53 - tall, t + Double(cx)) }
        }
    }
    /// Along the top of a shelf.
    static func shelfLights(_ m: Pixmap, _ x: Int, _ top: Int, _ t: Double) {
        for i in 0 ..< 7 {
            let on = 0.5 + 0.5 * sin(t * 1.9 + Double(i) * 2.1)
            m.rect(x + 3 + i * 6, top + 4 + i % 2, 2, 2, Pixmap.mix(0x8a5a2a, 0xffe9a0, on))
        }
    }
}
