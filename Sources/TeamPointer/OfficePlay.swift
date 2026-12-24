import SwiftUI

// More to do in the virtual office: lights and fans, a basketball hoop and a pet. What
// everyone shares (which lights are on, the score, where the pet was told to stay) is a
// small record per thing: each change adds one to `n`, and the highest wins, so all
// screens end up the same.

struct OfficeRecord: Codable, Equatable {
    var key: String
    var n: Int
    var by: UUID
    var v: [Double]
    var who: UUID?

    func wins(over old: OfficeRecord?) -> Bool {
        guard let old else { return true }
        return n > old.n || (n == old.n && by.uuidString < old.by.uuidString)
    }

    static func light(_ room: Int) -> String { "light\(room)" }

    /// Only things this version knows, with values that make sense.
    var isSane: Bool {
        guard n > 0, n < 1_000_000_000, v.allSatisfy({ $0.isFinite && $0 >= 0 && $0 < 10_000_000_000 }) else { return false }
        switch key {
        case "light1", "light2", "light3": return v.count == 3
        case "hoop1", "hoop2", "hoop3": return v.count == 2 && v[0] < 100_000
        case "music0", "music1", "music2", "music3": return v.count == 2 && v[0] <= Double(OfficeTune.all.count) && v[0] == v[0].rounded()
        case "castle": return v.count == 2 && v[0] <= Double(OfficeActivity.castleTop) && v[0] == v[0].rounded()
        case "arcade": return v == [Double(n)] && n < 1_000_000 && who != nil
        case "darts": return v == [Double(n)] && n <= 180 && who != nil
        case "four": return FourGame(v) != nil
        case "fourA", "fourB": return v == [who == nil ? 0 : 1]
        case "tree1", "tree2", "tree3": return OfficeOrnament.isSane(v)
        default: return PetKind(rawValue: key).map { v.count == 4 && v[3] <= 2 && $0.allows(CGPoint(x: v[1], y: v[2])) } ?? false
        }
    }
}

/// What the small bar over the office is asking me.
enum OfficePrompt: Equatable {
    case pet(PetKind), music, tree(Int)
}

/// What's open over the office.
enum OfficeScreen: Equatable { case board(Int), arcade, game(OfficeGame, Int) }

extension OfficeBall {
    /// The floor under the hoop, which hangs on Room 1's wall.
    static func hoop(_ room: Int) -> CGPoint { CGPoint(x: OfficePlan.left(room) + 90, y: 106) }
    static let rimHeight = 45.0
    static func shotTime(_ from: CGPoint, _ room: Int) -> Double { 0.45 + hypot(from.x - hoop(room).x, from.y - hoop(room).y) / 330 }

    /// Up to the rim, then through it or off it, and two bounces.
    func shotPlace(_ t: Double) -> (ground: CGPoint, height: Double, moving: Bool) {
        guard let start, t >= start else { return (rest, 0, false) }
        let up = Self.shotTime(from, zone), age = t - start, h = Self.hoop(zone)
        if age < up {
            let q = age / up, arc = 16 + hypot(h.x - from.x, h.y - from.y) * 0.14
            return (CGPoint(x: from.x + (h.x - from.x) * q, y: from.y + (h.y - from.y) * q),
                    Self.handHeight * (1 - q) + (Self.rimHeight + 4) * q + 4 * arc * q * (1 - q), true)
        }
        var since = age - up
        let fall = shot == 1 ? 0.36 : 0.55, arc = shot == 1 ? 0.0 : 9
        if since < fall {
            let q = since / fall
            return (CGPoint(x: h.x + (rest.x - h.x) * q, y: h.y + (rest.y - h.y) * q), (Self.rimHeight + 4) * (1 - q * q) + 4 * arc * q * (1 - q), true)
        }
        since -= fall
        for (length, high) in [(0.36, 9.0), (0.22, 3.5)] {
            if since < length { let q = since / length; return (rest, 4 * high * q * (1 - q), true) }
            since -= length
        }
        return (rest, 0, false)
    }
}

/// Everything here that only this screen keeps.
struct OfficePlayState {
    var records: [String: OfficeRecord] = [:]
    var pets: [PetKind: OfficePet] = [:]
    /// Pet (1) or feed (2) it once I'm there.
    var petPlan: (kind: PetKind, act: Int)?
    var noteUntil = 0.0
    /// How strong each room's party lights are now, 0 to 1.
    var party = [0.0, 0, 0, 0]
    // Whiteboards: 1 to 3 are the rooms'.
    var boards = [OfficeBoard](repeating: OfficeBoard(), count: 4)
    struct Pen { var room: Int, id: String, sent: Int, sentAt: Double }
    var pen: Pen?
    // The arcade
    var run = RooftopRun(seed: .random(in: 1 ... .max))
    var runStep = 0.0, runEnded = 0.0, beatBest = false, arcadeHeld = false
    // Games of the rooms: when the last disc fell, and my round of darts.
    var fourSince = 0.0
    var darts = DartsRound(), beatDarts = false
    // Christmas fun
    var gift: OfficeGiftOfDay?
    var snow: [OfficeSnowball] = [], snowedOn: [UUID: Double] = [:]
    /// The self-test keeps the dog, or the others, out of its way.
    var petStays: CGPoint?
    var onlyDog = false
    /// The dice, so the self-test can load them.
    var random: () -> Double = { .random(in: 0 ..< 1) }
}

@MainActor
extension OfficeStore {
    // MARK: What everyone shares

    /// Something from the team: a ball, a record or a drawing.
    func receive(_ s: OfficeSignal) {
        switch s.kind {
        case "ball": receiveBall(s)
        case "set": receiveRecord(s)
        case "board": receiveBoard(s)
        case "snow": receiveSnow(s)
        default: break
        }
    }

    /// What someone who just said "hi" has missed and should hear from me: my own changes,
    /// and those of people who have gone (or of the asker, after a restart).
    func missed(_ hi: OfficeSignal, isOnline: (UUID) -> Bool) -> [OfficeSignal] {
        guard let me = myID() else { return [] }
        func mine(_ by: UUID?) -> Bool { by.map { $0 == me || $0 == hi.from || !isOnline($0) } ?? false }
        let moved = zip(balls, hi.balls ?? []).filter { $0.n > $1 && mine($0.by) }.map { ballSignal($0.0, from: me, still: true) }
        guard let known = hi.records else { return moved }
        return moved + missedBoards(hi.boards ?? [], from: me, mine: mine) + play.records.values.filter { $0.n > known[$0.key] ?? 0 && mine($0.by) }.map { OfficeSignal(kind: "set", from: me, still: true, record: $0) }
    }

    func change(_ key: String, _ v: [Double], who: UUID? = nil) {
        guard let me = myID() else { return }
        let record = OfficeRecord(key: key, n: (play.records[key]?.n ?? 0) + 1, by: me, v: v, who: who)
        keep(record, still: false)
        send(OfficeSignal(kind: "set", from: me, record: record))
    }

    private func receiveRecord(_ s: OfficeSignal) {
        guard let r = s.record, r.isSane, r.wins(over: play.records[r.key]) else { return }
        keep(r, still: s.still == true)
    }

    private func keep(_ r: OfficeRecord, still: Bool) {
        play.records[r.key] = r
        // An open card or bar may be showing it.
        if screen != nil || prompt != nil { objectWillChange.send() }
        if r.key == "four", !still { fourMoved() }
        if let kind = PetKind(rawValue: r.key), !still, r.v[3] > 0 { play.pets[kind, default: OfficePet()].act = Int(r.v[3]); play.pets[kind]?.actSince = clock.timeIntervalSinceReferenceDate }
    }

    func say(_ text: String, _ seconds: Double = 4) {
        note = text
        play.noteUntil = clock.timeIntervalSinceReferenceDate + seconds
    }

    // MARK: Lights and fan

    enum Switch: Int { case lamp, party, fan }

    func isOn(_ s: Switch, _ room: Int) -> Bool {
        play.records[OfficeRecord.light(room)].map { $0.v[s.rawValue] > 0.5 } ?? (s == .lamp)
    }

    func toggle(_ s: Switch, _ room: Int) {
        var v = [Switch.lamp, .party, .fan].map { isOn($0, room) ? 1.0 : 0 }
        v[s.rawValue] = 1 - v[s.rawValue]
        change(OfficeRecord.light(room), v)
        OfficeSounds.click()
    }

    // MARK: Music

    func tune(in zone: Int) -> (tune: Int, started: Double) { play.records["music\(zone)"].map { (Int($0.v[0]), $0.v[1]) } ?? (0, 0) }

    /// Puts a tune on for everyone where I am; 0 stops it.
    func putOn(_ tune: Int) {
        change("music\(myRoom)", [Double(tune), clock.timeIntervalSinceReferenceDate.rounded()])
        OfficeSounds.click()
    }

    private func playMusic(_ t: Double, _ dt: Double) {
        let on = myRoom == 3 ? tune(in: 3) : (tune: 0, started: 0), quiet = isMusicMuted || !Sounds.isEnabled || myID() == nil
        let talking = myRoom > 0 && walkers.values.contains { $0.person.room == myRoom && $0.person.talking }
        music.play(quiet ? 0 : on.tune, started: on.started, now: t, talking: talking, dt: dt)
    }

    // MARK: Basketball

    /// Days since 2001, the same for everyone.
    var today: Double { (clock.timeIntervalSinceReferenceDate / 86_400).rounded(.down) }
    func hoopScore(_ room: Int) -> Int { play.records["hoop\(room)"].flatMap { $0.v[1] == today ? Int($0.v[0]) : nil } ?? 0 }

    static func chance(_ from: CGPoint, _ room: Int) -> Double {
        min(0.92, max(0.2, 1 - hypot(from.x - OfficeBall.hoop(room).x, from.y - OfficeBall.hoop(room).y) / 260))
    }

    func shoot(from: CGPoint, _ room: Int) {
        let h = OfficeBall.hoop(room), far = hypot(from.x - h.x, from.y - h.y) > 100, points = far ? 3 : 2
        let scores = play.random() < Self.chance(from, room)
        let aside = (play.random() - 0.5) * 2
        let miss = CGPoint(x: h.x + aside * 9, y: h.y + 28 + play.random() * 60)
        let spot = scores ? CGPoint(x: h.x + aside * 5, y: h.y + 4) : miss
        let rest = OfficePlan.nearestOpen(spot).flatMap { OfficePlan.room(at: $0) == room ? $0 : nil } ?? OfficePlan.ballHome(room)
        moveBall(room, holder: nil, from: from, rest: rest, shot: scores ? 1 : 0)
        OfficeSounds.toss()
        let land = lastStep.timeIntervalSinceReferenceDate + OfficeBall.shotTime(from, room)
        soundsDue.append((land, { [weak self] in
            guard let self else { return }
            if scores {
                OfficeSounds.swish(); OfficeSounds.cheer()
                self.change("hoop\(room)", [Double(self.hoopScore(room) + points), self.today])
                self.say("Basket! +\(points) for \(Rooms.name(room))")
            } else {
                OfficeSounds.rim()
                self.say("Off the rim!")
            }
        }))
        let floor = land + (scores ? 0.36 : 0.55)
        soundsDue += [(floor, { OfficeSounds.bounce(0.8) }), (floor + 0.36, { OfficeSounds.bounce(0.4) })]
    }

    /// How long ago the last basket went in in a room, while people are still cheering.
    func cheer(_ room: Int, _ t: Double) -> Double? {
        guard room > 0, balls[room].shot == 1, let start = balls[room].start else { return nil }
        let age = t - start - OfficeBall.shotTime(balls[room].from, room)
        return age > 0 && age < 2 ? age : nil
    }

    // MARK: Each step

    func playOn(_ t: Double, _ dt: Double, fresh: Bool) {
        movePets(t, dt, fresh: fresh)
        moveSnow(t)
        playMusic(t, dt)
        for room in OfficePlan.indoors {
            let on = isOn(.party, room) && walkers.values.contains { $0.person.room == room }
            play.party[room] = fresh ? (on ? 1 : 0) : min(1, max(0, play.party[room] + (on ? dt : -dt) * 2))
        }
        if note != nil, t > play.noteUntil { note = nil }
        guard let me = myID(), let w = walkers[me] else { return }
        // Whoever or whatever the bar is about has gone elsewhere.
        switch prompt {
        case .pet(let kind) where petZone(kind) != w.person.room: prompt = nil
        case .music where w.person.room != 3: prompt = nil
        case .tree(let room) where room != w.person.room: prompt = nil
        default: break
        }
        switch screen {
        case .board(let room) where room != w.person.room: screen = nil
        case .arcade where w.person.room != 2: screen = nil
        case .game(_, let room) where room != w.person.room: screen = nil
        default: break
        }
        // A seat is only mine while the board is open.
        if screen != .game(.four, 2) { leaveFour() }
        carryOutPetPlan(w)
    }

    // MARK: What the pointer is on

    func playThing(at p: CGPoint) -> OfficeThing? {
        func on(_ x: Int, _ y: Int, _ w: Int, _ h: Int) -> Bool { OfficePlan.isIn(.init(x: x, y: y, w: w, h: h), p) }
        if let kind = petAt(p) { return .pet(kind) }
        for act in OfficeActivity.allCases where act.isHit(p, from: myRoom) { return .relax(act) }
        if on(350, 294, 26, 37) { return .music(3) }
        for room in 1 ... 3 { if let game = OfficeGame.at(p.x - Double(OfficePlan.left(room)), p.y, room) { return .game(game, room) } }
        if let room = OfficePlan.isTree(p) { return .tree(room) }
        for room in OfficePlan.indoors {
            let x = OfficePlan.left(room), board = OfficePlan.board(room)
            if room == 1, on(x + 76, 37, 28, 32) { return .hoop(1) }
            if room == 2, on(x + 74, 57, 40, 41) { return .arcade }
            if on(x, 50, 15, 45) { return .lamp(room) }
            if on(x + 255, 50, 18, 45) { return .fan(room) }
            if on(OfficePlan.mirrorBall(room) - 6, 0, 12, 36) { return .party(room) }
            if on(board.x - 3, board.y - 3, board.w + 6, board.h + 6) { return .board(room) }
        }
        return nil
    }

    func playHint(_ thing: OfficeThing) -> String? {
        switch thing {
        case .pet(let kind): "Click to meet the \(kind.name)"
        case .hoop(let r): (isHoldingBall ? "Click to shoot" : "Click to fetch the ball, then shoot") + " · \(Rooms.name(r)) today: \(hoopScore(r))"
        case .lamp(let r): "Click to turn the lights \(isOn(.lamp, r) ? "off" : "on") for everyone here"
        case .party(let r): isOn(.party, r) ? "Click to stop the party lights" : "Click for party lights"
        case .fan(let r): "Click to turn the fan \(isOn(.fan, r) ? "off" : "on")"
        case .board: "Click to draw on the board"
        case .music(let z): tune(in: z).tune == 0 ? "Click to put some music on" : "Playing “\(OfficeTune.all[tune(in: z).tune - 1].name)” · click to change it"
        case .relax(let act): act.hint
        case .game(let game, _): gameHint(game)
        case .snowball(let id): "Click to throw a snowball at \(walkers[id]?.person.name ?? "them")"
        case .tree: "Click to decorate the tree" + (myGift == nil ? " and open today's gift" : "")
        case .arcade: "Click to play Rooftop Run" + (arcadeBest.map { " · team best: \($0.score)" + ($0.name.map { " by \($0)" } ?? "") } ?? "")
        default: nil
        }
    }
}

// MARK: - The bar that asks

struct OfficePromptBar: View {
    @EnvironmentObject private var office: OfficeStore

    var body: some View {
        if let prompt = office.prompt {
            HStack(spacing: 8) {
                switch prompt {
                case .pet(let kind):
                    choice("❤️", "Pet") { office.carePet(kind, 1) }
                    choice(kind.food, "Feed") { office.carePet(kind, 2) }
                    let mine = office.petFollows(kind) != nil && office.petFollows(kind) == office.myID()
                    choice("🐾", mine ? kind.uncall : kind.call) { office.callPet(kind) }
                case .tree: OfficeTreeChoices()
                case .music:
                    let on = office.tune(in: 3).tune
                    ForEach(OfficeTune.all.indices, id: \.self) { i in
                        choice(OfficeTune.all[i].emoji, OfficeTune.all[i].name, on: on == i + 1) { office.putOn(i + 1) }
                    }
                    if on > 0 { choice("⏹", "Stop") { office.putOn(0) } }
                    choice(office.isMusicMuted ? "🔇" : "🔊", office.isMusicMuted ? "Off for me" : "On for me") { office.isMusicMuted.toggle() }
                }
                Button { office.prompt = nil } label: {
                    Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).foregroundStyle(.white.opacity(0.6)).frame(width: 24, height: 24).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Close")
                .accessibilityLabel("Close")
            }
            .padding(.leading, 12)
            .padding(.trailing, 6)
            .padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.black.opacity(0.88)))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.white.opacity(0.18)))
            .padding(.bottom, 12)
        }
    }

    private func choice(_ emoji: String, _ text: String, on: Bool = false, _ action: @escaping () -> Void) -> some View {
        OfficeChoice(emoji: emoji, text: text, on: on, action: action)
    }
}

struct OfficeChoice: View {
    let emoji: String, text: String
    var on = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Text(emoji).font(.system(size: 13))
                Text(text).font(.system(size: 12, weight: .medium)).foregroundStyle(.white).lineLimit(1).fixedSize()
            }
            .padding(.horizontal, 9).padding(.vertical, 5)
            .background(Capsule().fill(Color.white.opacity(on ? 0.32 : 0.14)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Pictures

@MainActor
enum OfficePlayArt {
    private static let ink = 0x1a1830

    private static func made(_ w: Int, _ h: Int, _ draw: (Pixmap) -> Void) -> Pixmap {
        let m = Pixmap(w, h)
        draw(m)
        return m.outlined(ink)
    }

    // Lamp: 14 × 42, standing at y 76. The shade's light is drawn live.
    static let lamp = made(14, 42) { m in
        m.rect(6, 1, 2, 38, 0xab8659); m.rect(3, 38, 8, 3, 0x8a6d4c); m.ellipse(7, 8, 5, 6, 0xe6dcc9); for y in [5, 8, 11] { m.rect(2, y, 10, 1, 0xc9bba2) } // a paper lantern on a stand
    }
    static func lampLight(_ m: Pixmap, _ x: Int, _ top: Int) {
        for dy in -12 ... 12 { // a glow, stopping at the wall
            let half = Int(13 * (1 - Double(dy * dy) / 144).squareRoot()), from = max(x, x + 7 - half)
            m.rect(from, top + 8 + dy, x + 7 + half - from, 1, 0xffe08a, 0.22)
        }
        if OfficeChristmas.isOn { return OfficeCabin.lampLight(m, x, top) }
        m.ellipse(x + 7, top + 8, 5, 6, 0xffe2a0); for y in [5, 8, 11] { m.rect(x + 2, top + y, 10, 1, 0xf0c474) }; m.rect(x + 5, top + 6, 4, 5, 0xfff6d8)
    }

    // Fan: 18 × 42, standing at y 76, blades live.
    static let fan = made(18, 42) { m in
        m.ellipse(9, 9, 8, 7, 0xf3ecdf); m.ellipse(9, 9, 6, 5, 0xa39c91); m.rect(8, 17, 2, 21, 0xd6b588); m.rect(4, 38, 10, 3, 0xab8659)
    }
    static func blades(_ m: Pixmap, _ x: Int, _ top: Int, on: Bool, _ t: Double) {
        let cx = x + 8, cy = top + 9
        for k in 0 ..< 3 {
            let a = (on ? t * 13 : 0.5) + Double(k) * 2.094
            for r in 1 ..< 5 { m.rect(cx + Int((cos(a) * Double(r)).rounded()), cy + Int((sin(a) * Double(r)).rounded()), 2, 1, 0xf4fbff) }
        }
        m.rect(cx, cy, 2, 1, 0xab8659)
        guard on else { return }
        for i in 0 ..< 3 { // a breeze
            let q = (t * 1.1 + Double(i) * 0.33).truncatingRemainder(dividingBy: 1)
            m.rect(cx - 10 - Int(q * 26), cy + 4 + i * 6, 7, 1, 0xffffff, 0.4 * (1 - q))
        }
    }

    /// The mirror ball by the sign: tucked up small, or let down on its string.
    static func mirrorBall(_ m: Pixmap, _ x: Int, on: Bool, lit: Bool, _ t: Double) {
        let y = on ? 29 : 9, r = on ? 5 : 3
        m.rect(x, 0, 1, y - r, 0xc4cbe0)
        m.ellipse(x, y, r + 1, r + 1, lit ? 0xffffff : ink); m.ellipse(x, y, r, r, 0xaab4d4)
        for dy in stride(from: -r + 1, to: r, by: 2) { for dx in stride(from: -r + 1, to: r - 1, by: 2) {
            guard dx * dx + dy * dy < r * r else { continue }
            let k = (dx + dy * 3 + Int(t * (on ? 5 : 0)) + 40) % 5
            m.rect(x + dx, y + dy, 1, 1, on ? [0xffffff, 0xff8fd0, 0x7fe0ff, 0xffe066, 0x8d97ba][k] : [0xffffff, 0x8d97ba, 0xd8def0, 0x8d97ba, 0xd8def0][k])
        } }
    }

    // Hoop: 28 × 29, on the wall under the room's sign. The score is written on it live.
    static let hoop = made(28, 29) { m in
        let trim = 0xab8659
        m.soft(1, 1, 26, 18, trim); m.rect(3, 3, 22, 14, 0xfffaf0); m.rect(3, 3, 22, 7, 0x4a433d)
        m.rect(10, 12, 8, 1, trim); m.rect(10, 12, 1, 5, trim); m.rect(17, 12, 1, 5, trim)
        m.rect(8, 19, 12, 2, 0xd0704a)
        for y in 0 ..< 6 { for x in stride(from: y / 3 + (y % 2), to: 11 - y / 3, by: 2) { m.rect(9 + x, 21 + y, 1, 1, 0xffffff) } }
    }
    // Music player: 26 × 36, standing at y 74 in a room; its lights are drawn live.
    static let boombox = made(26, 36) { m in // a radio on a barrel
        m.soft(5, 20, 16, 15, 0x9a6238); m.rect(5, 23, 16, 2, 0x5f3722); m.rect(5, 30, 16, 2, 0x5f3722)
        m.rect(6, 3, 14, 2, 0xc4d2dc); m.soft(2, 6, 22, 14, 0x3fa0c8); m.rect(3, 6, 20, 2, 0x8cd3ea); m.rect(10, 9, 6, 4, 0x22284a)
        m.ellipse(6, 14, 3, 4, 0x22284a); m.ellipse(20, 14, 3, 4, 0x22284a); m.rect(9, 15, 8, 2, 0xfff4e0)
    }
    static func playing(_ m: Pixmap, _ x: Int, _ top: Int, on: Bool, _ t: Double) {
        guard on else { return }
        let c = [0xff5c8a, 0xffd84d, 0x4be08a, 0x5fb8ea, 0xc58bff], beat = Int(t * 3)
        for i in 0 ..< 3 { let h = 1 + Int(1.6 * (1 + sin(t * 9 + Double(i) * 2))); m.rect(x + 10 + i * 2, top + 13 - h, 1, h, c[(i + beat) % 5]) }
        for s in [6, 20] { m.ellipse(x + s, top + 14, 1 + beat % 2, 1 + beat % 2, 0xffd84d) }
        OfficeFunArt.notes(m, x + 13, top - 4, t)
    }

    /// 40 × 40.
    static let arcade = made(40, 40) { m in
        m.rect(1, 1, 38, 38, 0xd6b588); m.rect(1, 1, 2, 38, 0xebd4ae); m.rect(1, 1, 38, 7, 0xf3ecdf); m.rect(2, 2, 36, 5, 0x4a433d)
        m.rect(2, 8, 36, 21, 0x4a433d); m.rect(1, 29, 38, 5, OfficeChristmas.isOn ? OfficeCabin.red : 0xebd4ae); m.rect(1, 29, 38, 1, 0xfbeacb)
        m.rect(8, 27, 2, 4, 0xe8eefc); m.rect(7, 26, 4, 3, 0xcc8765); m.rect(25, 31, 3, 2, 0x93ab87); m.rect(30, 31, 3, 2, 0xcc8765)
        m.rect(15, 35, 10, 3, 0xab8659); m.rect(19, 36, 2, 1, 0xf3ecdf)
    }
    /// The machine's little picture, running while someone plays, and the best score on top.
    static func machine(_ m: Pixmap, _ x: Int, _ top: Int, busy: Bool, best: Int?, _ t: Double) {
        let at = busy ? t * 14 : 0, sx = x + 3, sy = top + 9
        m.rect(sx, sy, 34, 19, 0x2a2f6a); m.rect(sx, sy, 34, 8, 0x1c2250); m.ellipse(sx + 27, sy + 4, 2, 2, 0xfff2c8)
        for i in 0 ..< 4 { let k = (i * 12 + 48 - Int(at) % 48) % 48 - 9; for q in 0 ..< 9 where k + q >= 0 && k + q < 34 { m.rect(sx + k + q, sy + 14 - i % 2, 1, 5 + i % 2, [0x7fe0c0, 0xff8fae][i % 2]) } }
        m.rect(sx + 9, sy + 9 - (busy ? Int(4 * abs(sin(t * 4))) : 0), 3, 4, 0xffc53d)
        let s = best.map { "\(min(9999, $0))" } ?? ""
        if s.isEmpty { for i in 0 ..< 6 { m.rect(x + 6 + i * 5, top + 4, 2, 2, Int(t * 2) % 6 == i ? 0xff5c8a : 0x4a5490) } }
        else { m.text(s, x + 20 - (s.count * 4 - 1) / 2, top + 2, 0xffd84d) }
    }

    static func score(_ m: Pixmap, _ x: Int, _ top: Int, _ points: Int) {
        let s = "\(min(9999, points))"
        m.text(s, x + 14 - (s.count * 4 - 1) / 2, top + 4, 0xffd84d)
    }

    static func bowl(_ m: Pixmap, _ x: Int, _ y: Int) {
        m.soft(x - 5, y - 4, 11, 5, ink); m.rect(x - 4, y - 3, 9, 3, 0x4d8dff); m.rect(x - 3, y - 4, 7, 1, 0xb4683c)
    }
}

extension OfficeSounds {
    static func click() { make("office-click", 0.25, 0.05) { t, hiss, _ in hiss * exp(-t * 190) * 0.6 + sin(2 * .pi * 1500 * t) * exp(-t * 130) * 0.5 } }
    static func swish() { make("office-swish", 0.25, 0.35) { t, hiss, low in (hiss - low) * 0.5 * sin(.pi * min(1, t / 0.35)) * exp(-t * 6) } }
    static func rim() { make("office-rim", 0.2, 0.45) { t, _, _ in (sin(2 * .pi * 410 * t) + 0.5 * sin(2 * .pi * 1130 * t)) * exp(-t * 13) * 0.5 } }
    /// Three rising notes.
    static func cheer() { make("office-cheer", 0.16, 0.7) { t, _, _ in
        [523.25, 659.25, 783.99].enumerated().reduce(0) { sum, n in
            let s = t - Double(n.offset) * 0.11
            return s < 0 ? sum : sum + sin(2 * .pi * n.element * s) * exp(-s * 7) * 0.5
        }
    } }
    static func yip() { make("office-yip", 0.2, 0.3) { t, hiss, _ in
        let s = t < 0.15 ? t : t - 0.15
        return sin(2 * .pi * (520 + 500 * s) * s) * exp(-s * 26) * 0.8 + hiss * exp(-s * 50) * 0.15
    } }
    static func munch() { make("office-munch", 0.22, 1.5) { t, hiss, low in
        let s = t.truncatingRemainder(dividingBy: 0.3)
        return (hiss * 0.35 + low) * exp(-s * 26)
    } }
}
