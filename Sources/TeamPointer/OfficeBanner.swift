import Foundation

/// The little picture on the panel's Virtual Office button: the cabin from outside on a snowy
/// evening, or the same house by the sea when Christmas is put away (see `OfficeChristmas.isOn`).
/// The left side is kept quiet for the name and the faces.
@MainActor
enum OfficeBanner {
    static let width = 150, height = 44
    private static let ink = 0x2a1a24
    private static let doorway = 111

    /// Everything that doesn't move.
    private static let still: Pixmap = {
        let m = Pixmap(width, height), snowy = OfficeChristmas.isOn
        let top = snowy ? 0x141d4a : 0x3d3a78, low = snowy ? 0x4a5fa6 : 0xe58f6a
        for y in 0 ..< height { m.rect(0, y, width, 1, Pixmap.mix(top, low, min(1, Double(y) / 34))) }
        for (i, s) in [(6, 4), (17, 9), (29, 3), (41, 7), (54, 4), (66, 10), (77, 3), (90, 7), (103, 3), (146, 14)].enumerated() {
            m.rect(s.0, s.1, 1, 1, 0xffffff, i % 3 == 0 ? 0.9 : 0.55)
        }
        m.ellipse(74, 9, 4, 4, 0xf6f2d8); m.ellipse(76, 8, 3, 3, Pixmap.mix(top, low, 0.24))
        if snowy {
            // Hills, then the snow in front
            for x in 0 ..< width {
                let far = 28 + Int(3 * sin(Double(x) * 0.055 + 1) + 1.5 * sin(Double(x) * 0.13))
                m.rect(x, far, 1, height - far, 0x6d83c0)
                let near = 35 + Int(1.6 * sin(Double(x) * 0.08) + 0.8 * sin(Double(x) * 0.21))
                m.rect(x, near, 1, height - near, 0xdfeafa); m.rect(x, near, 1, 1, 0xffffff)
            }
            pine(m, 70, 35, 15); pine(m, 80, 37, 19); pine(m, 145, 37, 17)
        } else {
            m.rect(0, 28, width, 16, 0x3f7fa8); m.rect(0, 28, width, 1, 0xffc79a)
            for (x, y) in [(8, 31), (30, 33), (52, 31), (20, 36), (62, 34)] { m.rect(x, y, 7, 1, 0x8fc0d6, 0.7) }
            for x in 0 ..< width {
                let near = 36 + Int(1.6 * sin(Double(x) * 0.08) + 0.8 * sin(Double(x) * 0.21))
                m.rect(x, near, 1, height - near, 0xefd6a0); m.rect(x, near, 1, 1, 0xfbe9c4)
            }
        }
        house(m, snowy)
        return m
    }()

    private static func pine(_ m: Pixmap, _ x: Int, _ foot: Int, _ tall: Int) {
        m.rect(x - 1, foot - 2, 2, 3, 0x5a3826)
        for y in 0 ..< tall - 2 {
            let half = 1 + y % 5 + y / 4
            m.rect(x - half, foot - tall + y, half * 2, 1, y % 5 == 4 ? 0x1f4b35 : 0x2f6b47)
            if y % 5 < 2 { m.rect(x - half, foot - tall + y, half + (y % 5 == 0 ? half : 0), 1, 0xf4f9ff) }
        }
    }

    private static func house(_ m: Pixmap, _ snowy: Bool) {
        let wall = snowy ? 0xb06c38 : 0xf7f2e9, wallDark = snowy ? 0x7e4826 : 0xd9ccb6, roof = snowy ? 0x7a4a2c : 0xd98a5c, trim = snowy ? 0xd08e50 : 0xb98a5a
        // Chimney
        m.rect(127, 5, 7, 12, ink); m.rect(128, 6, 5, 11, 0x9c948c); m.rect(128, 9, 3, 1, 0x716a66); m.rect(130, 12, 3, 1, 0x716a66)
        if snowy { m.rect(127, 4, 7, 2, 0xffffff) }
        // Walls
        m.rect(86, 21, 51, 18, ink); m.rect(87, 21, 49, 17, wall)
        for y in stride(from: 24, to: 38, by: snowy ? 3 : 7) { m.rect(87, y, 49, 1, wallDark) }
        // Roof
        for y in 0 ..< 13 {
            let half = 17 + y
            m.rect(doorway - half - 1, 9 + y, half * 2 + 2, 1, ink)
            m.rect(doorway - half, 9 + y, half * 2, 1, y % 3 == 2 ? Pixmap.mix(roof, ink, 0.25) : roof)
        }
        if snowy {
            for x in doorway - 29 ..< doorway + 29 {
                let edge = max(0, abs(x - doorway) - 17), deep = 4 + Int(1.5 * sin(Double(x) * 0.5) + sin(Double(x) * 0.23))
                m.rect(x, 9 + edge, 1, min(deep, 13 - edge), 0xffffff)
                if x % 7 == 3 { m.rect(x, 22, 1, 2, 0xe6f1ff) }
            }
        } else { m.rect(doorway - 17, 9, 34, 1, 0xf0b088) }
        m.rect(doorway - 30, 21, 60, 1, trim)
        // The door, with its wreath
        m.rect(106, 26, 10, 13, ink); m.rect(107, 27, 8, 12, snowy ? 0xa8323a : 0x6c8562); m.rect(113, 33, 1, 1, 0xffd84d)
        if snowy { for (x, y) in [(110, 28), (111, 28), (109, 29), (112, 29), (109, 30), (112, 30), (110, 31), (111, 31)] { m.rect(x, y, 1, 1, 0x58b878) } }
        // The path
        for y in 39 ..< height { m.rect(106 - (y - 39), y, 10 + (y - 39) * 2, 1, snowy ? 0xb9cdea : 0xdcbd80) }
    }

    /// The picture `t` seconds in. `bright` turns the lamps up, for the pointer being over it.
    static func picture(_ t: Double, bright: Bool) -> Pixmap {
        let m = Pixmap(width, height), snowy = OfficeChristmas.isOn
        m.copy(from: still)
        // Warm windows, and their light on the ground
        let flicker = 0.04 * sin(t * 3.1) + 0.03 * sin(t * 7.3)
        for x in [91, 121] {
            m.rect(x - 2, 25, 14, 11, 0xffb347, (bright ? 0.42 : 0.24) + flicker)
            m.rect(x - 1, 26, 12, 9, ink); m.rect(x, 27, 10, 7, Pixmap.mix(0xffb84a, 0xfff0b0, (bright ? 0.6 : 0.3) + flicker * 2))
            m.rect(x, 32, 10, 2, 0xf09a3c, 0.5); m.rect(x + 5, 27, 1, 7, 0x7a4a2c); m.rect(x, 30, 10, 1, 0x7a4a2c)
            for y in 0 ..< 4 { m.rect(x - 1 - y, 39 + y, 12 + y * 2, 1, 0xffc766, (bright ? 0.5 : 0.32) * (1 - Double(y) / 5) + flicker) }
            if snowy { m.rect(x - 1, 35, 12, 1, 0xffffff) }
        }
        // Smoke
        for i in 0 ..< 3 {
            let k = (t * 0.22 + Double(i) / 3).truncatingRemainder(dividingBy: 1)
            m.ellipse(131 + Int(5 * k + 1.5 * sin(k * 6 + Double(i))), 4 - Int(k * 7), 1 + Int(k * 2), 1 + Int(k * 1.5), 0xdfe6f5, 0.5 * (1 - k))
        }
        guard snowy else { return m }
        // Coloured lights under the eaves
        for i in 0 ..< 10 {
            let c = OfficeChristmas.bulbColours[i % 4], lit = (Int(t * 1.4) + i) % 3 != 0
            m.rect(84 + i * 6, 22 + i % 2, 1, 2, lit ? c : Pixmap.mix(c, 0x20303a, 0.5))
        }
        for i in 0 ..< 34 {
            let k = Double(i), speed = 3.5 + Double(i % 4) * 1.2
            let y = Int((k * 17 + t * speed).truncatingRemainder(dividingBy: Double(height)))
            let x = Int((k * 41 + 3 * sin(t * 0.6 + k) + 6).truncatingRemainder(dividingBy: Double(width)))
            m.rect(x, y, 1, 1, 0xffffff, i % 3 == 0 ? 0.95 : 0.65)
        }
        return m
    }
}
