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
        "F": ["###", "#..", "##.", "#..", "#.."], "T": ["###", ".#.", ".#.", ".#.", ".#."], "P": ["###", "#.#", "###", "#..", "#.."],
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

/// Where everything stands, in picture pixels: two rooms side by side, the beach in front
/// of them, which is Room 3, and a boat on the water (0) for people in no room.
enum OfficePlan {
    static let width = 560, height = 424
    static let roomWidth = 272, wallHeight = 72, floorEnd = 250
    /// The rooms with walls.
    static let indoors = 1 ... 2
    /// The beach is measured from the plan's own edge.
    static func left(_ room: Int) -> Int { indoors.contains(room) ? 5 + (room - 1) * 278 : 0 }
    static func center(_ room: Int) -> Int { left(room) + 136 }

    struct Block { let x: Int, y: Int, w: Int, h: Int }
    /// Room 1's big shared table, from the room's left edge.
    static let table = Block(x: 50, y: 134, w: 172, h: 34)
    static let tableSeats = [74, 112, 160, 198]
    /// Room 2's, on the right: a sofa facing two armchairs, with a low table between and poufs
    /// behind it. The left of the room is for table tennis (see OfficeZoom.swift).
    static let couch = Block(x: 238, y: 118, w: 30, h: 60)
    static let armchairs = [132, 170], armchairsLeft = 150
    static let lowTable = Block(x: 184, y: 144, w: 48, h: 20)
    static let poufs = [190, 226]
    static let tennisTable = Block(x: 73, y: 141, w: 54, h: 49)
    /// Where Room 1's coin stand and Room 2's four in a row stand, along the front wall.
    static let coinStand = 165, fourTable = 160
    /// At Christmas a fireplace stands under Room 2's board.
    static let hearth = Block(x: 161, y: 72, w: 64, h: 26)
    /// The rows of deck chairs on the beach.
    static let sofas = [(60, 318), (434, 276)]
    static let sofaWidth = 66
    static let pier = Block(x: 374, y: 364, w: 28, h: 50)
    static let boat = Block(x: 422, y: 352, w: 156, h: 68)
    /// The way through the wall between the rooms.
    static let archway = (from: 114, to: 162)

    /// Where a room's board hangs, for drawings.
    static func board(_ room: Int) -> Block { Block(x: left(room) + (room == 1 ? 154 : 146), y: 9, w: 94, h: 55) }

    struct Spot { let point: CGPoint; let atDesk: Bool; let sits: Bool; var faces = OfficeFacing.down }

    /// How many of a room's seats are taken first: those that show faces, or leave elbow room.
    static func bestSeats(_ room: Int) -> Int { [5, 4, 6, 6][room] }

    /// Places for people in a room: seats first, then standing room.
    static func spots(_ room: Int) -> [Spot] { all[room] }
    private static let all: [[Spot]] = (0 ... 3).map { room in
        func seat(_ x: Int, _ y: Int, desk: Bool = false, _ faces: OfficeFacing = .down) -> Spot { Spot(point: CGPoint(x: left(room) + x, y: y), atDesk: desk, sits: true, faces: faces) }
        func stand(_ all: [(Int, Int)]) -> [Spot] { all.map { Spot(point: CGPoint(x: left(room) + $0.0, y: $0.1), atDesk: false, sits: false) } }
        switch room {
        case 0:
            return [(438, 388), (492, 388), (546, 388), (479, 402), (533, 402), (452, 402), (506, 402), (558, 402), (465, 388), (519, 388)].map { seat($0.0, $0.1) }
                + stand([(386, 402), (394, 398), (380, 398)])
        case 1:
            return tableSeats.map { seat($0, table.y - 2, desk: true) } + tableSeats.map { seat($0, 180, .up) }
                + stand([(110, 206), (166, 206), (118, 114), (30, 178), (238, 178), (200, 206)])
        case 2:
            return [seat(168, armchairs[0], .right), seat(250, 138, .left), seat(poufs[0], 130), seat(poufs[1], 130), seat(168, armchairs[1], .right), seat(250, 164, .left)]
                + stand([(140, 108), (236, 108), (30, 150), (156, 200), (34, 170), (242, 198)])
        default:
            return sofas.flatMap { s in [11, 33, 55].map { seat(s.0 + $0, s.1 + 19) } }
                + stand([(120, 298), (398, 306), (422, 322), (38, 306), (206, 330), (358, 350), (60, 354), (546, 314), (150, 298), (238, 358)])
        }
    }

    /// The room a point is in: 1 to 3, 0 for the boat and the end of the pier, nil in a doorway
    /// or further up the pier.
    static func room(at p: CGPoint) -> Int? {
        if isBoat(p) { return 0 }
        if isPier(p) { return p.y > 396 ? 0 : nil }
        if p.y > 254 { return 3 }
        return p.y > 232 ? nil : clickedRoom(p)
    }

    /// The same without doorways, for clicks.
    static func clickedRoom(_ p: CGPoint) -> Int { p.y >= CGFloat(floorEnd) ? (isBoat(p) ? 0 : 3) : p.x < 280 ? 1 : 2 }

    static func isIn(_ b: Block, _ p: CGPoint) -> Bool { p.x >= CGFloat(b.x) && p.x < CGFloat(b.x + b.w) && p.y >= CGFloat(b.y) && p.y < CGFloat(b.y + b.h) }
    static func isBoat(_ p: CGPoint) -> Bool { isIn(boat, p) }
    static func isPier(_ p: CGPoint) -> Bool { isIn(pier, p) && p.y >= 370 }

    /// Where the snow ends and the water begins: a bay on the right, for the boat.
    static func shore(_ x: Double) -> Double {
        let q = min(1, max(0, (x - 392) / 50)), bay = 34 * q * q * (3 - 2 * q)
        return 378 - bay - 50 * pow(min(1.05, abs(x - 280) / 312), 14)
    }
    static func isSea(_ p: CGPoint) -> Bool { p.y > shore(p.x) - 5 && !isBoat(p) && !isPier(p) }

    /// What feet can't cross.
    static let blocks: [Block] = {
        var b = [Block(x: 0, y: 0, w: width, h: wallHeight + 3), Block(x: 0, y: 0, w: 5, h: floorEnd), Block(x: 555, y: 0, w: 5, h: floorEnd),
                 Block(x: 277, y: 0, w: 6, h: archway.from), Block(x: 277, y: archway.to, w: 6, h: floorEnd - archway.to)]
        for room in indoors {
            let x = left(room)
            // The front wall, either side of the doorway, and what stands along it.
            b += [Block(x: x, y: 235, w: 120, h: 15), Block(x: x + 152, y: 235, w: 120, h: 15)]
            b += [Block(x: x, y: 214, w: 69, h: 21), Block(x: x + (room == 1 ? 196 : 232), y: 214, w: room == 1 ? 76 : 40, h: 21)]
        }
        let x1 = left(1), x2 = left(2)
        b += [Block(x: x1 + table.x, y: table.y, w: table.w, h: 52), Block(x: x1 + 20, y: 72, w: 52, h: 24), Block(x: x1 + 138, y: 72, w: 96, h: 26), Block(x: x1 + 238, y: 72, w: 14, h: 25)]
        b += [couch, lowTable, tennisTable, Block(x: armchairsLeft, y: 114, w: 30, h: 68)].map { Block(x: x2 + $0.x, y: $0.y, w: $0.w, h: $0.h) }
        b.append(Block(x: x2 + 74, y: 72, w: 40, h: 25))
        if OfficeChristmas.isOn { b.append(Block(x: x2 + hearth.x, y: hearth.y, w: hearth.w, h: hearth.h)) }
        // The beach
        b += sofas.map { Block(x: $0.0 - 3, y: $0.1 + 4, w: sofaWidth + 6, h: 17) }
        b += [Block(x: 4, y: 256, w: 44, h: 28), Block(x: 0, y: 0, w: 1, h: height), Block(x: width - 1, y: 0, w: 1, h: height)]
        // The water, but for the pier
        b += [Block(x: 0, y: 367, w: 372, h: 57), Block(x: 0, y: 356, w: 26, h: 20), Block(x: 404, y: 336, w: 156, h: 88), Block(x: 524, y: 320, w: 36, h: 20), Block(x: 372, y: 410, w: 32, h: 14)]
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

    /// With `clear`, also off the furniture standing in the open.
    static func nearestOpen(_ p: CGPoint, within limit: Double = .infinity, clear: Bool = false) -> CGPoint? {
        if clear ? isFree(p) : isOpen(p) { return p }
        let open = clear ? free : open
        var best: CGPoint?, distance = limit
        for i in open.indices where open[i] {
            let q = middle(i), d = hypot(q.x - p.x, q.y - p.y)
            if d < distance { best = q; distance = d }
        }
        return best
    }

    static func clearLine(_ a: CGPoint, _ b: CGPoint, clear: Bool = false) -> Bool {
        let steps = max(1, Int(hypot(b.x - a.x, b.y - a.y) / 2))
        return (0 ... steps).allSatisfy { i in
            let t = CGFloat(i) / CGFloat(steps)
            let p = CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
            return clear ? isFree(p) : isOpen(p)
        }
    }

    /// Corners to walk through from `a` to `b`, ending exactly at `b` (which may be a chair).
    static func path(from a: CGPoint, to b: CGPoint, clear: Bool = false) -> [CGPoint] {
        if clearLine(a, b, clear: clear) { return [b] }
        let open = clear ? free : open
        guard let start = nearestOpen(a, clear: clear), let end = nearestOpen(b, clear: clear), let s = index(start), let e = index(end) else { return [b] }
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
            while far > at + 1, !clearLine(raw[at], raw[far], clear: clear) { far -= 1 }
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
