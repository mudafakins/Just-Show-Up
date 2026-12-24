import SwiftUI

// Christmas fun: hang ornaments on a room's tree (shared, everyone sees them), open one
// small gift a day to wear, and throw snowballs at each other.

/// What a day's gift can be. Its name travels in my office message while I wear it.
enum OfficeGift: String, CaseIterable {
    case scarf, antlers, elf, crown, muffs, cookie
    var title: String { ["a stripy scarf", "reindeer antlers", "an elf hat", "a paper crown", "fluffy earmuffs", "a gingerbread cookie"][Self.allCases.firstIndex(of: self)!] }
    var short: String { ["scarf", "antlers", "elf hat", "crown", "earmuffs", "cookie"][Self.allCases.firstIndex(of: self)!] }
    /// Worn in place of the Santa hat.
    var isHat: Bool { self != .scarf && self != .cookie }
    static let cookieSeconds = 60.0
}

/// My gift of the day.
struct OfficeGiftOfDay { var day: Double, kind: OfficeGift, isWorn = true, since = 0.0 }

enum OfficeOrnament: Int, CaseIterable {
    case ball = 1, star, cane, bell, flake
    var emoji: String { ["🔴", "⭐️", "🍭", "🔔", "❄️"][rawValue - 1] }
    var name: String { ["Bauble", "Star", "Candy", "Bell", "Snowflake"][rawValue - 1] }
    /// How many a tree holds; after that the oldest makes room.
    static let places = 12

    /// A tree's record: where the next one goes, then what hangs in each place (0 is nothing).
    static func isSane(_ v: [Double]) -> Bool {
        v.count == places + 1 && v.allSatisfy { $0 == $0.rounded() } && v[0] < Double(places) && v.dropFirst().allSatisfy { $0 <= Double(allCases.count) }
    }
}

struct OfficeSnowball {
    var from: UUID, to: UUID, start: Double, origin: CGPoint
    var landed: Double?
    static func airTime(_ a: CGPoint, _ b: CGPoint) -> Double { 0.25 + hypot(b.x - a.x, b.y - a.y) / 340 }
}

extension OfficePlan {
    /// Where to stand to decorate a room's tree, best first.
    static func treeSpots(_ room: Int) -> [CGPoint] {
        let x = Double(left(room))
        return room == 3 ? [CGPoint(x: 178, y: 282), CGPoint(x: 178, y: 266)] : [CGPoint(x: x + 226, y: 194), CGPoint(x: x + 210, y: 194)]
    }
    /// The tree's top left corner. The rooms' trees are bigger than the beach's.
    static func tree(_ room: Int) -> (x: Int, y: Int) { room == 3 ? (184, 247) : (left(room) + 234, 172) }
    static func isTree(_ p: CGPoint) -> Int? {
        OfficeChristmas.isOn ? (1 ... 3).first { isIn(Block(x: tree($0).x, y: tree($0).y, w: $0 == 3 ? 24 : 38, h: $0 == 3 ? 40 : 62), p) } : nil
    }
}

@MainActor
extension OfficeStore {
    // MARK: The tree

    func ornaments(_ room: Int) -> [OfficeOrnament?] {
        play.records["tree\(room)"].map { $0.v.dropFirst().map { OfficeOrnament(rawValue: Int($0)) } } ?? []
    }

    func hang(_ kind: OfficeOrnament) {
        guard case .tree(let room) = prompt, room == myRoom else { return }
        var v = play.records["tree\(room)"]?.v ?? [Double](repeating: 0, count: OfficeOrnament.places + 1)
        let next = Int(v[0])
        v[next + 1] = Double(kind.rawValue)
        v[0] = Double((next + 1) % OfficeOrnament.places)
        change("tree\(room)", v)
        OfficeSounds.jingle()
    }

    // MARK: The gift

    var myGift: OfficeGiftOfDay? { play.gift.flatMap { $0.day == today ? $0 : nil } }
    /// What teammates see on me.
    var myWear: String? {
        guard OfficeChristmas.isOn, let g = myGift, g.isWorn, g.kind != .cookie || clock.timeIntervalSinceReferenceDate - g.since < OfficeGift.cookieSeconds else { return nil }
        return g.kind.rawValue
    }

    func openGift() {
        guard myGift == nil else { return }
        let all = OfficeGift.allCases, kind = all[min(all.count - 1, Int(play.random() * Double(all.count)))]
        play.gift = OfficeGiftOfDay(day: today, kind: kind, since: clock.timeIntervalSinceReferenceDate)
        saveGift()
        OfficeSounds.jingle()
        OfficeSounds.cheer()
        say("You got \(kind.title)! " + (kind == .cookie ? "Yum" : "It's yours for today"), 6)
        objectWillChange.send()
    }

    func wearGift(_ on: Bool) {
        play.gift?.isWorn = on
        saveGift()
        OfficeSounds.click()
        objectWillChange.send()
    }

    private static let giftKey = "officeGift"
    private func saveGift() {
        guard savesChoices, let g = play.gift else { return }
        UserDefaults.standard.set("\(Int(g.day))|\(g.kind.rawValue)|\(g.isWorn ? 1 : 0)", forKey: Self.giftKey)
    }
    func loadGift() {
        guard savesChoices, play.gift == nil, let parts = UserDefaults.standard.string(forKey: Self.giftKey)?.components(separatedBy: "|"),
              parts.count == 3, let day = Double(parts[0]), let kind = OfficeGift(rawValue: parts[1]) else { return }
        play.gift = OfficeGiftOfDay(day: day, kind: kind, isWorn: parts[2] == "1")
    }

    // MARK: Snowballs

    func throwSnow(at id: UUID) {
        guard let me = myID(), id != me, addSnow(from: me, to: id, gap: 0.35) else { return }
        send(OfficeSignal(kind: "snow", from: me, holder: id))
        OfficeSounds.toss()
    }

    func receiveSnow(_ s: OfficeSignal) {
        guard let to = s.holder, to != s.from else { return }
        _ = addSnow(from: s.from, to: to, gap: 0.2)
    }

    /// Only between two people in the same place, and not too many at a time.
    private func addSnow(from: UUID, to: UUID, gap: Double) -> Bool {
        let t = clock.timeIntervalSinceReferenceDate
        guard OfficeChristmas.isOn, let a = walkers[from], let b = walkers[to], a.person.room == b.person.room,
              !play.snow.contains(where: { $0.from == from && t - $0.start < gap }), play.snow.count < 40 else { return false }
        play.snow.append(OfficeSnowball(from: from, to: to, start: t, origin: staged(a, t).position))
        return true
    }

    func moveSnow(_ t: Double) {
        let me = myID()
        for i in play.snow.indices where play.snow[i].landed == nil {
            let s = play.snow[i]
            guard let to = walkers[s.to] else { play.snow[i].landed = 0; continue }
            guard t - s.start >= OfficeSnowball.airTime(s.origin, staged(to, t).position) else { continue }
            play.snow[i].landed = t
            play.snowedOn[s.to] = t
            if s.to == me || s.from == me { OfficeSounds.puff() }
            if s.to == me, let name = walkers[s.from]?.person.name { say("\(name) got you with a snowball!", 3) }
        }
        play.snow.removeAll { $0.landed.map { t - $0 > 0.7 } ?? (t - $0.start > 5) }
        play.snowedOn = play.snowedOn.filter { t - $0.value < 6 }
    }

    func drawSnow(_ m: Pixmap, _ t: Double) {
        for s in play.snow {
            guard let to = walkers[s.to].map({ staged($0, t) }) else { continue }
            let end = CGPoint(x: to.position.x, y: to.position.y - (to.isSeated ? 14 : 18))
            if let landed = s.landed { OfficeFestiveArt.puff(m, Int(end.x), Int(end.y), t - landed); continue }
            let q = min(1, (t - s.start) / OfficeSnowball.airTime(s.origin, to.position)), from = CGPoint(x: s.origin.x, y: s.origin.y - 20)
            let arc = 8 + hypot(end.x - from.x, end.y - from.y) * 0.16
            OfficeFestiveArt.snowball(m, Int(from.x + (end.x - from.x) * q), Int(from.y + (end.y - from.y) * q - 4 * arc * q * (1 - q)))
        }
    }
}

struct OfficeTreeChoices: View {
    @EnvironmentObject private var office: OfficeStore

    var body: some View {
        ForEach(OfficeOrnament.allCases, id: \.self) { o in OfficeChoice(emoji: o.emoji, text: o.name) { office.hang(o) } }
        if let gift = office.myGift {
            if gift.kind != .cookie { OfficeChoice(emoji: "🎁", text: (gift.isWorn ? "Take off the " : "Put on the ") + gift.kind.short) { office.wearGift(!gift.isWorn) } }
        } else {
            OfficeChoice(emoji: "🎁", text: "Open today's gift", on: true) { office.openGift() }
        }
    }
}

// MARK: - Pictures

@MainActor
enum OfficeFestiveArt {
    private static let ink = 0x2a1a24, red = 0xe0404a, gold = 0xffd84d

    // Where ornaments hang on the 24 × 40 tree, from the top down, and on the rooms' 38 × 62 one.
    private static let bigPlaces = [(18, 14), (14, 21), (21, 23), (11, 29), (25, 31), (16, 31), (8, 38), (21, 37), (28, 38), (11, 46), (18, 46), (25, 45)]
    private static let places = [(11, 10), (8, 15), (13, 14), (10, 19), (16, 19), (6, 20), (8, 25), (14, 24), (18, 27), (4, 28), (11, 28), (15, 28)]

    static func ornaments(_ m: Pixmap, _ x: Int, _ top: Int, _ all: [OfficeOrnament?], big: Bool) {
        for (o, p) in zip(all, big ? bigPlaces : places) {
            guard let o else { continue }
            let px = x + p.0, py = top + p.1
            switch o {
            case .ball: m.rect(px - 1, py, 4, 3, red); m.rect(px, py - 1, 2, 5, red); m.rect(px, py, 1, 1, 0xffffff)
            case .star: m.rect(px - 1, py, 5, 2, gold); m.rect(px + 1, py - 1, 1, 5, gold); m.rect(px + 1, py, 1, 1, 0xffffff)
            case .cane: m.rect(px, py - 1, 3, 1, 0xffffff); m.rect(px, py, 1, 1, red); m.rect(px + 2, py, 1, 4, 0xffffff); m.rect(px + 2, py + 1, 1, 1, red); m.rect(px + 2, py + 3, 1, 1, red)
            case .bell: m.rect(px, py - 1, 2, 1, gold); m.rect(px - 1, py, 4, 2, gold); m.rect(px - 2, py + 2, 6, 1, 0xe0a030); m.rect(px, py + 3, 2, 1, ink)
            case .flake: m.rect(px - 1, py + 1, 5, 1, 0xe8f6ff); m.rect(px + 1, py - 1, 1, 5, 0xe8f6ff); m.rect(px, py, 1, 1, 0x9fd8ff); m.rect(px + 2, py, 1, 1, 0x9fd8ff); m.rect(px, py + 2, 1, 1, 0x9fd8ff); m.rect(px + 2, py + 2, 1, 1, 0x9fd8ff)
            }
        }
    }

    /// Someone's gift, over their 22 × 31 picture with its top left at (x, y).
    static func wear(_ m: Pixmap, _ x: Int, _ y: Int, _ gift: OfficeGift, facing: Int, _ t: Double) {
        let back = facing == OfficeFacing.up.rawValue, left = facing == OfficeFacing.left.rawValue
        switch gift {
        case .scarf:
            m.rect(x + 4, y + 15, 14, 5, ink); m.rect(x + 5, y + 16, 12, 3, red)
            for i in 0 ..< 3 { m.rect(x + 7 + i * 4, y + 16, 2, 3, 0xffffff) }
            guard !back else { return }
            let tail = x + (left ? 6 : 12)
            m.rect(tail - 1, y + 19, 5, 6, ink); m.rect(tail, y + 19, 3, 5, red); m.rect(tail, y + 21, 3, 1, 0xffffff); m.rect(tail, y + 23, 3, 1, 0xffffff)
        case .antlers:
            for (a, s) in [(x + 6, -1), (x + 15, 1)] {
                m.rect(a - 1, y - 6, 3, 10, ink); m.rect(a + s * 2 - 1, y - 7, 3, 6, ink); m.rect(a + s * 3 - 1, y - 2, 3, 3, ink)
                m.rect(a, y - 5, 1, 9, 0xb98050); m.rect(a + s, y - 2, 1, 1, 0xb98050); m.rect(a + s * 2, y - 6, 1, 4, 0xb98050); m.rect(a + s * 2, y - 1, 2 * 1, 1, 0xb98050)
            }
            m.rect(x + 4, y + 4, 14, 2, red)
        case .elf:
            let c = 0x3fae6a
            m.rect(x + 3, y + 3, 16, 4, ink); m.rect(x + 5, y, 12, 4, ink); m.rect(x + 7, y - 4, 8, 5, ink); m.rect(x + 9, y - 7, 4, 4, ink)
            m.rect(x + 6, y + 1, 10, 3, c); m.rect(x + 8, y - 3, 6, 4, c); m.rect(x + 10, y - 5, 2, 3, c); m.rect(x + 8, y - 2, 2, 5, 0x7fd89a)
            m.rect(x + 4, y + 4, 14, 2, red); m.rect(x + 10, y - 8, 3, 3, gold)
        case .crown:
            m.rect(x + 3, y + 1, 16, 6, ink)
            for i in 0 ..< 4 { m.rect(x + 3 + i * 4, y - 3, 4, 5, ink) }
            m.rect(x + 4, y + 2, 14, 4, 0xc05bd8); for i in 0 ..< 4 { m.rect(x + 4 + i * 4, y - 2, 2, 4, 0xc05bd8) }
            m.rect(x + 4, y + 5, 14, 1, gold); m.rect(x + 7, y + 3, 1, 1, gold); m.rect(x + 11, y + 3, 1, 1, gold); m.rect(x + 15, y + 3, 1, 1, gold)
        case .muffs:
            m.rect(x + 4, y, 14, 3, ink); m.rect(x + 5, y + 1, 12, 1, 0xff9cc4); m.rect(x + 3, y + 2, 2, 7, ink); m.rect(x + 17, y + 2, 2, 7, ink)
            for cx in [x + 4, x + 17] { m.ellipse(cx, y + 11, 3, 4, ink); m.ellipse(cx, y + 11, 2, 3, 0xff5c9a); m.rect(cx - 1, y + 9, 1, 2, 0xffffff) }
        case .cookie: break
        }
    }

    /// A gingerbread man, his middle at (x, y).
    static func cookie(_ m: Pixmap, _ x: Int, _ y: Int) {
        for (g, c) in [(1, ink), (0, 0xc07a3c)] { m.rect(x - 1 - g, y - 4 - g, 3 + 2 * g, 3 + 2 * g, c); m.rect(x - 3 - g, y - 1 - g, 7 + 2 * g, 2 + 2 * g, c); m.rect(x - 1 - g, y - g, 3 + 2 * g, 3 + 2 * g, c); m.rect(x - 2 - g, y + 2 - g, 2 + 2 * g, 2 + 2 * g, c); m.rect(x + 1 - g, y + 2 - g, 2 + 2 * g, 2 + 2 * g, c) }
        m.rect(x - 1, y - 3, 1, 1, 0xffffff); m.rect(x + 1, y - 3, 1, 1, 0xffffff); m.rect(x, y, 1, 1, red); m.rect(x, y + 2, 1, 1, 0xffffff)
    }

    static func snowball(_ m: Pixmap, _ x: Int, _ y: Int) {
        m.ellipse(x, y, 4, 4, 0x5a7aa8); m.ellipse(x, y, 3, 3, 0xffffff); m.rect(x, y + 2, 2, 1, 0xc9dcf2)
    }

    static func puff(_ m: Pixmap, _ x: Int, _ y: Int, _ age: Double) {
        guard age >= 0, age < 0.7 else { return }
        let fade = 1 - age / 0.7
        for i in 0 ..< 12 {
            let a = Double(i) * 0.5236 + 0.2, far = 4 + age * (26 + Double(i * 7 % 5) * 5), size = i % 3 == 0 ? 3 : 2
            let px = x + Int(cos(a) * far), py = y + Int(sin(a) * far * 0.8 + age * age * 30)
            m.rect(px - 1, py - 1, size + 2, size + 2, 0x7f9cc4, fade * 0.7); m.rect(px, py, size, size, 0xffffff, fade)
        }
    }

    /// Snow left on someone's shoulders and hair, melting.
    static func snowed(_ m: Pixmap, _ x: Int, _ y: Int, _ age: Double) {
        let fade = min(1, (6 - age) / 2)
        m.rect(x + 5, y + 15, 4, 2, 0xffffff, fade); m.rect(x + 13, y + 16, 4, 2, 0xffffff, fade); m.rect(x + 4, y + 8, 3, 2, 0xffffff, fade); m.rect(x + 14, y + 6, 4, 2, 0xffffff, fade); m.rect(x + 9, y + 18, 3, 2, 0xffffff, fade)
    }
}

extension OfficeSounds {
    static func puff() { make("office-puff", 0.24, 0.22) { t, hiss, low in (low * 2.2 + hiss * 0.18) * exp(-t * 20) } }
    static func jingle() { make("office-jingle", 0.12, 0.5) { t, _, _ in
        [0.0, 0.07, 0.15].reduce(0) { sum, at in
            let s = t - at
            return s < 0 ? sum : sum + (sin(2 * .pi * 2637 * s) + 0.6 * sin(2 * .pi * 3951 * s)) * exp(-s * 16) * 0.4
        }
    } }
}
