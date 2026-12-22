import SwiftUI

// More to do in the virtual office: lights and fans, a basketball hoop, rock paper
// scissors and a pet. What everyone shares (which lights are on, the score, where the pet
// was told to stay) is a small record per thing: each change adds one to `n`, and the
// highest wins, so all screens end up the same.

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
        case "hoop": return v.count == 2 && v[0] < 100_000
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
    case pet
    /// My move against someone I'm challenging, or someone who challenged me.
    case pick(UUID), asked(UUID)
    case waiting(UUID)
    case music
}

/// What's open over the office.
enum OfficeScreen: Equatable { case board(Int), arcade }

enum OfficeMove: Int, CaseIterable {
    case rock, paper, scissors
    var emoji: String { ["🪨", "📄", "✂️"][rawValue] }
    var name: String { ["Rock", "Paper", "Scissors"][rawValue] }
    func beats(_ o: OfficeMove) -> Bool { (rawValue + 2) % 3 == o.rawValue }
    var verb: String { self == .paper ? "covers" : self == .scissors ? "cuts" : "breaks" }
}

/// The office cat, or the island's dog. It walks to its goal on every screen by itself.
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
    static let hoop = CGPoint(x: 128, y: 296)
    static let rimHeight = 36.0
    static func shotTime(_ from: CGPoint) -> Double { 0.45 + hypot(from.x - hoop.x, from.y - hoop.y) / 330 }

    /// Up to the rim, then through it or off it, and two bounces.
    func shotPlace(_ t: Double) -> (ground: CGPoint, height: Double, moving: Bool) {
        guard let start, t >= start else { return (rest, 0, false) }
        let up = Self.shotTime(from), age = t - start, h = Self.hoop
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
    struct Challenge { var game: String, with: UUID, mine: OfficeMove?, incoming: Bool, until: Double }
    var challenge: Challenge?
    struct Reveal { var a: UUID, b: UUID, first: OfficeMove, second: OfficeMove, since: Double }
    var reveals: [Reveal] = []
    static let suspense = 1.0, revealSeconds = 3.8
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

    /// Something from the team: a ball, a record or a game.
    func receive(_ s: OfficeSignal) {
        switch s.kind {
        case "ball": receiveBall(s)
        case "set": receiveRecord(s)
        case "rps": receiveGame(s)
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
    var hoopScore: Int { play.records["hoop"].flatMap { $0.v[1] == today ? Int($0.v[0]) : nil } ?? 0 }

    static func chance(_ from: CGPoint) -> Double {
        min(0.92, max(0.12, 1 - hypot(from.x - OfficeBall.hoop.x, from.y - OfficeBall.hoop.y) / 330))
    }

    func shoot(from: CGPoint) {
        let far = hypot(from.x - OfficeBall.hoop.x, from.y - OfficeBall.hoop.y) > 170, points = far ? 3 : 2
        let scores = play.random() < Self.chance(from), h = OfficeBall.hoop
        let aside = (play.random() - 0.5) * 2
        let miss = CGPoint(x: h.x + (aside < 0 ? -28 : 28) + aside * 26, y: h.y + 12 + play.random() * 26)
        let spot = scores ? CGPoint(x: h.x + aside * 5, y: h.y + 6) : miss
        let rest = OfficePlan.nearestOpen(spot).flatMap { OfficePlan.room(at: $0) == 0 ? $0 : nil } ?? OfficePlan.ballHome(0)
        moveBall(0, holder: nil, from: from, rest: rest, shot: scores ? 1 : 0)
        OfficeSounds.toss()
        let land = lastStep.timeIntervalSinceReferenceDate + OfficeBall.shotTime(from)
        soundsDue.append((land, { [weak self] in
            guard let self else { return }
            if scores {
                OfficeSounds.swish(); OfficeSounds.cheer()
                self.change("hoop", [Double(self.hoopScore + points), self.today])
                self.say("Basket! +\(points) for the team")
            } else {
                OfficeSounds.rim()
                self.say("Off the rim!")
            }
        }))
        let floor = land + (scores ? 0.36 : 0.55)
        soundsDue += [(floor, { OfficeSounds.bounce(0.8) }), (floor + 0.36, { OfficeSounds.bounce(0.4) })]
    }

    /// How long ago the last basket went in, while people are still cheering.
    func cheer(_ t: Double) -> Double? {
        guard balls[0].shot == 1, let start = balls[0].start else { return nil }
        let age = t - start - OfficeBall.shotTime(balls[0].from)
        return age > 0 && age < 2 ? age : nil
    }

    // MARK: Rock paper scissors

    func offerGame(to id: UUID) {
        guard let me = myID(), let mine = walkers[me], let them = walkers[id] else { return }
        guard !them.person.dnd else { say("\(them.person.name) is on Do Not Disturb"); return }
        guard play.challenge == nil else { return }
        prompt = .pick(id)
        // Go and stand next to them.
        guard hypot(mine.position.x - them.position.x, mine.position.y - them.position.y) > 34 else { return }
        let others = walkers.filter { $0.key != me }.map(\.value.goal)
        let spots = [18.0, -18].compactMap { OfficePlan.nearestOpen(CGPoint(x: them.goal.x + $0, y: them.goal.y), within: 40) }
            .filter { s in OfficePlan.room(at: s) == mine.person.room && !others.contains { hypot($0.x - s.x, $0.y - s.y) < 6 } }
        if let spot = spots.min(by: { hypot($0.x - mine.position.x, $0.y - mine.position.y) < hypot($1.x - mine.position.x, $1.y - mine.position.y) }) { walkMe(to: spot) }
    }

    func pick(_ move: OfficeMove) {
        guard let me = myID() else { return }
        switch prompt {
        case .pick(let id):
            let game = UUID().uuidString
            // A little longer than they get, for the message to travel.
            play.challenge = .init(game: game, with: id, mine: move, incoming: false, until: clock.timeIntervalSinceReferenceDate + 17)
            prompt = .waiting(id)
            send(OfficeSignal(kind: "rps", from: me, to: id, game: game, stage: "ask"))
        case .asked(let id):
            guard let c = play.challenge else { return }
            prompt = nil
            play.challenge?.mine = move
            play.challenge?.until = clock.timeIntervalSinceReferenceDate + 4
            send(OfficeSignal(kind: "rps", from: me, to: id, game: c.game, stage: "answer", pick: move.rawValue))
        default: break
        }
        OfficeSounds.click()
    }

    /// Closes the bar; someone who challenged me hears that I'm not playing.
    func dismissPrompt() {
        if case .asked(let id) = prompt, let me = myID(), let c = play.challenge {
            send(OfficeSignal(kind: "rps", from: me, to: id, game: c.game, stage: "no"))
        }
        switch prompt { case .asked, .waiting: play.challenge = nil; default: break }
        prompt = nil
    }

    private func receiveGame(_ s: OfficeSignal) {
        guard let me = myID(), s.from != me, let to = s.to, let game = s.game, game.count <= 60 else { return }
        let t = clock.timeIntervalSinceReferenceDate, name = walkers[s.from]?.person.name ?? "They"
        if s.stage == "show" {
            guard let a = s.pick.flatMap(OfficeMove.init), let b = s.pick2.flatMap(OfficeMove.init) else { return }
            reveal(s.from, to, a, b, t)
            if to == me, play.challenge?.game == game { play.challenge = nil }
            return
        }
        guard to == me else { return }
        switch s.stage {
        case "ask":
            func answer(_ stage: String, _ pick: OfficeMove? = nil) { send(OfficeSignal(kind: "rps", from: me, to: s.from, game: game, stage: stage, pick: pick?.rawValue)) }
            if let c = play.challenge {
                // We asked each other at once: one of the two games goes on, with the moves we both chose.
                guard c.with == s.from, !c.incoming, let mine = c.mine else { answer("no"); return }
                if me.uuidString < s.from.uuidString { return }
                play.challenge = .init(game: game, with: s.from, mine: mine, incoming: true, until: t + 4)
                prompt = nil
                answer("answer", mine)
                return
            }
            // My office is closed, or I don't want to be disturbed.
            guard Date().timeIntervalSince(lastStep) < 3, walkers[me]?.person.dnd == false, walkers[s.from] != nil else { answer("no"); return }
            play.challenge = .init(game: game, with: s.from, mine: nil, incoming: true, until: t + 15)
            prompt = .asked(s.from)
            OfficeSounds.pop()
        case "answer":
            guard let c = play.challenge, c.game == game, !c.incoming, c.with == s.from, let mine = c.mine, let theirs = s.pick.flatMap(OfficeMove.init) else { return }
            play.challenge = nil
            prompt = nil
            send(OfficeSignal(kind: "rps", from: me, to: s.from, game: game, stage: "show", pick: mine.rawValue, pick2: theirs.rawValue))
            reveal(me, s.from, mine, theirs, t)
        case "no":
            guard let c = play.challenge, c.game == game, !c.incoming else { return }
            play.challenge = nil
            prompt = nil
            say("\(name) can't play right now")
        default: break
        }
    }

    private func reveal(_ a: UUID, _ b: UUID, _ first: OfficeMove, _ second: OfficeMove, _ t: Double) {
        play.reveals.removeAll { t - $0.since > OfficePlayState.revealSeconds || [$0.a, $0.b].contains(a) || [$0.a, $0.b].contains(b) }
        guard play.reveals.count < 12 else { return }
        play.reveals.append(.init(a: a, b: b, first: first, second: second, since: t))
        guard let me = myID(), me == a || me == b else { return }
        let mine = me == a ? first : second, theirs = me == a ? second : first
        let name = walkers[me == a ? b : a]?.person.name ?? "They"
        soundsDue.append((t + OfficePlayState.suspense, { [weak self] in
            if mine == theirs { OfficeSounds.pop(); self?.say("A draw: you both chose \(mine.name.lowercased())") }
            else if mine.beats(theirs) { OfficeSounds.cheer(); self?.say("You win! \(mine.name) \(mine.verb) \(theirs.name.lowercased())") }
            else { OfficeSounds.rim(); self?.say("\(name) wins: \(theirs.name.lowercased()) \(theirs.verb) \(mine.name.lowercased())") }
        }))
    }

    /// Someone's part in a game being shown: their move, and 1 for a win, -1 for a loss.
    func duel(_ id: UUID, _ t: Double) -> (move: OfficeMove, result: Int, age: Double)? {
        guard let r = play.reveals.last(where: { ($0.a == id || $0.b == id) && t - $0.since < OfficePlayState.revealSeconds }) else { return nil }
        let mine = r.a == id ? r.first : r.second, theirs = r.a == id ? r.second : r.first
        return (mine, mine == theirs ? 0 : mine.beats(theirs) ? 1 : -1, max(0, t - r.since))
    }

    // MARK: The pet

    var petName: String { style == .island ? "dog" : "cat" }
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
        OfficeSounds.purr(dog: style == .island)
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
        else if goal != p.goal { p.path = p.position == goal ? [] : OfficePlan.path(from: p.position, to: goal, island: style == .island) }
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
        if let c = play.challenge, t > c.until {
            if !c.incoming { say("\(walkers[c.with]?.person.name ?? "They") didn't answer") }
            play.challenge = nil
            prompt = nil
        }
        guard let me = myID(), let w = walkers[me] else { return }
        // Whoever or whatever the bar is about has gone elsewhere.
        switch prompt {
        case .pet where petZone != w.person.room: prompt = nil
        case .pick(let id) where walkers[id]?.person.room != w.person.room: prompt = nil
        case .music where play.musicZone != w.person.room: prompt = nil
        default: break
        }
        switch screen {
        case .board(let room) where room != w.person.room: screen = nil
        case .arcade where w.person.room != 3: screen = nil
        default: break
        }
        if let act = play.petPlan {
            let p = play.pet
            if petZone != w.person.room { play.petPlan = nil }
            else if w.path.isEmpty {
                play.petPlan = nil
                if hypot(p.position.x - w.position.x, p.position.y - w.position.y) < 46 {
                    holdPet(act: act, who: petFollows)
                    if act == 1 { OfficeSounds.purr(dog: style == .island) } else { OfficeSounds.munch() }
                } else { say("The \(petName) wandered off") }
            }
        }
    }

    // MARK: What the pointer is on

    /// Where the music players stand: the lounge's, then each room's under its sign.
    static let musicSpots = [CGPoint(x: 434, y: 290)] + (1 ... 3).map { CGPoint(x: OfficePlan.left($0) + 90, y: 84) }

    func playThing(at p: CGPoint) -> OfficeThing? {
        let pet = play.pet.position, me = myID()
        if abs(p.x - pet.x) < 10, p.y > pet.y - 17, p.y < pet.y + 3 { return .pet }
        if abs(p.x - OfficeBall.hoop.x) < 17, p.y >= 232, p.y < 298 { return .hoop }
        for act in OfficeActivity.allCases where act.isHit(p, island: style == .island) { return .relax(act) }
        if abs(p.x - Self.musicSpots[0].x) < 13, p.y >= 256, p.y < 291 { return .music(0) }
        if !isHoldingBall {
            let near = walkers.values.filter { w in
                let at = staged(w, lastStep.timeIntervalSinceReferenceDate).position
                return w.person.id != me && w.person.room == myRoom && abs(at.x - p.x) < 10 && p.y < at.y + 4 && p.y > at.y - 30
            }
            if let w = near.min(by: { abs($0.position.x - p.x) < abs($1.position.x - p.x) }) { return .play(w.person.id) }
        }
        if p.y >= 206, p.y < 246, p.x >= Double(OfficePlan.left(3) + 2), p.x < Double(OfficePlan.left(3) + 28) { return .arcade }
        guard p.y < 86 else { return nil }
        for room in 1 ... 3 {
            let x = p.x - Double(OfficePlan.left(room))
            if x >= 78, x < 102, p.y >= 48 { return .music(room) }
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
        case .hoop: (isHoldingBall ? "Click to shoot" : "Click to fetch the ball, then shoot") + " · team score today: \(hoopScore)"
        case .play(let id): walkers[id].map { $0.person.dnd ? "\($0.person.name) is on Do Not Disturb" : "Click to play rock paper scissors with \($0.person.name)" }
        case .lamp(let r): "Click to turn the lights \(isOn(.lamp, r) ? "off" : "on") for everyone here"
        case .party(let r): isOn(.party, r) ? "Click to stop the party lights" : "Click for party lights"
        case .fan(let r): "Click to turn the fan \(isOn(.fan, r) ? "off" : "on")"
        case .board: "Click to open the whiteboard"
        case .music(let z): tune(in: z).tune == 0 ? "Click to put some music on" : "Playing “\(OfficeTune.all[tune(in: z).tune - 1].name)” · click to change it"
        case .relax(let act): act.hint(island: style == .island)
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
                    choice(office.style == .island ? "🦴" : "🐟", "Feed") { office.carePet(2) }
                    choice("🐾", office.petFollows != nil && office.petFollows == office.myID() ? "Stop following" : "Follow me") { office.callPet() }
                case .pick(let id):
                    title("You against \(name(id)):")
                    moves
                case .asked(let id):
                    title("\(name(id)) wants to play:")
                    moves
                    TimelineView(.periodic(from: .now, by: 0.5)) { _ in
                        Text("\(max(0, Int(((office.play.challenge?.until ?? 0) - Date().timeIntervalSinceReferenceDate).rounded(.up))))")
                            .font(.system(size: 11, weight: .semibold).monospacedDigit()).foregroundStyle(.white.opacity(0.5)).frame(width: 18)
                    }
                case .music:
                    let on = office.tune(in: office.play.musicZone).tune
                    ForEach(OfficeTune.all.indices, id: \.self) { i in
                        choice(OfficeTune.all[i].emoji, OfficeTune.all[i].name, on: on == i + 1) { office.putOn(i + 1) }
                    }
                    if on > 0 { choice("⏹", "Stop") { office.putOn(0) } }
                    choice(office.isMusicMuted ? "🔇" : "🔊", office.isMusicMuted ? "Off for me" : "On for me") { office.isMusicMuted.toggle() }
                case .waiting(let id):
                    ProgressView().controlSize(.small)
                    title("Waiting for \(name(id)) to choose…")
                }
                Button { office.dismissPrompt() } label: {
                    Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).foregroundStyle(.white.opacity(0.6)).frame(width: 24, height: 24).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(isAsked ? "Not now" : "Close")
                .accessibilityLabel(isAsked ? "Not now" : "Close")
            }
            .padding(.leading, 12)
            .padding(.trailing, 6)
            .padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.black.opacity(0.88)))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.white.opacity(0.18)))
            .padding(.bottom, 12)
        }
    }

    private var isAsked: Bool { if case .asked = office.prompt { true } else { false } }
    private func name(_ id: UUID) -> String { office.walkers[id]?.person.name ?? "them" }
    private func title(_ s: String) -> some View { Text(s).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white).lineLimit(1) }

    @ViewBuilder private var moves: some View {
        ForEach(OfficeMove.allCases, id: \.self) { m in choice(m.emoji, m.name) { office.pick(m) } }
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
        m.rect(6, 12, 2, 26, 0x9aa1c9); m.rect(3, 38, 8, 3, 0x6f769f); m.rect(4, 2, 6, 2, 0xb9a27c)
        for i in 0 ..< 9 { m.rect(4 - i / 4, 3 + i, 6 + i / 4 * 2, 1, 0xb9a27c) }
    }
    static let lantern = made(14, 42) { m in
        m.rect(6, 1, 2, 38, 0x8a5a34); m.rect(3, 38, 8, 3, 0x6e4228); m.soft(2, 3, 10, 11, 0xc7a878); m.rect(2, 6, 10, 1, 0x9a7648); m.rect(2, 10, 10, 1, 0x9a7648)
    }
    static func lampLight(_ m: Pixmap, _ x: Int, _ top: Int, island: Bool) {
        for dy in -12 ... 12 { // a glow, stopping at the wall
            let half = Int(13 * (1 - Double(dy * dy) / 144).squareRoot()), from = max(x, x + 7 - half)
            m.rect(from, top + 8 + dy, x + 7 + half - from, 1, 0xffe08a, 0.22)
        }
        if island { m.soft(x + 2, top + 3, 10, 11, 0xffcf6b); m.rect(x + 2, top + 6, 10, 1, 0xe0a040); m.rect(x + 2, top + 10, 10, 1, 0xe0a040); m.rect(x + 5, top + 4, 4, 8, 0xfff3c0) }
        else { for i in 0 ..< 9 { m.rect(x + 4 - i / 4, top + 3 + i, 6 + i / 4 * 2, 1, i < 2 ? 0xffd873 : 0xfff0a8) } }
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

    // Hoop: 34 × 66, standing at y 297.
    static let hoop = hoop(post: 0x6f769f, foot: 0x444d6e, board: 0xf4f6ff, trim: 0x4d8dff)
    static let beachHoop = hoop(post: 0x9a6238, foot: 0x6e4228, board: 0xfff0d0, trim: 0xe8505b)
    private static func hoop(post: Int, foot: Int, board: Int, trim: Int) -> Pixmap {
        made(34, 66) { m in
            m.rect(15, 26, 4, 36, post); m.rect(9, 61, 16, 4, foot); m.rect(9, 61, 16, 1, post)
            m.soft(3, 9, 28, 18, trim); m.rect(5, 11, 24, 14, board); m.rect(12, 15, 10, 1, trim); m.rect(12, 15, 1, 8, trim); m.rect(21, 15, 1, 8, trim)
            m.soft(8, 1, 18, 9, 0x22284a)
            m.rect(10, 27, 14, 2, 0xff7a2f)
            for y in 0 ..< 7 { for x in stride(from: y / 3 + (y % 2), to: 13 - y / 3, by: 2) { m.rect(11 + x, 29 + y, 1, 1, 0xffffff) } }
        }
    }
    // Music player: 26 × 36, standing at y 74 in a room; its lights are drawn live.
    static let jukebox = made(26, 36) { m in
        m.soft(3, 2, 20, 32, 0x8a4a3a); m.rect(5, 1, 16, 2, 0x8a4a3a); m.rect(5, 4, 16, 10, 0x22284a); m.rect(5, 17, 16, 3, 0xe9dcc6); m.rect(6, 22, 14, 9, 0x5a2c26)
        for i in 0 ..< 4 { m.rect(7 + i * 3, 23, 2, 7, 0x3a1c1c) }
        m.rect(4, 33, 4, 2, 0x3a1c1c); m.rect(18, 33, 4, 2, 0x3a1c1c)
    }
    static let boombox = made(26, 36) { m in // a radio on a barrel
        m.soft(5, 20, 16, 15, 0x9a6238); m.rect(5, 23, 16, 2, 0x5f3722); m.rect(5, 30, 16, 2, 0x5f3722)
        m.rect(6, 3, 14, 2, 0xc4d2dc); m.soft(2, 6, 22, 14, 0x3fa0c8); m.rect(3, 6, 20, 2, 0x8cd3ea); m.rect(10, 9, 6, 4, 0x22284a)
        m.ellipse(6, 14, 3, 4, 0x22284a); m.ellipse(20, 14, 3, 4, 0x22284a); m.rect(9, 15, 8, 2, 0xfff4e0)
    }
    static func playing(_ m: Pixmap, _ x: Int, _ top: Int, island: Bool, on: Bool, _ t: Double) {
        if on {
            let c = [0xff5c8a, 0xffd84d, 0x4be08a, 0x5fb8ea, 0xc58bff], beat = Int(t * 3)
            if island {
                for i in 0 ..< 3 { let h = 1 + Int(1.6 * (1 + sin(t * 9 + Double(i) * 2))); m.rect(x + 10 + i * 2, top + 13 - h, 1, h, c[(i + beat) % 5]) }
                for s in [6, 20] { m.ellipse(x + s, top + 14, 1 + beat % 2, 1 + beat % 2, 0xffd84d) }
            } else {
                for i in 0 ..< 5 { let h = 2 + Int(3 * (1 + sin(t * 8 + Double(i) * 1.7))); m.rect(x + 6 + i * 3, top + 14 - h, 2, h, c[(i + beat) % 5]) }
                for i in 0 ..< 4 { m.rect(x + 7 + i * 3, top + 18, 2, 1, c[(i + beat) % 5]) }
            }
            OfficeFunArt.notes(m, x + 13, top - 4, t)
        } else if !island { m.rect(x + 7, top + 8, 12, 1, 0x5a6496) }
    }

    static let arcade = arcade(0x5b3fa0, 0x7d5fc7, 0x33235f), beachArcade = arcade(0x9a6238, 0x3fa0c8, 0x5f3722)
    private static func arcade(_ side: Int, _ deck: Int, _ foot: Int) -> Pixmap {
        made(24, 39) { m in
            m.rect(2, 2, 20, 35, side); m.rect(2, 2, 20, 8, 0xf2c14e); m.rect(3, 3, 18, 6, 0x22284a)
            m.rect(4, 11, 16, 11, 0x15182f); m.rect(2, 23, 20, 4, deck); m.rect(5, 22, 2, 3, 0xe8505b); m.rect(13, 24, 2, 1, 0x7fe0c0); m.rect(16, 24, 2, 1, 0xf2c14e); m.rect(8, 30, 8, 4, foot)
        }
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
        m.text(s, x + 17 - (s.count * 4 - 1) / 2, top + 3, 0xffd84d)
    }

    // MARK: Rock paper scissors

    static func move(_ m: Pixmap, _ x: Int, _ y: Int, _ duel: (move: OfficeMove, result: Int, age: Double)) {
        let waiting = duel.age < OfficePlayState.suspense
        let hop = waiting ? Int(3 * abs(sin(duel.age * 3 * .pi))) : duel.result > 0 ? Int(2 * abs(sin(duel.age * 7))) : 0
        let top = y - 17 - hop
        let back = waiting || duel.result == 0 ? 0xffffff : duel.result > 0 ? 0xffd84d : 0x9298b5
        m.soft(x - 8, top, 17, 17, ink); m.soft(x - 7, top + 1, 15, 15, back)
        m.rect(x - 1, top + 17, 3, 1, ink)
        let cx = x, cy = top + 8
        switch waiting ? nil : duel.move {
        case nil:
            for i in 0 ..< 3 { m.rect(cx - 5 + i * 4, cy, 2, 2, Int(duel.age * 6) % 3 == i ? 0xe8505b : 0x8d93b0) }
        case .rock:
            m.ellipse(cx, cy + 1, 6, 4, 0x4a5070); m.ellipse(cx, cy, 5, 4, 0x7f88a8); m.rect(cx - 3, cy - 3, 3, 1, 0xb8c0d8); m.rect(cx + 1, cy + 1, 2, 1, 0x5d6584)
        case .paper:
            m.rect(cx - 4, cy - 5, 9, 11, 0x4d8dff); m.rect(cx - 3, cy - 4, 7, 9, 0xf6f8ff); for i in 0 ..< 3 { m.rect(cx - 2, cy - 2 + i * 2, 5, 1, 0x9fb0d8) }
        case .scissors:
            for i in 0 ..< 6 { m.rect(cx - 3 + i / 2, cy - 5 + i, 2, 1, 0x4a5070); m.rect(cx + 2 - i / 2, cy - 5 + i, 2, 1, 0x4a5070) }
            for s in [-5, 2] { m.soft(cx + s, cy + 1, 4, 4, 0xe8505b); m.rect(cx + s + 1, cy + 2, 2, 2, back) }
        }
        guard !waiting, duel.result > 0 else { return }
        m.rect(x - 4, top - 4, 9, 3, ink); for i in 0 ..< 3 { m.rect(x - 4 + i * 4, top - 6, 1, 3, 0xffd84d) }; m.rect(x - 3, top - 4, 7, 2, 0xffd84d) // a crown
    }

    // MARK: Pet

    enum PetPose: Hashable { case walk(Int), eat(Int), sit(Int), sleep }
    private struct PetKey: Hashable { let pose: PetPose, dog: Bool, left: Bool }
    private static var petCache: [PetKey: Pixmap] = [:]

    /// 22 × 18; feet on the bottom line but one.
    static func pet(_ pose: PetPose, dog: Bool, left: Bool) -> Pixmap {
        let key = PetKey(pose: pose, dog: dog, left: left)
        if let hit = petCache[key] { return hit }
        let coat = dog ? 0xfff4e4 : 0xf5a14e, mark = dog ? 0xa8683c : 0xc96f28, light = dog ? 0xffffff : 0xfff0dc, dark = 0x2a1a24
        let right = made(22, 18) { m in
            /// The head, its top left at (x, y).
            func head(_ x: Int, _ y: Int, front: Bool, shut: Bool) {
                if dog {
                    m.soft(x, y, 9, 8, coat); m.rect(x + (front ? 5 : 2), y, 4, 4, mark)
                    if front { m.rect(x - 1, y + 1, 2, 5, mark); m.rect(x + 8, y + 1, 2, 5, mark) } else { m.rect(x, y + 1, 3, 6, mark); m.rect(x + 8, y + 4, 3, 3, light) }
                } else {
                    m.soft(x, y + 1, 9, 7, coat); m.rect(x, y, 2, 2, coat); m.rect(x + 7, y, 2, 2, coat); m.rect(x + 3, y + 1, 1, 2, mark); m.rect(x + 5, y + 1, 1, 2, mark)
                }
                let eyes = front ? [x + 2, x + 6] : dog ? [x + 6] : [x + 4, x + 7]
                for e in eyes { m.rect(e, shut ? y + 5 : y + 3, 1, shut ? 1 : 2, dark) }
                if front { m.rect(x + 3, y + 5, 3, 2, light); m.rect(x + 4, y + 5, 1, 1, dog ? dark : 0xe86a7a) }
                else if dog { m.rect(x + 10, y + 4, 1, 1, dark) } else { m.rect(x + 6, y + 6, 1, 1, 0xe86a7a) }
            }
            switch pose {
            case .walk(let f), .eat(let f):
                let eating: Bool = { if case .eat = pose { true } else { false } }()
                m.soft(4, 9, 11, 5, coat); m.rect(6, 9, 2, 2, mark); m.rect(10, 9, 2, dog ? 3 : 2, mark); m.rect(6, 13, 7, 1, light)
                let step = eating ? 0 : f
                for (x, d) in [(4, step), (7, 1 - step), (10, step), (13, 1 - step)] { m.rect(x + (eating ? 0 : d), 14, 2, 2 - (eating ? 0 : d), coat) }
                if dog { m.rect(2 + f % 2, 6, 2, 4, mark) } else { m.rect(2, 5, 1, 5, mark); m.rect(1 + f, 4, 1, 2, mark); m.rect(3, 9, 1, 1, mark) }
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
    static func purr(dog: Bool) {
        if dog { make("office-yip", 0.2, 0.3) { t, hiss, _ in
            let s = t < 0.15 ? t : t - 0.15
            return sin(2 * .pi * (520 + 500 * s) * s) * exp(-s * 26) * 0.8 + hiss * exp(-s * 50) * 0.15
        } } else { make("office-purr", 0.35, 1.4) { t, _, low in low * 2.4 * (0.35 + 0.65 * pow(abs(sin(.pi * 13 * t)), 2)) * min(1, t * 5) * min(1, (1.4 - t) * 4) } }
    }
    static func munch() { make("office-munch", 0.22, 1.5) { t, hiss, low in
        let s = t.truncatingRemainder(dividingBy: 0.3)
        return (hiss * 0.35 + low) * exp(-s * 26)
    } }
}
