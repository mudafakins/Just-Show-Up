import CoreGraphics
import Foundation

// Original pixel art for the virtual office, all drawn in code: the floor plan, the
// furniture and the little people. Nothing here knows about calls or teammates.

/// A small picture made of whole pixels. Colours are 0xRRGGBB; 0 alpha means empty.
final class Pixmap {
    let width: Int, height: Int
    let px: UnsafeMutablePointer<UInt32>
    /// Where (0, 0) is, for drawing the floor plan inside a bigger picture.
    var originX = 0, originY = 0

    init(_ width: Int, _ height: Int) {
        self.width = width
        self.height = height
        px = .allocate(capacity: width * height)
        px.initialize(repeating: 0, count: width * height)
    }

    deinit { px.deallocate() }

    /// 0xRRGGBB as it's stored (bytes R, G, B, A).
    static func pack(_ c: Int) -> UInt32 {
        UInt32((c >> 16) & 255) | UInt32((c >> 8) & 255) << 8 | UInt32(c & 255) << 16 | 0xFF00_0000
    }

    static func mix(_ a: Int, _ b: Int, _ t: Double) -> Int {
        func m(_ s: Int) -> Int { Int(Double((a >> s) & 255) * (1 - t) + Double((b >> s) & 255) * t) << s }
        return m(16) | m(8) | m(0)
    }

    func rect(_ x: Int, _ y: Int, _ w: Int, _ h: Int, _ c: Int, _ alpha: Double = 1) {
        let x = x + originX, y = y + originY
        let x0 = max(0, x), x1 = min(width, x + w), y0 = max(0, y), y1 = min(height, y + h)
        guard x0 < x1, y0 < y1 else { return }
        let p = Self.pack(c)
        for yy in y0 ..< y1 {
            for i in (yy * width + x0) ..< (yy * width + x1) { px[i] = alpha >= 1 ? p : Self.blend(px[i], p, alpha) }
        }
    }

    private static func blend(_ under: UInt32, _ over: UInt32, _ alpha: Double) -> UInt32 {
        guard under >> 24 != 0 else { return under }
        let a = UInt32(alpha * 256)
        func m(_ s: UInt32) -> UInt32 { ((((under >> s) & 255) * (256 - a) + ((over >> s) & 255) * a) >> 8) << s }
        return m(0) | m(8) | m(16) | 0xFF00_0000
    }

    /// A rectangle with its corner pixels nibbled off.
    func soft(_ x: Int, _ y: Int, _ w: Int, _ h: Int, _ c: Int, _ alpha: Double = 1) {
        rect(x + 1, y, w - 2, 1, c, alpha)
        rect(x, y + 1, w, h - 2, c, alpha)
        rect(x + 1, y + h - 1, w - 2, 1, c, alpha)
    }

    func ellipse(_ cx: Int, _ cy: Int, _ rx: Int, _ ry: Int, _ c: Int, _ alpha: Double = 1) {
        guard ry > 0 else { return }
        for dy in -ry ... ry {
            let half = Int(Double(rx) * (1 - pow(Double(dy) / Double(ry), 2)).squareRoot())
            rect(cx - half, cy + dy, half * 2, 1, c, alpha)
        }
    }

    func blit(_ s: Pixmap, _ x: Int, _ y: Int, flipped: Bool = false) {
        let x = x + originX, y = y + originY
        for sy in 0 ..< s.height where y + sy >= 0 && y + sy < height {
            for sx in 0 ..< s.width where x + sx >= 0 && x + sx < width {
                let p = s.px[sy * s.width + (flipped ? s.width - 1 - sx : sx)]
                if p >> 24 != 0 { px[(y + sy) * width + x + sx] = p }
            }
        }
    }

    /// Only the top rows.
    func blit(_ s: Pixmap, _ x: Int, _ y: Int, rows: Int) {
        let top = Pixmap(s.width, min(rows, s.height))
        top.px.update(from: s.px, count: top.width * top.height)
        blit(top, x, y)
    }

    func copy(from s: Pixmap) { px.update(from: s.px, count: width * height) }

    /// Puts a dark line round everything drawn so far.
    func outlined(_ c: Int) -> Pixmap {
        let out = Pixmap(width, height), line = Self.pack(c)
        func full(_ x: Int, _ y: Int) -> Bool { x >= 0 && y >= 0 && x < width && y < height && px[y * width + x] >> 24 != 0 }
        for y in 0 ..< height {
            for x in 0 ..< width {
                if full(x, y) { out.px[y * width + x] = px[y * width + x] }
                else if full(x - 1, y) || full(x + 1, y) || full(x, y - 1) || full(x, y + 1) { out.px[y * width + x] = line }
            }
        }
        return out
    }

    func image() -> CGImage? {
        let data = Data(bytes: px, count: width * height * 4)
        guard let provider = CGDataProvider(data: data as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                       space: CGColorSpace(name: CGColorSpace.sRGB)!,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }

    private static let font: [Character: [String]] = [
        "R": ["##.", "#.#", "##.", "#.#", "#.#"], "O": ["###", "#.#", "#.#", "#.#", "###"], "M": ["#.#", "###", "###", "#.#", "#.#"],
        "L": ["#..", "#..", "#..", "#..", "###"], "U": ["#.#", "#.#", "#.#", "#.#", "###"], "N": ["##.", "#.#", "#.#", "#.#", "#.#"],
        "G": ["###", "#..", "#.#", "#.#", "###"], "E": ["###", "#..", "##.", "#..", "###"],
        "B": ["##.", "#.#", "##.", "#.#", "##."], "A": [".#.", "#.#", "###", "#.#", "#.#"], "C": ["###", "#..", "#..", "#..", "###"],
        "H": ["#.#", "#.#", "###", "#.#", "#.#"],
        "1": [".#.", "##.", ".#.", ".#.", "###"], "2": ["###", "..#", "###", "#..", "###"], "3": ["###", "..#", ".##", "..#", "###"],
        "0": ["###", "#.#", "#.#", "#.#", "###"], "4": ["#.#", "#.#", "###", "..#", "..#"], "5": ["###", "#..", "###", "..#", "###"], "6": ["###", "#..", "###", "#.#", "###"],
        "7": ["###", "..#", ".#.", ".#.", ".#."], "8": ["###", "#.#", "###", "#.#", "###"], "9": ["###", "#.#", "###", "..#", "###"],
        "z": ["###", "..#", ".#.", "#..", "###"],
    ]

    func text(_ s: String, _ x: Int, _ y: Int, _ c: Int) {
        for (i, ch) in s.enumerated() {
            for (r, row) in (Self.font[ch] ?? []).enumerated() {
                for (k, cell) in row.enumerated() where cell == "#" { rect(x + i * 4 + k, y + r, 1, 1, c) }
            }
        }
    }
}

/// Where everything stands, in picture pixels. Room 0 is the lounge.
enum OfficePlan {
    static let width = 560, height = 360
    static let roomWidth = 180, wallHeight = 56, floorEnd = 262
    static func left(_ room: Int) -> Int { 5 + (room - 1) * 185 }
    static func center(_ room: Int) -> Int { left(room) + 90 }

    struct Block { let x: Int, y: Int, w: Int, h: Int }
    static let deskSize = (w: 68, h: 32)
    /// Four two-seat desks in each room: top-left corners, from the room's left edge.
    static let desks = [(10, 94), (102, 94), (10, 168), (102, 168)]
    static let sofas = [(150, 284), (344, 284)]
    static let sofaWidth = 66

    struct Spot { let point: CGPoint; let atDesk: Bool; let sits: Bool }

    /// Places for people in a room: chairs first, then standing room.
    static func spots(_ room: Int) -> [Spot] {
        if room == 0 {
            let sofa = sofas.flatMap { s in [11, 33, 55].map { Spot(point: CGPoint(x: s.0 + $0, y: s.1 + 19), atDesk: false, sits: true) } }
            let stand = [(56, 322), (240, 334), (320, 334), (505, 322), (120, 342), (440, 342), (280, 316), (200, 346), (360, 346), (520, 344)]
            return sofa + stand.map { Spot(point: CGPoint(x: $0.0, y: $0.1), atDesk: false, sits: false) }
        }
        let x = left(room)
        let chairs = desks.flatMap { d in [17, 51].map { Spot(point: CGPoint(x: x + d.0 + $0, y: d.1 - 2), atDesk: true, sits: true) } }
        let stand = [(70, 224), (110, 224), (90, 150), (50, 150), (130, 150), (90, 236)]
        return chairs + stand.map { Spot(point: CGPoint(x: x + $0.0, y: $0.1), atDesk: false, sits: false) }
    }

    /// The room a point is in: 1–3, 0 for the lounge, nil in a doorway.
    static func room(at p: CGPoint) -> Int? {
        if p.y > 266 { return 0 }
        if p.y > 242 { return nil }
        return clickedRoom(p)
    }

    /// The same without doorways, for clicks.
    static func clickedRoom(_ p: CGPoint) -> Int {
        p.y >= CGFloat(floorEnd) ? 0 : min(3, max(1, Int((p.x - 2) / 185) + 1))
    }

    /// What feet can't cross.
    static let blocks: [Block] = {
        var b = [Block(x: 0, y: 0, w: width, h: wallHeight + 3), Block(x: 0, y: 355, w: width, h: 5)]
        for wall in 0 ... 3 { b.append(Block(x: wall * 185, y: 0, w: 5, h: floorEnd)) }
        for room in 1 ... 3 {
            let x = left(room)
            b += desks.map { Block(x: x + $0.0, y: $0.1, w: deskSize.w, h: deskSize.h) }
            // The front wall, either side of the doorway.
            b += [Block(x: x, y: 247, w: 74, h: 15), Block(x: x + 106, y: 247, w: 74, h: 15)]
            b += [Block(x: x + 2, y: 226, w: 46, h: 18), Block(x: x + 132, y: 226, w: 46, h: 18)]
        }
        b += sofas.map { Block(x: $0.0 - 3, y: $0.1 + 4, w: sofaWidth + 6, h: 17) }
        b += [Block(x: 4, y: 268, w: 44, h: 28), Block(x: 512, y: 268, w: 44, h: 28), Block(x: 0, y: 0, w: 1, h: height), Block(x: width - 1, y: 0, w: 1, h: height)]
        return b
    }()

    // Finding a way: a coarse grid of where feet can go.
    static let cell = 4, cols = width / cell, rows = height / cell
    static let open: [Bool] = {
        var grid = [Bool](repeating: true, count: cols * rows)
        for r in 0 ..< rows {
            for c in 0 ..< cols {
                let x = c * cell + 2, y = r * cell + 2
                // People are about 10 wide at the feet.
                if blocks.contains(where: { x > $0.x - 5 && x < $0.x + $0.w + 5 && y > $0.y - 1 && y < $0.y + $0.h + 2 }) { grid[r * cols + c] = false }
            }
        }
        return grid
    }()

    private static func index(_ p: CGPoint) -> Int? {
        guard p.x >= 0, p.y >= 0, p.x < CGFloat(width), p.y < CGFloat(height) else { return nil }
        return Int(p.y) / cell * cols + Int(p.x) / cell
    }

    private static func middle(_ i: Int) -> CGPoint { CGPoint(x: i % cols * cell + 2, y: i / cols * cell + 2) }

    static func isOpen(_ p: CGPoint) -> Bool { index(p).map { open[$0] } ?? false }

    /// With `island`, also clear of the furniture in the open (in the office or on the island).
    static func nearestOpen(_ p: CGPoint, within limit: Double = .infinity, island: Bool? = nil) -> CGPoint? {
        if island.map({ isFree(p, $0) }) ?? isOpen(p) { return p }
        let open = island.map(free) ?? open
        var best: CGPoint?, distance = limit
        for i in open.indices where open[i] {
            let q = middle(i), d = hypot(q.x - p.x, q.y - p.y)
            if d < distance { best = q; distance = d }
        }
        return best
    }

    static func clearLine(_ a: CGPoint, _ b: CGPoint, island: Bool? = nil) -> Bool {
        let steps = max(1, Int(hypot(b.x - a.x, b.y - a.y) / 2))
        return (0 ... steps).allSatisfy { i in
            let t = CGFloat(i) / CGFloat(steps)
            let p = CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
            return island.map { isFree(p, $0) } ?? isOpen(p)
        }
    }

    /// Corners to walk through from `a` to `b`, ending exactly at `b` (which may be a chair).
    static func path(from a: CGPoint, to b: CGPoint, island: Bool? = nil) -> [CGPoint] {
        if clearLine(a, b, island: island) { return [b] }
        let open = island.map(free) ?? open
        guard let start = nearestOpen(a, island: island), let end = nearestOpen(b, island: island), let s = index(start), let e = index(end) else { return [b] }
        // Breadth first from the goal, so walking downhill from the start gives the way.
        var cost = [Int](repeating: -1, count: open.count), queue = [e], head = 0
        cost[e] = 0
        func neighbours(_ i: Int) -> [Int] {
            let c = i % cols, r = i / cols
            func ok(_ c: Int, _ r: Int) -> Bool { c >= 0 && r >= 0 && c < cols && r < rows && open[r * cols + c] }
            var out: [Int] = []
            for (dc, dr) in [(1, 0), (-1, 0), (0, 1), (0, -1)] where ok(c + dc, r + dr) { out.append((r + dr) * cols + c + dc) }
            for (dc, dr) in [(1, 1), (-1, 1), (1, -1), (-1, -1)] where ok(c + dc, r + dr) && ok(c + dc, r) && ok(c, r + dr) { out.append((r + dr) * cols + c + dc) }
            return out
        }
        while head < queue.count, cost[s] < 0 {
            let i = queue[head]; head += 1
            for n in neighbours(i) where cost[n] < 0 { cost[n] = cost[i] + 1; queue.append(n) }
        }
        guard cost[s] >= 0 else { return [b] }
        var raw = [start], i = s
        while i != e {
            guard let next = neighbours(i).filter({ cost[$0] >= 0 }).min(by: { cost[$0] < cost[$1] }), cost[next] < cost[i] else { break }
            i = next
            raw.append(middle(i))
        }
        raw.append(end)
        // Pull the string tight: skip corners you can see past.
        var way = [start], at = 0
        while at < raw.count - 1 {
            var far = raw.count - 1
            while far > at + 1, !clearLine(raw[at], raw[far], island: island) { far -= 1 }
            way.append(raw[far])
            at = far
        }
        if way.last != b { way.append(b) }
        return way
    }
}

/// How someone looks, worked out from their id so it's the same on every screen.
struct OfficeLook: Hashable {
    var hair: Int, hairColour: Int, skin: Int, shirt: Int

    init(id: UUID, shirt: Int) {
        let h = Self.hash(id)
        hair = Int(h % 6)
        hairColour = [0x3b2a26, 0x6b3f26, 0xa8602f, 0xd9a441, 0x2a2d45, 0x8a3b4c][Int(h / 7 % 6)]
        skin = [0xf6d0b1, 0xe8b48c, 0xc98d63, 0x9c6644, 0x74492f][Int(h / 53 % 5)]
        self.shirt = shirt
    }

    /// Swift's own hash changes every launch; this one never does.
    static func hash(_ id: UUID) -> UInt32 {
        id.uuidString.uppercased().utf8.reduce(2_166_136_261) { ($0 ^ UInt32($1)) &* 16_777_619 }
    }
}

enum OfficeFacing: Int { case down, up, left, right }

/// A person, 22 × 31 pixels. Feet at the bottom, middle at x = 11.
@MainActor
enum OfficeSprites {
    struct Pose: Hashable {
        var facing = OfficeFacing.down.rawValue
        /// 0 standing, 1 and 2 the two steps.
        var step = 0
        var blink = false, mouthOpen = false, sitting = false
        /// One arm in the air; 2 is the other end of a wave.
        var armUp = 0
    }

    static let width = 22, height = 31
    private struct Key: Hashable { let look: OfficeLook, pose: Pose }
    private static var cache: [Key: Pixmap] = [:]

    static func person(_ look: OfficeLook, _ pose: Pose) -> Pixmap {
        let key = Key(look: look, pose: pose)
        if let hit = cache[key] { return hit }
        let made = draw(look, pose)
        cache[key] = made
        return made
    }

    private static func draw(_ l: OfficeLook, _ p: Pose) -> Pixmap {
        let g = Pixmap(width, height)
        let facing = OfficeFacing(rawValue: p.facing) ?? .down
        let side = facing == .left || facing == .right, back = facing == .up
        let dark = 0x1d1a2f
        let shirtDark = Pixmap.mix(l.shirt, 0x201a40, 0.32), shirtLight = Pixmap.mix(l.shirt, 0xffffff, 0.25)
        let hair = l.hairColour, hairLight = Pixmap.mix(hair, 0xffffff, 0.22), hairDark = Pixmap.mix(hair, 0x140f24, 0.35)
        let skinDark = Pixmap.mix(l.skin, 0x7a3040, 0.25)
        let trousers = 0x3c4468, shoes = 0x26283d

        // Long hair falls behind the body.
        if l.hair == 4, !back { g.soft(4, 10, 14, 11, hairDark) }

        // Legs
        if p.sitting {
            g.rect(6, 25, 4, 3, trousers); g.rect(12, 25, 4, 3, trousers)
            g.rect(6, 28, 4, 2, shoes); g.rect(12, 28, 4, 2, shoes)
        } else if side {
            let spread = p.step == 1 ? 3 : p.step == 2 ? -1 : 1
            g.rect(9 - spread, 24, 4, 4, Pixmap.mix(trousers, 0, 0.25)); g.rect(9 - spread, 28, 5, 2, shoes)
            g.rect(9 + spread, 24, 4, 4, trousers); g.rect(9 + spread, 28, 5, 2, shoes)
        } else {
            let l1 = p.step == 1 ? 2 : 0, l2 = p.step == 2 ? 2 : 0
            g.rect(7, 24, 3, 4 - l1, trousers); g.rect(7, 28 - l1, 3, 2, shoes)
            g.rect(12, 24, 3, 4 - l2, trousers); g.rect(12, 28 - l2, 3, 2, shoes)
        }

        // Body and arms
        g.soft(6, 16, 10, 9, l.shirt)
        g.rect(6, 22, 10, 2, shirtDark)
        g.rect(7, 16, 8, 1, shirtLight)
        if side {
            let swing = p.step == 1 ? -2 : p.step == 2 ? 2 : 0
            if p.armUp == 0 { g.rect(9 + swing, 18, 4, 5, shirtDark); g.rect(9 + swing, 23, 4, 2, l.skin) }
        } else {
            let a1 = p.step == 1 ? 1 : 0, a2 = p.step == 2 ? 1 : 0
            g.rect(4, 17, 2, 5 - a1, shirtDark); g.rect(4, 22 - a1, 2, 2, l.skin)
            if p.armUp == 0 { g.rect(16, 17, 2, 5 - a2, shirtDark); g.rect(16, 22 - a2, 2, 2, l.skin) }
            if !back { g.rect(9, 16, 4, 1, skinDark); g.rect(10, 17, 2, 1, skinDark) }
        }

        // Head (drawn facing right when sideways, then mirrored for left)
        g.soft(4, 5, 14, 12, l.skin)
        g.rect(5, 16, 12, 1, skinDark)
        if side {
            g.rect(4, 4, 7, 8, hair)
            g.rect(14, 10, 2, p.blink ? 1 : 3, dark)
            if !p.blink { g.rect(14, 10, 1, 1, 0xffffff) }
            g.rect(11, 13, 2, 1, 0xf08c8c, 0.6)
            g.rect(15, 14, 2, p.mouthOpen ? 2 : 1, 0x8a3b3b)
        } else if !back {
            for x in [7, 13] {
                g.rect(x, p.blink ? 12 : 10, 2, p.blink ? 1 : 3, dark)
                if !p.blink { g.rect(x, 10, 1, 1, 0xffffff) }
            }
            g.rect(5, 13, 2, 1, 0xf08c8c, 0.6); g.rect(15, 13, 2, 1, 0xf08c8c, 0.6)
            g.rect(10, 14, 2, p.mouthOpen ? 2 : 1, 0x8a3b3b)
        }

        // Hair
        let cap = l.hair == 5
        let top = cap ? l.shirt : hair, topLight = cap ? shirtLight : hairLight
        g.soft(4, 3, 14, 5, top)
        g.rect(6, 2, 10, 1, top)
        g.rect(7, 3, 6, 1, topLight)
        if back {
            g.soft(4, 4, 14, l.hair == 1 || l.hair == 4 ? 13 : 10, cap ? shirtDark : hair)
            g.rect(6, 5, 8, 1, topLight)
            if cap { g.rect(5, 12, 12, 3, hair) }
        } else if !cap {
            // A fringe
            g.rect(4, 7, 3, 3, hair)
            if !side { g.rect(15, 7, 3, 3, hair); g.rect(8, 8, 3, 1, hair) }
        }
        switch l.hair {
        case 1: // bob
            g.rect(3, 6, 2, 10, hair)
            if !side { g.rect(17, 6, 2, 10, hair) }
        case 2: // spikes
            for x in [5, 9, 13] { g.rect(x, 1, 3, 2, hair); g.rect(x + 1, 0 + 1, 1, 1, hairLight) }
        case 3: // two buns
            for x in side ? [3] : [2, 15] { g.soft(x, 1, 5, 5, hair); g.rect(x + 1, 2, 2, 1, hairLight) }
        case 4: // long
            g.rect(3, 6, 2, 13, hair)
            if !side { g.rect(17, 6, 2, 13, hair) }
            if back { g.soft(4, 6, 14, 15, hair); g.rect(8, 8, 1, 11, hairDark); g.rect(13, 8, 1, 11, hairDark) }
        case 5: // beanie
            g.rect(4, 7, 14, 2, shirtDark); g.soft(9, 1, 4, 2, shirtLight)
        default: break
        }

        if p.armUp > 0 {
            let tip = p.armUp == 2 ? 1 : 0
            g.rect(16, 14, 3, 5, shirtDark); g.rect(17, 9, 2, 5, shirtDark); g.rect(17 + tip, 6, 3, 3, l.skin)
        }

        let lined = g.outlined(dark)
        guard facing == .left else { return lined }
        let mirrored = Pixmap(width, height)
        mirrored.blit(lined, 0, 0, flipped: true)
        return mirrored
    }
}

/// The building and its furniture.
@MainActor
enum OfficeScenery {
    private static let ink = 0x1a1830
    struct Theme { let wall: Int, floor: Int, rug: Int, accent: Int }
    static let themes = [
        Theme(wall: 0x6a6da8, floor: 0x3a4578, rug: 0x4f62a8, accent: 0x8fb4ff),
        Theme(wall: 0x4f8c8c, floor: 0x2f5a66, rug: 0x3f8579, accent: 0x7fe0c0),
        Theme(wall: 0x95608f, floor: 0x573a66, rug: 0x8a4f86, accent: 0xffa9c6),
    ]

    /// Everything flat or against a wall: painted once.
    static let ground: Pixmap = {
        let m = Pixmap(OfficePlan.width, OfficePlan.height)
        m.rect(0, 0, m.width, m.height, ink)
        for room in 1 ... 3 { paintRoom(m, room) }
        paintLounge(m)
        return m
    }()

    private static func paintRoom(_ m: Pixmap, _ room: Int) {
        let t = themes[room - 1], x = OfficePlan.left(room), w = OfficePlan.roomWidth, wall = OfficePlan.wallHeight
        // Floor tiles
        m.rect(x, wall, w, OfficePlan.floorEnd - wall, t.floor)
        for r in 0 ..< 11 {
            for c in 0 ..< 9 where (r + c) % 2 == 0 { m.rect(x + c * 20, wall + r * 20, 20, min(20, OfficePlan.floorEnd - wall - r * 20), 0xffffff, 0.035) }
        }
        m.rect(x, wall, w, 5, 0x0a0820, 0.35)
        m.rect(x, wall + 5, w, 3, 0x0a0820, 0.18)
        m.rect(x, wall, 3, OfficePlan.floorEnd - wall, 0x0a0820, 0.25)
        // Rug by the door
        m.ellipse(x + 90, 222, 36, 13, Pixmap.mix(t.rug, 0, 0.3))
        m.ellipse(x + 90, 221, 34, 12, t.rug)
        m.ellipse(x + 90, 221, 27, 8, Pixmap.mix(t.rug, 0xffffff, 0.12))
        // Sunlight falling from the window
        for row in 0 ..< 120 { m.rect(x + 12 + row / 3, wall + row, 58 + row / 8, 1, 0xfff2c8, 0.13 * (1 - Double(row) / 120)) }

        // Wall
        m.rect(x, 0, w, wall, t.wall)
        for i in stride(from: 0, to: w, by: 12) { m.rect(x + i, 4, 1, wall - 8, 0, 0.05) }
        m.rect(x, 0, w, 4, Pixmap.mix(t.wall, 0, 0.55))
        m.rect(x, 4, w, 2, 0, 0.18)
        m.rect(x, wall - 5, w, 5, Pixmap.mix(t.wall, 0xffffff, 0.3))
        m.rect(x, wall - 1, w, 1, ink)

        // Window: sky, a cloud and a skyline
        m.rect(x + 10, 9, 62, 38, ink); m.rect(x + 11, 10, 60, 36, 0xe8e2f0)
        for i in 0 ..< 32 { m.rect(x + 13, 12 + i, 56, 1, Pixmap.mix(0x74c4ea, 0xd6f3ea, Double(i) / 32)) }
        m.soft(x + 20 + room * 6, 18, 16, 4, 0xffffff); m.soft(x + 24 + room * 6, 15, 8, 4, 0xffffff)
        for (i, h) in [9, 14, 7, 17, 11, 6, 13].enumerated() {
            let height = (h + room * 3) % 14 + 5
            m.rect(x + 13 + i * 8, 44 - height, 8, height, i % 2 == 0 ? 0x7ba6c4 : 0x6a93b5)
            for k in stride(from: 46 - height, to: 43, by: 4) { m.rect(x + 15 + i * 8, k, 2, 1, 0xd9eef5) }
        }
        m.rect(x + 40, 12, 2, 32, 0xe8e2f0); m.rect(x + 13, 27, 56, 1, 0xe8e2f0)
        m.rect(x + 8, 46, 66, 3, 0xf6f2fa); m.rect(x + 8, 49, 66, 1, ink, 0.5)

        // Sign, with a clock or picture under it
        m.soft(x + 75, 9, 30, 11, ink); m.soft(x + 76, 10, 28, 9, 0xf4efe2)
        m.text("ROOM \(room)", x + 79, 12, 0x2a2745)
        switch room {
        case 1:
            m.ellipse(x + 90, 34, 9, 8, ink); m.ellipse(x + 90, 34, 7, 6, 0xffffff)
            m.rect(x + 90, 29, 1, 6, ink); m.rect(x + 90, 34, 4, 1, 0xd9455f)
        case 2:
            m.rect(x + 81, 25, 18, 18, ink); m.rect(x + 82, 26, 16, 16, 0xf3e3bd)
            m.ellipse(x + 90, 36, 6, 4, 0x4c9a6a); m.rect(x + 82, 37, 16, 5, 0x3c7d8c); m.ellipse(x + 94, 30, 2, 2, 0xf08a4b)
        default:
            for (i, c) in [0xffd166, 0xef6f8f, 0x7fd6c2, 0xffffff].enumerated() {
                m.rect(x + 81 + i % 2 * 10, 25 + i / 2 * 10, 9, 9, ink, 0.35); m.rect(x + 80 + i % 2 * 10, 24 + i / 2 * 10, 9, 9, c)
                m.rect(x + 82 + i % 2 * 10, 27 + i / 2 * 10, 5, 1, ink, 0.4)
            }
        }
        // Wall screen (its picture is drawn live)
        m.soft(x + 112, 8, 60, 38, ink); m.rect(x + 114, 10, 56, 33, 0x2b2f4d)
        m.rect(x + 114, 44, 56, 1, 0x4a4e73)
    }

    private static func paintLounge(_ m: Pixmap) {
        let y0 = OfficePlan.floorEnd
        for r in 0 ..< 13 {
            m.rect(2, y0 + r * 8, m.width - 4, 8, r % 2 == 0 ? 0x94664a : 0x8c5f45)
            m.rect(2, y0 + r * 8, m.width - 4, 1, 0x744b38)
            for c in 0 ..< 7 { m.rect(c * 90 + (r * 37) % 90, y0 + r * 8, 1, 8, 0x744b38) }
        }
        m.rect(2, y0, m.width - 4, 4, 0x140a18, 0.3)
        // Rugs under the sofas, and a mat at each door
        for s in OfficePlan.sofas {
            m.soft(s.0 - 14, 300, 94, 38, 0x3f3763); m.soft(s.0 - 12, 302, 90, 34, 0x5a4f8c)
            for i in 0 ..< 11 { m.rect(s.0 - 8 + i * 8, 305, 4, 2, 0x8478bd); m.rect(s.0 - 8 + i * 8, 331, 4, 2, 0x8478bd) }
        }
        for room in 1 ... 3 {
            let x = OfficePlan.center(room), t = themes[room - 1]
            m.rect(x - 16, 246, 32, 18, Pixmap.mix(t.floor, 0, 0.25))
            m.soft(x - 13, 266, 26, 9, Pixmap.mix(t.rug, 0, 0.35)); m.soft(x - 12, 267, 24, 7, t.rug)
        }
        m.text("LOUNGE", 332, 346, 0xc79a72)
        m.rect(0, 0, 2, m.height, ink); m.rect(m.width - 2, 0, 2, m.height, ink); m.rect(0, m.height - 3, m.width, 3, ink)
    }

    // MARK: Things people can stand behind

    /// Something with height: `y` is where it meets the floor, for drawing in order.
    struct Prop {
        let picture: Pixmap; let x: Int, top: Int, y: Int
        /// What it's for, if you can click it.
        var use: Use?
        enum Use: Hashable { case drink(Int), sofa(Int), bed, lamp(Int), fan(Int), hoop, music(Int), arcade, relax(OfficeActivity) }
    }

    static let props: [Prop] = {
        var all: [Prop] = []
        for room in 1 ... 3 {
            let x = OfficePlan.left(room)
            for (i, d) in OfficePlan.desks.enumerated() {
                all.append(Prop(picture: desk(seed: room * 4 + i), x: x + d.0 - 1, top: d.1 - 5, y: d.1 + OfficePlan.deskSize.h))
                for s in [17, 51] { all.append(Prop(picture: chair, x: x + d.0 + s - 9, top: d.1 - 18, y: d.1 - 4)) }
            }
            // Front wall either side of the door
            for wx in [x, x + 106] { all.append(Prop(picture: lowWall(room), x: wx, top: 243, y: 262)) }
            all.append(Prop(picture: room == 1 ? cabinet : room == 2 ? plant(big: true) : OfficePlayArt.arcade, x: x + 3, top: 206, y: 243, use: room == 3 ? .arcade : nil))
            all.append(Prop(picture: OfficePlayArt.jukebox, x: x + 77, top: 49, y: 85, use: .music(room)))
            all.append(Prop(picture: cooler, x: x + 25, top: 206, y: 243, use: .drink(room)))
            all.append(Prop(picture: OfficePlayArt.lamp, x: x + 1, top: 35, y: 77, use: .lamp(room)))
            all.append(Prop(picture: OfficePlayArt.fan, x: x + 163, top: 35, y: 77, use: .fan(room)))
            if room == 3 {
                all.append(Prop(picture: daybed, x: x + 128, top: 206, y: 244, use: .bed))
            } else {
                all.append(Prop(picture: plant(big: room != 2), x: x + 153, top: 206, y: 244))
                all.append(Prop(picture: shelf, x: x + 130, top: 206, y: 243))
            }
        }
        for (i, s) in OfficePlan.sofas.enumerated() { all.append(Prop(picture: sofa, x: s.0 - 3, top: s.1 - 6, y: s.1 + 17, use: .sofa(i))) }
        all.append(Prop(picture: OfficeRelaxArt.table, x: 263, top: 298, y: 327, use: .relax(.fire)))
        for s in OfficeActivity.fire.spots { all.append(Prop(picture: OfficeRelaxArt.stool, x: Int(s.x) - 9, top: Int(s.y) - 1, y: Int(s.y))) }
        all.append(Prop(picture: OfficeRelaxArt.tank, x: 413, top: 311, y: 347, use: .relax(.fish)))
        all.append(Prop(picture: OfficeRelaxArt.pitBack, x: 144, top: 331, y: 340, use: .relax(.swim)))
        all.append(Prop(picture: OfficeRelaxArt.pitFront, x: 144, top: 340, y: 356, use: .relax(.swim)))
        all.append(Prop(picture: Pixmap(1, 1), x: 500, top: 340, y: 343, use: .relax(.castle)))
        all.append(Prop(picture: OfficePlayArt.jukebox, x: 421, top: 255, y: 291, use: .music(0)))
        all.append(Prop(picture: OfficePlayArt.hoop, x: 111, top: 232, y: 297, use: .hoop))
        all.append(Prop(picture: coffeeBar, x: 4, top: 262, y: 297, use: .drink(0)))
        all.append(Prop(picture: snackBar, x: 512, top: 262, y: 297))
        return all.sorted { $0.y < $1.y }
    }()

    private static func made(_ w: Int, _ h: Int, line: Bool = true, _ draw: (Pixmap) -> Void) -> Pixmap {
        let m = Pixmap(w, h)
        draw(m)
        return line ? m.outlined(ink) : m
    }

    /// 70 × 38: five rows for things that stick up, then the top, then the front.
    private static func desk(seed: Int) -> Pixmap {
        made(70, 38) { m in
            let wood = 0xd19a62
            m.rect(3, 21, 64, 13, 0x8d5d42)
            m.rect(3, 21, 64, 2, 0x6d4535)
            m.rect(34, 23, 2, 11, 0x7a4f3a)
            m.rect(3, 34, 4, 3, 0x5d3b30); m.rect(63, 34, 4, 3, 0x5d3b30)
            m.soft(1, 5, 68, 16, wood)
            m.rect(2, 5, 66, 2, 0xe6b57c); m.rect(1, 19, 68, 2, 0xb27b4c)
            for (i, x) in [18, 52].enumerated() {
                // Laptop, seen from behind
                m.soft(x - 8, 8, 16, 10, 0x3d4263); m.soft(x - 7, 8, 14, 8, 0x7f88b3)
                m.rect(x - 6, 8, 12, 1, 0xaab2d6); m.rect(x - 1, 11, 2, 2, 0xe9ecff)
                m.rect(x - 9, 17, 18, 1, 0x2d3150)
                switch (seed + i * 3) % 5 {
                case 0: m.rect(x + 10, 10, 4, 5, 0xf1f1f6); m.rect(x + 14, 11, 1, 3, 0xf1f1f6); m.rect(x + 11, 10, 2, 1, 0x6b4028)
                case 1: m.rect(x - 15, 9, 6, 8, 0xf6f3e8); m.rect(x - 14, 11, 4, 1, 0xa9a5b8); m.rect(x - 14, 13, 3, 1, 0xa9a5b8)
                case 2: m.rect(x + 9, 6, 6, 3, 0xd9556b); m.rect(x + 9, 9, 6, 3, 0x4d8fd1); m.rect(x + 9, 12, 6, 3, 0xf2c14e)
                case 3: m.rect(x - 14, 11, 4, 4, 0xb5593c); m.rect(x - 15, 6, 6, 5, 0x55a868); m.rect(x - 13, 5, 2, 3, 0x7cc98a)
                default: m.soft(x + 10, 11, 4, 4, 0x7fd6c2); m.rect(x + 11, 8, 1, 3, 0xf2c14e); m.rect(x + 13, 7, 1, 4, 0xd9556b)
                }
            }
        }
    }

    private static let chair = made(18, 22) { m in
        m.soft(2, 2, 14, 13, 0x3b3f66); m.soft(3, 3, 12, 10, 0x555b8e); m.rect(4, 3, 10, 1, 0x7279b0)
        m.rect(7, 15, 4, 5, 0x2c2f4d)
    }

    private static func lowWall(_ room: Int) -> Pixmap {
        made(74, 19, line: false) { m in
            let c = themes[room - 1].wall
            m.rect(0, 0, 74, 19, ink)
            m.rect(0, 1, 74, 4, Pixmap.mix(c, 0xffffff, 0.35))
            m.rect(0, 5, 74, 13, Pixmap.mix(c, 0, 0.25))
            m.rect(0, 5, 74, 2, 0, 0.2); m.rect(0, 15, 74, 3, Pixmap.mix(c, 0, 0.45))
        }
    }

    private static func plant(big: Bool) -> Pixmap {
        made(24, 40) { m in
            m.rect(7, 28, 10, 9, 0xb4573d); m.rect(6, 27, 12, 3, 0xd0704f); m.rect(8, 36, 8, 2, 0x8d3f2f)
            let a = 0x2f7d57, b = 0x46a56c, c = 0x79cf8a
            if big {
                m.ellipse(12, 17, 9, 9, a); m.ellipse(7, 12, 5, 5, b); m.ellipse(16, 11, 5, 6, b); m.ellipse(12, 7, 5, 5, b); m.ellipse(12, 19, 6, 4, b)
                for (x, y) in [(5, 10), (11, 5), (16, 8), (10, 14), (15, 17), (7, 19)] { m.rect(x, y, 3, 1, c) }
                m.rect(6, 15, 2, 2, 0xf26d6d); m.rect(17, 14, 2, 2, 0xf26d6d)
            } else {
                m.rect(11, 14, 2, 14, a)
                for (x, y, w) in [(3, 18, 8), (13, 15, 8), (5, 11, 7), (12, 9, 7), (9, 6, 6)] { m.soft(x, y, w, 5, b); m.rect(x + 1, y + 1, w - 3, 1, c) }
            }
        }
    }

    private static let cabinet = made(24, 39) { m in
        m.rect(2, 12, 20, 25, 0x6f769f); m.rect(2, 12, 20, 3, 0x9aa1c9)
        for y in [17, 24, 31] { m.rect(4, y, 16, 5, 0x5a608a); m.rect(10, y + 2, 4, 1, 0xdfe3f7) }
        m.rect(5, 7, 9, 5, 0x343a5c); m.rect(6, 5, 7, 3, 0xf2f2f7); m.rect(16, 8, 3, 4, 0xf2c14e)
    }

    private static let shelf = made(24, 39) { m in
        m.rect(2, 6, 20, 31, 0x7a4c37); m.rect(2, 6, 20, 2, 0xb07a54)
        let books = [0xd9556b, 0x4d8fd1, 0xf2c14e, 0x55a868, 0xa07fd6, 0xf1f1f6]
        for (r, y) in [9, 19, 29].enumerated() {
            m.rect(3, y, 18, 8, 0x4e2f27)
            for i in 0 ..< 6 { let h = 5 + (i * 3 + r) % 3; m.rect(4 + i * 3, y + 8 - h, 2, h, books[(i + r * 2) % 6]) }
        }
    }

    private static let cooler = made(24, 39) { m in
        m.soft(6, 3, 12, 13, 0x8fd3f0); m.rect(8, 5, 2, 8, 0xd8f3ff); m.rect(6, 11, 12, 1, 0x64b4da)
        m.rect(5, 16, 14, 21, 0xe9ecf6); m.rect(5, 16, 14, 2, 0xffffff); m.rect(5, 33, 14, 4, 0xb8bed4)
        m.rect(8, 21, 3, 3, 0x4d8fd1); m.rect(13, 21, 3, 3, 0xd9556b); m.rect(7, 26, 10, 2, 0x9298b5)
    }

    private static let daybed = made(52, 40) { m in
        m.soft(2, 8, 48, 14, 0x7a5fc0); m.rect(4, 8, 44, 2, 0xa78be6)
        m.soft(1, 20, 50, 11, 0x9a7fdc); m.rect(3, 20, 46, 1, 0xc4adf5); m.rect(2, 29, 48, 5, 0x5d469c)
        m.soft(3, 13, 12, 10, 0xfff4e0); m.rect(5, 14, 7, 1, 0xffffff)
        m.rect(4, 34, 4, 3, 0x5d3b30); m.rect(44, 34, 4, 3, 0x5d3b30)
    }
    private static let sofa = made(72, 30) { m in
        m.soft(4, 2, 64, 16, 0xc95d63); m.rect(6, 2, 60, 2, 0xe88a86)
        for x in [25, 46] { m.rect(x, 4, 1, 12, 0x9d434f) }
        m.soft(5, 15, 62, 9, 0xe07a78); m.rect(6, 22, 60, 4, 0xa94b56)
        for x in [25, 46] { m.rect(x, 15, 1, 8, 0xa94b56) }
        m.soft(1, 9, 6, 17, 0xb9525b); m.soft(65, 9, 6, 17, 0xb9525b); m.rect(2, 9, 4, 1, 0xe88a86); m.rect(66, 9, 4, 1, 0xe88a86)
        m.rect(4, 26, 4, 2, 0x5d3b30); m.rect(64, 26, 4, 2, 0x5d3b30)
    }

    private static let coffeeBar = made(44, 36) { m in
        m.rect(1, 14, 42, 8, 0xe9dcc6); m.rect(1, 14, 42, 1, 0xffffff); m.rect(1, 22, 42, 12, 0x5f6b8f); m.rect(1, 22, 42, 2, 0x444d6e)
        m.rect(15, 24, 1, 10, 0x444d6e); m.rect(29, 24, 1, 10, 0x444d6e)
        m.soft(5, 3, 13, 14, 0x3a3e5c); m.rect(7, 5, 9, 3, 0xd9556b); m.rect(9, 10, 5, 5, 0x1f2238); m.rect(10, 12, 3, 3, 0xffffff)
        m.rect(23, 11, 4, 5, 0xffffff); m.rect(29, 11, 4, 5, 0xf2c14e); m.rect(35, 9, 5, 7, 0x7fd6c2)
    }

    private static let snackBar = made(44, 36) { m in
        m.rect(4, 1, 26, 33, 0xd9556b); m.rect(4, 1, 26, 3, 0xf48a94); m.rect(7, 6, 15, 20, 0x22284a)
        let snacks = [0xf2c14e, 0x7fd6c2, 0xff8fab, 0x8fb4ff, 0xffffff, 0x55a868]
        for r in 0 ..< 3 { for c in 0 ..< 4 { m.rect(8 + c * 3 + c / 2, 8 + r * 6, 2, 4, snacks[(r * 2 + c) % 6]) } }
        m.rect(24, 8, 4, 6, 0xffe08a); m.rect(7, 28, 15, 3, 0x7c2739)
        m.rect(33, 24, 8, 10, 0x6c7590); m.rect(32, 22, 10, 3, 0x9aa3bd)
    }
}
