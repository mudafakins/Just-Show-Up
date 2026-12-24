import AppKit
import SwiftUI

// The virtual office: a design studio in a beach house (Rooms 1 and 2), the beach in front of it
// (Room 3), and a boat for whoever is in no room, with everyone who's online as a small character. Who's where comes from the team; people who wander share the spot
// they're heading for, and every screen walks them there itself.

/// One person as the office needs them.
struct OfficePerson: Equatable {
    var id: UUID
    var name: String
    var shirt: Int
    /// 0 in the boat, otherwise their room.
    var room = 0
    var talking = false, muted = false, dnd = false, hand = false, sharing = false
    /// A spot they chose themselves; nil means their own chair.
    var target: CGPoint?
    /// "water" or "coffee" (a coconut) while they have a drink.
    var drink: String?
    var lie = false
    /// An `OfficeReaction`, and a count so the same one can be sent twice.
    var react: String?, reactN = 0
    /// An `OfficeActivity`, and what they have in hand.
    var act: String?, item: String?, itemN = 0
    /// An `OfficeGift`.
    var wear: String?
}

/// One message on the team channel's "office" event. "hi" means my office is open, so
/// please tell me how you are; "me" is the answer. Nobody sends unless someone's looking.
struct OfficeSignal: Codable, Equatable {
    var kind: String
    var from: UUID
    var x: Double?, y: Double?
    var talking: Bool?, muted: Bool?, dnd: Bool?, hand: Bool?, sharing: Bool?
    var drink: String?, lie: Bool?, react: String?, reactN: Int?
    // Kind "ball": the ball of a room went from (fx, fy) to someone's
    // hands, or to (x, y) on the floor. `still` means it's just there: no need to show it move.
    var room: Int?, n: Int?, by: UUID?, holder: UUID?, fx: Double?, fy: Double?, still: Bool?
    /// Kind "hi": the last move of each ball that I know of.
    var balls: [Int]?
    /// Kind "ball", thrown at the hoop: 1 went in, 0 missed.
    var shot: Int?
    // Kind "set": something shared changed. "hi" says which changes I know of.
    var record: OfficeRecord?, records: [String: Int]?
    // Kind "board": see OfficeBoard.swift. "hi" says how much of each board I have.
    var board: OfficeBoardNote?, boards: [Int]?
    /// Kind "me": see OfficeRelax.swift.
    var act: String?, item: String?, itemN: Int?
    /// Kind "me": the gift they have on. Kind "snow" is a snowball `from` threw at `holder`; see OfficeFestive.swift.
    var wear: String?

    var target: CGPoint? {
        guard let x, let y, x.isFinite, y.isFinite, x >= 0, y >= 0,
              x < Double(OfficePlan.width), y < Double(OfficePlan.height) else { return nil }
        return CGPoint(x: x, y: y)
    }
}

@MainActor
final class OfficeStore: ObservableObject {
    /// Off in the self-test, which mustn't change my choices.
    var savesChoices = true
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
        /// Which way their seat faces.
        var faces = OfficeFacing.down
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
    var balls = (0 ... 3).map { OfficeBall(zone: $0) }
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
    @Published var screen: OfficeScreen? {
        didSet {
            guard screen != oldValue else { return }
            if case .game(let game, _) = oldValue { leaveGame(game) }
            if screen != nil { hoveredThing = nil; hoveredRoom = nil }
            moveCamera()
        }
    }
    /// Zoomed in on what I'm playing: see OfficeZoom.swift
    var camera = OfficeCamera()
    @Published var isGliding = false
    /// Who is flipping the coin, while I could go and watch.
    @Published var coinInvite: String?
    /// My pen on the board; nil is the rubber.
    @Published var pen: Int? = 0
    /// The coin and table tennis; they travel over the call.
    weak var games: GameStore?
    @Published var doing: OfficeDoing?
    let music = OfficeMusic()
    /// Music in the office, on or off just for me.
    @Published var isMusicMuted = UserDefaults.standard.bool(forKey: OfficeMusic.mutedKey) {
        didSet { if savesChoices { UserDefaults.standard.set(isMusicMuted, forKey: OfficeMusic.mutedKey) } }
    }
    /// The boards as they hang on the walls, redrawn when they change.
    private var smallBoards: [Int: (version: Int, picture: Pixmap)] = [:]
    static let drinkSeconds = 50.0
    /// What a cup of coffee is called in messages; "coffee" is the beach's coconut, from an older version.
    nonisolated static let coffee = "mug"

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
        loadGift()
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
            people[i].wear = myWear
            people[i].act = doing?.act.rawValue; people[i].item = doing?.item; people[i].itemN = doing?.itemN ?? 0
        }
        let places = Self.places(people)
        let here = Set(people.map(\.id))
        walkers = walkers.filter { here.contains($0.key) }

        for person in people {
            guard let place = places[person.id] else { continue }
            var w = walkers[person.id] ?? Walker(
                person: person,
                // Someone who comes online is in the boat, or comes from it.
                position: fresh || person.room == 0 ? place.point : CGPoint(x: 390, y: 402), goal: CGPoint(x: -1, y: -1)
            )
            w.person = person
            if fresh {
                w.position = place.point; w.goal = place.point; w.path = []; w.isWalking = false
                w.sits = place.sits; w.atDesk = place.atDesk; w.faces = place.faces; w.facing = place.faces
            } else if person.id == me, !keys.isEmpty {
                // I'm steering with the keys: moveMe did it.
                w.goal = place.point; w.path = []; w.sits = false
            } else {
                if w.goal != place.point {
                    w.goal = place.point; w.sits = place.sits; w.atDesk = place.atDesk; w.faces = place.faces
                    w.path = w.position == place.point ? [] : OfficePlan.path(from: w.position, to: place.point, clear: true)
                }
                Self.walk(&w, Self.speed * dt)
            }
            update(&w, now.timeIntervalSinceReferenceDate, fresh: fresh)
            walkers[person.id] = w
        }
        effects = effects.filter { here.contains($0.key) }
        doThings(now)
        playOn(now.timeIntervalSinceReferenceDate, dt, fresh: fresh)

        light[3] = 1 // outdoors
        for room in OfficePlan.indoors {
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
        if w.path.isEmpty, w.sits { w.facing = w.faces }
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
                let best = OfficePlan.bestSeats(room), first = Int(OfficeLook.hash(p.id) % UInt32(best))
                let free = ((0 ..< best).map { (first + $0) % best } + Array(best ..< chairs)).first { !taken.contains($0) }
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
        if down { keys.insert(d); return }
        // Letting go at the end of the pier: back into the boat.
        if keys.remove(d) != nil, keys.isEmpty, myRoom == 0 { myTarget = nil }
    }

    /// Walks me with the keys. Crossing a doorway joins that room; the end of the pier leaves mine.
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
        if !OfficePlan.isOpen(w.position), let p = w.person.room == 0 ? CGPoint(x: 390, y: 406) : OfficePlan.nearestOpen(w.position) { w.position = p }
        let d = Self.keySpeed * dt / hypot(dx, dy)
        w.facing = Self.facing(dx, dy)
        // Sliding along walls: try each direction on its own.
        let inside = !OfficePlan.isFree(w.position)
        // Round the furniture, unless I'm already in the middle of it.
        func may(_ p: CGPoint) -> Bool { inside ? OfficePlan.isOpen(p) : OfficePlan.isFree(p) }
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

    /// A click: walk there, and join the room it's in (the boat means leaving mine).
    func click(_ p: CGPoint) {
        // A click beside what I'm zoomed in on only zooms out again, and doesn't spoil a game.
        if screen != nil { if !isBusyPlaying { screen = nil }; return }
        guard let me = myID(), let w = walkers[me] else { return }
        if let thing = thing(at: p) {
            // Things in a room I'm not in do nothing: they mustn't join its call.
            if zone(of: thing) == w.person.room { use(thing) }
            return
        }
        intent = nil
        play.petPlan = nil
        prompt = nil
        let zone = OfficePlan.clickedRoom(p)
        let others = walkers.filter { $0.key != me }.map(\.value.goal)
        // A free chair near the click wins; people click the seated character's middle.
        let chair = OfficePlan.spots(zone).filter(\.sits)
            .map { (spot: $0.point, d: hypot($0.point.x - p.x, $0.point.y - 6 - p.y)) }
            .filter { c in c.d < 14 && !others.contains { hypot($0.x - c.spot.x, $0.y - c.spot.y) < 1.5 } }
            .min { $0.d < $1.d }?.spot
        let floor = OfficePlan.nearestOpen(p, within: 16, clear: true).flatMap { OfficePlan.room(at: $0) == zone ? $0 : nil }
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
        let p = screen == nil ? p : nil, thing = p.flatMap { thing(at: $0) }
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
        case .person(let id), .snowball(let id): return walkers[id]?.person.room ?? 0
        case .tree(let room): return room
        case .seat: return 3
        case .relax(let act): return act == .fish && myRoom == 0 ? 0 : 3 // there's fishing from the boat too
        case .coffee(let room), .hoop(let room), .game(_, let room), .snack(let room, _): return room
        case .bed: return 3
        case .lamp(let room), .party(let room), .fan(let room): return room
        case .pet(let kind): return petZone(kind)
        case .board(let room), .music(let room): return room
        case .arcade: return 2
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
        for ball in balls.dropFirst() where ball.holder != me || holder(of: ball) == nil {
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
        if let room = OfficePlan.isCoffee(p) { return .coffee(room) }
        if let at = OfficePlan.isSnack(p) { return .snack(at.room, at.snack) }
        if OfficeChristmas.isOn {
            let near = walkers.values.map { staged($0, t) }.filter { w in
                w.person.id != me && w.person.room == myRoom && abs(w.position.x - p.x) < 9 && p.y < w.position.y + 2 && p.y > w.position.y - 30
            }
            if let w = near.min(by: { abs($0.position.x - p.x) < abs($1.position.x - p.x) }) { return .snowball(w.person.id) }
        }
        let others = walkers.filter { $0.key != me }.map(\.value.goal)
        func isFree(_ s: CGPoint) -> Bool { !others.contains { hypot($0.x - s.x, $0.y - s.y) < 1.5 } }
        if OfficePlan.isBed(p) { return isFree(OfficePlan.bed) ? .bed : nil }
        if let sofa = OfficePlan.sofa(at: p) {
            let spots = OfficePlan.spots(3)
            return (sofa * 3 ..< sofa * 3 + 3).filter { isFree(spots[$0].point) }
                .min { abs(spots[$0].point.x - p.x) < abs(spots[$1].point.x - p.x) }.map { .seat($0) }
        }
        return nil
    }

    private func use(_ thing: OfficeThing) {
        guard let me = myID(), let w = walkers[me] else { return }
        intent = nil
        play.petPlan = nil
        prompt = nil
        func walk(to spot: CGPoint) { intent = (thing, spot); myTarget = spot; myLie = false }
        switch thing {
        case .drink(let zone), .coffee(let zone), .snack(let zone, _):
            let others = walkers.filter { $0.key != me }.map(\.value.goal)
            let spots = OfficePlan.drinkSpots(zone)
            walk(to: spots.first { s in !others.contains { hypot($0.x - s.x, $0.y - s.y) < 6 } } ?? spots[0])
        case .ball(let zone):
            chase(zone)
        case .person(let id):
            guard let to = walkers[id] else { return }
            moveBall(w.person.room, holder: id, from: w.position, rest: OfficePlan.isOpen(to.position) ? to.position : OfficePlan.ballHome(w.person.room))
            OfficeSounds.toss()
        case .snowball(let id): throwSnow(at: id)
        case .tree(let room):
            let others = walkers.filter { $0.key != me }.map(\.value.goal), spots = OfficePlan.treeSpots(room)
            walk(to: spots.first { s in !others.contains { hypot($0.x - s.x, $0.y - s.y) < 6 } } ?? spots[0])
        case .lamp(let room): toggle(.lamp, room)
        case .party(let room): toggle(.party, room)
        case .fan(let room): toggle(.fan, room)
        case .hoop(let room): if isHoldingBall { shoot(from: w.position, room) } else { chase(room) }
        case .pet(let kind): meetPet(kind)
        case .relax(let act): start(act)
        case .board(let room): screen = .board(room)
        case .music: prompt = .music
        case .arcade:
            let taken = walkers.contains { $0.key != me && hypot($0.value.goal.x - Self.arcadeSpot.x, $0.value.goal.y - Self.arcadeSpot.y) < 6 }
            walk(to: CGPoint(x: Self.arcadeSpot.x + (taken ? 14 : 0), y: Self.arcadeSpot.y))
        case .game(let game, let room):
            let others = walkers.filter { $0.key != me }.map(\.value.goal), spots = game.spots(room)
            walk(to: spots.first { s in !others.contains { hypot($0.x - s.x, $0.y - s.y) < 6 } } ?? spots[spots.count - 1])
        case .seat, .bed:
            let spot: CGPoint
            if case .seat(let i) = thing { spot = OfficePlan.spots(3)[i].point } else { spot = OfficePlan.bed }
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
        guard let zone = s.room, (1 ... 3).contains(zone), let n = s.n, let rest = s.target, OfficePlan.isOpen(rest),
              OfficePlan.room(at: rest) == zone, balls[zone].wins(n, s.by ?? s.from) else { return }
        balls[zone].n = n
        balls[zone].by = s.by ?? s.from
        balls[zone].holder = s.holder
        balls[zone].rest = rest
        balls[zone].shot = zone == 1 && s.holder == nil ? s.shot : nil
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
                    drinkKind = zone == 3 ? "coffee" : "water"
                    drinkUntil = now.addingTimeInterval(Self.drinkSeconds)
                    effects[me]?.drink = nil // a refill starts again
                    OfficeSounds.pour()
                case .coffee:
                    drinkKind = Self.coffee
                    drinkUntil = now.addingTimeInterval(Self.drinkSeconds)
                    effects[me]?.drink = nil
                    OfficeSounds.brew()
                case .snack(_, let snack):
                    drinkKind = snack.rawValue
                    drinkUntil = now.addingTimeInterval(Self.drinkSeconds)
                    effects[me]?.drink = nil
                    OfficeSounds.rustle()
                case .ball(let zone): chase(zone)
                case .arcade:
                    if play.run.phase == .over { play.run = RooftopRun(seed: .random(in: 1 ... .max)) }
                    screen = .arcade
                case .game(let game, let room): screen = .game(game, room)
                case .tree(let room): prompt = .tree(room)
                default: break
                }
            }
        }
        let sipping = effects[me].map { $0.drink != nil && Self.sips(t - $0.drinkSince) } ?? false
        if sipping, !wasSipping { if effects[me]?.drink.flatMap(OfficeSnack.init) != nil { OfficeSounds.nibble() } else { OfficeSounds.sip() } }
        wasSipping = sipping
        let due = soundsDue.filter { $0.at <= t }
        soundsDue.removeAll { $0.at <= t }
        due.forEach { $0.play() }
    }

    /// Lying down, not just sitting: flat in the hammock, or dozing in a deck chair.
    private func lies(_ w: Walker) -> (lying: Bool, flat: Bool) {
        guard w.person.lie, w.isSeated, !w.atDesk else { return (false, false) }
        if w.goal == OfficePlan.bed { return (true, true) }
        return (w.person.room == 3, false)
    }

    // MARK: Drawing

    private lazy var canvas: Pixmap = {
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
        let t = now.timeIntervalSinceReferenceDate, m = canvas, sky = sky(now)
        if island?.sky != sky { island = (sky, IslandScenery.ground(sky), IslandScenery.roof(sky)) }
        m.copy(from: island!.ground)
        // The scenery round the house is placed on the whole picture.
        m.originX = 0; m.originY = 0
        // Clouds pass behind the house: the roof goes over them, and they stay above the walls.
        IslandScenery.clouds(m, sky, t)
        m.blit(island!.roof, 0, 0)
        IslandScenery.sea(m, sky, t) { drawRay(m, t) }
        m.originX = IslandScenery.left; m.originY = IslandScenery.top
        IslandScenery.beachAnimals(m, t)
        if OfficeRink.isOpen { OfficeRink.lights(m, t) }
        for room in OfficePlan.indoors {
            wallScreen(m, room, t)
            if OfficeChristmas.isOn { OfficeCabin.lights(m, room, t) }
            OfficePlayArt.mirrorBall(m, OfficePlan.mirrorBall(room), on: isOn(.party, room), lit: hoveredThing == .party(room) && myRoom == room, t)
        }

        // Furniture, people and balls from back to front.
        let people = (walkers.values.map { staged($0, t) } + [computerPlayer()].compactMap { $0 }).filter { !isInTheWay($0) }.sorted { ($0.position.y, $0.person.id.uuidString) < ($1.position.y, $1.person.id.uuidString) }
        let places = balls.map { ballPlace($0, t) }
        var crowd: [(y: Double, draw: () -> Void)] = people.map { w in
            // Someone lying down is on top of the bed they're in.
            (w.position.y + (lies(w).lying ? 13 : 0), { self.drawPerson(w, m, t); self.bat(w, m) })
        }
        for (ball, at) in zip(balls, places) where ball.zone > 0 && !at.moving && holder(of: ball) == nil { crowd.append((at.ground.y, { self.draw(ball, at, m, t) })) }
        // A parrot in the air is over everything.
        let flying = petsAbout.contains(.parrot) && pet(.parrot).isWalking
        for kind in petsAbout where kind != .ray && !(kind == .parrot && flying) { crowd.append((pet(kind).position.y, { self.drawPet(kind, m, t) })) }
        crowd.sort { $0.y < $1.y }
        let lit = hoveredThing.flatMap { zone(of: $0) == myRoom ? $0 : nil }
        var next = 0
        for prop in IslandScenery.props {
            while next < crowd.count, crowd[next].y < Double(prop.y) { crowd[next].draw(); next += 1 }
            let glows: Bool
            switch (lit, prop.use) {
            case (.drink(let a), .drink(let b)), (.coffee(let a), .coffee(let b)), (.hoop(let a), .hoop(let b)): glows = a == b
            case (.snack(let a, _), .snacks(let b)): glows = a == b
            case (.seat(let a), .sofa(let b)): glows = a / 3 == b
            case (.bed, .bed), (.arcade, .arcade): glows = true
            case (.relax(let a), .relax(let b)): glows = a == b
            case (.tree(let a), .tree(let b)): glows = a == b
            case (.game(let a, let r), .game(let b, let s)): glows = a == b && r == s
            case (.lamp(let a), .lamp(let b)), (.fan(let a), .fan(let b)), (.music(let a), .music(let b)): glows = a == b
            default: glows = false
            }
            if prop.use == .boat {
                // Rocking on the water; it lights up when a click would take me there.
                let y = prop.top + Self.bob(t)
                if hoveredRoom == 0, myRoom != 0 { m.blit(OfficeFunArt.glow(prop.picture), prop.x - 1, y - 1) } else { m.blit(prop.picture, prop.x, y) }
                continue
            }
            if glows { m.blit(OfficeFunArt.glow(prop.picture), prop.x - 1, prop.top - 1) } else { m.blit(prop.picture, prop.x, prop.top) }
            switch prop.use {
            case .lamp(let room): if isOn(.lamp, room) { OfficePlayArt.lampLight(m, prop.x, prop.top) }
            case .fan(let room): OfficePlayArt.blades(m, prop.x, prop.top, on: isOn(.fan, room), t)
            case .music(let zone): OfficePlayArt.playing(m, prop.x, prop.top, on: tune(in: zone).tune > 0, t)
            case .arcade: OfficePlayArt.machine(m, prop.x, prop.top, busy: someoneAtArcade, best: arcadeBest?.score, t)
            case .relax(.fire): OfficeRelaxArt.flames(m, Int(OfficeActivity.fireplace.x), Int(OfficeActivity.fireplace.y) - 4, t)
            case .relax(.castle):
                let c = castle(t), at = OfficeActivity.castlePlace
                OfficeRelaxArt.sandcastle(m, Int(at.x), Int(at.y), c.level, falling: c.falling, t)
            case .hoop(let room): OfficePlayArt.score(m, prop.x, prop.top, hoopScore(room))
            case .game(.coin, let room): if closeUp != .game(.coin, room) { OfficeGameArt.coin(m, prop.x, prop.top, room == myRoom ? games : nil, now) }
            case .game(.tableTennis, _):
                guard myRoom == 2, let g = games?.tableTennis else { break }
                if closeUp != .game(.tableTennis, 2) { if g.a != nil, g.b != nil { m.blit(OfficeTableArt.small, prop.x, prop.top) }; OfficeTableArt.live(m, g, t) }
            case .tree(let room):
                if room == 3 { OfficeChristmas.treeLights(m, prop.x, prop.top, t) } else { OfficeCabin.treeLights(m, prop.x, prop.top, t) }
                OfficeFestiveArt.ornaments(m, prop.x, prop.top, ornaments(room), big: room != 3)
            case .train: OfficeCabin.train(m, prop.x, prop.top, t)
            case .hearth: OfficeCabin.fire(m, prop.x, prop.top, t)
            case .shelf: OfficeCabin.shelfLights(m, prop.x, prop.top, t)
            case .lowTable: OfficeCabin.flame(m, prop.x + 24, prop.top + 5, t)
            case .game(.four, _): OfficeGameArt.fourLive(m, prop.x, prop.top, four, waiting: (fourSeat(0) == nil) != (fourSeat(1) == nil), t)
            default: break
            }
        }
        while next < crowd.count { crowd[next].draw(); next += 1 }
        if flying { drawPet(.parrot, m, t) }

        // A lit laptop in front of anyone sharing their screen, then the icons on top.
        for w in people where w.person.sharing && w.isSeated && w.atDesk {
            let x = Int(w.position.x), y = Int(w.position.y), pulse = 0.35 + 0.2 * sin(t * 4)
            m.ellipse(x, y + 9, 15, 9, 0x7dffb0, pulse * 0.5)
            m.soft(x - 7, y + 5, 14, 8, 0x4be08a); m.rect(x - 1, y + 8, 2, 2, 0xffffff)
        }
        m.originX = 0; m.originY = 0
        IslandScenery.gulls(m, sky, t)
        if OfficeChristmas.isOn { OfficeChristmas.lights(m, t); OfficeChristmas.snow(m, t) }
        m.originX = IslandScenery.left; m.originY = IslandScenery.top
        // What people hold and throw, then what's over their heads.
        for w in people { cup(w, m, t); drawRelax(w, m, t) }
        for (ball, at) in zip(balls, places) where ball.zone > 0 && (at.moving || holder(of: ball) != nil) { draw(ball, at, m, t) }
        drawSnow(m, t)
        for w in people { icons(w, m, t) }
        for w in people {
            guard let (kind, age) = showing(w.person.id, t) else { continue }
            let head = headTop(w), busy = w.person.hand || w.person.talking || w.person.dnd || w.person.muted
            OfficeFunArt.over(m, kind, head.x, head.y - (busy ? 13 : 0), age)
            if kind == .five, let other = fivePartner(w) {
                OfficeFunArt.spark(m, Int((w.position.x + other.position.x) / 2) + 4, Int((w.position.y + other.position.y) / 2) - 22, age)
            }
        }
        if let age = cheer(1, t) { OfficeFunArt.over(m, .party, Int(OfficeBall.hoop(1).x), 56, age) }
        return m.image()
    }

    private func draw(_ ball: OfficeBall, _ at: (ground: CGPoint, height: Double, moving: Bool), _ m: Pixmap, _ t: Double) {
        let x = Int(at.ground.x.rounded()), y = Int(at.ground.y.rounded()), held = !at.moving && holder(of: ball) != nil
        if !held { m.ellipse(x, y, 5, 2, 0x0a0820, 0.3) }
        let centre = y - 5 - Int(at.height.rounded())
        if hoveredThing == .ball(ball.zone), ball.zone == myRoom { m.ellipse(x, centre, 8, 8, 0xffffff) }
        OfficeFunArt.ball(m, x, centre, turn: at.moving ? Int(t * 14) : 1)
    }

    /// The cup in someone's hand, at their mouth, or still under the tap.
    private func cup(_ w: Walker, _ m: Pixmap, _ t: Double) {
        if w.person.wear == OfficeGift.cookie.rawValue, w.person.drink == nil, !lies(w).lying, w.facing != .up {
            let x = Int(w.position.x.rounded()), y = Int(w.position.y.rounded()), bite = Self.sips(t) && !w.isWalking
            OfficeFestiveArt.cookie(m, bite ? x + 2 : x + (w.facing == .left ? -9 : 9), bite ? y - 13 + (w.isSeated ? 5 : 0) : y - 7 + (w.isSeated ? 5 : 0))
        }
        guard let e = effects[w.person.id], let drink = e.drink, !lies(w).lying else { return }
        let age = t - e.drinkSince, x = Int(w.position.x.rounded()), y = Int(w.position.y.rounded())
        if age < 1.4, OfficePlan.atDrinks(w.position, w.person.room) {
            if w.person.room == 3 {
                m.rect(x - 15, y - 15, 1, 6, 0xfff4e0)
                OfficeFunArt.cup(m, x - 17, y - 10, drink, t)
            } else { // under the tap, or just off the shelf
                let left = OfficePlan.left(w.person.room) + OfficePlan.pantry.x, top = OfficePlan.pantry.y
                if OfficeSnack(rawValue: drink) != nil { OfficeFunArt.cup(m, x - 14 + Int(age * 3), y - 14 - Int(4 * sin(age / 1.4 * .pi)), drink, t) }
                else {
                    let tap = left + (drink == Self.coffee ? 10 : 34)
                    m.rect(tap, top + 21, 1, 5, drink == "water" ? 0x7fd0f0 : 0x6e4228)
                    OfficeFunArt.cup(m, tap - 3, top + 24, drink, t)
                }
            }
        } else if w.isSeated, w.atDesk {
            if Self.sips(age) { OfficeFunArt.cup(m, x - 3, y - 9, drink, t) } else { OfficeFunArt.cup(m, x + 8, y - 1, drink, t) }
        } else if w.facing != .up {
            let side = w.facing == .left ? -1 : 1, drop = w.isSeated ? 5 : 0
            if Self.sips(age), !w.isWalking { OfficeFunArt.cup(m, w.facing == .down ? x - 3 : x + side * 7 - 3, y - 16 + drop, drink, t); if OfficeSnack(rawValue: drink) != nil { OfficePantryArt.crumbs(m, x + (w.facing == .down ? 0 : side * 6), y - 9 + drop, t) } }
            // The other hand from the one that holds the ball.
            else { OfficeFunArt.cup(m, w.facing == .down ? x - 11 : x + side * 6 - 3, y - 11 + drop, drink, t) }
        }
    }

    func drawPerson(_ w: Walker, _ m: Pixmap, _ t: Double) {
        let lie = lies(w)
        if lie.flat {
            let x = Int(w.position.x) - 16, y = Int(w.position.y) - 21 + Int((t * 0.9).truncatingRemainder(dividingBy: 2))
            m.blit(OfficeFunArt.lying(OfficeLook(id: w.person.id, shirt: w.person.shirt)), x, y)
            OfficeChristmas.lyingHat(m, x, y)
            return
        }
        let seed = Double(OfficeLook.hash(w.person.id) % 1000)
        var pose = OfficeSprites.Pose()
        pose.facing = w.facing.rawValue
        if !w.isWalking, !w.isSeated, !isAtTable(w.person.id), let look = OfficeGame.facing(at: w.position, room: w.person.room) ?? (w.person.room == 2 && Self.isAtArcade(w.position) ? .up : nil) { pose.facing = look.rawValue }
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
        if !w.isWalking, !lie.lying, let age = cheer(w.person.room, t) { pose.armUp = 1 + Int(age * 6) % 2 }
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
            dress(w, m, x - 11, y - 30, facing: pose.facing, t)
            return
        }
        if !w.isSeated { m.ellipse(x, y, 7, 2, 0x0a0820, 0.35) }
        m.blit(OfficeSprites.person(OfficeLook(id: w.person.id, shirt: w.person.shirt), pose), x - 11, y - 30 + bob)
        dress(w, m, x - 11, y - 30 + bob, facing: pose.facing, t)
    }

    private func isAtTable(_ id: UUID) -> Bool { walkers[id].map { atTable($0) != nil } ?? (id == Pong.computer) }
    private func bat(_ w: Walker, _ m: Pixmap) {
        guard isAtTable(w.person.id), let g = games?.tableTennis, closeUp != .game(.tableTennis, 2) else { return }
        let q = g.swingStart(w.person.id).map { Date().timeIntervalSince($0) / Pong.swingTime }.flatMap { $0 >= 0 && $0 < 1 ? $0 : nil }
        OfficeTableArt.smallBat(m, Int(w.position.x.rounded()), Int(w.position.y.rounded()), near: w.position.y > OfficeTable.near, swing: q)
    }

    /// The hat or gift someone has on, and any snow that hit them.
    private func dress(_ w: Walker, _ m: Pixmap, _ x: Int, _ y: Int, facing: Int, _ t: Double) {
        let gift = OfficeChristmas.isOn ? w.person.wear.flatMap(OfficeGift.init) : nil
        if gift?.isHat != true { OfficeChristmas.hat(m, x, y, facing: facing) }
        if let gift { OfficeFestiveArt.wear(m, x, y, gift, facing: facing, t) }
        if let hit = play.snowedOn[w.person.id] { OfficeFestiveArt.snowed(m, x, y, t - hit) }
    }

    /// Where the space above someone's head starts.
    private func headTop(_ w: Walker) -> (x: Int, y: Int) {
        if lies(w).flat { return (Int(w.position.x) - 9, Int(w.position.y) - 20) }
        return (Int(w.position.x.rounded()), Int(w.position.y.rounded()) - (OfficeChristmas.isOn ? 35 : 31) + (w.isSeated ? (w.atDesk ? 8 : 5) : 0))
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
        if isInBackRow(w) { y -= 12 } // over the name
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
        let b = OfficePlan.board(room), x = b.x, y = b.y, wide = b.w, tall = b.h, accent = IslandScenery.themes[room - 1].accent
        if hoveredThing == .board(room), myRoom == room { m.rect(x - 1, y - 1, wide + 2, tall + 2, 0xffffff) }
        if walkers.values.contains(where: { $0.person.room == room && $0.person.sharing }) {
            m.rect(x, y, wide, tall, 0x123b36)
            m.rect(x + 3, y + 3, wide * 30 / 56, 2, 0x7dffb0); m.rect(x + 3, y + 7, wide * 20 / 56, 1, 0x4fae86)
            for i in 0 ..< 5 {
                let h = 6 + Int(4.5 * (1 + sin(t * 1.7 + Double(i) * 0.9)))
                m.rect(x + 2 + i * 7, y + tall - 2 - h, 5, h, i % 2 == 0 ? 0x7dffb0 : accent)
            }
        } else {
            let board = play.boards[room]
            if !board.lines.isEmpty {
                if smallBoards[room]?.version != board.version { smallBoards[room] = (board.version, board.small(wide, tall)) }
                m.blit(smallBoards[room]!.picture, x, y)
                return
            }
            m.rect(x, y, wide, tall, 0x3d3a3b)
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
        if isInBackRow(w) { return CGPoint(x: w.position.x, y: w.position.y - 35) }
        if isAtTable(w.person.id), w.position.y < OfficeTable.near { return CGPoint(x: w.position.x, y: w.position.y - 41) } // the table would hide it
        return CGPoint(x: w.position.x, y: w.position.y + (w.isSeated ? (w.atDesk ? 25 : 12) : 7))
    }

    /// At the back of the boat, where a name under the feet would be on someone else's head.
    private func isInBackRow(_ w: Walker) -> Bool { w.person.room == 0 && w.isSeated && w.goal.y < 395 }

    /// How far the boat is down in the water now.
    static func bob(_ t: Double) -> Int { Int((1.6 * sin(t * 1.3)).rounded()) }
}

// MARK: - Window

@MainActor
final class OfficeWindow {
    static let shared = OfficeWindow()
    private var window: NSWindow?
    var nsWindow: NSWindow? { window }
    private static let size = NSSize(width: 976, height: 848)

    func show(_ office: OfficeStore, team: TeamStore, activate: Bool = true) {
        if window == nil {
            let w = NSWindow(
                contentRect: NSRect(origin: .zero, size: Self.size),
                styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
                backing: .buffered, defer: false
            )
            w.title = "Virtual Office"
            w.titlebarAppearsTransparent = true
            w.isReleasedWhenClosed = false
            w.backgroundColor = .black
            w.appearance = NSAppearance(named: .darkAqua)
            w.contentView = NSHostingView(rootView: OfficeView().environmentObject(office).environmentObject(team).environmentObject(team.games))
            // Closing the window gives up my side of a game, as closing the game does.
            NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: w, queue: .main) { [weak office] _ in
                MainActor.assumeIsolated { office?.screen = nil }
            }
            // Arrow keys or WASD walk me around.
            NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp]) { [weak office] event in
                guard let office, event.window === w else { return event }
                if office.screen != nil {
                    guard event.modifierFlags.intersection([.command, .control, .option]).isEmpty else { return event }
                    let down = event.type == .keyDown
                    return office.zoomKey(event.keyCode, down: down, again: down && event.isARepeat, walk: Self.direction(event.keyCode)) ? nil : event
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
            fit()
        }
        if activate {
            NSApp.activate(ignoringOtherApps: true)
            window?.makeKeyAndOrderFront(nil)
        } else {
            window?.orderFrontRegardless()
        }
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

    /// Its usual size, wherever it was last. Keeps the top middle in place.
    private func fit() {
        guard let window else { return }
        var size = Self.size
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
                let scale = geo.size.width / CGFloat(IslandScenery.width)
                TimelineView(.animation(minimumInterval: office.isGliding ? nil : 1.0 / 30)) { context in
                    Canvas { canvas, size in draw(canvas, size, scale, context.date) }
                }
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.white.opacity(0.1)))
                .contentShape(Rectangle())
                .overlay(alignment: .bottom) { OfficePromptBar() }
                .overlay(alignment: .top) { if office.screen == nil { OfficeDoingBar() } }
                .onContinuousHover(coordinateSpace: .local) { phase in
                    if case .active(let p) = phase { office.hover(onPlan(p, scale)) } else { office.hover(nil) }
                }
                .onTapGesture(coordinateSpace: .local) { p in if let p = onPlan(p, scale) { office.click(p) } }
                .accessibilityElement()
                .accessibilityLabel("Virtual office")
            }
            .aspectRatio(CGSize(width: IslandScenery.width, height: IslandScenery.height), contentMode: .fit)
            .overlay { OfficeZoomView() }
            .overlay(alignment: .top) { OfficeNoticeBar() }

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
                // Keeps the reactions in the middle.
                Color.clear.frame(maxWidth: .infinity, maxHeight: 1)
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
        let o = CGPoint(x: IslandScenery.left, y: IslandScenery.top), x = p.x / scale - o.x, y = p.y / scale - o.y
        // The island's roof, sky and the sea beside the house are only scenery.
        if y < 0 || (y < Double(OfficePlan.floorEnd) && (x < 0 || x >= Double(OfficePlan.width))) { return nil }
        return CGPoint(x: min(Double(OfficePlan.width) - 1, max(0, x)), y: min(Double(OfficePlan.height) - 1, max(0, y)))
    }

    private var caption: String {
        let mine = office.myID().flatMap { office.walkers[$0]?.person.room } ?? 0
        if let note = office.note { return note }
        switch office.screen {
        case .board: return "Drag to draw · Esc zooms out"
        case .game(let game, _): return game == .tableTennis && office.isPlayingGame ? "Move the mouse and click to hit · Esc leaves the game" : game == .coin ? "Click the coin or press space to flip · Esc zooms out" : game == .darts ? "Your aim sways: click to throw · Esc zooms out" : office.isPlayingGame ? "Esc leaves the game" : "Esc zooms out"
        case .arcade: return "Space or click to jump, hold to go higher · Esc zooms out"
        case nil: break
        }
        if let thing = office.hoveredThing {
            let zone = office.zone(of: thing)
            guard zone == mine else { return "Join \(Rooms.name(zone)) first to use this" }
            switch thing {
            case .drink: return mine < 3 ? "Click to get some water" : "Click to get a coconut drink"
            case .coffee: return "Click to make a coffee"
            case .snack(_, let snack): return "Click to take \(snack.hint)"
            case .ball(let zone):
                return office.holder(of: office.balls[zone]).map { "Click to take the ball from \($0.person.name)" } ?? "Click to pick up the ball"
            case .person(let id): return "Click to throw the ball to \(office.walkers[id]?.person.name ?? "them")"
            case .seat(let i): return office.myLie && office.myTarget == OfficePlan.spots(3)[i].point ? "Click to sit up" : "Click to lie down"
            case .bed: return "Click to lie down"
            default: return office.playHint(thing) ?? ""
            }
        }
        if office.isHoldingBall, office.hoveredRoom == nil || office.hoveredRoom == mine {
            return "Click a teammate to throw them the ball, or the floor to kick it · arrow keys walk"
        }
        if let room = office.hoveredRoom, room != mine {
            return room == 0 ? "Click to leave \(Rooms.name(mine)) and get in the boat" : "Click to join \(Rooms.name(room))"
        }
        if mine == 0 { return "Click a room or the snow to join it · click the water to fish" }
        return "Click or use the arrow keys to walk · click a chair to sit · walk into a room to join it"
    }

    private static func colour(_ c: Int) -> Color {
        Color(red: Double((c >> 16) & 255) / 255, green: Double((c >> 8) & 255) / 255, blue: Double(c & 255) / 255)
    }

    /// A glow `r` wide each way, `flat` times as high, fading out to nothing at its edge.
    private static func spot(_ canvas: GraphicsContext, at c: CGPoint, _ r: Double, flat: Double, _ colour: Color) {
        var g = canvas
        g.translateBy(x: c.x, y: c.y)
        g.scaleBy(x: 1, y: flat)
        g.fill(Path(ellipseIn: CGRect(x: -r, y: -r, width: r * 2, height: r * 2)),
               with: .radialGradient(Gradient(colors: [colour, colour.opacity(0)]), center: .zero, startRadius: 0, endRadius: r))
    }

    private func draw(_ view: GraphicsContext, _ size: CGSize, _ scale: Double, _ now: Date) {
        guard let picture = office.picture(now: now) else { return }
        // Everything but the names is drawn through the camera.
        let real = Date().timeIntervalSinceReferenceDate, camera = office.camera.view(real), near = office.camera.nearness(real)
        let zoom = Double(IslandScenery.width) / camera.width
        var canvas = view
        canvas.scaleBy(x: zoom, y: zoom)
        canvas.translateBy(x: -camera.minX * scale, y: -camera.minY * scale)
        canvas.withCGContext { cg in
            cg.interpolationQuality = .none
            // CGImages are upside down in here.
            cg.translateBy(x: 0, y: size.height)
            cg.scaleBy(x: 1, y: -1)
            cg.draw(picture, in: CGRect(origin: .zero, size: size))
        }
        let o = CGPoint(x: IslandScenery.left, y: IslandScenery.top)
        func room(_ n: Int) -> CGRect {
            // The eaves hang over the top of the wall.
            let top = 5.0
            return CGRect(x: (Double(OfficePlan.left(n)) + o.x) * scale, y: (o.y + top) * scale,
                          width: Double(OfficePlan.roomWidth) * scale, height: (Double(OfficePlan.floorEnd) - top) * scale)
        }
        // The light outside: evening and night fall on everything but the rooms.
        let sky = office.sky(now)
        let night = sky.night
        var outside = Path(CGRect(origin: .zero, size: size))
        for n in OfficePlan.indoors { outside.addRect(room(n)) }
        canvas.fill(outside, with: .color(Self.colour(sky.tint).opacity(sky.tintAmount)), style: FillStyle(eoFill: true))
        // At Christmas it's always a cosy evening indoors: dim and golden, with pools of warm light.
        // The boards stay as bright as they are.
        let clock = now.timeIntervalSinceReferenceDate
        for n in OfficePlan.indoors where OfficeChristmas.isOn && office.light[n] > 0 {
            let light = office.light[n], b = OfficePlan.board(n)
            var walls = Path(room(n))
            walls.addRect(CGRect(x: (Double(b.x) + o.x) * scale, y: (Double(b.y) + o.y) * scale, width: Double(b.w) * scale, height: Double(b.h) * scale))
            // And it's still whatever time it is outside the windows.
            if n == 1 { walls.addRect(CGRect(x: (Double(OfficePlan.left(1)) + 21 + o.x) * scale, y: (13 + o.y) * scale, width: 42 * scale, height: 38 * scale)) }
            else { walls.addEllipse(in: CGRect(x: (Double(OfficePlan.left(2)) + 81 + o.x) * scale, y: (30 + o.y) * scale, width: 26 * scale, height: 26 * scale)) }
            var dim = canvas
            dim.blendMode = .multiply
            dim.fill(walls, with: .color(Color(red: 0.86, green: 0.66, blue: 0.5).opacity(light)), style: FillStyle(eoFill: true))
            var warm = canvas
            warm.clip(to: walls, style: FillStyle(eoFill: true))
            warm.blendMode = .plusLighter
            for (i, p) in OfficeCabin.pools(n, lamp: office.isOn(.lamp, n)).enumerated() {
                let flicker = 1 + 0.05 * sin(clock * 4.3 + Double(i) * 2) + 0.03 * sin(clock * 9.1 + Double(i))
                Self.spot(warm, at: CGPoint(x: (p.at.x + o.x) * scale, y: (p.at.y + o.y) * scale), p.reach * scale, flat: p.flat, Color(red: 1, green: 0.66, blue: 0.27).opacity(p.strength * light * flicker))
            }
            // The coloured bulbs, soft on the wall under the garland and fainter on the floor
            for i in 0 ..< 10 {
                let c = Self.colour([0xff3b3b, 0x36d06a, 0xffc53d, 0x4b9bff][i % 4]), x = Double(OfficePlan.left(n)) + 14 + Double(i) * 27, glow = 0.75 + 0.25 * sin(clock * 1.1 + Double(i) * 2.2)
                Self.spot(warm, at: CGPoint(x: (x + o.x) * scale, y: (16 + o.y) * scale), 24 * scale, flat: 0.9, c.opacity(0.26 * glow * light))
                if i % 2 == n % 2 { Self.spot(warm, at: CGPoint(x: (x + o.x) * scale, y: (222 - Double(i % 3) * 52 + o.y) * scale), 42 * scale, flat: 0.45, c.opacity(0.1 * glow * light)) }
            }
        }
        for n in OfficePlan.indoors where night > 0 && office.light[n] > 0 {
            if !OfficeChristmas.isOn { canvas.fill(Path(room(n)), with: .color(.orange.opacity(0.13 * night * office.light[n]))) }
            // Lamplight spilling out of the door
            let glow = Color(red: 1, green: 0.75, blue: 0.35).opacity(0.5 * night * office.light[n])
            let door = CGPoint(x: (Double(OfficePlan.center(n)) + o.x) * scale, y: (Double(OfficePlan.floorEnd) + o.y) * scale)
            let sand = CGRect(x: door.x - 46 * scale, y: door.y, width: 92 * scale, height: 46 * scale)
            canvas.fill(Path(sand), with: .radialGradient(Gradient(colors: [glow, glow.opacity(0)]), center: door, startRadius: 0, endRadius: 45 * scale))
        }
        if night > 0 { // the campfire
            let c = CGPoint(x: (OfficeActivity.fireplace.x + o.x) * scale, y: (OfficeActivity.fireplace.y - 12 + o.y) * scale), t = now.timeIntervalSinceReferenceDate
            let r = (62 + 3 * sin(t * 7) + 2 * sin(t * 13)) * scale, glow = Color(red: 1, green: 0.6, blue: 0.2).opacity(0.5 * night)
            var light = canvas
            light.blendMode = .plusLighter
            Self.spot(light, at: c, r, flat: 0.62, glow)
        }
        if night > 0 { // the attic lamp
            let attic = CGRect(x: 305 * scale, y: 21 * scale, width: 14 * scale, height: 14 * scale)
            canvas.fill(Path(ellipseIn: attic), with: .color(Color(red: 1, green: 0.8, blue: 0.4).opacity(0.6 * night)))
        }
        // Nobody in a room: lights off.
        for n in OfficePlan.indoors where office.light[n] < 1 {
            canvas.fill(Path(room(n)), with: .color(Color(red: 0.03, green: 0.02, blue: 0.1).opacity((0.5 + 0.15 * night) * (1 - office.light[n]))))
        }
        if OfficeChristmas.isOn { // the fireplace: its glow stays when the lights are off
            let f = OfficePlan.hearth, t = now.timeIntervalSinceReferenceDate, dark = max(0.75, night, 1 - office.light[2])
            let c = CGPoint(x: (Double(OfficePlan.left(2) + f.x + f.w / 2) + o.x) * scale, y: (90 + o.y) * scale)
            var light = canvas
            light.blendMode = .plusLighter
            light.clip(to: Path(room(2)))
            Self.spot(light, at: c, (76 + 3 * sin(t * 6) + 2 * sin(t * 11)) * scale, flat: 0.75, Color(red: 1, green: 0.55, blue: 0.2).opacity(0.42 * dark))
        }
        // Party lights: slow coloured spots wandering over the room.
        for n in OfficePlan.indoors where office.play.party[n] > 0 {
            let strength = office.play.party[n], area = room(n), t = now.timeIntervalSinceReferenceDate
            canvas.fill(Path(room(n)), with: .color(Color(red: 0.05, green: 0.02, blue: 0.16).opacity(0.3 * strength)))
            var spots = canvas
            spots.clip(to: Path(room(n)))
            spots.blendMode = .plusLighter
            for i in 0 ..< 7 {
                let k = Double(i), c = CGPoint(x: area.midX + area.width * 0.44 * sin(t * (0.34 + k * 0.05) + k * 2.1), y: area.minY + area.height * (0.58 + 0.36 * sin(t * (0.27 + k * 0.04) + k * 1.3)))
                let r = (20 + k * 2) * scale, colour = Self.colour([0xff3d9a, 0x3dd6ff, 0xffd23d, 0x7a5cff, 0x3dff9a, 0xff6a3d, 0xd63dff][i])
                Self.spot(spots, at: c, r, flat: 0.7, colour.opacity(0.5 * strength))
            }
        }
        if OfficeChristmas.isOn { // the coloured lights shine through the dark
            let t = now.timeIntervalSinceReferenceDate
            var cores = [Path](repeating: Path(), count: 4), halos = cores
            for (i, b) in OfficeChristmas.bulbs.enumerated() where OfficeChristmas.isLit(i, t) {
                cores[i % 4].addRect(CGRect(x: Double(b.x) * scale, y: Double(b.y) * scale, width: 2 * scale, height: 3 * scale))
                halos[i % 4].addEllipse(in: CGRect(x: Double(b.x - 3) * scale, y: (Double(b.y) - 2.5) * scale, width: 8 * scale, height: 8 * scale))
            }
            for i in 0 ..< 4 {
                let c = Self.colour(OfficeChristmas.bulbColours[i])
                canvas.fill(halos[i], with: .color(c.opacity(0.1 + 0.18 * night)))
                canvas.fill(cores[i], with: .color(c))
            }
        }
        if near > 0 { // the room steps back a little
            let far = Gradient(stops: [.init(color: .black.opacity(0), location: 0.45), .init(color: .black.opacity(0.42 * near), location: 1)])
            view.fill(Path(CGRect(origin: .zero, size: size)), with: .radialGradient(far, center: CGPoint(x: size.width / 2, y: size.height * 0.47), startRadius: 0, endRadius: size.width * 0.66))
        }
        let me = office.myID()
        let everyone = (Array(office.walkers.values) + [office.computerPlayer()].compactMap { $0 }).filter { !office.isInTheWay($0) }
        for w in everyone.sorted(by: { $0.position.y < $1.position.y }) {
            let mine = w.person.id == me
            let name = view.resolve(
                Text(mine ? "You" : w.person.name)
                    .font(.system(size: max(8, 6.4 * scale), weight: .semibold, design: .rounded))
                    .foregroundStyle(mine ? Color.black : Color.white)
            )
            let text = name.measure(in: size), at = office.namePoint(w), p = CGPoint(x: (at.x + o.x - camera.minX) * zoom, y: (at.y + o.y - camera.minY) * zoom)
            let box = CGRect(x: p.x * scale - text.width / 2 - 5, y: p.y * scale - text.height / 2 - 1, width: text.width + 10, height: text.height + 2)
            view.fill(Path(roundedRect: box, cornerRadius: 4), with: .color(mine ? .white : .black.opacity(0.6)))
            view.draw(name, at: CGPoint(x: box.midX, y: box.midY))
        }
    }
}
