import SwiftUI

// Taking it easy in the lounge, or on the beach: a campfire (a snack table in the office),
// fishing (a fish tank), a sandcastle (a block tower) and swimming (a ball pit). Each pair
// is one activity with two looks. People share only "I'm doing this, at this spot" and what
// they have in hand; each screen draws it its own way.

enum OfficeActivity: String, CaseIterable {
    case fire, fish, castle, swim

    /// Where people stand for it, on the shared floor plan.
    var spots: [CGPoint] {
        switch self {
        case .fire: [CGPoint(x: 256, y: 322), CGPoint(x: 304, y: 322), CGPoint(x: 266, y: 338), CGPoint(x: 294, y: 338)]
        case .fish: [CGPoint(x: 424, y: 349), CGPoint(x: 442, y: 349)]
        case .castle: [CGPoint(x: 476, y: 338), CGPoint(x: 526, y: 338), CGPoint(x: 484, y: 350), CGPoint(x: 518, y: 350)]
        case .swim: [CGPoint(x: 160, y: 349), CGPoint(x: 180, y: 349), CGPoint(x: 200, y: 349)]
        }
    }

    static let fireplace = CGPoint(x: 280, y: 326), castlePlace = CGPoint(x: 501, y: 342), tank = CGPoint(x: 433, y: 346)
    /// The castle's last piece, and how long the finished thing stands.
    static let castleTop = 12, castleStands = 45.0, castleFades = 60.0, castleFalls = 2.5

    func isHit(_ p: CGPoint, island: Bool) -> Bool {
        func box(_ x: Double, _ y: Double, _ w: Double, _ h: Double) -> Bool { p.x >= x && p.x < x + w && p.y >= y && p.y < y + h }
        switch self {
        case .fire: return box(264, 298, 32, 30)
        case .castle: return box(482, 306, 38, 37)
        // The sea is past the floor plan's edge, where clicks land on its last row.
        case .fish: return island ? box(418, 351, 32, 9) : box(413, 312, 40, 35)
        case .swim: return island ? p.y >= 358 && p.x > 30 && p.x < 410 : box(146, 331, 68, 28)
        }
    }

    func hint(island: Bool) -> String {
        switch self {
        case .fire: island ? "Click to sit by the campfire and toast a marshmallow" : "Click to sit at the snack table and make toast"
        case .fish: island ? "Click to go fishing" : "Click to feed the fish"
        case .castle: island ? "Click to help build the sandcastle" : "Click to help build the block tower"
        case .swim: island ? "Click to go for a swim" : "Click to jump in the ball pit"
        }
    }
}

/// What I'm doing now.
struct OfficeDoing: Equatable {
    var act: OfficeActivity
    var spot: CGPoint
    var arrived = false
    /// "toast", "eat0" to "eat2", "wait", "bite", "got0" to "got7", "build", "splash".
    var item: String?, itemN = 0, itemSince = 0.0
    var biteAt = 0.0
}

extension OfficePlan {
    // Things in the open that people walk round. Not part of the shared floor plan, where
    // older versions may still place someone, so standing there stays allowed.
    private static func around(_ things: [Block]) -> [Bool] {
        open.indices.map { i in
            let x = i % cols * cell + 2, y = i / cols * cell + 2
            return open[i] && !things.contains { x > $0.x - 5 && x < $0.x + $0.w + 5 && y > $0.y - 1 && y < $0.y + $0.h + 2 }
        }
    }
    private static let inBoth = [Block(x: 117, y: 290, w: 22, h: 7), Block(x: 423, y: 285, w: 22, h: 6), Block(x: 270, y: 316, w: 20, h: 8), Block(x: 487, y: 332, w: 28, h: 9)]
        + (1 ... 3).map { Block(x: left($0) + 80, y: 79, w: 20, h: 5) }
    static let freeOnIsland = around(inBoth)
    static let freeInOffice = around(inBoth + [Block(x: 146, y: 338, w: 68, h: 17), Block(x: 415, y: 338, w: 36, h: 8)])
    static func free(_ island: Bool) -> [Bool] { island ? freeOnIsland : freeInOffice }
    static func isFree(_ p: CGPoint, _ island: Bool) -> Bool { isOpen(p) && free(island)[Int(p.y) / cell * cols + Int(p.x) / cell] }
}

@MainActor
extension OfficeStore {
    private var onIsland: Bool { style == .island }

    // MARK: Mine

    func start(_ act: OfficeActivity) {
        guard let me = myID() else { return }
        if let d = doing, d.act == act {
            // Already at it: clicking the thing itself carries on.
            switch act { case .castle: build(); case .swim: splash(); case .fish: pull(); case .fire: if d.item == "toast" { eat() } else if d.item == nil { toast() } }
            return
        }
        let others = walkers.filter { $0.key != me }.map(\.value.goal)
        guard let spot = Self.freeSpot(act, others) else { say("It's full: someone has to leave first"); return }
        walkMe(to: spot)
        doing = OfficeDoing(act: act, spot: spot)
    }

    private static func freeSpot(_ act: OfficeActivity, _ others: [CGPoint]) -> CGPoint? {
        act.spots.first { s in !others.contains { hypot($0.x - s.x, $0.y - s.y) < 6 } }
    }

    func stopDoing() {
        guard let d = doing else { return }
        doing = nil
        let away = CGPoint(x: d.spot.x + (d.act == .castle ? (d.spot.x < 500 ? -14 : 14) : 0), y: d.act == .castle ? 326 : d.act == .fire ? 348 : 326)
        if let p = OfficePlan.nearestOpen(away) { walkMe(to: p) }
    }

    private func hold(_ item: String?) {
        doing?.item = item
        doing?.itemN += 1
        doing?.itemSince = clock.timeIntervalSinceReferenceDate
    }
    private var held: Double { clock.timeIntervalSinceReferenceDate - (doing?.itemSince ?? 0) }

    func toast() { guard doing?.arrived == true else { return }; hold("toast"); OfficeSounds.click() }

    /// 0 too pale, 1 golden, 2 burnt.
    static func browned(_ seconds: Double) -> Int { seconds < 5 ? 0 : seconds < 9 ? 1 : 2 }

    func eat() {
        guard doing?.item == "toast" else { return }
        let how = Self.browned(held)
        hold("eat\(how)")
        OfficeSounds.munch()
        say(["Still pale: give it a little longer next time", "Perfectly golden!", "Burnt! Crunchy, though"][how])
    }

    private func cast() {
        hold("wait")
        doing?.biteAt = clock.timeIntervalSinceReferenceDate + 3.5 + play.random() * 7
    }

    static let catches = ["a little fish", "a very surprised fish", "an old boot", "a crab, who waved", "a treasure chest", "a rubber duck", "a message in a bottle", "a golden fish"]
    static let eaters = ["Bubbles", "Captain Fin", "Noodle", "Sir Swims", "Pearl", "Duckie", "Shadow", "Goldie"]

    func pull() {
        guard doing?.act == .fish, doing?.arrived == true else { return }
        if doing?.item == "bite" {
            let n = min(7, Int(play.random() * 8))
            hold("got\(n)")
            OfficeSounds.splash()
            say(onIsland ? "You caught \(Self.catches[n])!" : "\(Self.eaters[n]) ate it out of your hand!")
        } else if doing?.item == "wait" {
            say(onIsland ? "Too early: wait for the float to dip" : "Too early: wait for a fish to come up")
            cast()
        }
    }

    func splash() {
        guard doing?.act == .swim, doing?.arrived == true, doing?.item != "splash" || held > 0.5 else { return }
        hold("splash")
        OfficeSounds.splash()
    }

    func build() {
        guard doing?.act == .castle, doing?.arrived == true, doing?.item != "build" || held > 0.6 else { return }
        let t = clock.timeIntervalSinceReferenceDate, now = castle(t)
        guard now.falling == nil else { return }
        guard now.level < OfficeActivity.castleTop else { say(onIsland ? "It's finished! Here comes the tide…" : "It's finished! Careful, it's wobbling…"); return }
        hold("build")
        change("castle", [Double(now.level + 1), t])
        if now.level + 1 == OfficeActivity.castleTop { OfficeSounds.cheer(); say(onIsland ? "The sandcastle is finished!" : "The tower is finished!") } else { OfficeSounds.pat() }
    }

    /// How much of it stands, or how long it has been coming down. Left alone, the tide takes it bit by bit.
    func castle(_ t: Double) -> (level: Int, falling: Double?) {
        guard let r = play.records["castle"] else { return (0, nil) }
        let level = Int(r.v[0]), age = max(0, t - r.v[1])
        if level >= OfficeActivity.castleTop {
            if age < OfficeActivity.castleStands { return (level, nil) }
            let falling = age - OfficeActivity.castleStands
            return falling < OfficeActivity.castleFalls ? (level, falling) : (0, nil)
        }
        return (max(0, level - Int(age / OfficeActivity.castleFades)), nil)
    }

    /// Each step: have I arrived, did something bite, is the toast eaten.
    func relaxOn(_ t: Double, _ me: Walker) {
        guard let d = doing else { return }
        guard myTarget == d.spot, me.person.room == 0 else { doing = nil; return }
        // Two of us chose the same place at the same moment: the one with the larger id moves over.
        if walkers.contains(where: { $0.key != me.person.id && $0.value.goal == d.spot && $0.key.uuidString < me.person.id.uuidString }) {
            if let other = Self.freeSpot(d.act, walkers.filter { $0.key != me.person.id }.map(\.value.goal)) {
                walkMe(to: other)
                doing = OfficeDoing(act: d.act, spot: other, itemN: d.itemN)
            } else { stopDoing(); say("It's full: someone has to leave first") }
            return
        }
        if !d.arrived {
            guard me.path.isEmpty, hypot(me.position.x - d.spot.x, me.position.y - d.spot.y) < 1 else { return }
            doing?.arrived = true
            switch d.act {
            case .fire: toast()
            case .fish: cast()
            case .castle: build()
            case .swim: splash()
            }
            return
        }
        switch d.item {
        case "wait" where t > d.biteAt: hold("bite"); OfficeSounds.pop()
        case "bite" where t > d.itemSince + 1.8: say(onIsland ? "It got away" : "It swam off again"); cast()
        case let i? where i.hasPrefix("got") && t > d.itemSince + 3.6: cast()
        case let i? where i.hasPrefix("eat") && t > d.itemSince + 4: hold(nil)
        default: break
        }
    }

    // MARK: Everyone's

    /// Someone as they should be drawn: in the water, on the jetty, on a log.
    func staged(_ w: Walker, _ t: Double) -> Walker {
        guard let e = effects[w.person.id] else { return w }
        var out = w
        if let act = e.act {
            let i = act.spots.firstIndex { hypot($0.x - w.position.x, $0.y - w.position.y) < 2 } ?? 0
            let q = min(1, max(0, (t - e.actSince) / 0.6)), to = offset(act, i, t)
            out.position = CGPoint(x: w.position.x + to.x * q, y: w.position.y + to.y * q)
            if act == .swim, q < 1 { out.position.y -= 18 * 4 * q * (1 - q) }
            let middle = act == .fire ? OfficeActivity.fireplace.x : act == .castle ? OfficeActivity.castlePlace.x : OfficeActivity.tank.x
            switch act {
            case .fire: out.sits = true; out.facing = i > 1 ? .up : w.position.x < middle ? .right : .left
            case .castle: out.facing = w.position.x < middle ? .right : .left
            case .fish: out.facing = (w.position.x < middle) == onIsland ? .left : .right
            case .swim: out.facing = .down; out.sits = !onIsland
            }
        } else if let left = e.left, t - left.at < 0.4, t >= left.at {
            // Back up on the sand.
            let q = 1 - (t - left.at) / 0.4
            out.position = CGPoint(x: w.position.x + left.by.x * q, y: w.position.y + left.by.y * q)
        }
        return out
    }

    private func offset(_ act: OfficeActivity, _ i: Int, _ t: Double) -> CGPoint {
        switch act {
        case .fish: onIsland ? CGPoint(x: 0, y: 24) : CGPoint(x: i == 0 ? -19 : 19, y: -4)
        case .swim: onIsland ? CGPoint(x: Double(i - 1) * 26 + 6 * sin(t * 0.5 + Double(i) * 2), y: 42 + 1.2 * sin(t * 1.6 + Double(i))) : .zero
        default: .zero
        }
    }

    /// Notes when someone begins or stops doing something, or takes something in hand.
    func updateRelax(_ w: Walker, _ e: inout Effect, _ t: Double, fresh: Bool) {
        let act = w.person.act.flatMap(OfficeActivity.init).flatMap { a in
            !w.isWalking && w.path.isEmpty && w.person.room == 0 && a.spots.contains { hypot($0.x - w.position.x, $0.y - w.position.y) < 2 } ? a : nil
        }
        if act != e.act {
            if let was = e.act { e.left = (t, offset(was, was.spots.firstIndex { hypot($0.x - w.position.x, $0.y - w.position.y) < 14 } ?? 0, t)) }
            e.act = act
            e.actSince = fresh ? t - 10 : t
        }
        if w.person.item != e.item || w.person.itemN != e.itemN {
            e.item = w.person.item
            e.itemN = w.person.itemN
            e.itemSince = t
        }
    }

    func isSwimming(_ id: UUID, _ t: Double) -> Bool { onIsland && effects[id].map { $0.act == .swim && t - $0.actSince > 0.55 } ?? false }

    /// What people have in their hands, and splashes. `w` is already staged.
    func drawRelax(_ w: Walker, _ m: Pixmap, _ t: Double) {
        guard let e = effects[w.person.id], let act = e.act else { return }
        let x = Int(w.position.x.rounded()), y = Int(w.position.y.rounded()), age = max(0, t - e.itemSince), side = w.facing == .left ? -1 : 1
        let item = e.item ?? ""
        switch act {
        case .fire:
            if item == "toast" { OfficeRelaxArt.toasting(m, x, y, side: w.facing == .up ? (w.position.x < 280 ? 1 : -1) : side, up: w.facing == .up, age, island: onIsland, t) }
            if item.hasPrefix("eat"), let how = Int(item.dropFirst(3)), age < 4, w.facing != .up { OfficeRelaxArt.bite(m, x + side * 8, y - 8, how, island: onIsland, small: age > 2) }
        case .fish:
            if onIsland { OfficeRelaxArt.rod(m, x, y, side: side, item: item, age, t) } else { OfficeRelaxArt.feeding(m, x, y, side: side, item: item, age, t) }
            // Above the speech bubble or the raised hand, if there is one.
            let p = w.person, lift = p.talking || p.hand || p.muted || p.dnd ? 13 : 0
            if item == "bite" { OfficeRelaxArt.alert(m, x, y - 44 - lift - Int(t * 8) % 2) }
            if item.hasPrefix("got"), let n = Int(item.dropFirst(3)), age < 3.4 { OfficeRelaxArt.prize(m, x, y - 41 - lift - Int(4 * min(1, age * 3)), n, island: onIsland) }
        case .castle:
            if item == "build", age < 0.7 { OfficeRelaxArt.dust(m, x + side * 12, y - 4, age, island: onIsland) }
        case .swim:
            if onIsland, t - e.actSince > 0.55 { OfficeRelaxArt.ripple(m, x, y - 12, t) }
            if item == "splash", age < 0.9 { OfficeRelaxArt.splash(m, x, y - (onIsland ? 14 : 12), age, island: onIsland) }
        }
    }

    /// Mostly for arms: busy building or splashing.
    func isBusyWithHands(_ id: UUID, _ t: Double) -> Bool {
        guard let e = effects[id], e.act != nil, let item = e.item else { return false }
        return (item == "build" && t - e.itemSince < 0.5) || (item == "splash" && t - e.itemSince < 0.7) || (item.hasPrefix("got") && t - e.itemSince < 1.5)
    }
}

/// The bar for what I'm doing, at the top so it doesn't cover the lounge.
struct OfficeDoingBar: View {
    @EnvironmentObject private var office: OfficeStore

    var body: some View {
        if let doing = office.doing, doing.arrived, office.prompt == nil, office.screen == nil {
            let island = office.style == .island
            HStack(spacing: 8) {
                switch doing.act {
                case .fire:
                    if doing.item == "toast" {
                        Text(island ? "Watch the colour…" : "Watch the toast…").font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                        OfficeChoice(emoji: "😋", text: "Eat it") { office.eat() }
                    } else {
                        OfficeChoice(emoji: island ? "🍡" : "🍞", text: island ? "Toast a marshmallow" : "Make toast") { office.toast() }
                    }
                case .fish:
                    let bite = doing.item == "bite"
                    OfficeChoice(emoji: island ? "🎣" : "🐟", text: bite ? (island ? "Pull now!" : "Feed it now!") : (island ? "Wait for a bite…" : "Wait for a fish…"), on: bite) { office.pull() }
                case .castle:
                    OfficeChoice(emoji: island ? "🏖️" : "🧱", text: island ? "Add some sand" : "Add a block") { office.build() }
                case .swim:
                    OfficeChoice(emoji: island ? "💦" : "🎈", text: island ? "Splash" : "Throw some balls") { office.splash() }
                }
                Button { office.stopDoing() } label: {
                    Text(doing.act == .swim ? "Get out" : "Stop").font(.system(size: 12, weight: .medium)).foregroundStyle(.white.opacity(0.7)).padding(.horizontal, 6).frame(height: 24).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.black.opacity(0.88)))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.white.opacity(0.18)))
            .padding(.top, 12)
        }
    }
}

// MARK: - Pictures

@MainActor
enum OfficeRelaxArt {
    private static let ink = 0x1a1830

    private static func made(_ w: Int, _ h: Int, _ draw: (Pixmap) -> Void) -> Pixmap {
        let m = Pixmap(w, h)
        draw(m)
        return m.outlined(ink)
    }

    // Campfire: 34 × 20 with its middle at x + 17, on the ground at y 328.
    static let campfire = made(34, 20) { m in
        m.ellipse(17, 14, 14, 4, 0x4a3a34)
        for (x, y) in [(3, 12), (8, 15), (14, 16), (20, 16), (26, 14), (28, 11), (5, 9), (25, 8)] { m.soft(x, y - 1, 5, 4, 0x9a9aa8); m.rect(x + 1, y - 1, 2, 1, 0xc4c4d0) }
        for i in 0 ..< 14 { m.rect(10 + i, 13 - i / 3, 2, 3, 0x8a5a34); m.rect(23 - i, 13 - i / 3, 2, 3, 0x6e4228) }
    }
    static func flames(_ m: Pixmap, _ x: Int, _ y: Int, _ t: Double) {
        for (c, w, h) in [(0xe8502f, 8, 17), (0xff8a2f, 6, 13), (0xffd84d, 4, 8), (0xfff3c0, 2, 4)] {
            for row in 0 ..< h {
                let q = Double(row) / Double(h), half = Int((Double(w) * (1 - q * q) * (0.85 + 0.15 * sin(t * 11 + Double(row)))).rounded())
                let sway = Int((q * 2.6 * sin(t * 6 + q * 4 + Double(w))).rounded())
                m.rect(x - half + sway, y - row, half * 2, 1, c)
            }
        }
        for i in 0 ..< 5 {
            let q = (t * 0.7 + Double(i) * 0.21).truncatingRemainder(dividingBy: 1)
            m.rect(x + Int(9 * sin(Double(i) * 2.3 + q * 4)), y - 14 - Int(q * 20), 1, 1, 0xffb84d, 1 - q)
        }
    }
    static let log = made(18, 10) { m in m.soft(1, 2, 16, 7, 0x8a5a34); m.rect(3, 2, 12, 1, 0xb98050); m.soft(1, 3, 5, 5, 0xe0bb8a); m.rect(3, 5, 1, 1, 0x8a5a34) }
    static let stool = made(18, 10) { m in m.soft(2, 1, 14, 4, 0xe07a78); m.rect(4, 1, 10, 1, 0xf4a8a4); m.rect(4, 5, 2, 4, 0x5d3b30); m.rect(12, 5, 2, 4, 0x5d3b30) }

    // Snack table: 34 × 30, standing at y 328.
    static let table = made(34, 30) { m in
        m.soft(1, 12, 32, 9, 0xd19a62); m.rect(3, 12, 28, 2, 0xe6b57c); m.rect(2, 19, 30, 2, 0xb27b4c); m.rect(4, 21, 3, 8, 0x8d5d42); m.rect(27, 21, 3, 8, 0x8d5d42)
        m.soft(11, 5, 13, 9, 0xc4cbe0); m.rect(12, 6, 11, 1, 0xffffff); m.rect(13, 5, 9, 1, 0x3a3e5c); m.rect(22, 9, 2, 2, 0xe8505b)
        m.ellipse(6, 14, 4, 2, 0xffffff); m.rect(4, 11, 5, 3, 0xff8fab); m.rect(5, 10, 3, 1, 0xffd0dc)
        m.rect(27, 10, 4, 5, 0x7fd6c2); m.rect(28, 7, 1, 3, 0xffffff)
    }
    static func toaster(_ m: Pixmap, _ x: Int, _ top: Int, busy: Bool, _ t: Double) {
        if busy {
            m.rect(x + 14, top + 3, 3, 2, 0xf2c078); m.rect(x + 18, top + 3, 3, 2, 0xf2c078); m.rect(x + 13, top + 11, 9, 1, 0xff8a3d, 0.6 + 0.4 * sin(t * 5))
            for i in 0 ..< 2 { let q = (t * 0.8 + Double(i) * 0.5).truncatingRemainder(dividingBy: 1); m.rect(x + 15 + i * 4 + Int(2 * sin(q * 6)), top + 1 - Int(q * 9), 1, 2, 0xffffff, 0.5 * (1 - q)) }
        }
    }

    private static func crust(_ seconds: Double) -> Int {
        seconds < 5 ? Pixmap.mix(0xfffaf0, 0xffe0a0, seconds / 5) : seconds < 9 ? Pixmap.mix(0xf5c26a, 0xd98a3d, (seconds - 5) / 4) : Pixmap.mix(0x7a4a2a, 0x2a1c1a, min(1, (seconds - 9) / 3))
    }

    /// A marshmallow on a stick over the fire, or a slice on a fork over the toaster.
    static func toasting(_ m: Pixmap, _ x: Int, _ y: Int, side: Int, up: Bool, _ age: Double, island: Bool, _ t: Double) {
        let from = (x: x + side * (up ? 6 : 7), y: y - (up ? 14 : 9)), to = (x: 280 - side * 6, y: island ? 308 : 300)
        for i in 0 ... 14 { m.rect(from.x + (to.x - from.x) * i / 14, from.y + (to.y - from.y) * i / 14, 1, 1, island ? 0x8a5a34 : 0xc4cbe0) }
        let c = crust(age)
        if island { m.soft(to.x - 3, to.y - 3, 7, 6, ink); m.rect(to.x - 2, to.y - 2, 5, 4, c) }
        else { m.soft(to.x - 4, to.y - 4, 9, 8, ink); m.rect(to.x - 3, to.y - 3, 7, 6, Pixmap.mix(c, 0x9a6238, 0.35)); m.rect(to.x - 2, to.y - 2, 5, 4, c) }
        if age > 9 { for i in 0 ..< 3 { let q = (t + Double(i) / 3).truncatingRemainder(dividingBy: 1); m.ellipse(to.x + Int(3 * sin(q * 5 + Double(i))), to.y - 5 - Int(q * 12), 2, 2, 0x5a5a6a, 0.6 * (1 - q)) } }
    }
    static func bite(_ m: Pixmap, _ x: Int, _ y: Int, _ how: Int, island: Bool, small: Bool) {
        let c = crust([2, 7, 12][max(0, min(2, how))])
        m.soft(x - 3, y - 3, small ? 5 : 7, 6, ink); m.rect(x - 2, y - 2, small ? 3 : 5, 4, c)
        if how == 1 { m.rect(x + 4, y - 6, 1, 3, 0xffe066); m.rect(x + 3, y - 5, 3, 1, 0xffe066) }
    }

    static func alert(_ m: Pixmap, _ x: Int, _ y: Int) {
        m.soft(x - 5, y, 11, 12, ink); m.soft(x - 4, y + 1, 9, 10, 0xffd84d); m.rect(x, y + 2, 2, 5, 0xe8505b); m.rect(x, y + 8, 2, 2, 0xe8505b)
    }

    static func rod(_ m: Pixmap, _ x: Int, _ y: Int, side: Int, item: String, _ age: Double, _ t: Double) {
        let pulled = item.hasPrefix("got") && age < 0.8
        let hand = (x: x + side * 7, y: y - 11), tip = (x: x + side * (pulled ? 14 : 23), y: y - (pulled ? 36 : 27))
        for i in 0 ... 16 { m.rect(hand.x + (tip.x - hand.x) * i / 16, hand.y + (tip.y - hand.y) * i / 16, i < 5 ? 2 : 1, 1, i < 5 ? 0x3d2418 : 0x8a5a34) }
        guard !item.hasPrefix("got") else { return }
        let bite = item == "bite", out = item == "wait" ? min(1, age * 2.2) : 1
        let bx = tip.x + Int(Double(side) * 5 * out), by = tip.y + Int(Double(y + 4 - tip.y) * out) + (bite ? 2 + Int(t * 10) % 2 : Int((sin(t * 2.4)).rounded()))
        for i in 0 ... 12 { m.rect(tip.x + (bx - tip.x) * i / 12, tip.y + (by - tip.y) * i / 12, 1, 1, 0xffffff, 0.6) }
        m.rect(bx - 1, by - 1, 3, 2, 0xe8505b); m.rect(bx - 1, by + 1, 3, 1, 0xffffff)
        if out >= 1 { let r = bite ? 5 + Int(t * 9) % 3 : 3; m.rect(bx - r, by + 2, r * 2 + 1, 1, 0xffffff, bite ? 0.8 : 0.4) }
    }

    // Fish tank: 40 × 36, standing at y 347.
    static let tank = made(40, 36) { m in
        m.rect(3, 26, 34, 8, 0x5f6b8f); m.rect(3, 26, 34, 2, 0x8f9ac0); m.rect(19, 28, 1, 6, 0x444d6e)
        m.rect(2, 4, 36, 22, 0x4fa8d8); m.rect(2, 4, 36, 2, 0xd8f3ff); m.rect(2, 22, 36, 4, 0xe8d09a); m.rect(1, 2, 38, 2, 0x3a3e5c)
        for (x, h) in [(6, 9), (9, 6), (31, 11), (34, 7)] { m.rect(x, 22 - h, 1, h, 0x46a56c); m.rect(x + 1, 22 - h + 2, 1, 2, 0x79cf8a) }
        m.soft(16, 19, 8, 5, 0x9a7fdc)
    }
    private static let fishColours = [0xff8a3d, 0x5fe08a, 0xffd84d, 0xc58bff, 0xffffff, 0xffe066, 0x3a4060, 0xffc02f]
    static func swimmers(_ m: Pixmap, _ x: Int, _ top: Int, up: Bool, _ t: Double) {
        for i in 0 ..< 4 {
            let a = t * (0.35 + Double(i) * 0.09) + Double(i) * 1.7, right = cos(a) > 0
            let fx = x + 19 + Int(12 * sin(a)), fy = up && i == 0 ? top + 6 : top + 9 + i * 3 + Int(1.4 * sin(t * 1.3 + Double(i)))
            m.rect(fx - 2, fy, 5, 3, fishColours[i]); m.rect(right ? fx - 4 : fx + 3, fy - (Int(t * 5) % 2), 2, 3, fishColours[i]); m.rect(right ? fx + 1 : fx - 1, fy, 1, 1, ink)
        }
        for i in 0 ..< 3 { let q = (t * 0.5 + Double(i) / 3).truncatingRemainder(dividingBy: 1); m.rect(x + 12 + i * 8, top + 21 - Int(q * 15), 1, 1, 0xffffff, 0.7) }
    }
    static func feeding(_ m: Pixmap, _ x: Int, _ y: Int, side: Int, item: String, _ age: Double, _ t: Double) {
        m.rect(x + side * 8, y - 14, 4, 2, 0xc98d63); m.soft(x + side * 9, y - 19, 5, 6, 0xe8505b); m.rect(x + side * 9 + 1, y - 18, 3, 1, 0xffffff)
        guard item == "wait" else { return }
        for i in 0 ..< 3 { let q = (t * 0.7 + Double(i) / 3).truncatingRemainder(dividingBy: 1); m.rect(x + side * (14 + i * 2), y - 34 + Int(q * 9), 1, 1, 0xb4683c, 1 - q * 0.5) }
    }

    /// What came up on the hook, or who came up for food.
    static func prize(_ m: Pixmap, _ x: Int, _ y: Int, _ n: Int, island: Bool) {
        let gold = n == 7
        m.soft(x - 10, y - 8, 21, 16, ink); m.soft(x - 9, y - 7, 19, 14, gold ? 0xfff0b0 : 0xffffff)
        func fish(_ c: Int) {
            m.ellipse(x - 1, y, 6, 4, ink); m.ellipse(x - 1, y, 5, 3, c); m.rect(x + 4, y - 3, 3, 7, ink); m.rect(x + 5, y - 2, 1, 5, c); m.rect(x - 4, y - 1, 1, 1, ink); m.rect(x - 1, y - 2, 3, 1, 0xffffff, 0.5)
        }
        guard island else { fish(fishColours[n % 8]); return }
        switch n {
        case 0: fish(0x5fb8ea)
        case 1: fish(0xff8fab); m.rect(x - 5, y - 3, 3, 3, 0xffffff); m.rect(x - 4, y - 2, 1, 1, ink)
        case 2: m.rect(x - 4, y - 5, 5, 8, ink); m.rect(x - 4, y + 1, 10, 4, ink); m.rect(x - 3, y - 4, 3, 7, 0x8a5a34); m.rect(x - 3, y + 1, 8, 2, 0x8a5a34)
        case 3: m.ellipse(x, y + 1, 5, 3, 0xe8503f); m.rect(x - 7, y - 4, 3, 3, 0xe8503f); m.rect(x + 5, y - 5, 3, 3, 0xe8503f); m.rect(x - 2, y - 3, 1, 2, ink); m.rect(x + 2, y - 3, 1, 2, ink)
        case 4: m.rect(x - 6, y - 4, 13, 9, ink); m.rect(x - 5, y - 3, 11, 3, 0xc98f56); m.rect(x - 5, y + 1, 11, 3, 0x9a6238); m.rect(x - 1, y - 1, 3, 3, 0xffd84d)
        case 5: m.ellipse(x, y + 2, 6, 3, 0xffd84d); m.ellipse(x - 3, y - 2, 3, 3, 0xffd84d); m.rect(x - 8, y - 2, 3, 2, 0xff8a3d); m.rect(x - 4, y - 3, 1, 1, ink)
        case 6: m.rect(x - 5, y - 2, 9, 5, 0x7fd6a8); m.rect(x + 4, y - 1, 3, 3, 0x7fd6a8); m.rect(x + 7, y - 1, 1, 3, 0x9a6238); m.rect(x - 3, y - 1, 5, 3, 0xfff4e0)
        default: fish(0xffc02f); m.rect(x - 7, y - 5, 1, 3, 0xff9f2f); m.rect(x - 8, y - 4, 3, 1, 0xff9f2f)
        }
    }

    // Castle and tower: their middle at (x, y) on the ground, one more piece for each level.
    private static func sand(_ m: Pixmap, _ x: Int, _ y: Int, _ w: Int, _ h: Int) {
        m.rect(x - 1, y - 1, w + 2, h + 2, 0x9a7440); m.rect(x, y, w, h, 0xe6c07a); m.rect(x, y, w, 1, 0xf8dfa4); m.rect(x + w - 2, y + 1, 2, h - 1, 0xcfa35e)
    }
    private static func teeth(_ m: Pixmap, _ x: Int, _ y: Int, _ w: Int) { for i in stride(from: 0, to: w, by: 4) { sand(m, x + i, y - 3, 2, 3) } }

    static func sandcastle(_ m: Pixmap, _ x: Int, _ y: Int, _ level: Int, falling: Double?, _ t: Double) {
        let sink = falling.map { Int($0 * 14) } ?? 0
        m.ellipse(x, y, 20, 4, 0xc9a566, 0.7)
        if sink < 30, level > 0 {
            // It slumps into the sand: what has sunk is hidden by drawing it short.
            func piece(_ px: Int, _ top: Int, _ w: Int, _ h: Int) { let up = min(h, top + h - (y - 34) - sink); if up > 0, h - sink > 0 { sand(m, px, min(y - 1, top + sink), w, max(1, min(h, y - (top + sink)))) } }
            if level >= 5 { piece(x - 8, y - 16, 17, 16) }
            if level >= 6 { piece(x - 5, y - 25, 11, 12) }
            if level >= 9, sink == 0 { teeth(m, x - 5, y - 25, 11) }
            if level >= 3 { piece(x - 17, y - 17, 9, 17) }
            if level >= 4 { piece(x + 9, y - 17, 9, 17) }
            if level >= 7, sink == 0 { teeth(m, x - 17, y - 17, 9) }
            if level >= 8, sink == 0 { teeth(m, x + 9, y - 17, 9) }
            if level >= 2 { piece(x - 14, y - 8, 29, 8) }
            piece(x - 18, y - 4, 37, 4)
            if level >= 10, sink == 0 { m.rect(x - 2, y - 8, 5, 8, 0x7a5a30); m.rect(x - 1, y - 9, 3, 1, 0x7a5a30) }
            if level >= 11, sink == 0 { for (dx, dy) in [(-13, -12), (13, -12), (0, -19)] { m.rect(x + dx, y + dy, 2, 3, 0x7a5a30) }; m.rect(x - 9, y - 4, 3, 2, 0xffb3a1); m.rect(x + 7, y - 4, 3, 2, 0xffffff) }
            if level >= OfficeActivity.castleTop, sink == 0 {
                m.rect(x, y - 38, 1, 13, 0x6e4228)
                for i in 0 ..< 7 { m.rect(x + 1 + i, y - 38 + Int((sin(t * 6 - Double(i))).rounded()), 1, 5, i % 4 < 2 ? 0xe8505b : 0xfff4e0) }
            }
        } else if level == 0, falling == nil { sand(m, x - 6, y - 3, 13, 3); m.rect(x - 3, y - 5, 7, 2, 0xe6c07a) }
        if let falling { // the wave
            let up = 32 * sin(min(1, falling / OfficeActivity.castleFalls) * .pi)
            for dx in stride(from: -38, to: 39, by: 2) {
                let q = Double(dx) / 39, reach = up * (1 - q * q) + 1.5 * sin(Double(dx) * 0.3 + t * 5)
                guard reach > 1 else { continue }
                let top = y + 20 - Int(reach)
                m.rect(x + dx, top, 2, y + 20 - top, 0x5fb4d8, 0.7); m.rect(x + dx, top, 2, 2, 0xffffff)
                if reach > 9 { m.rect(x + dx, top + 5 + (dx / 2) % 2, 2, 1, 0xffffff, 0.45) }
            }
        }
    }

    static func tower(_ m: Pixmap, _ x: Int, _ y: Int, _ level: Int, falling: Double?, _ t: Double) {
        let colours = [0xe8505b, 0x4d8dff, 0xffd84d, 0x4be08a, 0xc58bff, 0xff8a3d]
        m.ellipse(x, y, 19, 3, 0x0a0820, 0.25)
        if level == 0 { for (i, dx) in [-14, -3, 8].enumerated() { block(m, x + dx, y - 6 - (i == 1 ? 1 : 0), 9, colours[i]) }; return }
        let rows = [3, 3, 2, 2, 1, 1]
        var n = 0
        for (r, count) in rows.enumerated() {
            for k in 0 ..< count where n < level {
                var bx = Double(x - count * 5 + k * 10), by = Double(y - 6 - r * 6)
                if level >= OfficeActivity.castleTop, falling == nil { bx += Double(r) * 0.35 * sin(t * 2.2) }
                if let falling {
                    // Each block tumbles its own way and comes to rest.
                    let q = min(1, falling * 1.3), out = Double((n * 29) % 37) - 18
                    bx += out * q; by += (Double(y - 6) - by) * q * q - 10 * sin(q * .pi) * Double(r) / 5
                }
                block(m, Int(bx.rounded()), Int(by.rounded()), 9, colours[(n * 5 + r) % 6])
                n += 1
            }
        }
    }
    private static func block(_ m: Pixmap, _ x: Int, _ y: Int, _ w: Int, _ c: Int) {
        m.rect(x - 1, y - 1, w + 2, 8, ink); m.rect(x, y, w, 6, c); m.rect(x, y, w, 1, Pixmap.mix(c, 0xffffff, 0.5)); m.rect(x, y + 5, w, 1, Pixmap.mix(c, 0x100a20, 0.35))
    }
    static func dust(_ m: Pixmap, _ x: Int, _ y: Int, _ age: Double, island: Bool) {
        for i in 0 ..< 6 { let d = age * 22; m.rect(x + Int(Double(i - 3) * d / 4), y - Int(d) + Int(age * age * 40), 2, 2, island ? 0xe6c07a : 0xffffff, 1 - age / 0.7) }
    }

    // Ball pit: 72 wide from x 144. The back is behind the people in it, the front before them.
    private static let ballColours = [0xe8505b, 0x4d8dff, 0xffd84d, 0x4be08a, 0xc58bff, 0xff8a3d]
    private static func balls(_ m: Pixmap, _ y: Int, _ rows: Int, _ salt: Int) {
        for r in 0 ..< rows { for i in 0 ..< 13 {
            let x = 5 + i * 5 + (r % 2) * 2, c = ballColours[(i * 7 + r * 5 + salt) % 6]
            m.ellipse(x, y + r * 4, 3, 3, Pixmap.mix(c, 0x100a20, 0.3)); m.ellipse(x, y + r * 4, 2, 2, c); m.rect(x - 1, y + r * 4 - 1, 1, 1, 0xffffff, 0.8)
        } }
    }
    static let pitBack = made(72, 18) { m in m.soft(1, 1, 70, 16, 0x3f8579); m.rect(3, 1, 66, 2, 0x7fe0c0); m.rect(4, 5, 64, 12, 0x24303f); balls(m, 8, 2, 0) }
    static let pitFront = made(72, 18) { m in balls(m, 4, 2, 3); m.soft(1, 9, 70, 8, 0x4f9c8c); m.rect(2, 9, 68, 2, 0x9ff0d0); for x in stride(from: 8, to: 66, by: 12) { m.soft(x, 12, 5, 3, 0xffd84d) } }

    /// The sea closing round someone's shoulders.
    static func ripple(_ m: Pixmap, _ x: Int, _ y: Int, _ t: Double) {
        let r = 11 + Int((1.5 * sin(t * 2)).rounded())
        m.rect(x - r, y, r * 2, 1, 0xffffff, 0.75); m.rect(x - r - 3, y + 2, r * 2 + 6, 1, 0xffffff, 0.35)
    }
    static func splash(_ m: Pixmap, _ x: Int, _ y: Int, _ age: Double, island: Bool) {
        for i in 0 ..< 14 {
            let out = (Double(i) - 6.5) * 4.4, up = 34 + Double((i * 31) % 17)
            let px = Double(x) + out * age * 1.6, py = Double(y) - up * age * 1.5 + 60 * age * age
            if island { m.rect(Int(px), Int(py), 2, 2, i % 3 == 0 ? 0xffffff : 0x9fe4f0, 1 - age * 0.7) } else { m.ellipse(Int(px), Int(py), 2, 2, ballColours[i % 6]) }
        }
    }
}

extension OfficeSounds {
    static func splash() { make("office-splash", 0.22, 0.7) { t, hiss, low in (hiss * 0.25 + low * 1.4) * min(1, t * 40) * exp(-t * 6) } }
    static func pat() { make("office-pat", 0.3, 0.14) { t, hiss, low in low * 2.2 * exp(-t * 34) + hiss * exp(-t * 80) * 0.2 } }
}
