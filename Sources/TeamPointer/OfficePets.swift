import SwiftUI

// The island's animals: a dog, a cat, a penguin, a parrot and a ray fish. Each lives in the
// same place on everyone's screen without a word being sent: where it goes next follows
// from the clock. Only being petted, fed or called is shared, as one record per animal.

enum PetKind: String, CaseIterable, Hashable {
    /// The dog keeps the name it had when it was the only one, for older versions.
    case dog = "pet", cat, penguin, parrot, ray

    var name: String { switch self { case .dog: "dog"; case .cat: "cat"; case .penguin: "penguin"; case .parrot: "parrot"; case .ray: "ray fish" } }
    var food: String { switch self { case .dog: "🦴"; case .cat: "🥛"; case .penguin: "🐟"; case .parrot: "🥜"; case .ray: "🦐" } }
    var call: String { self == .parrot ? "Sit on my shoulder" : self == .ray ? "Swim along with me" : "Follow me" }
    var uncall: String { self == .parrot ? "Fly off" : self == .ray ? "Swim off" : "Stop following" }
    var called: String { self == .parrot ? "The parrot sits on your shoulder now" : self == .ray ? "The ray fish swims along with you now" : "The \(name) follows you now" }

    /// Different for each, so they don't all move at once to the same tune.
    private var salt: Int { switch self { case .dog: 0; case .cat: 7_001; case .penguin: 13_007; case .parrot: 29_009; case .ray: 0 } }
    func roll(_ slot: Int) -> UInt32 {
        var h = UInt32(truncatingIfNeeded: slot &+ salt) &* 2_654_435_761
        h ^= h >> 15; h = h &* 2_246_822_519; h ^= h >> 13
        return h
    }

    /// A place it likes: the floor there, and how high above it it sits (on a desk, a shelf, a roof).
    struct Haunt: Equatable { let point: CGPoint; var lift = 0.0 }
    private static func make(_ kind: PetKind) -> [Haunt] {
        func rooms(_ all: [(Int, Double, Double, Double)]) -> [Haunt] { all.map { Haunt(point: CGPoint(x: Double(OfficePlan.left($0.0)) + $0.1, y: $0.2), lift: $0.3) } }
        switch kind {
        case .dog:
            return rooms([(1, 170, 220, 0), (1, 30, 150, 0), (1, 242, 118, 0), (2, 136, 214, 0), (2, 30, 154, 0), (2, 150, 114, 0)])
                + [(110, 302), (206, 346), (358, 346), (418, 306), (544, 314), (120, 354)].map { Haunt(point: CGPoint(x: $0.0, y: $0.1)) }
        case .cat: // mostly on top of things
            // The paper cabinets, the plotter, and Room 2's low table.
            return rooms([(1, 158, 102, 26), (1, 214, 102, 26), (1, 46, 100, 35), (1, 100, 206, 0), (2, 136, 176, 14), (2, 126, 176, 14), (2, 160, 214, 0)]) + [Haunt(point: CGPoint(x: 398, y: 314)), Haunt(point: CGPoint(x: 118, y: 306))]
        case .penguin:
            return rooms([(1, 154, 214, 0), (2, 126, 110, 0)]) + [(440, 310), (38, 310), (358, 354), (206, 322), (530, 310), (170, 298)].map { Haunt(point: CGPoint(x: $0.0, y: $0.1)) }
        case .parrot: // the hoop, shelves, the arcade, the drinks hut, the music player, the signpost and the snowman
            return rooms([(1, 90, 102, 66), (1, 212, 232, 37), (2, 94, 99, 40), (2, 196, 232, 37), (2, 222, 232, 37)])
                + [Haunt(point: CGPoint(x: 26, y: 286), lift: 44), Haunt(point: CGPoint(x: 363, y: 331), lift: 35), Haunt(point: CGPoint(x: 369, y: 297), lift: 34)]
                + (OfficeChristmas.isOn ? [Haunt(point: CGPoint(x: 96, y: 286), lift: 34)] : [])
        case .ray: return []
        }
    }
    private static let all = Dictionary(uniqueKeysWithValues: allCases.map { ($0, make($0)) })
    var haunts: [Haunt] { Self.all[self]! }
    func haunt(_ slot: Int) -> Haunt { haunts[Int(roll(slot) % UInt32(haunts.count))] }
    func naps(_ slot: Int) -> Bool { roll(slot) / 64 % 5 < (self == .cat ? 4 : self == .penguin ? 1 : 2) }

    /// Where it may have been told to wait.
    func allows(_ p: CGPoint) -> Bool {
        switch self {
        case .dog, .cat, .penguin: OfficePlan.isOpen(p)
        case .parrot: OfficePlan.isOpen(p) || haunts.contains { $0.point == p }
        case .ray: p.x <= CGFloat(OfficePlan.width) && p.y >= 290 && p.y <= 410
        }
    }
}

struct OfficePet {
    var position = CGPoint.zero, goal = CGPoint(x: -1, y: -1)
    var path: [CGPoint] = []
    var facesLeft = false, isWalking = false
    var walked = 0.0
    /// 1 petted, 2 fed; and when that began here.
    var act = 0, actSince = -100.0
    /// Since when it has been sitting still.
    var restSince = 0.0
    /// How high it is off the floor.
    var lift = 0.0
    /// The parrot's flight: where it took off, and how far it goes.
    var flyFrom = CGPoint.zero, flyLift = 0.0, flyLength = 1.0
    /// The parrot on someone's shoulder.
    var isCarried = false
    /// The ray: out of sight, or up (-1) or down (1) the water beside the house.
    var isAway = false, along = 0

    static let slotSeconds = 24.0
}

@MainActor
extension OfficeStore {
    /// The self-test sometimes wants only the dog about.
    var petsAbout: [PetKind] { play.onlyDog ? [.dog] : PetKind.allCases }

    func pet(_ kind: PetKind) -> OfficePet { play.pets[kind] ?? OfficePet() }
    func petZone(_ kind: PetKind) -> Int { kind == .ray ? (myRoom == 0 ? 0 : 3) : OfficePlan.clickedRoom(pet(kind).position) }
    func petFollows(_ kind: PetKind) -> UUID? { play.records[kind.rawValue]?.who.flatMap { walkers[$0] == nil ? nil : $0 } }
    private func slot(_ t: Double) -> Int { Int(t / OfficePet.slotSeconds) }

    /// Tells it to wait where it is for a while, following whoever it followed.
    private func holdPet(_ kind: PetKind, act: Int, who: UUID?) {
        var p = pet(kind).position
        if kind == .ray { p = CGPoint(x: min(540, max(20, p.x)), y: 0); p.y = Self.bay(p.x) }
        // Rounded first: beside furniture that can tip it into a place others wouldn't accept.
        p = CGPoint(x: p.x.rounded(), y: p.y.rounded())
        if !kind.allows(p) { p = OfficePlan.nearestOpen(p) ?? kind.haunts[0].point }
        change(kind.rawValue, [Double(slot(lastStep.timeIntervalSinceReferenceDate) + 1), p.x, p.y, Double(act)], who: who)
    }

    func meetPet(_ kind: PetKind) {
        guard let me = myID(), let w = walkers[me] else { return }
        holdPet(kind, act: 0, who: petFollows(kind))
        prompt = .pet(kind)
        play.petPlan = nil
        let p = pet(kind).position
        if kind == .ray { // from the snow right above it, or from the boat
            if w.person.room == 0 { return }
            if abs(p.x - w.position.x) > 20 || w.position.y < OfficePlan.shore(p.x) - 36, let spot = OfficePlan.nearestOpen(CGPoint(x: min(520, max(40, p.x)), y: OfficePlan.shore(p.x) - 16), clear: true) { walkMe(to: spot) }
            return
        }
        guard hypot(p.x - w.position.x, p.y - w.position.y) > 26 else { return }
        let side = w.position.x < p.x ? -17.0 : 17
        if let spot = OfficePlan.nearestOpen(CGPoint(x: p.x + side, y: p.y), clear: true), OfficePlan.room(at: spot) == w.person.room { walkMe(to: spot) }
    }

    /// 1 to pet it, 2 to feed it: as soon as I'm there.
    func carePet(_ kind: PetKind, _ act: Int) {
        play.petPlan = (kind, act)
        prompt = nil
    }

    func callPet(_ kind: PetKind) {
        guard let me = myID() else { return }
        prompt = nil
        holdPet(kind, act: 0, who: petFollows(kind) == me ? nil : me)
        say(petFollows(kind) == me ? kind.called : "The \(kind.name) goes its own way")
        OfficeSounds.greet(kind)
    }

    /// Someone who said they'd pet or feed one does it once they're there.
    func carryOutPetPlan(_ w: Walker) {
        guard let (kind, act) = play.petPlan else { return }
        let p = pet(kind).position
        if petZone(kind) != w.person.room { play.petPlan = nil; return }
        guard w.path.isEmpty else { return }
        play.petPlan = nil
        let near = kind == .ray ? w.person.room == 0 || (abs(p.x - w.position.x) < 44 && w.position.y > 290) : hypot(p.x - w.position.x, p.y - w.position.y) < 46
        guard near else { say("The \(kind.name) wandered off"); return }
        holdPet(kind, act: act, who: petFollows(kind))
        if act == 1 { OfficeSounds.greet(kind) } else { OfficeSounds.munch() }
    }

    // MARK: Moving about

    func movePets(_ t: Double, _ dt: Double, fresh: Bool) {
        for kind in petsAbout {
            switch kind {
            case .parrot: moveParrot(t, dt, fresh: fresh)
            case .ray: moveRay(t, dt, fresh: fresh)
            default: walkPet(kind, t, dt, fresh: fresh)
            }
        }
    }

    /// Where it was told to wait, if that still holds.
    private func waiting(_ kind: PetKind, _ t: Double) -> CGPoint? {
        guard let r = play.records[kind.rawValue], slot(t) <= Int(r.v[0]), slot(t) >= Int(r.v[0]) - 2 else { return nil }
        return CGPoint(x: r.v[1], y: r.v[2])
    }

    private func walkPet(_ kind: PetKind, _ t: Double, _ dt: Double, fresh: Bool) {
        var p = pet(kind)
        var speed = kind == .penguin ? 27.0 : kind == .cat ? 40 : 46
        var goal: CGPoint
        if let who = petFollows(kind), let w = walkers[who] {
            // One behind the other, if they all follow the same person.
            let behind = kind == .dog ? 17.0 : kind == .cat ? 34 : 50
            goal = OfficePlan.nearestOpen(CGPoint(x: w.position.x + (w.facing == .right ? -behind : behind), y: w.position.y + 1)) ?? p.goal
            if hypot(goal.x - p.goal.x, goal.y - p.goal.y) < 14 { goal = p.goal }
            speed = hypot(goal.x - p.position.x, goal.y - p.position.y) > 40 ? 118 : 80
        } else if kind == .dog, let spot = play.petStays {
            goal = spot
        } else {
            goal = waiting(kind, t) ?? kind.haunt(slot(t)).point
        }
        if fresh || p.goal.x < 0 { p.position = goal; p.path = []; p.restSince = t - 10 }
        else if goal != p.goal { p.path = p.position == goal ? [] : OfficePlan.path(from: p.position, to: goal, clear: true) }
        p.goal = goal
        // The penguin goes on its belly when it's far.
        if kind == .penguin, Self.isSliding(p) { speed = max(speed, 92) }
        // Down from the desk first.
        let up = p.path.isEmpty && petFollows(kind) == nil ? kind.haunts.first { $0.point == p.position }?.lift ?? 0 : 0
        p.lift = fresh ? up : p.lift + max(-110 * dt, min(110 * dt, up - p.lift))
        p.isWalking = !p.path.isEmpty
        var left = p.lift > 8 && up == 0 ? 0 : speed * dt
        while left > 0, let next = p.path.first {
            let dx = next.x - p.position.x, dy = next.y - p.position.y, d = hypot(dx, dy)
            if abs(dx) > 0.3 { p.facesLeft = dx < 0 }
            if d <= left { p.position = next; p.path.removeFirst() }
            else { p.position = CGPoint(x: p.position.x + dx / d * left, y: p.position.y + dy / d * left) }
            p.walked += min(d, left)
            left -= d
            p.restSince = t
        }
        play.pets[kind] = p
    }

    private static func isSliding(_ p: OfficePet) -> Bool {
        var from = p.position, length = 0.0
        for next in p.path { length += hypot(next.x - from.x, next.y - from.y); from = next }
        return length > 46
    }

    private func moveParrot(_ t: Double, _ dt: Double, fresh: Bool) {
        var p = pet(.parrot)
        if let who = petFollows(.parrot), let w = walkers[who].map({ staged($0, t) }) {
            let to = CGPoint(x: w.position.x + 9, y: w.position.y + 0.5), up = 14.0 - (w.isSeated ? (w.atDesk ? 8 : 5) : 0)
            let dx = to.x - p.position.x, dy = to.y - p.position.y, d = hypot(dx, dy), go = 170 * dt
            if fresh || p.isCarried || (d <= go + 2 && abs(p.lift - up) < 6) {
                p.position = to; p.lift = up; p.isCarried = true; p.isWalking = false
                if w.isWalking, w.facing == .left || w.facing == .right { p.facesLeft = w.facing == .left }
            } else {
                if d > 1 { let q = min(1, go / d); p.position = CGPoint(x: p.position.x + dx * q, y: p.position.y + dy * q); p.facesLeft = dx < 0 }
                let high = d > 40 ? up + 24 : up
                p.lift += max(-90 * dt, min(90 * dt, high - p.lift))
                p.isWalking = true; p.walked += go; p.restSince = t
            }
            p.goal = p.position
        } else {
            let spot = waiting(.parrot, t).map { p in PetKind.Haunt(point: p, lift: PetKind.parrot.haunts.first { $0.point == p }?.lift ?? 0) } ?? PetKind.parrot.haunt(slot(t))
            if fresh || p.goal.x < 0 { p.position = spot.point; p.lift = spot.lift; p.restSince = t - 10; p.isWalking = false }
            else if spot.point != p.goal {
                p.flyFrom = p.position; p.flyLift = p.lift; p.flyLength = max(1, hypot(spot.point.x - p.position.x, spot.point.y - p.position.y)); p.isWalking = true
            }
            p.goal = spot.point; p.isCarried = false
            if p.isWalking {
                let gone = min(p.flyLength, hypot(p.position.x - p.flyFrom.x, p.position.y - p.flyFrom.y) + 96 * dt), q = gone / p.flyLength
                p.position = CGPoint(x: p.flyFrom.x + (spot.point.x - p.flyFrom.x) * q, y: p.flyFrom.y + (spot.point.y - p.flyFrom.y) * q)
                p.lift = p.flyLift + (spot.lift - p.flyLift) * q + sin(.pi * q) * min(34, 8 + p.flyLength / 4)
                if abs(spot.point.x - p.flyFrom.x) > 1 { p.facesLeft = spot.point.x < p.flyFrom.x }
                p.walked += 96 * dt; p.restSince = t
                if q >= 1 { p.position = spot.point; p.lift = spot.lift; p.isWalking = false }
            }
        }
        play.pets[.parrot] = p
    }

    // The ray's way round: along the beach, up the water on the right, behind the island where
    // nobody sees it, and down the left.
    private static func bay(_ x: Double) -> Double { min(394, OfficePlan.shore(x) + 16) }
    private static func rayRound(_ t: Double) -> (at: CGPoint, along: Int, away: Bool) {
        let s = t.truncatingRemainder(dividingBy: 92)
        if s < 58 { let x = -60 + s / 58 * 680; return (CGPoint(x: x, y: bay(x)), 0, false) }
        if s >= 63, s < 73 { return (CGPoint(x: 580, y: 150 - (s - 63) * 9.5), -1, false) }
        if s >= 79, s < 89 { return (CGPoint(x: -20, y: 55 + (s - 79) * 9.5), 1, false) }
        return (CGPoint(x: -60, y: 340), 0, true)
    }

    private func moveRay(_ t: Double, _ dt: Double, fresh: Bool) {
        var p = pet(.ray)
        let round = Self.rayRound(t)
        var to = round.at.x, inBay = round.along == 0 && !round.away, speed = 60.0
        if let who = petFollows(.ray), let w = walkers[who] { to = min(530, max(20, w.position.x + 4)); inBay = true; speed = 95 }
        else if let spot = waiting(.ray, t) { to = spot.x; inBay = true; speed = 40 }
        let wasInBay = p.along == 0 && !p.isAway && p.goal.x >= 0
        if fresh || p.goal.x < 0 || (!wasInBay && !inBay) {
            p.position = inBay ? CGPoint(x: to, y: Self.bay(to)) : round.at
            p.along = inBay ? 0 : round.along; p.isAway = !inBay && round.away
        } else {
            // Never over land: out of the picture at one end, and on from there.
            if !wasInBay { p.position.x = to < 280 ? -40 : 600; p.along = 0; p.isAway = false }
            let edge = p.position.x < 280 ? -46.0 : 606
            if !inBay { to = edge }
            let dx = to - p.position.x, go = min(abs(dx), speed * dt)
            if abs(dx) > 2 { p.facesLeft = dx < 0 }
            p.position.x += dx < 0 ? -go : go
            p.position.y = Self.bay(p.position.x)
            if !inBay, p.position.x == edge { p.isAway = true }
        }
        if p.along != 0 { p.facesLeft = false }
        p.goal = CGPoint(x: 0, y: 0)
        play.pets[.ray] = p
    }

    func petPose(_ kind: PetKind, _ t: Double) -> OfficePlayArt.PetPose {
        let p = pet(kind)
        if kind == .ray { return .walk(Int(t * 3) % 4) }
        if p.isWalking {
            if kind == .parrot { return .fly(Int(t * 11) % 2) }
            if kind == .penguin, Self.isSliding(p) { return .slide }
            return .walk(Int(p.walked / (kind == .penguin ? 3 : 5)) % 2)
        }
        if p.act == 2, t - p.actSince < 5 { return .eat(Int(t * 5) % 2) }
        let left = petFollows(kind) == nil && slot(t) > Int(play.records[kind.rawValue]?.v[0] ?? 0)
        return left && kind.naps(slot(t)) && t - p.restSince > 1.5 && t - p.actSince > 5 ? .sleep : .sit(Int(t * 2) % 2)
    }

    // MARK: Under the pointer, and in the picture

    func petAt(_ p: CGPoint) -> PetKind? {
        petsAbout.reversed().first { kind in
            let at = pet(kind).position
            if kind == .ray { return pet(kind).along == 0 && !pet(kind).isAway && abs(p.x - at.x) < 13 && abs(p.y - at.y) < 9 }
            let y = at.y - pet(kind).lift
            return abs(p.x - at.x) < 10 && p.y > y - 17 && p.y < y + 3
        }
    }

    /// Everyone but the ray, which `drawRay` puts in the water.
    func drawPet(_ kind: PetKind, _ m: Pixmap, _ t: Double) {
        let p = pet(kind), x = Int(p.position.x.rounded()), floor = Int(p.position.y.rounded()), y = floor - Int(p.lift.rounded()), pose = petPose(kind, t)
        if !p.isCarried, p.lift < 1 || p.isWalking { m.ellipse(x, floor, p.lift < 1 ? 8 : 5, 2, 0x0a0820, p.lift < 1 ? 0.3 : 0.18) }
        let picture = OfficePlayArt.pet(kind, pose, left: p.facesLeft)
        if hoveredThing == .pet(kind), petZone(kind) == myRoom { m.blit(OfficeFunArt.glow(picture), x - 12, y - 18) } else { m.blit(picture, x - 11, y - 17) }
        if let head = OfficePlayArt.petHead(kind, pose) { OfficeChristmas.petHat(m, x - 11, y - 17, head: head, left: p.facesLeft) }
        if case .eat = pose, p.lift < 1 { OfficePlayArt.bowl(m, x + (p.facesLeft ? -10 : 10), y + 1) }
        if p.act == 1, t - p.actSince < OfficeReaction.seconds { OfficeFunArt.over(m, .heart, x, y - 17, t - p.actSince) }
        if pose == .sleep {
            let phase = (t * 0.7).truncatingRemainder(dividingBy: 1)
            m.text("z", x + (p.facesLeft ? -12 : 9), y - 15 - Int(phase * 5), 0xffffff)
        }
    }

    /// In the water, under the jetty and the boat. The picture's origin is its corner here.
    func drawRay(_ m: Pixmap, _ t: Double) {
        let p = pet(.ray)
        guard petsAbout.contains(.ray), !p.isAway else { return }
        let x = Int(p.position.x.rounded()) + IslandScenery.left, y = Int((p.position.y + sin(t * 1.1)).rounded()) + IslandScenery.top
        let picture = OfficePlayArt.ray(Int(t * 3) % 4, left: p.facesLeft, along: p.along)
        if hoveredThing == .pet(.ray), myRoom == 0 { m.blit(OfficeFunArt.glow(picture), x - picture.width / 2 - 1, y - picture.height / 2 - 1) }
        else { m.blit(picture, x - picture.width / 2, y - picture.height / 2) }
        if p.act == 2, t - p.actSince < 4 { // shrimps
            for i in 0 ..< 3 { let q = t - p.actSince - Double(i) * 0.9; if q > 0, q < 1 { m.rect(x + (p.facesLeft ? -14 : 12) + i * 3 - 3, y - 12 + Int(q * 11), 3, 2, 0xff9d7a) } }
        }
        if p.act == 1, t - p.actSince < OfficeReaction.seconds { OfficeFunArt.over(m, .heart, x, y - 6, t - p.actSince) }
    }
}

// MARK: - Pictures

extension OfficePlayArt {
    enum PetPose: Hashable { case walk(Int), eat(Int), sit(Int), sleep, fly(Int), slide }
    private struct PetKey: Hashable { let kind: PetKind, pose: PetPose, left: Bool, along: Int }
    private static var petCache: [PetKey: Pixmap] = [:]
    private static let dark = 0x2a1a24

    private static func mirrored(_ p: Pixmap) -> Pixmap {
        let out = Pixmap(p.width, p.height)
        out.blit(p, 0, 0, flipped: true)
        return out
    }

    /// 22 × 18; feet on the bottom line but one.
    static func pet(_ kind: PetKind, _ pose: PetPose, left: Bool) -> Pixmap {
        let key = PetKey(kind: kind, pose: pose, left: left, along: 0)
        if let hit = petCache[key] { return hit }
        let m = Pixmap(22, 18)
        switch kind {
        case .cat: cat(m, pose)
        case .penguin: penguin(m, pose)
        case .parrot: parrot(m, pose)
        case .dog, .ray: dog(m, pose)
        }
        let right = m.outlined(0x1a1830), out = left ? mirrored(right) : right
        petCache[key] = out
        return out
    }

    /// Where its head starts in that picture, for a hat.
    static func petHead(_ kind: PetKind, _ pose: PetPose) -> (x: Int, y: Int)? {
        switch (kind, pose) {
        case (.ray, _), (.parrot, .fly): nil
        case (.parrot, .eat(let f)): (7, 3 + f)
        case (.parrot, _): (7, 2)
        case (.penguin, .slide): (12, 8)
        case (.penguin, .eat(let f)): (7, 2 + f)
        case (.penguin, _): (7, 1)
        case (.cat, .sleep): (10, 9)
        case (_, .walk), (_, .fly), (_, .slide): (10, 3)
        case (_, .eat(let f)): (10, 7 + f)
        case (_, .sit): (6, 2)
        case (_, .sleep): (11, 8)
        }
    }

    private static func dog(_ m: Pixmap, _ pose: PetPose) {
        let coat = 0xfff4e4, mark = 0xa8683c, light = 0xffffff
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
        case .walk(let f), .eat(let f), .fly(let f):
            let eating: Bool = { if case .eat = pose { true } else { false } }()
            m.soft(4, 9, 11, 5, coat); m.rect(6, 9, 2, 2, mark); m.rect(10, 9, 2, 3, mark); m.rect(6, 13, 7, 1, light)
            let step = eating ? 0 : f
            for (x, d) in [(4, step), (7, 1 - step), (10, step), (13, 1 - step)] { m.rect(x + (eating ? 0 : d), 14, 2, 2 - (eating ? 0 : d), coat) }
            m.rect(2 + f % 2, 6, 2, 4, mark)
            head(10, eating ? 7 + f : 3, front: false, shut: eating)
        case .sit, .slide:
            let f: Int = { if case .sit(let f) = pose { f } else { 0 } }()
            m.soft(6, 9, 9, 7, coat); m.rect(8, 11, 5, 4, light); m.rect(7, 15, 2, 1, light); m.rect(12, 15, 2, 1, light)
            m.rect(15, 14 - f, 3, 2, mark); m.rect(17, 12 - f, 1, 2, mark)
            head(6, 2, front: true, shut: false)
        case .sleep:
            m.ellipse(10, 12, 8, 4, coat); m.rect(5, 9, 2, 3, mark); m.rect(9, 8, 2, 3, mark); m.rect(3, 14, 10, 2, mark)
            head(11, 8, front: false, shut: true)
        }
    }

    private static func cat(_ m: Pixmap, _ pose: PetPose) {
        let coat = 0xf2a552, stripe = 0xc87430, light = 0xfff0dc
        func head(_ x: Int, _ y: Int, front: Bool, shut: Bool) {
            m.rect(x, y - 1, 2, 3, coat); m.rect(x + 6, y - 1, 2, 3, coat); m.rect(x, y, 1, 1, 0xffb8b0); m.rect(x + 7, y, 1, 1, 0xffb8b0)
            m.soft(x - (front ? 0 : 0), y + 1, 8, 7, coat); m.rect(x + 3, y + 1, 1, 2, stripe); m.rect(x + 5, y + 1, 1, 2, stripe)
            for e in front ? [x + 1, x + 5] : [x + 5] { if shut { m.rect(e, y + 5, 2, 1, dark) } else { m.rect(e, y + 3, 2, 2, 0x5fbf6a); m.rect(e + (front ? 0 : 1), y + 3, 1, 2, dark) } }
            m.rect(x + (front ? 2 : 5), y + 6, front ? 4 : 3, 2, light); m.rect(x + (front ? 3 : 7), y + 5, front ? 2 : 1, 1, 0xf07a8c)
        }
        switch pose {
        case .sit, .slide, .fly:
            let f: Int = { if case .sit(let f) = pose { f } else { 0 } }()
            m.soft(7, 9, 8, 7, coat); m.rect(9, 11, 4, 4, light); m.rect(8, 15, 2, 1, light); m.rect(12, 15, 2, 1, light); m.rect(7, 11, 1, 2, stripe); m.rect(14, 11, 1, 2, stripe)
            m.rect(15, 14, 4, 2, coat); m.rect(18, 11 - f, 2, 4 + f, coat); m.rect(18, 11 - f, 2, 1, stripe)
            head(7, 2, front: true, shut: false)
        case .walk(let f), .eat(let f):
            let eating: Bool = { if case .eat = pose { true } else { false } }()
            m.soft(4, 9, 11, 4, coat); for x in [6, 9, 12] { m.rect(x, 9, 1, 2, stripe) }
            let step = eating ? 0 : f
            for (x, d) in [(4, step), (7, 1 - step), (10, step), (13, 1 - step)] { m.rect(x + (eating ? 0 : d), 13, 1, 3 - (eating ? 0 : d), coat) }
            m.rect(2, 3 + f, 2, 7 - f, coat); m.rect(1, 2 + f, 2, 2, stripe) // tail up
            head(11, eating ? 7 + f : 3, front: false, shut: eating)
        case .sleep: // curled up
            m.ellipse(10, 12, 8, 4, coat); for x in [5, 8, 11] { m.rect(x, 8, 1, 3, stripe) }
            m.rect(3, 14, 12, 2, stripe); m.rect(3, 13, 2, 2, stripe)
            head(11, 8, front: false, shut: true)
        }
    }

    private static func penguin(_ m: Pixmap, _ pose: PetPose) {
        let coat = 0x33406b, belly = 0xffffff, beak = 0xffa63d
        if pose == .slide { // on its belly
            m.soft(3, 11, 14, 5, coat); m.rect(5, 14, 12, 2, belly); m.rect(1, 12, 3, 1, beak); m.rect(1, 14, 3, 1, beak); m.rect(7, 9, 5, 2, coat)
            m.soft(13, 8, 7, 7, coat); m.rect(16, 10, 3, 4, belly); m.rect(17, 10, 1, 2, dark); m.rect(19, 12, 2, 1, beak)
            return
        }
        let f: Int, eating: Bool
        switch pose { case .walk(let k): f = k; eating = false; case .eat(let k): f = k; eating = true; default: f = 0; eating = false }
        let walking: Bool = { if case .walk = pose { true } else { false } }(), lean = walking ? f * 2 - 1 : 0, y = eating ? 3 + f : 2
        m.rect(7 + (walking ? f : 0), 15, 3, 1, beak); m.rect(12 - (walking ? f : 0), 15, 3, 1, beak)
        m.soft(6, 6, 10, 9, coat); m.soft(8, 8, 6, 7, belly)
        m.rect(4 + (walking ? f : 0), 8, 2, 5, coat); m.rect(16 - (walking ? 1 - f : 0), 8, 2, 5, coat)
        m.soft(7 + lean, y, 8, 7, coat); m.rect(8 + lean, y + 2, 6, 4, belly); m.rect(10 + lean, y + 1, 2, 2, coat)
        for e in [9, 12] { m.rect(e + lean, pose == .sleep ? y + 4 : y + 3, 1, pose == .sleep ? 1 : 2, dark) }
        m.rect(10 + lean, y + 5, 2, eating ? 2 : 1, beak)
    }

    private static func parrot(_ m: Pixmap, _ pose: PetPose) {
        let body = 0xe8434f, wing = 0x3a7fe0, band = 0xffd23d, beak = 0xffe9c4
        if case .fly(let f) = pose {
            m.rect(1, 10, 5, 2, wing); m.rect(1, 9, 3, 1, body)
            m.soft(5, 8, 10, 5, body)
            if f == 0 { m.rect(7, 2, 5, 7, wing); m.rect(6, 2, 2, 5, wing); m.rect(8, 7, 5, 2, band) } else { m.rect(7, 11, 5, 5, wing); m.rect(6, 13, 2, 3, wing); m.rect(8, 10, 5, 2, band) }
            m.soft(13, 6, 6, 6, body); m.rect(16, 7, 2, 2, 0xffffff); m.rect(17, 7, 1, 2, dark); m.rect(18, 9, 2, 2, beak)
            return
        }
        let dip: Int = { if case .eat(let f) = pose { 1 + f } else { 0 } }(), wag: Int = { if case .sit(let f) = pose { f } else { 0 } }()
        m.rect(5, 13, 3, 3, wing); m.rect(4, 14 + wag, 2, 3 - wag, wing)
        m.soft(7, 8, 7, 7, body); m.soft(6, 9, 5, 5, wing); m.rect(7, 9, 4, 1, band); m.rect(9, 15, 1, 1, 0x8a7a6a); m.rect(12, 15, 1, 1, 0x8a7a6a)
        m.soft(8, 4 + dip, 7, 6, body); m.rect(11, 5 + dip, 3, 3, 0xffffff)
        m.rect(12, pose == .sleep ? 7 : 5 + dip, pose == .sleep ? 2 : 1, pose == .sleep ? 1 : 2, dark)
        m.rect(14, 7 + dip, 3, 2, beak); m.rect(15, 9 + dip, 1, 1, beak)
    }

    /// From above. 32 × 18 along the beach, turned when it swims up (-1) or down (1).
    static func ray(_ f: Int, left: Bool, along: Int) -> Pixmap {
        let key = PetKey(kind: .ray, pose: .walk(f), left: left, along: along)
        if let hit = petCache[key] { return hit }
        let m = Pixmap(32, 18), skin = 0x4f6fb0, light = 0x7f9fd8, spot = 0xcfe0ff
        let flap = [0, 1, 2, 1][f]
        for x in 1 ..< 13 { m.rect(x, 8 + (x < 7 ? Int((sin(Double(x) * 0.8 + Double(f) * 1.57)).rounded()) : 0), 1, x > 8 ? 2 : 1, skin) } // the tail
        for x in 12 ..< 28 { // the wings: a kite, its tips beating
            let half = x < 19 ? (x - 11) * (8 - flap) / 7 : (28 - x) * (8 - flap) / 9
            m.rect(x, 9 - half, 1, max(1, half * 2), skin)
            if half > 3 { m.rect(x, 9 - half + 1, 1, 1, light); m.rect(x, 9 + half - 2, 1, 1, light) }
        }
        m.soft(16, 6, 13, 6, light); m.rect(18, 7, 8, 4, skin)
        for (x, y) in [(16, 5), (17, 12), (20, 4 + flap / 2), (21, 13 - flap / 2)] { m.rect(x, y, 1, 1, spot) }
        m.rect(26, 6, 2, 2, 0xffffff); m.rect(26, 10, 2, 2, 0xffffff); m.rect(27, 6, 1, 2, dark); m.rect(27, 10, 1, 2, dark)
        if OfficeChristmas.isOn { m.rect(19, 7, 5, 4, 0xe0404a); m.rect(23, 6, 2, 6, 0xffffff); m.rect(17, 8, 2, 2, 0xffffff) }
        var out = m.outlined(0x24345e)
        if left { out = mirrored(out) }
        if along != 0 {
            let up = Pixmap(18, 32)
            for y in 0 ..< 18 { for x in 0 ..< 32 { up.px[(along > 0 ? x : 31 - x) * 18 + y] = out.px[y * 32 + x] } }
            out = up
        }
        petCache[key] = out
        return out
    }
}

extension OfficeSounds {
    static func greet(_ kind: PetKind) {
        switch kind {
        case .dog: yip()
        case .cat: make("office-meow", 0.16, 0.55) { t, _, _ in // up, then down
            let f = 520 + 260 * sin(.pi * min(1, t / 0.5)), a = 2 * .pi * f * t
            return (sin(a) + 0.35 * sin(2 * a)) * sin(.pi * min(1, t / 0.55)) * 0.7
        }
        case .penguin: make("office-honk", 0.14, 0.4) { t, _, _ in
            let s = t < 0.2 ? t : t - 0.2
            return (sin(2 * .pi * 330 * s) + 0.5 * sin(2 * .pi * 660 * s) + 0.3 * sin(2 * .pi * 990 * s)) * exp(-s * 16) * 0.6
        }
        case .parrot: make("office-chirp", 0.14, 0.45) { t, _, _ in
            let s = t.truncatingRemainder(dividingBy: 0.15)
            return sin(2 * .pi * (1500 + 5200 * s) * s) * exp(-s * 24) * 0.7
        }
        case .ray: make("office-bubbles", 0.2, 0.6) { t, _, _ in
            let s = t.truncatingRemainder(dividingBy: 0.14)
            return sin(2 * .pi * (300 + 2600 * s) * s) * exp(-s * 30) * 0.8
        }
        }
    }
}
