import SwiftUI

// Christmas on the island: snow, a snowy beach, coloured lights, trees, wreaths, stockings, a snowman and
// Santa hats. Only pictures: set `isOn` to false and it's all put away.

@MainActor
enum OfficeChristmas {
    nonisolated static let isOn = true

    private static let ink = 0x2a1a24
    private static let red = 0xe0404a, redDark = 0xb02c3c, green = 0x2f8f56, greenDark = 0x226b45, greenLight = 0x58b878, gold = 0xffd84d
    static let bulbColours = [0xff4d5e, 0xffd84d, 0x4be08a, 0x5fb8ff]

    private static func made(_ w: Int, _ h: Int, _ draw: (Pixmap) -> Void) -> Pixmap {
        let m = Pixmap(w, h)
        draw(m)
        return m.outlined(ink)
    }

    // MARK: Painted with the house

    /// Snow lying on the roof; coordinates are the whole picture's.
    static func roofSnow(_ m: Pixmap) {
        for x in 106 ..< 518 { m.rect(x, 10, 1, 3 + Int(1.6 + 1.6 * sin(Double(x) * 0.23) + sin(Double(x) * 0.09)), 0xffffff) }
        for x in 22 ..< 602 {
            let deep = 2 + Int(1.6 + 1.6 * sin(Double(x) * 0.19) + 1.2 * sin(Double(x) * 0.07))
            m.rect(x, 45 - deep, 1, deep, 0xffffff); m.rect(x, 44, 1, 1, 0xd6e4f6)
        }
    }

    /// Snow on the attic's little roof, and a wreath round its window.
    static func attic(_ m: Pixmap) {
        for y in 0 ..< 4 { m.rect(304 - y * 2, 3 + y, 16 + y * 4, 1, 0xffffff) }
        for x in stride(from: 300, to: 324, by: 5) { m.rect(x, 7, 3, 1 + x % 3, 0xffffff) }
        wreath(m, 312, 28, 9, 24)
    }

    /// `quiet`: for the rooms, with linen and gold in place of red.
    static func wreath(_ m: Pixmap, _ x: Int, _ y: Int, _ r: Double, _ dots: Int, quiet: Bool = false) {
        let red = quiet ? 0xb5524a : red, redDark = quiet ? 0x8a3c38 : redDark, green = quiet ? 0x5f8a62 : green, greenDark = quiet ? 0x47694b : greenDark
        for i in 0 ..< dots {
            let a = Double(i) / Double(dots) * 2 * .pi, px = x + Int((cos(a) * r).rounded()), py = y + Int((sin(a) * r).rounded())
            m.rect(px - 1, py - 1, 3, 3, i % 2 == 0 ? green : greenDark)
        }
        for i in 0 ..< dots / 4 {
            let a = Double(i * 4 + 1) / Double(dots) * 2 * .pi
            m.rect(x + Int((cos(a) * r).rounded()), y + Int((sin(a) * r).rounded()), 1, 1, i % 2 == 0 ? (quiet ? 0xfff6e0 : 0xff6b6b) : gold)
        }
        let low = y + Int(r)
        m.rect(x - 3, low - 1, 3, 3, red); m.rect(x + 1, low - 1, 3, 3, red); m.rect(x, low, 1, 2, redDark)
    }

    /// Three stockings hanging side by side.
    static func stockings(_ m: Pixmap, _ x: Int, _ y: Int, quiet: Bool = false) {
        let ink = quiet ? 0x5c4a3c : ink
        for (i, c) in (quiet ? [0xb5524a, 0x5f8a62, 0xb5524a] : [red, green, red]).enumerated() {
            let at = x + i * 11
            m.rect(at - 1, y, 6, 9, ink); m.rect(at + 5, y + 4, 3, 5, ink); m.rect(at, y, 4, 3, 0xffffff); m.rect(at, y + 3, 4, 5, c); m.rect(at + 4, y + 5, 3, 3, c)
        }
    }

    /// Greenery in swags along the top of a wall.
    static func garland(_ m: Pixmap, _ x: Int, _ wide: Int) {
        for i in 0 ..< wide {
            let sag = Int(4 * abs(sin(Double(i) / Double(wide) * .pi * 6)))
            m.rect(x + i, 4 + sag, 1, 3, i % 3 == 0 ? 0x86ab84 : i % 3 == 1 ? 0x5f8a62 : 0x47694b)
            if i % 11 == 5 { m.rect(x + i - 1, 6 + sag, 2, 2, i % 2 == 0 ? 0xb5524a : gold) }
        }
    }

    // MARK: Things standing about

    /// A little tree with gifts, 24 × 40.
    static let tree = made(24, 40) { m in
        m.rect(10, 30, 4, 7, 0x7a4a2a)
        for (top, tall, wide) in [(5, 9, 5), (11, 10, 8), (18, 13, 10)] {
            for y in 0 ..< tall {
                let half = 1 + y * wide / tall
                m.rect(12 - half, top + y, half * 2, 1, y == tall - 1 ? greenDark : green)
                m.rect(12 - half, top + y, max(1, half / 2), 1, y == tall - 1 ? green : greenLight)
            }
        }
        m.rect(11, 1, 2, 5, gold); m.rect(9, 2, 6, 2, gold); m.rect(11, 2, 1, 2, 0xffffff)
        m.rect(1, 30, 8, 8, red); m.rect(4, 30, 2, 8, 0xffffff); m.rect(1, 33, 8, 1, 0xffffff)
        m.rect(14, 32, 9, 6, 0x4b8fe0); m.rect(18, 32, 2, 6, gold); m.rect(17, 31, 4, 1, gold)
    }

    /// Its lights, drawn live.
    static func treeLights(_ m: Pixmap, _ x: Int, _ top: Int, _ t: Double) {
        for (i, p) in [(12, 9), (9, 14), (14, 17), (7, 19), (11, 21), (16, 23), (6, 27), (12, 27), (18, 28)].enumerated() {
            let lit = (Int(t * 1.5) + i) % 3 != 0, c = bulbColours[i % 4]
            m.rect(x + p.0, top + p.1, 2, 2, lit ? c : Pixmap.mix(c, 0x20303a, 0.5))
        }
    }

    /// 28 × 36.
    static let snowman = made(28, 36) { m in
        let snow = 0xeaf2fd, light = 0xffffff, shade = 0xb9cfe8
        m.ellipse(14, 28, 9, 6, shade); m.ellipse(13, 27, 8, 5, snow); m.ellipse(14, 19, 6, 5, shade); m.ellipse(13, 18, 5, 4, snow); m.rect(9, 16, 2, 3, light); m.rect(7, 25, 3, 2, light)
        m.rect(2, 15, 6, 1, 0x7a4a2a); m.rect(2, 13, 1, 2, 0x7a4a2a); m.rect(20, 15, 6, 1, 0x7a4a2a); m.rect(25, 12, 1, 3, 0x7a4a2a)
        m.ellipse(14, 10, 5, 5, snow); m.rect(12, 9, 1, 2, ink); m.rect(16, 9, 1, 2, ink); m.rect(14, 11, 4, 1, 0xff8a3d)
        m.rect(9, 14, 11, 2, red); m.rect(17, 15, 2, 6, redDark)
        m.rect(14, 19, 1, 1, ink); m.rect(14, 22, 1, 1, ink); m.rect(14, 27, 1, 1, ink)
        m.rect(8, 5, 12, 2, 0xffffff); m.rect(10, 2, 8, 3, red); m.rect(12, 1, 7, 1, red); m.rect(19, 2, 2, 2, 0xffffff)
    }

    /// The same picture with snow lying on whatever faces up.
    static func capped(_ p: Pixmap, _ deep: Int) -> Pixmap {
        guard isOn else { return p }
        let m = Pixmap(p.width, p.height)
        m.blit(p, 0, 0)
        for x in 0 ..< p.width {
            guard let top = (0 ..< p.height).first(where: { p.px[$0 * p.width + x] != 0 }) else { continue }
            m.rect(x, top + 1, 1, deep + (x * 7 / 3) % 2, 0xffffff)
        }
        return m
    }

    // MARK: Hats

    /// 18 × 12: the brim's middle is at x = 9, its lower edge at y = 10. The tip hangs to the right.
    private static let hat = made(18, 12) { m in
        m.rect(3, 5, 12, 3, red); m.rect(4, 3, 10, 2, red); m.rect(6, 1, 7, 2, red); m.rect(12, 2, 3, 3, red); m.rect(4, 5, 3, 1, 0xff7078); m.rect(13, 4, 2, 2, redDark)
        m.rect(2, 7, 14, 3, 0xffffff); m.rect(2, 9, 14, 1, 0xdfe5f2)
        m.rect(14, 4, 3, 3, 0xffffff)
    }
    private static let hatLeft = flipped(hat)
    private static let smallHat = made(12, 8) { m in
        m.rect(3, 2, 6, 3, red); m.rect(5, 1, 4, 1, red); m.rect(1, 5, 9, 2, 0xffffff); m.rect(9, 2, 2, 2, 0xffffff)
    }
    private static let smallHatLeft = flipped(smallHat)
    private static let hatLying: Pixmap = {
        let m = Pixmap(hat.height, hat.width)
        for y in 0 ..< hat.height { for x in 0 ..< hat.width { m.px[(hat.width - 1 - x) * m.width + y] = hat.px[y * hat.width + x] } }
        return m
    }()
    private static func flipped(_ p: Pixmap) -> Pixmap {
        let m = Pixmap(p.width, p.height)
        m.blit(p, 0, 0, flipped: true)
        return m
    }

    /// On someone whose picture has its top left at (x, y).
    static func hat(_ m: Pixmap, _ x: Int, _ y: Int, facing: Int) {
        guard isOn else { return }
        // The tip trails behind.
        m.blit(facing == OfficeFacing.right.rawValue ? hatLeft : hat, x + 2, y - 5)
    }
    static func lyingHat(_ m: Pixmap, _ x: Int, _ y: Int) {
        guard isOn else { return }
        m.blit(hatLying, x - 5, y + 2)
    }
    /// On a pet whose head starts at `head` in its 22-wide picture at (x, y).
    static func petHat(_ m: Pixmap, _ x: Int, _ y: Int, head: (x: Int, y: Int), left: Bool) {
        guard isOn else { return }
        if left { m.blit(smallHat, x + 22 - head.x - 11, y + head.y - 5) } else { m.blit(smallHatLeft, x + head.x - 1, y + head.y - 5) }
    }

    // MARK: Lights and snow

    /// Every bulb on the eaves and the palms, on the whole picture.
    static let bulbs: [(x: Int, y: Int)] = {
        var all: [(x: Int, y: Int)] = []
        for (i, x) in stride(from: 20, to: 604, by: 11).enumerated() { all.append((x, 49 + [0, 1, 2, 1][i % 4])) }
        for right in [false, true] {
            for (i, y) in stride(from: 30, to: 182, by: 11).enumerated() {
                let trunk = 16 + Int(9 * sin(Double(y) / 190 * 1.7)) + i % 3 * 3
                all.append((right ? 566 + 56 - trunk : trunk - 2, (right ? 120 : 106) + 34 + y))
            }
        }
        return all
    }()
    static func isLit(_ i: Int, _ t: Double) -> Bool { (Int(t * 1.4) + i) % 4 != 0 }

    static func lights(_ m: Pixmap, _ t: Double) {
        for (i, b) in bulbs.enumerated() {
            let c = bulbColours[i % 4]
            m.rect(b.x, b.y - 1, 2, 1, 0x26483a)
            m.rect(b.x, b.y, 2, 3, isLit(i, t) ? c : Pixmap.mix(c, 0x20303a, 0.55))
        }
    }

    /// A light snowfall, outdoors only.
    static func snow(_ m: Pixmap, _ t: Double) {
        for i in 0 ..< 110 {
            let k = Double(i), speed = 13 + Double(i % 5) * 3
            let y = Int((k * 47 + t * speed).truncatingRemainder(dividingBy: Double(IslandScenery.height)))
            let x = Int((k * 83 + 9 * sin(t * 0.7 + k)).truncatingRemainder(dividingBy: Double(IslandScenery.width)))
            if y > 46, y < IslandScenery.top + OfficePlan.floorEnd, x > IslandScenery.left - 4, x < IslandScenery.width - IslandScenery.left + 4 { continue }
            m.rect(x, y, 1 + i % 2, 1 + i % 2, 0xffffff, 0.9)
        }
    }
}
