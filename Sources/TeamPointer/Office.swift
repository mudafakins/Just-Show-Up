import AppKit
import SwiftUI

// The virtual office: the three rooms and a lounge, with everyone who's online as a
// small character. Who's where comes from the team; people who wander share the spot
// they're heading for, and every screen walks them there itself.

/// One person as the office needs them.
struct OfficePerson: Equatable {
    var id: UUID
    var name: String
    var shirt: Int
    /// 0 in the lounge, otherwise their room.
    var room = 0
    var talking = false, muted = false, dnd = false, hand = false, sharing = false
    /// A spot they chose themselves; nil means their own chair.
    var target: CGPoint?
    /// "water" or "coffee" while they have a cup.
    var drink: String?
    var lie = false
    /// An `OfficeReaction`, and a count so the same one can be sent twice.
    var react: String?, reactN = 0
    /// An `OfficeActivity`, and what they have in hand.
    var act: String?, item: String?, itemN = 0
}

/// One message on the team channel's "office" event. "hi" means my office is open, so
/// please tell me how you are; "me" is the answer. Nobody sends unless someone's looking.
struct OfficeSignal: Codable, Equatable {
    var kind: String
    var from: UUID
    var x: Double?, y: Double?
    var talking: Bool?, muted: Bool?, dnd: Bool?, hand: Bool?, sharing: Bool?
    var drink: String?, lie: Bool?, react: String?, reactN: Int?
    // Kind "ball": the ball of a room (0 for the lounge) went from (fx, fy) to someone's
    // hands, or to (x, y) on the floor. `still` means it's just there: no need to show it move.
    var room: Int?, n: Int?, by: UUID?, holder: UUID?, fx: Double?, fy: Double?, still: Bool?
    /// Kind "hi": the last move of each ball that I know of.
    var balls: [Int]?
    /// Kind "ball", thrown at the hoop: 1 went in, 0 missed.
    var shot: Int?
    // Kind "set": something shared changed. "hi" says which changes I know of.
    var record: OfficeRecord?, records: [String: Int]?
    // Kind "rps", rock paper scissors: "ask", "answer" or "no", and "show" for everyone.
    var to: UUID?, game: String?, stage: String?, pick: Int?, pick2: Int?
    // Kind "board": see OfficeBoard.swift. "hi" says how much of each board I have.
    var board: OfficeBoardNote?, boards: [Int]?
    /// Kind "me": see OfficeRelax.swift.
    var act: String?, item: String?, itemN: Int?

    var target: CGPoint? {
        guard let x, let y, x.isFinite, y.isFinite, x >= 0, y >= 0,
              x < Double(OfficePlan.width), y < Double(OfficePlan.height) else { return nil }
        return CGPoint(x: x, y: y)
    }
}

/// How my office looks. Only my own view: the floor plan is the same in both.
enum OfficeStyle: String, CaseIterable {
    case office = "Office", island = "Island"

    /// The picture's size, and where the floor plan starts in it.
    @MainActor var size: CGSize {
        self == .office ? CGSize(width: OfficePlan.width, height: OfficePlan.height) : CGSize(width: IslandScenery.width, height: IslandScenery.height)
    }
    @MainActor var origin: CGPoint { self == .office ? .zero : CGPoint(x: IslandScenery.left, y: IslandScenery.top) }
    /// The window's size for it.
    var window: NSSize { self == .office ? NSSize(width: 880, height: 668) : NSSize(width: 976, height: 776) }
}

@MainActor
final class OfficeStore: ObservableObject {
    @Published var style = OfficeStyle(rawValue: UserDefaults.standard.string(forKey: "officeStyle") ?? "") ?? .office {
        didSet {
            guard style != oldValue else { return }
            if savesStyle { UserDefaults.standard.set(style.rawValue, forKey: "officeStyle") }
            OfficeWindow.shared.fit(style)
        }
    }
    /// Off in the self-test, which mustn't change my choice.
    var savesStyle = true
    /// The self-test's clock, in hours; nil is the real one.
    var hourOverride: Double?

    // Hooks from the team
    /// Everyone online, me included. My own `target` is ignored: this store has it.
    var roster: () -> [OfficePerson] = { [] }
    var myID: () -> UUID? = { nil }
    var join: (Int) -> Void = { _ in }
    var leave: () -> Void = {}
    /// Tells the team my office is open.
    var sayHi: () -> Void = {}
    /// Tells the team something moved or changed.
    var send: (OfficeSignal) -> Void = { _ in }

    /// Someone's character on the floor.
    struct Walker {
        var person: OfficePerson
        var position: CGPoint
        var goal: CGPoint
        var path: [CGPoint] = []
        var facing = OfficeFacing.down
        var sits = false, atDesk = false
        var walked = 0.0
        var isWalking = false
        /// Still at the chair or spot they were heading for.
        var isSeated: Bool { sits && path.isEmpty && !isWalking }
    }

    private(set) var walkers: [UUID: Walker] = [:]
    /// How lit each room is, 0 to 1: empty rooms go dark.
    private(set) var light: [Double] = [1, 0, 0, 0]
    /// The spot I chose, if I've wandered off from my chair.
    private(set) var myTarget: CGPoint?
    @Published private(set) var hoveredRoom: Int?
    @Published private(set) var hoveredThing: OfficeThing?

    // Fun: see OfficeFun.swift
    private(set) var balls = (0 ... 3).map { OfficeBall(zone: $0) }
    /// I'm holding the ball where I am.
    @Published private(set) var isHoldingBall = false
    private(set) var myLie = false
    private(set) var reactionCount = 0
    private var drinkKind: String?, drinkUntil = Date.distantPast
    private var reaction: OfficeReaction?, reactionUntil = Date.distantPast
    /// What I'm walking over to do.
    private var intent: (thing: OfficeThing, spot: CGPoint)?
    var soundsDue: [(at: Double, play: () -> Void)] = []
    private var wasSipping = false
    // More: see OfficePlay.swift
    var play = OfficePlayState()
    @Published var prompt: OfficePrompt?
    /// Something to tell me for a moment, in place of the hint.
    @Published var note: String?
    @Published var screen: OfficeScreen?
    @Published var doing: OfficeDoing?
    let music = OfficeMusic()
    /// Music in the office, on or off just for me.
    @Published var isMusicMuted = UserDefaults.standard.bool(forKey: OfficeMusic.mutedKey) {
        didSet { if savesStyle { UserDefaults.standard.set(isMusicMuted, forKey: OfficeMusic.mutedKey) } }
    }
    /// The boards as they hang on the walls, redrawn when they change.
    private var smallBoards: [Int: (version: Int, island: Bool, picture: Pixmap)] = [:]
    static let drinkSeconds = 50.0

    /// When each person's cup and reaction started, on this screen.
    struct Effect {
        var drink: String?, drinkSince = 0.0, react: OfficeReaction?, reactN = 0, reactSince = 0.0
        var act: OfficeActivity?, actSince = 0.0, left: (at: Double, by: CGPoint)?, item: String?, itemN = 0, itemSince = 0.0
    }
    private(set) var effects: [UUID: Effect] = [:]
    /// Now, or the self-test's clock when that's ahead.
    var clock: Date { max(Date(), lastStep) }
    var myDrink: String? { clock < drinkUntil ? drinkKind : nil }
    var myReaction: String? { clock < reactionUntil ? reaction?.rawValue : nil }

    private var keys: Set<Direction> = []
    enum Direction { case up, down, left, right }

    private var timer: Timer?
    private(set) var lastStep = Date.distantPast
    private var lastHi = Date.distantPast
    static let speed = 105.0, keySpeed = 90.0

    // MARK: Running

    func start() {
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, let window = OfficeWindow.shared.nsWindow, window.isVisible else { self?.music.silence(); return }
                if !window.isKeyWindow { self.keys = [] }
                self.step(now: Date())
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        music.silence()
        keys = []
        lastStep = .distantPast
    }

    /// Moves everyone on to `now`.
    func step(now: Date) {
        let gap = now.timeIntervalSince(lastStep)
        // Opened just now, or after a while: everyone is simply where they belong.
        let fresh = gap > 1.5 || gap < 0
        let dt = min(0.1, max(0, gap))
        lastStep = now
        if fresh || now.timeIntervalSince(lastHi) > 20 { lastHi = now; sayHi() }

        moveMe(dt)

        var people = roster()
        let me = myID()
        if let i = people.firstIndex(where: { $0.id == me }) {
            // I went to another room some other way: my old spot no longer counts.
            if let t = myTarget, let room = OfficePlan.room(at: t), room != people[i].room { myTarget = nil; myLie = false; intent = nil }
            people[i].target = myTarget
            people[i].lie = myLie
            people[i].drink = myDrink
            people[i].react = myReaction; people[i].reactN = reactionCount
            people[i].act = doing?.act.rawValue; people[i].item = doing?.item; people[i].itemN = doing?.itemN ?? 0
        }
        let places = Self.places(people)
        let here = Set(people.map(\.id))
        walkers = walkers.filter { here.contains($0.key) }

        for person in people {
            guard let place = places[person.id] else { continue }
            var w = walkers[person.id] ?? Walker(
                person: person,
                // Someone who comes online walks in through the lounge.
                position: fresh ? place.point : CGPoint(x: 14, y: 328), goal: CGPoint(x: -1, y: -1)
            )
            w.person = person
            if fresh {
                w.position = place.point; w.goal = place.point; w.path = []; w.isWalking = false
                w.sits = place.sits; w.atDesk = place.atDesk; w.facing = .down
            } else if person.id == me, !keys.isEmpty {
                // I'm steering with the keys: moveMe did it.
                w.goal = place.point; w.path = []; w.sits = false
            } else {
                if w.goal != place.point {
                    w.goal = place.point; w.sits = place.sits; w.atDesk = place.atDesk
                    w.path = w.position == place.point ? [] : OfficePlan.path(from: w.position, to: place.point, island: style == .island)
                }
                Self.walk(&w, Self.speed * dt)
            }
            update(&w, now.timeIntervalSinceReferenceDate, fresh: fresh)
            walkers[person.id] = w
        }
        effects = effects.filter { here.contains($0.key) }
        doThings(now)
        playOn(now.timeIntervalSinceReferenceDate, dt, fresh: fresh)

        for room in 1 ... 3 {
            let on = people.contains { $0.room == room } && isOn(.lamp, room) || (hoveredRoom == room && room != myRoom)
            light[room] = fresh ? (on ? 1 : 0) : min(1, max(0, light[room] + (on ? dt : -dt) * 2.5))
        }
    }

    private static func walk(_ w: inout Walker, _ distance: Double) {
        var left = distance
        w.isWalking = !w.path.isEmpty
        while left > 0, let next = w.path.first {
            let dx = next.x - w.position.x, dy = next.y - w.position.y, d = hypot(dx, dy)
            if d > 0.5 { w.facing = facing(dx, dy) }
            if d <= left {
                w.position = next
                w.path.removeFirst()
                left -= d
                w.walked += d
            } else {
                w.position = CGPoint(x: w.position.x + dx / d * left, y: w.position.y + dy / d * left)
                w.walked += left
                left = 0
            }
        }
        if w.path.isEmpty, w.sits { w.facing = .down }
    }

    private static func facing(_ dx: Double, _ dy: Double) -> OfficeFacing {
        abs(dx) >= abs(dy) ? (dx < 0 ? .left : .right) : (dy < 0 ? .up : .down)
    }

    /// Who goes where. Everyone's screen works this out from the same facts, so all see
    /// the same seating: chosen spots first, then a chair picked from each person's id.
    static func places(_ people: [OfficePerson]) -> [UUID: OfficePlan.Spot] {
        var out: [UUID: OfficePlan.Spot] = [:]
        let ordered = people.sorted { $0.id.uuidString < $1.id.uuidString }
        for room in 0 ... 3 {
            let spots = OfficePlan.spots(room)
            let chairs = spots.filter(\.sits).count
            var taken = Set<Int>(), rest: [OfficePerson] = []
            for p in ordered where p.room == room {
                // A spot in another room is left over from before they moved.
                guard let t = p.target, OfficePlan.room(at: t).map({ $0 == room }) ?? true else { rest.append(p); continue }
                if p.lie, room == 3, hypot(t.x - OfficePlan.bed.x, t.y - OfficePlan.bed.y) < 1.5 {
                    // One at a time in the hammock.
                    if out.values.contains(where: { $0.point == OfficePlan.bed }) { rest.append(p) }
                    else { out[p.id] = OfficePlan.Spot(point: OfficePlan.bed, atDesk: false, sits: true) }
                    continue
                }
                if let i = spots.firstIndex(where: { $0.sits && hypot($0.point.x - t.x, $0.point.y - t.y) < 1.5 }) {
                    if taken.insert(i).inserted { out[p.id] = spots[i] } else { rest.append(p) }
                } else if OfficePlan.isOpen(t) {
                    out[p.id] = OfficePlan.Spot(point: t, atDesk: false, sits: false)
                } else {
                    rest.append(p)
                }
            }
            for p in rest {
                let first = Int(OfficeLook.hash(p.id) % UInt32(chairs))
                let free = (0 ..< chairs).map { (first + $0) % chairs }.first { !taken.contains($0) }
                    ?? (chairs ..< spots.count).first { !taken.contains($0) }
                    ?? chairs
                taken.insert(free)
                out[p.id] = spots[free]
            }
        }
        return out
    }

    // MARK: Me

    func key(_ d: Direction, down: Bool) {
        if down { keys.insert(d) } else { keys.remove(d) }
    }

    /// Walks me with the keys. Crossing a doorway joins that room, or leaves mine.
    private func moveMe(_ dt: Double) {
        guard !keys.isEmpty, let me = myID(), var w = walkers[me] else { return }
        var dx = 0.0, dy = 0.0
        if keys.contains(.left) { dx -= 1 }
        if keys.contains(.right) { dx += 1 }
        if keys.contains(.up) { dy -= 1 }
        if keys.contains(.down) { dy += 1 }
        w.isWalking = dx != 0 || dy != 0
        guard w.isWalking else { walkers[me] = w; return }
        // Getting up from a chair: step to the nearest bit of floor first.
        if !OfficePlan.isOpen(w.position), let p = OfficePlan.nearestOpen(w.position) { w.position = p }
        let d = Self.keySpeed * dt / hypot(dx, dy)
        w.facing = Self.facing(dx, dy)
        // Sliding along walls: try each direction on its own.
        let island = style == .island, inside = !OfficePlan.isFree(w.position, island)
        // Round the furniture, unless I'm already in the middle of it.
        func may(_ p: CGPoint) -> Bool { inside ? OfficePlan.isOpen(p) : OfficePlan.isFree(p, island) }
        let sideways = CGPoint(x: w.position.x + dx * d, y: w.position.y)
        if may(sideways) { w.position = sideways }
        let along = CGPoint(x: w.position.x, y: w.position.y + dy * d)
        if may(along) { w.position = along }
        w.walked += Self.keySpeed * dt
        w.path = []
        w.sits = false
        walkers[me] = w
        myTarget = w.position
        myLie = false
        intent = nil

        if let zone = OfficePlan.room(at: w.position), zone != w.person.room { go(to: zone) }
    }

    /// A click: walk there, and join the room it's in (the lounge means leaving mine).
    func click(_ p: CGPoint) {
        guard let me = myID(), let w = walkers[me] else { return }
        if let thing = thing(at: p) {
            // Things in a room I'm not in do nothing: they mustn't join its call.
            if zone(of: thing) == w.person.room { use(thing) }
            return
        }
        intent = nil
        play.petPlan = nil
        switch prompt { case .pet, .pick, .music: prompt = nil; default: break }
        let zone = OfficePlan.clickedRoom(p)
        let others = walkers.filter { $0.key != me }.map(\.value.goal)
        // A free chair near the click wins; people click the seated character's middle.
        let chair = OfficePlan.spots(zone).filter(\.sits)
            .map { (spot: $0.point, d: hypot($0.point.x - p.x, $0.point.y - 6 - p.y)) }
            .filter { c in c.d < 14 && !others.contains { hypot($0.x - c.spot.x, $0.y - c.spot.y) < 1.5 } }
            .min { $0.d < $1.d }?.spot
        let floor = OfficePlan.nearestOpen(p, within: 16, island: style == .island).flatMap { OfficePlan.room(at: $0) == zone ? $0 : nil }
        if zone == w.person.room {
            if chair == nil, let floor, isHoldingBall {
                kick(to: floor)
            } else if let spot = chair ?? floor {
                myTarget = spot
                myLie = false
            }
        } else {
            myTarget = chair ?? floor
            myLie = false
            go(to: zone)
        }
    }

    private func go(to zone: Int) {
        if zone == 0 { leave() } else { join(zone) }
    }

    // MARK: Things to do

    /// Where the pointer is on the floor plan; nil when it's off it.
    func hover(_ p: CGPoint?) {
        let thing = p.flatMap { thing(at: $0) }
        let room = thing == nil ? p.map(OfficePlan.clickedRoom) : nil
        if hoveredThing != thing { hoveredThing = thing }
        if hoveredRoom != room { hoveredRoom = room }
    }

    func walkMe(to spot: CGPoint) {
        intent = nil
        myTarget = spot
        myLie = false
    }

    var myRoom: Int { myID().flatMap { walkers[$0]?.person.room } ?? 0 }

    func zone(of thing: OfficeThing) -> Int {
        switch thing {
        case .drink(let zone), .ball(let zone): return zone
        case .person(let id): return walkers[id]?.person.room ?? 0
        case .seat, .hoop, .relax: return 0
        case .bed: return 3
        case .lamp(let room), .party(let room), .fan(let room): return room
        case .pet: return petZone
        case .play(let id): return walkers[id]?.person.room ?? 0
        case .board(let room), .music(let room): return room
        case .arcade: return 3
        }
    }

    /// Whoever has a ball, if they're really in its room.
    func holder(of ball: OfficeBall) -> Walker? {
        ball.holder.flatMap { walkers[$0] }.flatMap { $0.person.room == ball.zone ? $0 : nil }
    }

    func ballPlace(_ ball: OfficeBall, _ t: Double) -> (ground: CGPoint, height: Double, moving: Bool) {
        ball.place(t, hands: holder(of: ball).map { staged($0, t) }.map { CGPoint(x: $0.position.x + 9, y: $0.position.y + ($0.isSeated ? 5 : 0)) })
    }

    func thing(at p: CGPoint) -> OfficeThing? {
        let me = myID(), t = lastStep.timeIntervalSinceReferenceDate
        for ball in balls where ball.holder != me || holder(of: ball) == nil {
            let at = ballPlace(ball, t)
            if hypot(at.ground.x - p.x, at.ground.y - at.height - 5 - p.y) < 9 { return .ball(ball.zone) }
        }
        if isHoldingBall {
            let near = walkers.values.filter { w in
                w.person.id != me && w.person.room == myRoom && abs(w.position.x - p.x) < 11 && p.y < w.position.y + 6 && p.y > w.position.y - 32
            }
            if let w = near.min(by: { abs($0.position.x - p.x) < abs($1.position.x - p.x) }) { return .person(w.person.id) }
        }
        if let more = playThing(at: p) { return more }
        if let zone = OfficePlan.isDrinks(p) { return .drink(zone) }
        let others = walkers.filter { $0.key != me }.map(\.value.goal)
        func isFree(_ s: CGPoint) -> Bool { !others.contains { hypot($0.x - s.x, $0.y - s.y) < 1.5 } }
        if OfficePlan.isBed(p) { return isFree(OfficePlan.bed) ? .bed : nil }
        if let sofa = OfficePlan.sofa(at: p) {
            let spots = OfficePlan.spots(0)
            return (sofa * 3 ..< sofa * 3 + 3).filter { isFree(spots[$0].point) }
                .min { abs(spots[$0].point.x - p.x) < abs(spots[$1].point.x - p.x) }.map { .seat($0) }
        }
        return nil
    }

    private func use(_ thing: OfficeThing) {
        guard let me = myID(), let w = walkers[me] else { return }
        intent = nil
        play.petPlan = nil
        switch prompt { case .pet, .pick, .music: prompt = nil; default: break }
        func walk(to spot: CGPoint) { intent = (thing, spot); myTarget = spot; myLie = false }
        switch thing {
        case .drink(let zone):
            let others = walkers.filter { $0.key != me }.map(\.value.goal)
            let spots = OfficePlan.drinkSpots(zone)
            walk(to: spots.first { s in !others.contains { hypot($0.x - s.x, $0.y - s.y) < 6 } } ?? spots[0])
        case .ball(let zone):
            chase(zone)
        case .person(let id):
            guard let to = walkers[id] else { return }
            moveBall(w.person.room, holder: id, from: w.position, rest: OfficePlan.isOpen(to.position) ? to.position : OfficePlan.ballHome(w.person.room))
            OfficeSounds.toss()
        case .lamp(let room): toggle(.lamp, room)
        case .party(let room): toggle(.party, room)
        case .fan(let room): toggle(.fan, room)
        case .hoop: if isHoldingBall { shoot(from: w.position) } else { chase(0) }
        case .pet: meetPet()
        case .play(let id): offerGame(to: id)
        case .relax(let act): start(act)
        case .board(let room): screen = .board(room)
        case .music(let zone): play.musicZone = zone; prompt = .music
        case .arcade:
            let taken = walkers.contains { $0.key != me && hypot($0.value.goal.x - Self.arcadeSpot.x, $0.value.goal.y - Self.arcadeSpot.y) < 6 }
            walk(to: CGPoint(x: Self.arcadeSpot.x + (taken ? 14 : 0), y: Self.arcadeSpot.y))
        case .seat, .bed:
            let spot: CGPoint
            if case .seat(let i) = thing { spot = OfficePlan.spots(0)[i].point } else { spot = OfficePlan.bed }
            // Clicking where I already lie sits me up; the hammock is only for lying in.
            let there = w.isSeated && w.goal == spot
            if there, myLie, thing != .bed { myLie = false; myTarget = spot } else { myTarget = spot; myLie = true }
        }
    }

    /// Picks up the ball if it's within reach, or walks to it.
    private func chase(_ zone: Int) {
        guard let me = myID(), let w = walkers[me] else { return }
        let at = ballPlace(balls[zone], lastStep.timeIntervalSinceReferenceDate)
        if !at.moving, hypot(at.ground.x - w.position.x, at.ground.y - w.position.y) < 26 {
            intent = nil
            moveBall(zone, holder: me, from: at.ground, rest: OfficePlan.isOpen(w.position) ? w.position : balls[zone].rest)
            OfficeSounds.bounce(0.5)
        } else if let spot = OfficePlan.nearestOpen(at.ground) {
            intent = (.ball(zone), spot)
            myTarget = spot
            myLie = false
        }
    }

    private func kick(to p: CGPoint) {
        guard let me = myID(), let w = walkers[me] else { return }
        let t = lastStep.timeIntervalSinceReferenceDate, land = t + OfficeBall.airTime(w.position, p)
        moveBall(w.person.room, holder: nil, from: w.position, rest: p)
        OfficeSounds.toss()
        soundsDue += [(land, { OfficeSounds.bounce(1) }), (land + 0.36, { OfficeSounds.bounce(0.5) }), (land + 0.58, { OfficeSounds.bounce(0.2) })]
    }

    /// I moved a ball: show it, and tell the team.
    func moveBall(_ zone: Int, holder: UUID?, from: CGPoint, rest: CGPoint, still: Bool = false, shot: Int? = nil) {
        guard let me = myID() else { return }
        balls[zone].n += 1
        balls[zone].by = me
        balls[zone].holder = holder
        balls[zone].from = from
        balls[zone].rest = rest
        balls[zone].shot = shot
        balls[zone].start = still ? nil : lastStep.timeIntervalSinceReferenceDate
        send(ballSignal(balls[zone], from: me, still: still))
        noteHolding()
    }

    func ballSignal(_ b: OfficeBall, from: UUID, still: Bool) -> OfficeSignal {
        func r(_ v: Double) -> Double { (v * 10).rounded() / 10 }
        return OfficeSignal(kind: "ball", from: from, x: r(b.rest.x), y: r(b.rest.y), room: b.zone, n: b.n, by: b.by, holder: b.holder,
                            fx: r(b.from.x), fy: r(b.from.y), still: still ? true : nil, shot: b.shot)
    }

    func receiveBall(_ s: OfficeSignal) {
        guard let zone = s.room, balls.indices.contains(zone), let n = s.n, let rest = s.target, OfficePlan.isOpen(rest),
              OfficePlan.room(at: rest) == zone, balls[zone].wins(n, s.by ?? s.from) else { return }
        balls[zone].n = n
        balls[zone].by = s.by ?? s.from
        balls[zone].holder = s.holder
        balls[zone].rest = rest
        balls[zone].shot = zone == 0 && s.holder == nil ? s.shot : nil
        let from = OfficeSignal(kind: "", from: s.from, x: s.fx, y: s.fy).target
        balls[zone].from = from ?? rest
        balls[zone].start = s.still == true || from == nil ? nil : clock.timeIntervalSinceReferenceDate
        noteHolding()
    }

    private func noteHolding() {
        let me = myID(), holding = me != nil && balls.contains { $0.holder == me && $0.zone == myRoom }
        if isHoldingBall != holding { isHoldingBall = holding }
    }

    func react(_ kind: OfficeReaction) {
        guard let me = myID() else { return }
        reaction = kind
        reactionCount += 1
        reactionUntil = clock.addingTimeInterval(OfficeReaction.seconds)
        if kind == .five, walkers[me].flatMap(fivePartner) != nil { soundsDue.append((lastStep.timeIntervalSinceReferenceDate + 0.2, { OfficeSounds.clap() })) }
        else if kind != .five, kind != .wave { OfficeSounds.pop() }
    }

    /// Who gets the other half of someone's high-five: the nearest person beside them.
    func fivePartner(_ w: Walker) -> Walker? {
        func d(_ o: Walker) -> Double { hypot(o.position.x - w.position.x, o.position.y - w.position.y) }
        return walkers.values.filter { $0.person.id != w.person.id && $0.person.room == w.person.room && !$0.isWalking && d($0) < 38 }
            .min { (d($0), $0.person.id.uuidString) < (d($1), $1.person.id.uuidString) }
    }

    /// Notes when someone's cup or reaction starts.
    private func update(_ w: inout Walker, _ t: Double, fresh: Bool) {
        var e = effects[w.person.id] ?? Effect()
        if w.person.drink != e.drink {
            e.drink = w.person.drink
            e.drinkSince = fresh ? t - 2 : t
            if !fresh, e.drink != nil, OfficePlan.atDrinks(w.position, w.person.room) { w.facing = .left }
        }
        let react = w.person.react.flatMap(OfficeReaction.init)
        if react != e.react || w.person.reactN != e.reactN {
            e.react = react
            e.reactN = w.person.reactN
            e.reactSince = t
        }
        updateRelax(w, &e, t, fresh: fresh)
        effects[w.person.id] = e
    }

    /// The reaction someone is showing now, and for how long they have been.
    func showing(_ id: UUID, _ t: Double) -> (kind: OfficeReaction, age: Double)? {
        guard let e = effects[id], let kind = e.react, t - e.reactSince < OfficeReaction.seconds else { return nil }
        return (kind, max(0, t - e.reactSince))
    }

    private static func sips(_ age: Double) -> Bool { age > 4 && age.truncatingRemainder(dividingBy: 7) < 0.9 }

    /// Each step: what I walked over to do, balls that lost their holder, and my sounds.
    private func doThings(_ now: Date) {
        let t = now.timeIntervalSinceReferenceDate
        for i in balls.indices { if let w = holder(of: balls[i]), OfficePlan.isOpen(w.position), OfficePlan.room(at: w.position) == i { balls[i].rest = w.position } }
        guard let me = myID(), let w = walkers[me] else { return }
        relaxOn(t, w)
        // I left with it: it stays behind where I last stood.
        for ball in balls where ball.holder == me && ball.zone != w.person.room { moveBall(ball.zone, holder: nil, from: ball.rest, rest: ball.rest, still: true) }
        noteHolding()

        if let (thing, spot) = intent {
            if myTarget != spot || zone(of: thing) != w.person.room { intent = nil }
            else if w.path.isEmpty, hypot(w.position.x - spot.x, w.position.y - spot.y) < 2 {
                intent = nil
                switch thing {
                case .drink(let zone):
                    drinkKind = zone == 0 ? "coffee" : "water"
                    drinkUntil = now.addingTimeInterval(Self.drinkSeconds)
                    effects[me]?.drink = nil // a refill starts again
                    OfficeSounds.pour()
                case .ball(let zone): chase(zone)
                case .arcade:
                    if play.run.phase == .over { play.run = RooftopRun(seed: .random(in: 1 ... .max)) }
                    screen = .arcade
                default: break
                }
            }
        }
        let sipping = effects[me].map { $0.drink != nil && Self.sips(t - $0.drinkSince) } ?? false
        if sipping, !wasSipping { OfficeSounds.sip() }
        wasSipping = sipping
        let due = soundsDue.filter { $0.at <= t }
        soundsDue.removeAll { $0.at <= t }
        due.forEach { $0.play() }
    }

    /// Lying down, not just sitting: stretched out flat if there's room, else dozing in the seat.
    private func lies(_ w: Walker) -> (lying: Bool, flat: Bool) {
        guard w.person.lie, w.isSeated, !w.atDesk else { return (false, false) }
        if w.goal == OfficePlan.bed { return (true, true) }
        guard w.person.room == 0 else { return (false, false) }
        guard style == .office, let i = OfficePlan.spots(0).firstIndex(where: { $0.point == w.goal }), i % 3 == 1 else { return (true, false) }
        return (true, !walkers.values.contains { $0.person.id != w.person.id && hypot($0.goal.x - w.goal.x, $0.goal.y - w.goal.y) < 30 })
    }

    // MARK: Drawing

    private let canvas = Pixmap(OfficePlan.width, OfficePlan.height)
    private lazy var islandCanvas: Pixmap = {
        let m = Pixmap(IslandScenery.width, IslandScenery.height)
        m.originX = IslandScenery.left
        m.originY = IslandScenery.top
        return m
    }()
    /// The island's still parts, repainted when the light changes.
    private var island: (sky: IslandSky, ground: Pixmap, roof: Pixmap)?

    /// The sky over the island now, in steps of five minutes.
    func sky(_ now: Date) -> IslandSky {
        let c = Calendar.current.dateComponents([.hour, .minute], from: now)
        return IslandSky.at(hour: hourOverride ?? Double(c.hour ?? 12) + Double((c.minute ?? 0) / 5 * 5) / 60)
    }

    /// The whole office as it is at `now`, without names.
    func picture(now: Date) -> CGImage? {
        let t = now.timeIntervalSinceReferenceDate, onIsland = style == .island
        let m = onIsland ? islandCanvas : canvas
        let sky = onIsland ? sky(now) : nil
        if let sky {
            if island?.sky != sky { island = (sky, IslandScenery.ground(sky), IslandScenery.roof(sky)) }
            m.copy(from: island!.ground)
            // The scenery round the house is placed on the whole picture.
            m.originX = 0; m.originY = 0
            // Clouds pass behind the house: the roof goes over them, and they stay above the walls.
            IslandScenery.clouds(m, sky, t)
            m.blit(island!.roof, 0, 0)
            IslandScenery.sea(m, sky, t)
            m.originX = IslandScenery.left; m.originY = IslandScenery.top
            IslandScenery.beachAnimals(m, t)
        } else {
            m.copy(from: OfficeScenery.ground)
        }
        for room in 1 ... 3 {
            wallScreen(m, room, t)
            OfficePlayArt.mirrorBall(m, OfficePlan.left(room) + 108, on: isOn(.party, room), lit: hoveredThing == .party(room) && myRoom == room, t)
        }

        // Furniture, people and balls from back to front.
        let people = walkers.values.map { staged($0, t) }.sorted { ($0.position.y, $0.person.id.uuidString) < ($1.position.y, $1.person.id.uuidString) }
        let places = balls.map { ballPlace($0, t) }
        var crowd: [(y: Double, draw: () -> Void)] = people.map { w in
            // Someone lying down is on top of the bed they're in.
            (w.position.y + (lies(w).lying ? 13 : 0), { self.draw(w, m, t) })
        }
        for (ball, at) in zip(balls, places) where !at.moving && holder(of: ball) == nil { crowd.append((at.ground.y, { self.draw(ball, at, m, t) })) }
        crowd.append((play.pet.position.y, { self.drawPet(m, t) }))
        crowd.sort { $0.y < $1.y }
        let lit = hoveredThing.flatMap { zone(of: $0) == myRoom ? $0 : nil }
        var next = 0
        for prop in onIsland ? IslandScenery.props : OfficeScenery.props {
            while next < crowd.count, crowd[next].y < Double(prop.y) { crowd[next].draw(); next += 1 }
            let glows: Bool
            switch (lit, prop.use) {
            case (.drink(let a), .drink(let b)): glows = a == b
            case (.seat(let a), .sofa(let b)): glows = a / 3 == b
            case (.bed, .bed), (.hoop, .hoop), (.arcade, .arcade): glows = true
            case (.relax(let a), .relax(let b)): glows = a == b
            case (.lamp(let a), .lamp(let b)), (.fan(let a), .fan(let b)), (.music(let a), .music(let b)): glows = a == b
            default: glows = false
            }
            if glows { m.blit(OfficeFunArt.glow(prop.picture), prop.x - 1, prop.top - 1) } else { m.blit(prop.picture, prop.x, prop.top) }
            switch prop.use {
            case .lamp(let room): if isOn(.lamp, room) { OfficePlayArt.lampLight(m, prop.x, prop.top, island: onIsland) }
            case .fan(let room): OfficePlayArt.blades(m, prop.x, prop.top, on: isOn(.fan, room), t)
            case .music(let zone): OfficePlayArt.playing(m, prop.x, prop.top, island: onIsland, on: tune(in: zone).tune > 0, t)
            case .arcade: OfficePlayArt.machine(m, prop.x, prop.top, busy: someoneAtArcade, best: arcadeBest?.score, t)
            case .relax(.fire):
                let x = Int(OfficeActivity.fireplace.x)
                if onIsland { OfficeRelaxArt.flames(m, x, 322, t) }
                else { OfficeRelaxArt.toaster(m, prop.x, prop.top, busy: effects.values.contains { $0.act == .fire && $0.item == "toast" }, t) }
            case .relax(.fish): if !onIsland { OfficeRelaxArt.swimmers(m, prop.x, prop.top, up: effects.values.contains { $0.act == .fish && $0.item == "bite" }, t) }
            case .relax(.castle):
                let c = castle(t), at = OfficeActivity.castlePlace
                if onIsland { OfficeRelaxArt.sandcastle(m, Int(at.x), Int(at.y), c.level, falling: c.falling, t) } else { OfficeRelaxArt.tower(m, Int(at.x), Int(at.y), c.level, falling: c.falling, t) }
            case .hoop: OfficePlayArt.score(m, prop.x, prop.top, hoopScore)
            default: break
            }
        }
        while next < crowd.count { crowd[next].draw(); next += 1 }

        // A lit laptop in front of anyone sharing their screen, then the icons on top.
        for w in people where w.person.sharing && w.isSeated && w.atDesk {
            let x = Int(w.position.x), y = Int(w.position.y), pulse = 0.35 + 0.2 * sin(t * 4)
            m.ellipse(x, y + 9, 15, 9, 0x7dffb0, pulse * 0.5)
            m.soft(x - 7, y + 5, 14, 8, 0x4be08a); m.rect(x - 1, y + 8, 2, 2, 0xffffff)
        }
        if let sky {
            m.originX = 0; m.originY = 0
            IslandScenery.gulls(m, sky, t)
            m.originX = IslandScenery.left; m.originY = IslandScenery.top
        }
        // What people hold and throw, then what's over their heads.
        for w in people { cup(w, m, t); drawRelax(w, m, t) }
        for (ball, at) in zip(balls, places) where at.moving || holder(of: ball) != nil { draw(ball, at, m, t) }
        for w in people { icons(w, m, t) }
        for w in people {
            guard let (kind, age) = showing(w.person.id, t) else { continue }
            let head = headTop(w), busy = w.person.hand || w.person.talking || w.person.dnd || w.person.muted
            OfficeFunArt.over(m, kind, head.x, head.y - (busy ? 13 : 0), age)
            if kind == .five, let other = fivePartner(w) {
                OfficeFunArt.spark(m, Int((w.position.x + other.position.x) / 2) + 4, Int((w.position.y + other.position.y) / 2) - 22, age)
            }
        }
        for w in people {
            guard let duel = duel(w.person.id, t) else { continue }
            let head = headTop(w), busy = w.person.hand || w.person.talking || w.person.dnd || w.person.muted
            OfficePlayArt.move(m, head.x, head.y - (busy ? 13 : 0), duel)
        }
        if let age = cheer(t) { OfficeFunArt.over(m, .party, Int(OfficeBall.hoop.x), 250, age) }
        return m.image()
    }

    private func drawPet(_ m: Pixmap, _ t: Double) {
        let p = play.pet, x = Int(p.position.x.rounded()), y = Int(p.position.y.rounded()), pose = petPose(t)
        m.ellipse(x, y, 8, 2, 0x0a0820, 0.3)
        let picture = OfficePlayArt.pet(pose, dog: style == .island, left: p.facesLeft)
        if hoveredThing == .pet, petZone == myRoom { m.blit(OfficeFunArt.glow(picture), x - 12, y - 18) } else { m.blit(picture, x - 11, y - 17) }
        if case .eat = pose { OfficePlayArt.bowl(m, x + (p.facesLeft ? -10 : 10), y + 1) }
        if p.act == 1, t - p.actSince < OfficeReaction.seconds { OfficeFunArt.over(m, .heart, x, y - 17, t - p.actSince) }
        if pose == .sleep {
            let phase = (t * 0.7).truncatingRemainder(dividingBy: 1)
            m.text("z", x + (p.facesLeft ? -12 : 9), y - 15 - Int(phase * 5), 0xffffff)
        }
    }

    private func draw(_ ball: OfficeBall, _ at: (ground: CGPoint, height: Double, moving: Bool), _ m: Pixmap, _ t: Double) {
        let x = Int(at.ground.x.rounded()), y = Int(at.ground.y.rounded()), held = !at.moving && holder(of: ball) != nil
        if !held { m.ellipse(x, y, 5, 2, 0x0a0820, 0.3) }
        let centre = y - 5 - Int(at.height.rounded())
        if hoveredThing == .ball(ball.zone), ball.zone == myRoom { m.ellipse(x, centre, 8, 8, 0xffffff) }
        OfficeFunArt.ball(m, x, centre, beach: style == .island, turn: at.moving ? Int(t * 14) : 1)
    }

    /// The cup in someone's hand, at their mouth, or still under the tap.
    private func cup(_ w: Walker, _ m: Pixmap, _ t: Double) {
        guard let e = effects[w.person.id], let drink = e.drink, !lies(w).lying else { return }
        let age = t - e.drinkSince, x = Int(w.position.x.rounded()), y = Int(w.position.y.rounded()), island = style == .island
        if age < 1.4, OfficePlan.atDrinks(w.position, w.person.room) {
            m.rect(x - 15, y - 15, 1, 6, drink == "water" ? 0x7fd0f0 : island ? 0xfff4e0 : 0x7a4a2a)
            OfficeFunArt.cup(m, x - 17, y - 10, drink, island: island, t)
        } else if w.isSeated, w.atDesk {
            if Self.sips(age) { OfficeFunArt.cup(m, x - 3, y - 9, drink, island: island, t) } else { OfficeFunArt.cup(m, x + 8, y - 1, drink, island: island, t) }
        } else if w.facing != .up {
            let side = w.facing == .left ? -1 : 1, drop = w.isSeated ? 5 : 0
            if Self.sips(age), !w.isWalking { OfficeFunArt.cup(m, w.facing == .down ? x - 3 : x + side * 7 - 3, y - 16 + drop, drink, island: island, t) }
            // The other hand from the one that holds the ball.
            else { OfficeFunArt.cup(m, w.facing == .down ? x - 11 : x + side * 6 - 3, y - 11 + drop, drink, island: island, t) }
        }
    }

    private func draw(_ w: Walker, _ m: Pixmap, _ t: Double) {
        let lie = lies(w)
        if lie.flat {
            m.blit(OfficeFunArt.lying(OfficeLook(id: w.person.id, shirt: w.person.shirt)), Int(w.position.x) - 16, Int(w.position.y) - 21 + Int((t * 0.9).truncatingRemainder(dividingBy: 2)))
            return
        }
        let seed = Double(OfficeLook.hash(w.person.id) % 1000)
        var pose = OfficeSprites.Pose()
        pose.facing = w.facing.rawValue
        pose.sitting = w.isSeated
        if w.isWalking { pose.step = [0, 1, 0, 2][Int(w.walked / 6) % 4] }
        pose.blink = (t + seed).truncatingRemainder(dividingBy: 3.7) < 0.13
        pose.mouthOpen = w.person.talking && Int(t * 7 + seed) % 2 == 0
        if lie.lying { pose.blink = true; pose.mouthOpen = false }
        var hop = 0
        if let (kind, age) = showing(w.person.id, t), !w.isWalking {
            if kind == .wave { pose.armUp = 1 + Int(age * 6) % 2 }
            if kind == .five { pose.armUp = 1 }
            if kind == .dance {
                let beat = Int(age * 5)
                pose.facing = [OfficeFacing.down, .right, .down, .left][beat % 4].rawValue
                pose.step = w.isSeated ? 0 : 1 + beat % 2
                hop = -Int(3 * abs(sin(age * 5 * .pi)))
            }
        }
        if let duel = duel(w.person.id, t), !w.isWalking {
            if duel.age < OfficePlayState.suspense { pose.armUp = 1 + Int(duel.age * 6) % 2 } else if duel.result > 0 { pose.armUp = 1; hop = -Int(3 * abs(sin(duel.age * 7))) }
        }
        if w.person.room == 0, !w.isWalking, !lie.lying, let age = cheer(t) { pose.armUp = 1 + Int(age * 6) % 2 }
        if isBusyWithHands(w.person.id, t) { pose.armUp = 1 + Int(t * 9) % 2 }
        if pose.armUp == 0, !w.isWalking, walkers.values.contains(where: { o in
            showing(o.person.id, t)?.kind == .five && fivePartner(o)?.person.id == w.person.id
        }) { pose.armUp = 1 }
        let bob = hop != 0 ? hop : w.isWalking ? (pose.step == 0 ? 0 : -1)
            : w.person.talking ? -Int((t * 5 + seed).truncatingRemainder(dividingBy: 2))
            : Int((t * 0.9 + seed).truncatingRemainder(dividingBy: 2))
        let x = Int(w.position.x.rounded()), y = Int(w.position.y.rounded()) + (w.isSeated ? (w.atDesk ? 8 : 5) : 0)
        if isSwimming(w.person.id, t) {
            // Only what's above the water.
            m.blit(OfficeSprites.person(OfficeLook(id: w.person.id, shirt: w.person.shirt), pose), x - 11, y - 30, rows: 19)
            return
        }
        if !w.isSeated { m.ellipse(x, y, 7, 2, 0x0a0820, 0.35) }
        m.blit(OfficeSprites.person(OfficeLook(id: w.person.id, shirt: w.person.shirt), pose), x - 11, y - 30 + bob)
    }

    /// Where the space above someone's head starts.
    private func headTop(_ w: Walker) -> (x: Int, y: Int) {
        if lies(w).flat { return (Int(w.position.x) - 9, Int(w.position.y) - 20) }
        return (Int(w.position.x.rounded()), Int(w.position.y.rounded()) - 31 + (w.isSeated ? (w.atDesk ? 8 : 5) : 0))
    }

    private static let handIcon = ["...#.#...", ".#.#.#.#.", ".#.#.#.#.", ".#.#.#.#.", ".#######.", "########.", "########.", ".######..", "..####..."]
    private static let micIcon = ["..###..", "..###..", "..###..", "#.###.#", "#.###.#", ".#...#.", "..###..", "...#...", "..###.."]

    private func stamp(_ rows: [String], _ m: Pixmap, _ x: Int, _ y: Int, _ c: Int) {
        for (r, row) in rows.enumerated() { for (k, cell) in row.enumerated() where cell == "#" { m.rect(x + k, y + r, 1, 1, c) } }
    }

    private func icons(_ w: Walker, _ m: Pixmap, _ t: Double) {
        var (x, y) = headTop(w)
        let ink = 0x1a1830
        let show = [w.person.hand, w.person.talking, w.person.dnd || lies(w).lying, w.person.muted && !w.person.talking]
        x -= (show.filter { $0 }.count * 14) / 2
        y -= 11
        if show[0] {
            let up = Int(t * 2) % 2
            m.soft(x, y - up, 13, 13, ink); m.soft(x + 1, y + 1 - up, 11, 11, 0xffd60a)
            stamp(Self.handIcon, m, x + 2, y + 2 - up, ink)
            x += 14
        }
        if show[1] {
            m.soft(x, y, 13, 10, ink); m.soft(x + 1, y + 1, 11, 8, 0xffffff); m.rect(x + 5, y + 10, 3, 1, ink); m.rect(x + 6, y + 9, 1, 1, 0xffffff)
            for i in 0 ..< 3 { m.rect(x + 3 + i * 3, y + 4 - (Int(t * 6) % 3 == i ? 1 : 0), 2, 2, 0x3aa86b) }
            x += 14
        }
        if show[2] {
            let phase = (t * 0.8).truncatingRemainder(dividingBy: 1)
            m.text("z", x + 2, y + 6 - Int(phase * 4), 0xcfd6ff)
            m.text("z", x + 6, y + 1 - Int(phase * 4), 0xffffff)
            x += 14
        }
        if show[3] {
            m.soft(x, y - 1, 13, 13, ink); m.soft(x + 1, y, 11, 11, 0x4a4468)
            stamp(Self.micIcon, m, x + 3, y + 1, 0xffffff)
            for i in 0 ..< 9 { m.rect(x + 2 + i, y + 1 + i, 2, 1, 0xff4d5e) }
        }
    }

    /// The screen on a room's wall: busy while someone there is sharing.
    private func wallScreen(_ m: Pixmap, _ room: Int, _ t: Double) {
        // The island's old televisions are smaller than the office's wall screens.
        let tv = style == .island
        let x = OfficePlan.left(room) + (tv ? 117 : 114), y = tv ? 14 : 10, wide = tv ? 38 : 56, tall = tv ? 26 : 33
        let accent = tv ? IslandScenery.themes[room - 1].accent : OfficeScenery.themes[room - 1].accent
        if hoveredThing == .board(room), myRoom == room { m.rect(x - 1, y - 1, wide + 2, tall + 2, 0xffffff) }
        if !tv { m.rect(x, y, wide, tall, 0x2b2f4d) }
        if walkers.values.contains(where: { $0.person.room == room && $0.person.sharing }) {
            m.rect(x, y, wide, tall, 0x123b36)
            m.rect(x + 3, y + 3, wide * 30 / 56, 2, 0x7dffb0); m.rect(x + 3, y + 7, wide * 20 / 56, 1, 0x4fae86)
            for i in 0 ..< (tv ? 5 : 7) {
                let h = 6 + Int((tv ? 4.5 : 7) * (1 + sin(t * 1.7 + Double(i) * 0.9)))
                m.rect(x + (tv ? 2 : 4) + i * 7, y + tall - 2 - h, 5, h, i % 2 == 0 ? 0x7dffb0 : accent)
            }
        } else {
            let board = play.boards[room]
            if !board.lines.isEmpty {
                if smallBoards[room]?.version != board.version || smallBoards[room]?.island != tv { smallBoards[room] = (board.version, tv, board.small(wide, tall)) }
                m.blit(smallBoards[room]!.picture, x, y)
                return
            }
            if tv { m.rect(x, y, wide, tall, 0x2b3350) }
            for i in 0 ..< wide {
                let h = tall * 13 / 33 + Int(4 * sin(t * 0.6 + Double(i) * 0.16 + Double(room)))
                m.rect(x + i, y + tall - h, 1, h, accent, 0.28)
                m.rect(x + i, y + tall - h / 2, 1, h / 2, accent, 0.28)
            }
        }
    }

    /// Where to write someone's name: under their feet, or on the desk they're at.
    func namePoint(_ w: Walker) -> CGPoint {
        let w = staged(w, lastStep.timeIntervalSinceReferenceDate)
        if isSwimming(w.person.id, lastStep.timeIntervalSinceReferenceDate) { return CGPoint(x: w.position.x, y: w.position.y - 37) }
        return CGPoint(x: w.position.x, y: w.position.y + (w.isSeated ? (w.atDesk ? 25 : 12) : 7))
    }
}

// MARK: - Window

@MainActor
final class OfficeWindow {
    static let shared = OfficeWindow()
    private var window: NSWindow?
    var nsWindow: NSWindow? { window }

    func show(_ office: OfficeStore, team: TeamStore) {
        if window == nil {
            let w = NSWindow(
                contentRect: NSRect(origin: .zero, size: office.style.window),
                styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
                backing: .buffered, defer: false
            )
            w.title = "Virtual Office"
            w.titlebarAppearsTransparent = true
            w.isReleasedWhenClosed = false
            w.backgroundColor = .black
            w.appearance = NSAppearance(named: .darkAqua)
            w.contentView = NSHostingView(rootView: OfficeView().environmentObject(office).environmentObject(team))
            // Arrow keys or WASD walk me around.
            NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp]) { [weak office] event in
                guard let office, event.window === w else { return event }
                if let screen = office.screen {
                    let down = event.type == .keyDown
                    if event.keyCode == 53 { if down { office.screen = nil }; return nil }
                    if screen == .arcade, [49, 126, 13].contains(event.keyCode), event.modifierFlags.intersection([.command, .control, .option]).isEmpty {
                        if !down { office.play.run.release() } else if !event.isARepeat { office.arcadePress() }
                        return nil
                    }
                    return event
                }
                guard let direction = Self.direction(event.keyCode) else { return event }
                let down = event.type == .keyDown
                if down, !event.modifierFlags.intersection([.command, .control, .option]).isEmpty { return event }
                office.key(direction, down: down)
                return nil
            }
            w.center()
            w.setFrameAutosaveName("OfficeWindow")
            _ = w.setFrameUsingName("OfficeWindow")
            window = w
            fit(office.style)
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    private static func direction(_ keyCode: UInt16) -> OfficeStore.Direction? {
        switch keyCode {
        case 126, 13: .up      // ↑ W
        case 125, 1: .down     // ↓ S
        case 123, 0: .left     // ← A
        case 124, 2: .right    // → D
        default: nil
        }
    }

    /// Each look has its own size. Keeps the top middle in place.
    func fit(_ style: OfficeStyle) {
        guard let window else { return }
        var size = style.window
        // On a small screen the picture shrinks to fit.
        if let screen = (window.screen ?? NSScreen.main)?.visibleFrame {
            size = NSSize(width: min(size.width, screen.width - 20), height: min(size.height, screen.height - 40))
        }
        var frame = window.frameRect(forContentRect: NSRect(origin: .zero, size: size))
        frame.origin = NSPoint(x: window.frame.midX - frame.width / 2, y: window.frame.maxY - frame.height)
        if let screen = (window.screen ?? NSScreen.main)?.visibleFrame {
            frame.origin.x = max(screen.minX, min(frame.origin.x, screen.maxX - frame.width))
            frame.origin.y = max(screen.minY, min(frame.origin.y, screen.maxY - frame.height))
        }
        window.contentMinSize = size
        window.setFrame(frame, display: true, animate: window.isVisible)
    }
}

struct OfficeView: View {
    @EnvironmentObject private var office: OfficeStore

    var body: some View {
        VStack(spacing: 10) {
            GeometryReader { geo in
                let scale = geo.size.width / office.style.size.width
                TimelineView(.animation(minimumInterval: 1.0 / 30)) { context in
                    Canvas { canvas, size in draw(canvas, size, scale, context.date) }
                }
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.white.opacity(0.1)))
                .contentShape(Rectangle())
                .overlay(alignment: .bottom) { OfficePromptBar() }
                .overlay(alignment: .top) { OfficeDoingBar() }
                .onContinuousHover(coordinateSpace: .local) { phase in
                    if case .active(let p) = phase { office.hover(onPlan(p, scale)) } else { office.hover(nil) }
                }
                .onTapGesture(coordinateSpace: .local) { p in if let p = onPlan(p, scale) { office.click(p) } }
                .accessibilityElement()
                .accessibilityLabel("Virtual office")
            }
            .aspectRatio(office.style.size, contentMode: .fit)
            .overlay { OfficeScreenView() }

            Text(caption)
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.55))
                .lineLimit(1)
                .frame(height: 14)

            HStack {
                OfficeCallControls()
                    .frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: 2) {
                    ForEach(OfficeReaction.allCases, id: \.self) { r in
                        Button { office.react(r) } label: { Text(r.emoji).font(.system(size: 14)).frame(width: 26, height: 24).contentShape(Rectangle()) }
                            .buttonStyle(.plain)
                            .help(r.help)
                            .accessibilityLabel(r.help)
                    }
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Capsule().fill(Color.white.opacity(0.08)))
                Picker("Look", selection: $office.style) {
                    ForEach(OfficeStyle.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 140)
                .help("How the office looks to you. Teammates choose their own.")
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .frame(height: 32)
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black)
        .preferredColorScheme(.dark)
        .onAppear { office.start() }
        .onDisappear { office.stop() }
    }

    /// From a point in the view to the floor plan.
    private func onPlan(_ p: CGPoint, _ scale: Double) -> CGPoint? {
        let o = office.style.origin, x = p.x / scale - o.x, y = p.y / scale - o.y
        // The island's roof, sky and the sea beside the house are only scenery.
        if y < 0 || (y < Double(OfficePlan.floorEnd) && (x < 0 || x >= Double(OfficePlan.width))) { return nil }
        return CGPoint(x: min(Double(OfficePlan.width) - 1, max(0, p.x / scale - o.x)), y: min(Double(OfficePlan.height) - 1, max(0, p.y / scale - o.y)))
    }

    private var caption: String {
        let mine = office.myID().flatMap { office.walkers[$0]?.person.room } ?? 0
        let island = office.style == .island
        if let note = office.note { return note }
        switch office.screen {
        case .board: return "Drag to draw · a small copy hangs on the wall · Esc closes"
        case .arcade: return "Space or click to jump, hold to go higher · Esc closes"
        case nil: break
        }
        if let thing = office.hoveredThing {
            let zone = office.zone(of: thing)
            guard zone == mine else { return zone == 0 ? "Go to the \(island ? "beach" : "lounge") first to use this" : "Join \(Rooms.name(zone)) first to use this" }
            switch thing {
            case .drink: return mine > 0 ? "Click to get some water" : island ? "Click to get a coconut drink" : "Click to make coffee"
            case .ball(let zone):
                return office.holder(of: office.balls[zone]).map { "Click to take the ball from \($0.person.name)" } ?? "Click to pick up the ball"
            case .person(let id): return "Click to throw the ball to \(office.walkers[id]?.person.name ?? "them")"
            case .seat(let i): return office.myLie && office.myTarget == OfficePlan.spots(0)[i].point ? "Click to sit up" : "Click to lie down"
            case .bed: return "Click to lie down"
            default: return office.playHint(thing) ?? ""
            }
        }
        if office.isHoldingBall, office.hoveredRoom == nil || office.hoveredRoom == mine {
            return "Click a teammate to throw them the ball, or the floor to kick it · arrow keys walk"
        }
        if let room = office.hoveredRoom, room != mine {
            return room == 0 ? "Click to leave \(Rooms.name(mine)) and go to the \(office.style == .island ? "beach" : "lounge")" : "Click to join \(Rooms.name(room))"
        }
        return "Click or use the arrow keys to walk · click a chair to sit · walk into a room to join it"
    }

    private static func colour(_ c: Int) -> Color {
        Color(red: Double((c >> 16) & 255) / 255, green: Double((c >> 8) & 255) / 255, blue: Double(c & 255) / 255)
    }

    private func draw(_ canvas: GraphicsContext, _ size: CGSize, _ scale: Double, _ now: Date) {
        guard let picture = office.picture(now: now) else { return }
        canvas.withCGContext { cg in
            cg.interpolationQuality = .none
            // CGImages are upside down in here.
            cg.translateBy(x: 0, y: size.height)
            cg.scaleBy(x: 1, y: -1)
            cg.draw(picture, in: CGRect(origin: .zero, size: size))
        }
        let o = office.style.origin
        func room(_ n: Int) -> CGRect {
            // On the island the eaves hang over the top of the wall.
            let top = office.style == .island ? 5.0 : 0
            return CGRect(x: (Double(OfficePlan.left(n)) + o.x) * scale, y: (o.y + top) * scale,
                          width: Double(OfficePlan.roomWidth) * scale, height: (Double(OfficePlan.floorEnd) - top) * scale)
        }
        // What the room's light falls on: not the hoop, whose top stands in front of room 1.
        func lit(_ n: Int) -> Path {
            var path = Path(room(n))
            if n == 1 {
                for (x, y, w, h) in [(118.0, 232.0, 20.0, 8.0), (113, 240, 30, 20), (120, 260, 16, 2)] {
                    path.addRect(CGRect(x: (x + o.x) * scale, y: (y + o.y) * scale, width: w * scale, height: h * scale))
                }
            }
            return path
        }
        let around = FillStyle(eoFill: true)
        var night = 0.0
        if office.style == .island {
            // The light outside: evening and night fall on everything but the rooms.
            let sky = office.sky(now)
            night = sky.night
            var outside = Path(CGRect(origin: .zero, size: size))
            for n in 1 ... 3 { outside.addRect(room(n)) }
            canvas.fill(outside, with: .color(Self.colour(sky.tint).opacity(sky.tintAmount)), style: FillStyle(eoFill: true))
            for n in 1 ... 3 where night > 0 && office.light[n] > 0 {
                canvas.fill(Path(room(n)), with: .color(.orange.opacity(0.13 * night * office.light[n])))
                // Lamplight spilling out of the door
                let glow = Color(red: 1, green: 0.75, blue: 0.35).opacity(0.5 * night * office.light[n])
                let door = CGPoint(x: (Double(OfficePlan.center(n)) + o.x) * scale, y: (Double(OfficePlan.floorEnd) + o.y) * scale)
                let sand = CGRect(x: door.x - 46 * scale, y: door.y, width: 92 * scale, height: 46 * scale)
                canvas.fill(Path(sand), with: .radialGradient(Gradient(colors: [glow, glow.opacity(0)]), center: door, startRadius: 0, endRadius: 45 * scale))
            }
            if night > 0 { // the campfire
                let c = CGPoint(x: (OfficeActivity.fireplace.x + o.x) * scale, y: (314 + o.y) * scale), t = now.timeIntervalSinceReferenceDate
                let r = (62 + 3 * sin(t * 7) + 2 * sin(t * 13)) * scale, glow = Color(red: 1, green: 0.6, blue: 0.2).opacity(0.5 * night)
                var light = canvas
                light.blendMode = .plusLighter
                light.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r * 0.62, width: r * 2, height: r * 1.24)), with: .radialGradient(Gradient(colors: [glow, glow.opacity(0)]), center: c, startRadius: 0, endRadius: r * 0.8))
            }
            if night > 0 { // the attic lamp
                let attic = CGRect(x: 305 * scale, y: 21 * scale, width: 14 * scale, height: 14 * scale)
                canvas.fill(Path(ellipseIn: attic), with: .color(Color(red: 1, green: 0.8, blue: 0.4).opacity(0.6 * night)))
            }
        }
        // Nobody in a room: lights off.
        for n in 1 ... 3 where office.light[n] < 1 {
            canvas.fill(lit(n), with: .color(Color(red: 0.03, green: 0.02, blue: 0.1).opacity((0.5 + 0.15 * night) * (1 - office.light[n]))), style: around)
        }
        // Party lights: slow coloured spots wandering over the room.
        for n in 1 ... 3 where office.play.party[n] > 0 {
            let strength = office.play.party[n], area = room(n), t = now.timeIntervalSinceReferenceDate
            canvas.fill(lit(n), with: .color(Color(red: 0.05, green: 0.02, blue: 0.16).opacity(0.3 * strength)), style: around)
            var spots = canvas
            spots.clip(to: lit(n), style: around)
            spots.blendMode = .plusLighter
            for i in 0 ..< 7 {
                let k = Double(i), c = CGPoint(x: area.midX + area.width * 0.44 * sin(t * (0.34 + k * 0.05) + k * 2.1), y: area.minY + area.height * (0.58 + 0.36 * sin(t * (0.27 + k * 0.04) + k * 1.3)))
                let r = (20 + k * 2) * scale, colour = Self.colour([0xff3d9a, 0x3dd6ff, 0xffd23d, 0x7a5cff, 0x3dff9a, 0xff6a3d, 0xd63dff][i])
                spots.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r * 0.7, width: r * 2, height: r * 1.4)),
                           with: .radialGradient(Gradient(colors: [colour.opacity(0.5 * strength), colour.opacity(0)]), center: c, startRadius: 0, endRadius: r))
            }
        }
        let me = office.myID()
        for w in office.walkers.values.sorted(by: { $0.position.y < $1.position.y }) {
            let mine = w.person.id == me
            let name = canvas.resolve(
                Text(mine ? "You" : w.person.name)
                    .font(.system(size: max(8, 6.4 * scale), weight: .semibold, design: .rounded))
                    .foregroundStyle(mine ? Color.black : Color.white)
            )
            let text = name.measure(in: size), at = office.namePoint(w), p = CGPoint(x: at.x + o.x, y: at.y + o.y)
            let box = CGRect(x: p.x * scale - text.width / 2 - 5, y: p.y * scale - text.height / 2 - 1, width: text.width + 10, height: text.height + 2)
            canvas.fill(Path(roundedRect: box, cornerRadius: 4), with: .color(mine ? .white : .black.opacity(0.6)))
            canvas.draw(name, at: CGPoint(x: box.midX, y: box.midY))
        }
    }
}
