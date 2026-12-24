import Foundation

// The pantry in each room (coffee, water and a rack of snacks on one long counter), and the
// ice rink that lies on the beach at Christmas.

/// What's on the rack, from the top shelf down. What someone nibbles travels as their `drink`.
enum OfficeSnack: String, CaseIterable, Hashable {
    case chips, cookies, popcorn
    var hint: String { switch self { case .chips: "a bag of chips"; case .cookies: "some cookies"; case .popcorn: "some popcorn" } }
}

extension OfficePlan {
    /// The counter, from a room's left edge, and where its three parts begin.
    static let pantry = Block(x: 1, y: 178, w: 68, h: 54)
    static let pantryParts = [0, 26, 43, 68]

    private static func pantryPart(_ p: CGPoint) -> (room: Int, part: Int)? {
        for room in indoors where isIn(Block(x: left(room) + pantry.x, y: pantry.y, w: pantry.w, h: pantry.h), p) {
            let x = Int(p.x) - left(room) - pantry.x
            return (room, x < pantryParts[1] ? 0 : x < pantryParts[2] ? 1 : 2)
        }
        return nil
    }
    static func isCoffee(_ p: CGPoint) -> Int? { pantryPart(p).flatMap { $0.part == 0 ? $0.room : nil } }
    static func isWater(_ p: CGPoint) -> Int? { pantryPart(p).flatMap { $0.part == 1 ? $0.room : nil } }
    static func isSnack(_ p: CGPoint) -> (room: Int, snack: OfficeSnack)? {
        pantryPart(p).flatMap { $0.part == 2 ? ($0.room, p.y < 191 ? .chips : p.y < 201 ? .cookies : .popcorn) : nil }
    }
}

@MainActor
enum OfficePantryArt {
    private static let line = 0x3e2a20, gold = 0xe8b84a, cream = 0xfbf1df

    /// 68 × 54, cut in three so each part can light up by itself.
    static let parts: [Pixmap] = (0 ..< 3).map { i in
        let from = OfficePlan.pantryParts[i], m = Pixmap(OfficePlan.pantryParts[i + 1] - from, whole.height)
        m.blit(whole, -from, 0)
        return m
    }

    private static let whole: Pixmap = {
        let m = Pixmap(68, 54), xmas = OfficeChristmas.isOn
        let oak = xmas ? 0xcf9f66 : 0xd6b588, light = xmas ? 0xe8c48c : 0xebd4ae, dark = xmas ? 0x9a6a3e : 0xab8659
        let paint = xmas ? OfficeCabin.red : 0xf3ecdf, deep = xmas ? OfficeCabin.redDark : 0xddd0b9, body = xmas ? 0x2f6b47 : 0x4a433d
        // The counter: doors in the middle, open ends with mugs and wood
        m.rect(1, 35, 66, 18, dark); m.rect(1, 32, 66, 3, light); m.rect(1, 34, 66, 1, oak)
        for x in [3, 24, 45] { m.rect(x, 37, 20, 13, paint); m.rect(x, 37, 20, 1, 0xffffff, 0.35); m.rect(x + 9, 37, 2, 13, deep); m.rect(x, 49, 20, 1, deep); m.rect(x + 7, 42, 1, 3, gold); m.rect(x + 12, 42, 1, 3, gold) }
        m.rect(3, 51, 62, 2, line)
        if xmas { for x in 1 ..< 67 { let sag = Int(2.4 * abs(sin(Double(x) / 7))); m.rect(x, 34 + sag, 1, 2, x % 3 == 0 ? 0x5a9a68 : x % 3 == 1 ? 0x2f6b47 : 0x1f4b35); if x % 11 == 5 { m.rect(x, 36 + sag, 2, 2, x % 2 == 0 ? 0xe0404a : gold) } } }
        // The coffee machine, mugs warming on top
        m.soft(2, 11, 22, 21, body); m.rect(3, 12, 20, 1, 0xffffff, 0.3); m.rect(2, 9, 22, 2, 0xc4cbd4)
        for (x, c) in [(3, 0xe8505b), (9, cream), (15, 0x5f9ed8)] { m.rect(x, 5, 5, 4, c); m.rect(x + 5, 6, 1, 2, c); m.rect(x, 5, 5, 1, 0xffffff, 0.4) }
        m.rect(4, 14, 18, 4, 0xd8dee6); m.ellipse(8, 16, 1, 1, 0xe0404a); m.ellipse(18, 16, 1, 1, 0x4be08a); m.rect(11, 15, 4, 2, 0x22284a)
        m.rect(5, 19, 16, 10, 0x241c1c); m.rect(8, 19, 4, 3, 0xaab2bd); m.rect(15, 19, 4, 3, 0xaab2bd); m.rect(6, 22, 5, 1, 0x7a4a2c) // the group heads
        m.rect(15, 24, 4, 4, cream); m.rect(19, 25, 1, 2, cream); m.rect(4, 29, 18, 2, 0xaab2bd)
        // The water dispenser, a big bottle upside down on it
        m.soft(28, 2, 12, 13, 0x7fc4ec); m.rect(30, 3, 2, 10, 0xd8f3ff); m.rect(28, 6, 12, 1, 0x5fa8d8); m.rect(28, 10, 12, 1, 0x5fa8d8); m.rect(31, 14, 6, 2, 0x5fa8d8)
        m.soft(27, 16, 14, 16, 0xf6f2ea); m.rect(38, 17, 2, 14, 0xd9d2c4); m.rect(30, 19, 3, 3, 0x4b8fe0); m.rect(35, 19, 3, 3, 0xe0404a); m.rect(29, 23, 10, 6, 0xc9c2b4); m.rect(32, 24, 4, 5, 0xd8f3ff); m.rect(29, 29, 10, 1, 0x9c948c)
        // The rack: chips, cookies in jars, popcorn
        m.rect(45, 2, 22, 30, dark); m.rect(46, 3, 20, 28, 0x5a3823); m.rect(44, 1, 24, 2, light)
        for y in [12, 22] { m.rect(45, y, 22, 1, light) }
        for (i, c) in [0xf2b63d, 0xd8433f, 0x3f8fd0, 0x5aa65a].enumerated() { let x = 47 + i * 5; m.rect(x, 4, 4, 8, c); m.rect(x, 4, 4, 1, 0xfff6d8); m.rect(x, 11, 4, 1, 0xfff6d8); m.ellipse(x + 2, 8, 1, 1, 0xfff0a8) }
        for x in [47, 57] { m.rect(x, 14, 8, 8, 0xd8e6ea); m.rect(x + 1, 13, 6, 1, 0xc23a44); for k in 0 ..< 4 { m.rect(x + 1 + k % 2 * 3, 16 + k / 2 * 3, 3, 2, 0xc98a4a); m.rect(x + 2 + k % 2 * 3, 16 + k / 2 * 3, 1, 1, 0x6b3d20) } }
        for i in 0 ..< 3 { let x = 47 + i * 7; m.rect(x, 25, 5, 6, cream); m.rect(x, 25, 1, 6, 0xd8433f); m.rect(x + 2, 25, 1, 6, 0xd8433f); m.rect(x + 4, 25, 1, 6, 0xd8433f); m.rect(x, 23, 5, 2, 0xfff0b8); m.rect(x + 1, 23, 1, 1, 0xf2cf6a) }
        return m.outlined(line)
    }()

    /// In someone's hand, its top left at (x, y), like a cup.
    static func snack(_ m: Pixmap, _ x: Int, _ y: Int, _ kind: OfficeSnack) {
        switch kind {
        case .chips: m.rect(x - 1, y - 1, 8, 9, line); m.rect(x, y, 6, 7, 0xf2b63d); m.rect(x, y, 6, 1, 0xfff6d8); m.rect(x, y + 6, 6, 1, 0xfff6d8); m.ellipse(x + 3, y + 3, 2, 1, 0xd8433f)
        case .cookies: m.rect(x - 1, y, 8, 7, line); m.rect(x, y + 1, 6, 5, 0xc98a4a); m.rect(x + 1, y + 2, 1, 1, 0x5a3320); m.rect(x + 4, y + 2, 1, 1, 0x5a3320); m.rect(x + 2, y + 4, 1, 1, 0x5a3320)
        case .popcorn: m.rect(x - 1, y + 1, 8, 7, line); m.rect(x, y + 2, 6, 5, cream); for k in [0, 2, 4] { m.rect(x + k, y + 2, 1, 5, 0xd8433f) }; m.rect(x, y - 1, 6, 3, 0xfff0b8); m.rect(x + 1, y - 2, 2, 1, 0xfff0b8); m.rect(x + 4, y, 1, 1, 0xf2cf6a)
        }
    }
    /// Crumbs, while they munch.
    static func crumbs(_ m: Pixmap, _ x: Int, _ y: Int, _ t: Double) {
        for i in 0 ..< 3 { let q = (t * 2.2 + Double(i) / 3).truncatingRemainder(dividingBy: 1); m.rect(x - 3 + i * 3, y + Int(q * 7), 1, 1, 0xf2cf6a, 1 - q) }
    }
}

// MARK: - The rink

enum OfficeRink {
    static let isOpen = OfficeChristmas.isOn
    static let middle = CGPoint(x: 280, y: 316), wide = 60.0, deep = 40.0

    static func isOn(_ p: CGPoint) -> Bool { isOpen && hypot((p.x - middle.x) / (wide + 5), (p.y - middle.y) / (deep + 5)) < 1 }

    /// Where whoever began at the `i`th place glides, the same on every screen.
    static func skater(_ i: Int, _ t: Double) -> (at: CGPoint, goesRight: Bool) {
        let way = i % 2 == 0 ? 1.0 : -1.0, a = way * t * (0.75 + Double(i) * 0.07) + Double(i) * 1.7
        let r = 0.72 - Double(i % 3) * 0.13 + 0.09 * sin(t * 0.37 + Double(i) * 2)
        return (CGPoint(x: middle.x + cos(a) * wide * r, y: middle.y + sin(a) * deep * r), -sin(a) * way > 0)
    }

    /// Ice with a rim of shovelled snow.
    @MainActor static func paint(_ m: Pixmap) {
        let cx = Int(middle.x), cy = Int(middle.y), rx = Int(wide), ry = Int(deep)
        m.ellipse(cx, cy + 3, rx + 9, ry + 7, 0xa9c0de); m.ellipse(cx, cy, rx + 9, ry + 7, 0xffffff); m.ellipse(cx, cy + 1, rx + 4, ry + 3, 0xc4d6ec)
        for i in 0 ..< 44 { let a = Double(i) / 44 * 2 * .pi; m.ellipse(cx + Int(cos(a) * (wide + 7)), cy + Int(sin(a) * (deep + 5)), 4 + i * 7 % 3, 3 + i % 2, i % 3 == 0 ? 0xeaf2fc : 0xffffff) }
        for dy in -ry ... ry {
            let half = Int(Double(rx) * (1 - pow(Double(dy) / Double(ry), 2)).squareRoot())
            m.rect(cx - half, cy + dy, half * 2, 1, Pixmap.mix(0xa8d8f0, 0xd4eefa, Double(dy + ry) / Double(ry * 2)))
        }
        for (x, y, w) in [(-34, -20, 22), (-12, -26, 14), (14, -10, 26), (-44, 4, 18), (6, 16, 20), (-22, 24, 16)] { for k in 0 ..< w { m.rect(cx + x + k, cy + y - k / 4, 2, 1, 0xf4fcff, 0.7) } } // shine
        for k in 0 ..< 150 { // loops left by skates
            let a = Double(k) / 150 * 2 * .pi
            m.rect(cx + Int(cos(a) * 42), cy + Int(sin(a) * 27), 1, 1, 0xffffff, 0.75); m.rect(cx - 10 + Int(cos(a) * 20), cy + 3 + Int(sin(a) * 12), 1, 1, 0xffffff, 0.6); m.rect(cx + 22 + Int(cos(a) * 13), cy - 5 + Int(sin(a) * 8), 1, 1, 0xffffff, 0.6)
        }
    }

    /// Small lamps in the snow round it.
    static let lamps: [(x: Int, y: Int)] = (0 ..< 14).map { i in
        let a = (Double(i) + 0.5) / 14 * 2 * .pi
        return (Int(middle.x + cos(a) * (wide + 8)), Int(middle.y + sin(a) * (deep + 6)))
    }
    @MainActor static func lights(_ m: Pixmap, _ t: Double) {
        for (i, p) in lamps.enumerated() {
            let on = 0.65 + 0.35 * sin(t * 1.6 + Double(i) * 1.9)
            m.ellipse(p.x + 1, p.y - 2, 4, 4, 0xffc860, 0.28 * on); m.rect(p.x, p.y - 3, 2, 4, 0x6b4326); m.rect(p.x, p.y - 4, 2, 2, Pixmap.mix(0xc98a3a, 0xfff3c0, on))
        }
    }
    /// Blades under someone's boots, and a fresh line on the ice behind them.
    @MainActor static func skates(_ m: Pixmap, _ x: Int, _ y: Int, i: Int, _ t: Double) {
        for k in 1 ..< 14 { let p = skater(i, t - Double(k) * 0.07).at; m.rect(Int(p.x), Int(p.y) + 1, 2, 1, 0xffffff, 0.8 * (1 - Double(k) / 14)) }
        for side in [-5, 1] { m.rect(x + side, y, 5, 1, 0xe8f2fa); m.rect(x + side, y + 1, 5, 1, 0x5a6b80) }
    }
}

extension OfficeSounds {
    static func rustle() { make("office-rustle", 0.12, 0.5) { t, hiss, _ in hiss * (0.4 + 0.6 * abs(sin(t * 47) * sin(t * 19))) * min(1, (0.5 - t) * 6) * 0.7 } }
    static func nibble() { make("office-nibble", 0.13, 0.7) { t, hiss, low in let s = t.truncatingRemainder(dividingBy: 0.23); return (hiss * 0.4 + low) * exp(-s * 34) } }
    static func glide() { make("office-glide", 0.09, 0.7) { t, hiss, low in (hiss - low) * 0.5 * sin(.pi * t / 0.7) } }
}
