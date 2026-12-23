import Foundation

// Things to do in the virtual office: get a drink, pass a ball round, lie down, and
// react. Each person says what they're doing in their own office message; only the balls
// are shared, one for each room and one for the beach.

/// Something in the office you can click.
enum OfficeThing: Hashable {
    /// The water in a room, or the beach's coconuts.
    case drink(Int)
    /// A room's coffee machine.
    case coffee(Int)
    case ball(Int)
    /// Someone to throw the ball to.
    case person(UUID)
    /// Someone to throw a snowball at, and a room's Christmas tree: see OfficeFestive.swift.
    case snowball(UUID), tree(Int)
    /// A deck chair to doze in, by its number in `OfficePlan.spots(0)`.
    case seat(Int)
    /// Room 3's daybed, or the hammock on the island.
    case bed
    // See OfficePlay.swift
    case lamp(Int), party(Int), fan(Int)
    /// The coin or the tennis court in a room.
    case game(OfficeGame, Int)
    /// A room's basketball hoop.
    case hoop(Int)
    case pet(PetKind)
    /// A room's whiteboard, a room's music player (0 is the beach's), and room 3's arcade machine.
    case board(Int), music(Int), arcade
    /// See OfficeRelax.swift
    case relax(OfficeActivity)
}

enum OfficeReaction: String, CaseIterable {
    case wave, dance, five, heart, laugh, party
    var emoji: String { ["👋", "💃", "🙌", "❤️", "😂", "🎉"][Self.allCases.firstIndex(of: self)!] }
    var help: String { ["Wave", "Dance", "High-five someone next to you", "Heart", "Laugh", "Celebrate"][Self.allCases.firstIndex(of: self)!] }
    static let seconds = 2.6
}

/// A ball as this screen knows it. Whoever moves it adds one to `n`; the highest wins,
/// so everyone ends up with the same ball even when two people grab it at once.
struct OfficeBall {
    let zone: Int
    var n = 0
    var by: UUID?
    var holder: UUID?
    /// Where its last move started, and where it lies when nobody has it.
    var from: CGPoint, rest: CGPoint
    /// When that move started on this screen; nil when it's simply there.
    var start: Double?
    /// Its last move was a shot at the hoop: 1 went in, 0 missed.
    var shot: Int?

    static let handHeight = 9.0

    init(zone: Int) {
        self.zone = zone
        from = OfficePlan.ballHome(zone)
        rest = from
    }

    func wins(_ n: Int, _ by: UUID) -> Bool {
        n > self.n || (n == self.n && self.by.map { by.uuidString < $0.uuidString } ?? false)
    }

    static func airTime(_ a: CGPoint, _ b: CGPoint) -> Double { 0.3 + hypot(b.x - a.x, b.y - a.y) / 300 }

    /// Where it is at `t`: its spot on the floor and its height above it.
    /// `hands` is where its holder stands; nil if they're not in the room (any more).
    func place(_ t: Double, hands: CGPoint?) -> (ground: CGPoint, height: Double, moving: Bool) {
        if shot != nil, hands == nil { return shotPlace(t) }
        let end = hands ?? rest, endHeight = hands == nil ? 0 : Self.handHeight
        guard let start, t >= start else { return (end, endHeight, false) }
        let air = Self.airTime(from, end), age = t - start
        if age < air {
            let q = age / air, arc = min(46, hypot(end.x - from.x, end.y - from.y) * 0.3) + 5
            return (CGPoint(x: from.x + (end.x - from.x) * q, y: from.y + (end.y - from.y) * q),
                    Self.handHeight * (1 - q) + endHeight * q + 4 * arc * q * (1 - q), true)
        }
        guard hands == nil else { return (end, endHeight, false) }
        // Two small bounces, then still.
        var since = age - air
        for (length, high) in [(0.36, 9.0), (0.22, 3.5)] {
            if since < length { let q = since / length; return (end, 4 * high * q * (1 - q), true) }
            since -= length
        }
        return (end, 0, false)
    }
}

extension OfficePlan {
    static func ballHome(_ zone: Int) -> CGPoint { zone == 0 ? CGPoint(x: 100, y: 344) : CGPoint(x: left(zone) + (zone == 3 ? 78 : 118), y: 234) }
    static let bed = CGPoint(x: left(3) + 154, y: 232)

    /// Where to stand for a drink, best first.
    static func drinkSpots(_ zone: Int) -> [CGPoint] {
        zone == 0 ? [CGPoint(x: 58, y: 290), CGPoint(x: 58, y: 306)] : [CGPoint(x: left(zone) + 58, y: 238), CGPoint(x: left(zone) + 58, y: 224)]
    }

    static func atDrinks(_ p: CGPoint, _ zone: Int) -> Bool { drinkSpots(zone).contains { hypot($0.x - p.x, $0.y - p.y) < 2 } }

    static func isDrinks(_ p: CGPoint) -> Int? {
        if p.y >= 250 { return p.x < 50 && p.y < 298 ? 0 : nil }
        guard p.y >= 206, p.y < 246 else { return nil }
        return (1 ... 3).first { p.x >= CGFloat(left($0) + 37) && p.x < CGFloat(left($0) + 50) }
    }
    static func isCoffee(_ p: CGPoint) -> Int? {
        guard p.y >= 206, p.y < 246 else { return nil }
        return (1 ... 3).first { p.x >= CGFloat(left($0) + 25) && p.x < CGFloat(left($0) + 37) }
    }

    static func isBed(_ p: CGPoint) -> Bool { p.x >= bed.x - 25 && p.x < bed.x + 26 && p.y >= 208 && p.y < 246 }
    /// Which sofa (or row of deck chairs) a point is on.
    static func sofa(at p: CGPoint) -> Int? {
        sofas.firstIndex { p.x >= CGFloat($0.0 - 3) && p.x < CGFloat($0.0 + 69) && p.y >= CGFloat($0.1 - 6) && p.y < CGFloat($0.1 + 24) }
    }
}

/// Quiet, and only on my own Mac.
@MainActor
enum OfficeSounds {
    static var isOn = true
    private static let rate = 44_100.0

    static func pour() { make("office-pour", 0.16, 1.2) { t, hiss, low in low * 1.6 * min(1, t * 8) * min(1, (1.2 - t) * 6) * (0.7 + 0.3 * sin(t * 60)) + sin(2 * .pi * (380 + 420 * t) * t) * 0.05 } }
    static func brew() { make("office-brew", 0.15, 1.6) { t, hiss, low in (low * 1.5 * (0.6 + 0.4 * sin(t * 130)) + hiss * 0.12) * min(1, t * 5) * min(1, (1.6 - t) * 4) } }
    static func sip() { make("office-sip", 0.14, 0.28) { t, hiss, low in hiss * 0.35 * sin(.pi * t / 0.28) * (0.6 + 0.4 * sin(t * 240)) } }
    static func bounce(_ strength: Double) { make("office-bounce\(Int(strength * 10))", Float(0.3 * strength), 0.16) { t, _, low in sin(2 * .pi * (150 - 300 * t) * t) * exp(-t * 26) + low * exp(-t * 90) } }
    static func toss() { make("office-toss", 0.14, 0.3) { t, _, low in low * 2.2 * sin(.pi * t / 0.3) } }
    static func clap() { make("office-clap", 0.3, 0.12) { t, hiss, _ in hiss * exp(-t * 55) * 0.9 } }
    static func pop() { make("office-pop", 0.2, 0.1) { t, _, _ in sin(2 * .pi * (420 + 2600 * t) * t) * exp(-t * 34) } }

    static func make(_ key: String, _ volume: Float, _ seconds: Double, _ wave: (_ t: Double, _ hiss: Double, _ low: Double) -> Double) {
        guard isOn else { return }
        CoinSounds.play(key, volume: volume) {
            let n = Int(seconds * rate), hiss = CoinSounds.noise(n)
            var low = 0.0
            return (0 ..< n).map { i in
                low += (hiss[i] - low) * 0.12
                return wave(Double(i) / rate, hiss[i], low)
            }
        }
    }
}

/// The small moving pictures that go with it all.
@MainActor
enum OfficeFunArt {
    private static let ink = 0x1a1830

    static func ball(_ m: Pixmap, _ x: Int, _ y: Int, turn: Int) {
        m.ellipse(x, y, 6, 6, ink); m.ellipse(x, y, 5, 5, 0xfff4e0)
        let k = turn % 3 - 1
        m.rect(x - 1 + k * 2, y - 4, 2, 9, 0xe8505b); m.rect(x - 4, y - 1 + k, 3, 3, 0xffd873); m.rect(x + 2, y - 1 - k, 3, 3, 0x3fa0c8)
        m.rect(x - 3, y - 3, 2, 1, 0xffffff, 0.8)
    }

    /// A cup with its top left at (x, y): 6 by 8 with its outline.
    static func cup(_ m: Pixmap, _ x: Int, _ y: Int, _ kind: String, _ t: Double) {
        if kind == OfficeStore.coffee { // a red mug, steaming
            m.rect(x, y + 1, 6, 6, ink); m.rect(x + 6, y + 2, 2, 4, ink); m.rect(x + 1, y + 2, 4, 4, 0xe8505b); m.rect(x + 1, y + 2, 4, 1, 0x5a3320); m.rect(x + 6, y + 3, 1, 2, 0xe8505b)
            for i in 0 ..< 2 {
                let q = (t * 0.7 + Double(i) * 0.5).truncatingRemainder(dividingBy: 1)
                m.rect(x + 1 + i * 2 + Int((sin(q * 6 + Double(i))).rounded()), y - Int(q * 6), 1, 2, 0xffffff, 0.8 * (1 - q))
            }
            return
        }
        if kind == "coffee" { // a coconut; "coffee" is what older versions pour here
            m.soft(x - 1, y, 8, 8, ink); m.soft(x, y + 1, 6, 6, 0x8a5a34); m.rect(x + 1, y + 1, 4, 2, 0xfff4e0); m.rect(x + 4, y - 3, 1, 4, 0xe8505b)
        } else {
            m.rect(x, y, 6, 7, ink); m.rect(x + 1, y + 1, 4, 5, 0xd8f3ff); m.rect(x + 1, y + 3, 4, 3, 0x5fb8ea)
        }
    }

    private static func stamp(_ m: Pixmap, _ rows: [String], _ x: Int, _ y: Int, _ colours: [Character: Int], _ alpha: Double = 1) {
        for (r, row) in rows.enumerated() { for (k, ch) in row.enumerated() { if let c = colours[ch] { m.rect(x + k, y + r, 1, 1, c, alpha) } } }
    }

    private static let heart = [".##.##.", "#oo#oo#", "#ooooo#", "#ooooo#", ".#ooo#.", "..#o#..", "...#..."]
    private static let face = ["...#####...", "..#ooooo#..", ".#ooooooo#.", "#oo#ooo#oo#", "#o#o#o#o#o#", "#ooooooooo#", "#b#######b#", "#b#wwwww#b#", ".#o#rrr#o#.", "..#o###o#..", "...#####..."]
    private static let note = ["..##", "..#.", "..#.", "###.", "###."]

    /// What floats over someone's head; (x, y) is just above it.
    static func over(_ m: Pixmap, _ kind: OfficeReaction, _ x: Int, _ y: Int, _ age: Double) {
        let fade = min(1, max(0, (OfficeReaction.seconds - age) * 3))
        switch kind {
        case .heart:
            for i in 0 ..< 3 {
                let a = age - Double(i) * 0.45
                guard a > 0 else { continue }
                stamp(m, heart, x - 3 + [0, -8, 8][i] + Int(2 * sin(a * 5)), y - 8 - Int(a * 11), ["#": ink, "o": 0xff4d6d], fade)
            }
        case .laugh:
            stamp(m, face, x - 5, y - 11 - (Int(age * 9) % 2), ["#": ink, "o": 0xffd84d, "w": 0xffffff, "r": 0xe8505b, "b": 0x64b4ff], fade)
        case .party:
            for i in 0 ..< 22 {
                let side = Double((i * 37) % 23) - 11, up = 26 + Double((i * 53) % 17)
                let px = Double(x) + side * min(1.6, age * 1.8), py = Double(y) + 4 - up * age * 1.7 + 27 * age * age
                m.rect(Int(px), Int(py), 2, i % 2 + 1, [0xff4d6d, 0xffd84d, 0x4be08a, 0x5fb8ea, 0xc58bff][i % 5], fade)
            }
        case .dance:
            for i in 0 ..< 2 {
                let a = (age * 0.8 + Double(i) * 0.5).truncatingRemainder(dividingBy: 1)
                stamp(m, note, x + (i == 0 ? -13 : 9), y + 4 - Int(a * 12), ["#": i == 0 ? 0xffffff : 0xffd84d], fade * (1 - a * 0.6))
            }
        case .wave, .five: break
        }
    }

    /// Notes drifting up from a music player.
    static func notes(_ m: Pixmap, _ x: Int, _ y: Int, _ t: Double) {
        for i in 0 ..< 2 {
            let q = (t * 0.45 + Double(i) * 0.5).truncatingRemainder(dividingBy: 1)
            stamp(m, note, x + (i == 0 ? -10 : 5) + Int(3 * sin(q * 7 + Double(i))), y - Int(q * 15), ["#": i == 0 ? 0xffffff : 0xffd84d], 1 - q)
        }
    }

    static func spark(_ m: Pixmap, _ x: Int, _ y: Int, _ age: Double) {
        guard age > 0.15, age < 0.75 else { return }
        let r = 2 + Int((age - 0.15) * 12)
        for (dx, dy) in [(1, 0), (-1, 0), (0, 1), (0, -1), (1, 1), (-1, -1), (1, -1), (-1, 1)] { m.rect(x + dx * r, y + dy * r, 2, 2, 0xffe066) }
        m.rect(x - 1, y - 1, 3, 3, 0xffffff)
    }

    private static var flatCache: [OfficeLook: Pixmap] = [:]
    /// Someone lying on their back with their eyes shut, head to the left.
    static func lying(_ look: OfficeLook) -> Pixmap {
        if let hit = flatCache[look] { return hit }
        var pose = OfficeSprites.Pose()
        pose.blink = true
        let s = OfficeSprites.person(look, pose), m = Pixmap(s.height, s.width)
        for y in 0 ..< s.height { for x in 0 ..< s.width { m.px[(s.width - 1 - x) * m.width + y] = s.px[y * s.width + x] } }
        flatCache[look] = m
        return m
    }

    private static var glowCache: [ObjectIdentifier: Pixmap] = [:]
    /// A picture with a bright line round it, one pixel bigger on every side.
    static func glow(_ p: Pixmap) -> Pixmap {
        if let hit = glowCache[ObjectIdentifier(p)] { return hit }
        let m = Pixmap(p.width + 2, p.height + 2)
        m.blit(p, 1, 1)
        let lit = m.outlined(0xffffff)
        glowCache[ObjectIdentifier(p)] = lit
        return lit
    }
}
