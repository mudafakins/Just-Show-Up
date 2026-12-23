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
        case "pet": return v.count == 4 && OfficePlan.isOpen(CGPoint(x: v[1], y: v[2]))
        default: return false
        }
    }
}

/// What the small bar over the office is asking me.
enum OfficePrompt: Equatable {
    case pet, music
}

/// What's open over the office.
enum OfficeScreen: Equatable { case board(Int), arcade, game(OfficeGame, Int) }

/// The island's dog. It walks to its goal on every screen by itself.
struct OfficePet {
    var position = CGPoint.zero, goal = CGPoint(x: -1, y: -1)
    var path: [CGPoint] = []
    var facesLeft = false, isWalking = false
    var walked = 0.0
    /// 1 petted, 2 fed; and when that began here.
    var act = 0, actSince = -100.0
    /// Since when it has been sitting still.
    var restSince = 0.0

    static let slotSeconds = 24.0
    /// Where it likes to go.
    static let haunts: [CGPoint] = (1 ... 3).flatMap { r -> [CGPoint] in
        let x = Double(OfficePlan.left(r))
        return [CGPoint(x: x + 90, y: 226), CGPoint(x: x + 90, y: 140), CGPoint(x: x + 30, y: 150)]
    } + [CGPoint(x: 280, y: 296), CGPoint(x: 60, y: 336), CGPoint(x: 236, y: 306), CGPoint(x: 330, y: 316), CGPoint(x: 390, y: 346), CGPoint(x: 460, y: 312)]

    private static func roll(_ slot: Int) -> UInt32 {
        var h = UInt32(truncatingIfNeeded: slot) &* 2_654_435_761
        h ^= h >> 15; h = h &* 2_246_822_519; h ^= h >> 13
        return h
    }
    static func haunt(_ slot: Int) -> CGPoint { haunts[Int(roll(slot) % UInt32(haunts.count))] }
    static func naps(_ slot: Int) -> Bool { roll(slot) / 64 % 5 < 2 }
}

extension OfficeBall {
    /// The floor under a room's hoop, which hangs on the wall over the music player.
    static func hoop(_ room: Int) -> CGPoint { CGPoint(x: OfficePlan.left(room) + 90, y: 90) }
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
    var pet = OfficePet()
    /// Pet or feed it once I'm there.
    var petPlan: Int?
    /// Which music player the bar is about.
    var musicZone = 0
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
    /// The self-test keeps the pet out of its way.
    var petStays: CGPoint?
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
        if r.key == "pet", !still, r.v[3] > 0 { play.pet.act = Int(r.v[3]); play.pet.actSince = clock.timeIntervalSinceReferenceDate }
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
        let on = tune(in: myRoom), quiet = isMusicMuted || !Sounds.isEnabled || myID() == nil
        let talking = myRoom > 0 && walkers.values.contains { $0.person.room == myRoom && $0.person.talking }
        music.play(quiet ? 0 : on.tune, started: on.started, now: t, talking: talking, dt: dt)
    }

    // MARK: Basketball

    /// Days since 2001, the same for everyone.
    private var today: Double { (clock.timeIntervalSinceReferenceDate / 86_400).rounded(.down) }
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

    // MARK: The pet

    var petName: String { "dog" }
    var petZone: Int { OfficePlan.clickedRoom(play.pet.position) }
    var petFollows: UUID? { play.records["pet"]?.who.flatMap { walkers[$0] == nil ? nil : $0 } }

    private func slot(_ t: Double) -> Int { Int(t / OfficePet.slotSeconds) }

    /// Tells it to wait where it is for a while, following whoever it followed.
    private func holdPet(act: Int, who: UUID?) {
        let p = OfficePlan.nearestOpen(play.pet.position) ?? OfficePet.haunts[0]
        change("pet", [Double(slot(lastStep.timeIntervalSinceReferenceDate) + 1), p.x.rounded(), p.y.rounded(), Double(act)], who: who)
    }

    func meetPet() {
        guard let me = myID(), let w = walkers[me] else { return }
        holdPet(act: 0, who: petFollows)
        prompt = .pet
        play.petPlan = nil
        let p = play.pet.position
        guard hypot(p.x - w.position.x, p.y - w.position.y) > 26 else { return }
        let side = w.position.x < p.x ? -17.0 : 17
        if let spot = OfficePlan.nearestOpen(CGPoint(x: p.x + side, y: p.y)), OfficePlan.room(at: spot) == w.person.room { walkMe(to: spot) }
    }

    /// 1 to pet it, 2 to feed it: as soon as I'm there.
    func carePet(_ act: Int) {
        play.petPlan = act
        prompt = nil
    }

    func callPet() {
        guard let me = myID() else { return }
        prompt = nil
        holdPet(act: 0, who: petFollows == me ? nil : me)
        say(petFollows == me ? "The \(petName) follows you now" : "The \(petName) goes its own way")
        OfficeSounds.yip()
    }

    private func movePet(_ t: Double, _ dt: Double, fresh: Bool) {
        var p = play.pet
        var speed = 46.0
        var goal: CGPoint
        if let who = petFollows, let w = walkers[who] {
            let dx = w.facing == .right ? -17.0 : 17
            goal = OfficePlan.nearestOpen(CGPoint(x: w.position.x + dx, y: w.position.y + 1)) ?? p.goal
            if hypot(goal.x - p.goal.x, goal.y - p.goal.y) < 14 { goal = p.goal }
            speed = hypot(goal.x - p.position.x, goal.y - p.position.y) > 40 ? 118 : 80
        } else if let spot = play.petStays {
            goal = spot
        } else if let r = play.records["pet"], slot(t) <= Int(r.v[0]), slot(t) >= Int(r.v[0]) - 2 {
            goal = CGPoint(x: r.v[1], y: r.v[2])
        } else {
            goal = OfficePet.haunt(slot(t))
        }
        if fresh || p.goal.x < 0 { p.position = goal; p.path = []; p.restSince = t - 10 }
        else if goal != p.goal { p.path = p.position == goal ? [] : OfficePlan.path(from: p.position, to: goal, clear: true) }
        p.goal = goal
        p.isWalking = !p.path.isEmpty
        var left = speed * dt
        while left > 0, let next = p.path.first {
            let dx = next.x - p.position.x, dy = next.y - p.position.y, d = hypot(dx, dy)
            if abs(dx) > 0.3 { p.facesLeft = dx < 0 }
            if d <= left { p.position = next; p.path.removeFirst() }
            else { p.position = CGPoint(x: p.position.x + dx / d * left, y: p.position.y + dy / d * left) }
            p.walked += min(d, left)
            left -= d
            p.restSince = t
        }
        play.pet = p
    }

    func petPose(_ t: Double) -> OfficePlayArt.PetPose {
        let p = play.pet
        if p.isWalking { return .walk(Int(p.walked / 5) % 2) }
        if p.act == 2, t - p.actSince < 5 { return .eat(Int(t * 5) % 2) }
        let left = petFollows == nil && slot(t) > Int(play.records["pet"]?.v[0] ?? 0)
        return left && OfficePet.naps(slot(t)) && t - p.restSince > 1.5 && t - p.actSince > 5 ? .sleep : .sit(Int(t * 2) % 2)
    }

    // MARK: Each step

    func playOn(_ t: Double, _ dt: Double, fresh: Bool) {
        movePet(t, dt, fresh: fresh)
        playMusic(t, dt)
        for room in 1 ... 3 {
            let on = isOn(.party, room) && walkers.values.contains { $0.person.room == room }
            play.party[room] = fresh ? (on ? 1 : 0) : min(1, max(0, play.party[room] + (on ? dt : -dt) * 2))
        }
        if note != nil, t > play.noteUntil { note = nil }
        guard let me = myID(), let w = walkers[me] else { return }
        // Whoever or whatever the bar is about has gone elsewhere.
        switch prompt {
        case .pet where petZone != w.person.room: prompt = nil
        case .music where play.musicZone != w.person.room: prompt = nil
        default: break
        }
        switch screen {
        case .board(let room) where room != w.person.room: screen = nil
        case .arcade where w.person.room != 3: screen = nil
        case .game(_, let room) where room != w.person.room: screen = nil
        default: break
        }
        if let act = play.petPlan {
            let p = play.pet
            if petZone != w.person.room { play.petPlan = nil }
            else if w.path.isEmpty {
                play.petPlan = nil
                if hypot(p.position.x - w.position.x, p.position.y - w.position.y) < 46 {
                    holdPet(act: act, who: petFollows)
                    if act == 1 { OfficeSounds.yip() } else { OfficeSounds.munch() }
                } else { say("The \(petName) wandered off") }
            }
        }
    }

    // MARK: What the pointer is on

    /// Where the music players stand: the beach's, then each room's under its sign.
    static let musicSpots = [CGPoint(x: 434, y: 290)] + (1 ... 3).map { CGPoint(x: OfficePlan.left($0) + 90, y: 84) }

    func playThing(at p: CGPoint) -> OfficeThing? {
        let pet = play.pet.position
        if abs(p.x - pet.x) < 10, p.y > pet.y - 17, p.y < pet.y + 3 { return .pet }
        for act in OfficeActivity.allCases where act.isHit(p) { return .relax(act) }
        if abs(p.x - Self.musicSpots[0].x) < 13, p.y >= 256, p.y < 291 { return .music(0) }
        if p.y >= 206, p.y < 246, p.x >= Double(OfficePlan.left(3) + 2), p.x < Double(OfficePlan.left(3) + 28) { return .arcade }
        for room in 1 ... 3 { if let game = OfficeGame.at(p.x - Double(OfficePlan.left(room)), p.y) { return .game(game, room) } }
        guard p.y < 86 else { return nil }
        for room in 1 ... 3 {
            let x = p.x - Double(OfficePlan.left(room))
            if x >= 78, x < 102, p.y >= 50 { return .music(room) }
            if x >= 77, x < 103, p.y >= 21 { return .hoop(room) }
            guard p.y < 78 else { continue }
            if x >= 0, x < 15, p.y >= 34 { return .lamp(room) }
            if x >= 164, x < 181, p.y >= 34 { return .fan(room) }
            if x >= 103, x < 113, p.y < 36 { return .party(room) }
            if x >= 112, x < 172, p.y >= 8, p.y < 47 { return .board(room) }
        }
        return nil
    }

    func playHint(_ thing: OfficeThing) -> String? {
        switch thing {
        case .pet: "Click to meet the \(petName)"
        case .hoop(let r): (isHoldingBall ? "Click to shoot" : "Click to fetch the ball, then shoot") + " · \(Rooms.name(r)) today: \(hoopScore(r))"
        case .lamp(let r): "Click to turn the lights \(isOn(.lamp, r) ? "off" : "on") for everyone here"
        case .party(let r): isOn(.party, r) ? "Click to stop the party lights" : "Click for party lights"
        case .fan(let r): "Click to turn the fan \(isOn(.fan, r) ? "off" : "on")"
        case .board: "Click to open the whiteboard"
        case .music(let z): tune(in: z).tune == 0 ? "Click to put some music on" : "Playing “\(OfficeTune.all[tune(in: z).tune - 1].name)” · click to change it"
        case .relax(let act): act.hint
        case .game(let game, _): gameHint(game)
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
                case .pet:
                    choice("❤️", "Pet") { office.carePet(1) }
                    choice("🦴", "Feed") { office.carePet(2) }
                    choice("🐾", office.petFollows != nil && office.petFollows == office.myID() ? "Stop following" : "Follow me") { office.callPet() }
                case .music:
                    let on = office.tune(in: office.play.musicZone).tune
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
        m.rect(6, 1, 2, 38, 0x8a5a34); m.rect(3, 38, 8, 3, 0x6e4228); m.soft(2, 3, 10, 11, 0xc7a878); m.rect(2, 6, 10, 1, 0x9a7648); m.rect(2, 10, 10, 1, 0x9a7648)
    }
    static func lampLight(_ m: Pixmap, _ x: Int, _ top: Int) {
        for dy in -12 ... 12 { // a glow, stopping at the wall
            let half = Int(13 * (1 - Double(dy * dy) / 144).squareRoot()), from = max(x, x + 7 - half)
            m.rect(from, top + 8 + dy, x + 7 + half - from, 1, 0xffe08a, 0.22)
        }
        m.soft(x + 2, top + 3, 10, 11, 0xffcf6b); m.rect(x + 2, top + 6, 10, 1, 0xe0a040); m.rect(x + 2, top + 10, 10, 1, 0xe0a040); m.rect(x + 5, top + 4, 4, 8, 0xfff3c0)
    }

    // Fan: 18 × 42, standing at y 76, blades live.
    static let fan = made(18, 42) { m in
        m.ellipse(9, 9, 8, 7, 0xdfe5f2); m.ellipse(9, 9, 6, 5, 0x8c99b8); m.rect(8, 17, 2, 21, 0xb8bed4); m.rect(4, 38, 10, 3, 0x7f88a8)
    }
    static func blades(_ m: Pixmap, _ x: Int, _ top: Int, on: Bool, _ t: Double) {
        let cx = x + 8, cy = top + 9
        for k in 0 ..< 3 {
            let a = (on ? t * 13 : 0.5) + Double(k) * 2.094
            for r in 1 ..< 5 { m.rect(cx + Int((cos(a) * Double(r)).rounded()), cy + Int((sin(a) * Double(r)).rounded()), 2, 1, 0xf4fbff) }
        }
        m.rect(cx, cy, 2, 1, 0xe8505b)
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
        let trim = 0xe8505b
        m.soft(1, 1, 26, 18, trim); m.rect(3, 3, 22, 14, 0xfff0d0); m.rect(3, 3, 22, 7, 0x22284a)
        m.rect(10, 12, 8, 1, trim); m.rect(10, 12, 1, 5, trim); m.rect(17, 12, 1, 5, trim)
        m.rect(8, 19, 12, 2, 0xff7a2f)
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

    static let arcade = made(24, 39) { m in
        m.rect(2, 2, 20, 35, 0x9a6238); m.rect(2, 2, 20, 8, 0xf2c14e); m.rect(3, 3, 18, 6, 0x22284a)
        m.rect(4, 11, 16, 11, 0x15182f); m.rect(2, 23, 20, 4, 0x3fa0c8); m.rect(5, 22, 2, 3, 0xe8505b); m.rect(13, 24, 2, 1, 0x7fe0c0); m.rect(16, 24, 2, 1, 0xf2c14e); m.rect(8, 30, 8, 4, 0x5f3722)
    }
    /// The machine's little picture, running while someone plays, and the best score on top.
    static func machine(_ m: Pixmap, _ x: Int, _ top: Int, busy: Bool, best: Int?, _ t: Double) {
        let at = busy ? t * 14 : 0
        m.rect(x + 4, top + 11, 16, 11, 0x1c2250)
        for i in 0 ..< 3 { let k = (i * 9 + 27 - Int(at) % 27) % 27 - 5; for q in 0 ..< 6 where k + q >= 0 && k + q < 16 { m.rect(x + 4 + k + q, top + 19 - i % 2, 1, 3 + i % 2, 0x7fe0c0) } }
        m.rect(x + 8, top + 15 - (busy ? Int(3 * abs(sin(t * 4))) : 0), 2, 3, 0xff8fab)
        let s = best.map { "\(min(9999, $0))" } ?? ""
        if s.isEmpty { for i in 0 ..< 4 { m.rect(x + 5 + i * 4, top + 5, 2, 2, Int(t * 2) % 4 == i ? 0xff5c8a : 0x4a5490) } }
        else { m.text(s, x + 12 - (s.count * 4 - 1) / 2, top + 3, 0xffd84d) }
    }

    static func score(_ m: Pixmap, _ x: Int, _ top: Int, _ points: Int) {
        let s = "\(min(9999, points))"
        m.text(s, x + 14 - (s.count * 4 - 1) / 2, top + 4, 0xffd84d)
    }

    // MARK: Pet

    enum PetPose: Hashable { case walk(Int), eat(Int), sit(Int), sleep }
    private struct PetKey: Hashable { let pose: PetPose, left: Bool }
    private static var petCache: [PetKey: Pixmap] = [:]

    /// 22 × 18; feet on the bottom line but one.
    static func pet(_ pose: PetPose, left: Bool) -> Pixmap {
        let key = PetKey(pose: pose, left: left)
        if let hit = petCache[key] { return hit }
        let coat = 0xfff4e4, mark = 0xa8683c, light = 0xffffff, dark = 0x2a1a24
        let right = made(22, 18) { m in
            /// The head, its top left at (x, y).
            func head(_ x: Int, _ y: Int, front: Bool, shut: Bool) {
                m.soft(x, y, 9, 8, coat); m.rect(x + (front ? 5 : 2), y, 4, 4, mark)
                if front { m.rect(x - 1, y + 1, 2, 5, mark); m.rect(x + 8, y + 1, 2, 5, mark) } else { m.rect(x, y + 1, 3, 6, mark); m.rect(x + 8, y + 4, 3, 3, light) }
                let eyes = front ? [x + 2, x + 6] : [x + 6]
                for e in eyes { m.rect(e, shut ? y + 5 : y + 3, 1, shut ? 1 : 2, dark) }
                if front { m.rect(x + 3, y + 5, 3, 2, light); m.rect(x + 4, y + 5, 1, 1, dark) }
                else { m.rect(x + 10, y + 4, 1, 1, dark) }
            }
            switch pose {
            case .walk(let f), .eat(let f):
                let eating: Bool = { if case .eat = pose { true } else { false } }()
                m.soft(4, 9, 11, 5, coat); m.rect(6, 9, 2, 2, mark); m.rect(10, 9, 2, 3, mark); m.rect(6, 13, 7, 1, light)
                let step = eating ? 0 : f
                for (x, d) in [(4, step), (7, 1 - step), (10, step), (13, 1 - step)] { m.rect(x + (eating ? 0 : d), 14, 2, 2 - (eating ? 0 : d), coat) }
                m.rect(2 + f % 2, 6, 2, 4, mark)
                head(eating ? 10 : 10, eating ? 7 + f : 3, front: false, shut: eating)
            case .sit(let f):
                m.soft(6, 9, 9, 7, coat); m.rect(8, 11, 5, 4, light); m.rect(7, 15, 2, 1, light); m.rect(12, 15, 2, 1, light)
                m.rect(15, 14 - f, 3, 2, mark); m.rect(17, 12 - f, 1, 2, mark)
                head(6, 2, front: true, shut: false)
            case .sleep:
                m.ellipse(10, 12, 8, 4, coat); m.rect(5, 9, 2, 3, mark); m.rect(9, 8, 2, 3, mark); m.rect(3, 14, 10, 2, mark)
                head(11, 8, front: false, shut: true)
            }
        }
        var out = right
        if left { out = Pixmap(22, 18); out.blit(right, 0, 0, flipped: true) }
        petCache[key] = out
        return out
    }

    /// Where its head starts in that picture.
    static func petHead(_ pose: PetPose) -> (x: Int, y: Int) {
        switch pose {
        case .walk: (10, 3)
        case .eat(let f): (10, 7 + f)
        case .sit: (6, 2)
        case .sleep: (11, 8)
        }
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
