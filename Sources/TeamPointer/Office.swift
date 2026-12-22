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
}

/// One message on the team channel's "office" event. "hi" means my office is open, so
/// please tell me how you are; "me" is the answer. Nobody sends unless someone's looking.
struct OfficeSignal: Codable, Equatable {
    var kind: String
    var from: UUID
    var x: Double?, y: Double?
    var talking: Bool?, muted: Bool?, dnd: Bool?, hand: Bool?, sharing: Bool?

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
    /// The Games window's size for it.
    var window: NSSize { self == .office ? NSSize(width: 880, height: 662) : NSSize(width: 976, height: 770) }
}

@MainActor
final class OfficeStore: ObservableObject {
    @Published var style = OfficeStyle(rawValue: UserDefaults.standard.string(forKey: "officeStyle") ?? "") ?? .office {
        didSet {
            guard style != oldValue else { return }
            if savesStyle { UserDefaults.standard.set(style.rawValue, forKey: "officeStyle") }
            GamesWindow.shared.fit(.office, office: style)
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
    @Published var hoveredRoom: Int?

    private var keys: Set<Direction> = []
    enum Direction { case up, down, left, right }

    private var timer: Timer?
    private var lastStep = Date.distantPast
    private var lastHi = Date.distantPast
    static let speed = 105.0, keySpeed = 90.0

    // MARK: Running

    func start() {
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, let window = GamesWindow.shared.nsWindow, window.isVisible else { return }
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
            if let t = myTarget, let room = OfficePlan.room(at: t), room != people[i].room { myTarget = nil }
            people[i].target = myTarget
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
                    w.path = w.position == place.point ? [] : OfficePlan.path(from: w.position, to: place.point)
                }
                Self.walk(&w, Self.speed * dt)
            }
            walkers[person.id] = w
        }

        for room in 1 ... 3 {
            let on = people.contains { $0.room == room } || hoveredRoom == room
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
        let sideways = CGPoint(x: w.position.x + dx * d, y: w.position.y)
        if OfficePlan.isOpen(sideways) { w.position = sideways }
        let along = CGPoint(x: w.position.x, y: w.position.y + dy * d)
        if OfficePlan.isOpen(along) { w.position = along }
        w.walked += Self.keySpeed * dt
        w.path = []
        w.sits = false
        walkers[me] = w
        myTarget = w.position

        if let zone = OfficePlan.room(at: w.position), zone != w.person.room { go(to: zone) }
    }

    /// A click: walk there, and join the room it's in (the lounge means leaving mine).
    func click(_ p: CGPoint) {
        guard let me = myID(), let w = walkers[me] else { return }
        let zone = OfficePlan.clickedRoom(p)
        let others = walkers.filter { $0.key != me }.map(\.value.goal)
        // A free chair near the click wins; people click the seated character's middle.
        let chair = OfficePlan.spots(zone).filter(\.sits)
            .map { (spot: $0.point, d: hypot($0.point.x - p.x, $0.point.y - 6 - p.y)) }
            .filter { c in c.d < 14 && !others.contains { hypot($0.x - c.spot.x, $0.y - c.spot.y) < 1.5 } }
            .min { $0.d < $1.d }?.spot
        let floor = OfficePlan.nearestOpen(p, within: 16).flatMap { OfficePlan.room(at: $0) == zone ? $0 : nil }
        if zone == w.person.room {
            if let spot = chair ?? floor { myTarget = spot }
        } else {
            myTarget = chair ?? floor
            go(to: zone)
        }
    }

    private func go(to zone: Int) {
        if zone == 0 { leave() } else { join(zone) }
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
        for room in 1 ... 3 { wallScreen(m, room, t) }

        // Furniture and people from back to front.
        let people = walkers.values.sorted { ($0.position.y, $0.person.id.uuidString) < ($1.position.y, $1.person.id.uuidString) }
        var next = 0
        for prop in onIsland ? IslandScenery.props : OfficeScenery.props {
            while next < people.count, Double(people[next].position.y) < Double(prop.y) {
                draw(people[next], m, t); next += 1
            }
            m.blit(prop.picture, prop.x, prop.top)
        }
        while next < people.count { draw(people[next], m, t); next += 1 }

        // A lit laptop in front of anyone sharing their screen, then the icons on top.
        for w in people where w.person.sharing && w.isSeated && w.atDesk {
            let x = Int(w.position.x), y = Int(w.position.y), pulse = 0.35 + 0.2 * sin(t * 4)
            m.ellipse(x, y + 9, 15, 9, 0x7dffb0, pulse * 0.5)
            m.soft(x - 7, y + 5, 14, 8, 0x4be08a); m.rect(x - 1, y + 8, 2, 2, 0xffffff)
        }
        if let sky {
            IslandScenery.fanBlades(m, t)
            m.originX = 0; m.originY = 0
            IslandScenery.gulls(m, sky, t)
            m.originX = IslandScenery.left; m.originY = IslandScenery.top
        }
        for w in people { icons(w, m, t) }
        return m.image()
    }

    private func draw(_ w: Walker, _ m: Pixmap, _ t: Double) {
        let seed = Double(OfficeLook.hash(w.person.id) % 1000)
        var pose = OfficeSprites.Pose()
        pose.facing = w.facing.rawValue
        pose.sitting = w.isSeated
        if w.isWalking { pose.step = [0, 1, 0, 2][Int(w.walked / 6) % 4] }
        pose.blink = (t + seed).truncatingRemainder(dividingBy: 3.7) < 0.13
        pose.mouthOpen = w.person.talking && Int(t * 7 + seed) % 2 == 0
        let bob = w.isWalking ? (pose.step == 0 ? 0 : -1)
            : w.person.talking ? -Int((t * 5 + seed).truncatingRemainder(dividingBy: 2))
            : Int((t * 0.9 + seed).truncatingRemainder(dividingBy: 2))
        let x = Int(w.position.x.rounded()), y = Int(w.position.y.rounded()) + (w.isSeated ? (w.atDesk ? 8 : 5) : 0)
        if !w.isSeated { m.ellipse(x, y, 7, 2, 0x0a0820, 0.35) }
        m.blit(OfficeSprites.person(OfficeLook(id: w.person.id, shirt: w.person.shirt), pose), x - 11, y - 30 + bob)
    }

    /// Where the space above someone's head starts.
    private func headTop(_ w: Walker) -> (x: Int, y: Int) {
        (Int(w.position.x.rounded()), Int(w.position.y.rounded()) - 31 + (w.isSeated ? (w.atDesk ? 8 : 5) : 0))
    }

    private static let handIcon = ["...#.#...", ".#.#.#.#.", ".#.#.#.#.", ".#.#.#.#.", ".#######.", "########.", "########.", ".######..", "..####..."]
    private static let micIcon = ["..###..", "..###..", "..###..", "#.###.#", "#.###.#", ".#...#.", "..###..", "...#...", "..###.."]

    private func stamp(_ rows: [String], _ m: Pixmap, _ x: Int, _ y: Int, _ c: Int) {
        for (r, row) in rows.enumerated() { for (k, cell) in row.enumerated() where cell == "#" { m.rect(x + k, y + r, 1, 1, c) } }
    }

    private func icons(_ w: Walker, _ m: Pixmap, _ t: Double) {
        var (x, y) = headTop(w)
        let ink = 0x1a1830
        let show = [w.person.hand, w.person.talking, w.person.dnd, w.person.muted && !w.person.talking]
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
        if walkers.values.contains(where: { $0.person.room == room && $0.person.sharing }) {
            m.rect(x, y, wide, tall, 0x123b36)
            m.rect(x + 3, y + 3, wide * 30 / 56, 2, 0x7dffb0); m.rect(x + 3, y + 7, wide * 20 / 56, 1, 0x4fae86)
            for i in 0 ..< (tv ? 5 : 7) {
                let h = 6 + Int((tv ? 4.5 : 7) * (1 + sin(t * 1.7 + Double(i) * 0.9)))
                m.rect(x + (tv ? 2 : 4) + i * 7, y + tall - 2 - h, 5, h, i % 2 == 0 ? 0x7dffb0 : accent)
            }
        } else {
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
        CGPoint(x: w.position.x, y: w.position.y + (w.isSeated ? (w.atDesk ? 25 : 12) : 7))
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
                .onContinuousHover(coordinateSpace: .local) { phase in
                    var room: Int?
                    if case .active(let p) = phase { room = OfficePlan.clickedRoom(onPlan(p, scale)) }
                    if office.hoveredRoom != room { office.hoveredRoom = room }
                }
                .onTapGesture(coordinateSpace: .local) { p in office.click(onPlan(p, scale)) }
                .accessibilityElement()
                .accessibilityLabel("Virtual office")
            }
            .aspectRatio(office.style.size, contentMode: .fit)

            HStack {
                Text(caption)
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.55))
                Spacer()
                Picker("Look", selection: $office.style) {
                    ForEach(OfficeStyle.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 140)
                .help("How the office looks to you. Teammates choose their own.")
            }
            .frame(height: 26)
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 14)
        .onAppear { office.start() }
        .onDisappear { office.stop() }
    }

    /// From a point in the view to the floor plan.
    private func onPlan(_ p: CGPoint, _ scale: Double) -> CGPoint {
        let o = office.style.origin
        return CGPoint(x: min(Double(OfficePlan.width) - 1, max(0, p.x / scale - o.x)), y: min(Double(OfficePlan.height) - 1, max(0, p.y / scale - o.y)))
    }

    private var caption: String {
        let mine = office.myID().flatMap { office.walkers[$0]?.person.room } ?? 0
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
            if night > 0 { // the attic lamp
                let attic = CGRect(x: 305 * scale, y: 21 * scale, width: 14 * scale, height: 14 * scale)
                canvas.fill(Path(ellipseIn: attic), with: .color(Color(red: 1, green: 0.8, blue: 0.4).opacity(0.6 * night)))
            }
        }
        // Nobody in a room: lights off.
        for n in 1 ... 3 where office.light[n] < 1 {
            canvas.fill(Path(room(n)), with: .color(Color(red: 0.03, green: 0.02, blue: 0.1).opacity((0.5 + 0.15 * night) * (1 - office.light[n]))))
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
