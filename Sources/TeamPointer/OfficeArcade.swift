import SwiftUI

// Rooftop Run, the arcade machine's own little game: run across the roofs at night, jump
// the gaps and the chimneys, and pick up stars. The best score is the whole team's.

struct RooftopRun {
    static let width = 280, height = 158, me = 62.0
    struct Roof { var x: Double, w: Double, top: Double, chimney: Double?, stars: [CGPoint], look: Int }
    enum Phase { case ready, running, over }
    enum Event { case jump, star, land, crash }

    var phase = Phase.ready
    /// How far I've run, and where my feet are.
    private(set) var distance = 0.0, y = 124.0, vy = 0.0
    private(set) var stars = 0
    private(set) var roofs: [Roof] = []
    private(set) var onRoof = true
    var events: [Event] = []
    private var holding = false, wantsJump = 0.0, sinceRoof = 0.0, spare = 0.0
    private var seed: UInt32

    static let chimney = (w: 10.0, h: 12.0)
    var speed: Double { min(168, 92 + distance * 0.011) }
    var score: Int { Int(distance / 10) + stars * 10 }

    init(seed: UInt32) {
        self.seed = seed | 1
        roofs = [Roof(x: -80, w: 430, top: 124, chimney: nil, stars: [], look: 0)]
        while roofs.last!.x < 700 { build() }
    }

    private mutating func roll() -> Double {
        seed ^= seed << 13; seed ^= seed >> 17; seed ^= seed << 5
        return Double(seed) / Double(UInt32.max)
    }

    /// The next roof: always near enough to reach.
    private mutating func build() {
        let last = roofs.last!, pace = min(168, 92 + max(0, last.x + last.w - Self.me) * 0.011)
        let gap = pace * (0.26 + 0.24 * roll()), w = pace * (1.7 + 1.5 * roll())
        let top = max(94, min(136, last.top + 24 - 44 * roll()))
        let x = last.x + last.w + gap
        let chimney = w > pace * 2.3 && roll() < 0.6 ? pace * 1.0 + roll() * (w - pace * 2.0) : nil
        var stars: [CGPoint] = []
        if roll() < 0.75 {
            // An arc over the gap, or over the chimney.
            let mid = chimney.map { x + $0 } ?? x - gap / 2, base = chimney == nil ? min(top, last.top) : top
            for i in -1 ... 1 { stars.append(CGPoint(x: mid + Double(i) * 20, y: base - 44 + Double(abs(i)) * 7)) }
        }
        roofs.append(Roof(x: x, w: w, top: top, chimney: chimney, stars: stars, look: Int(roll() * 4)))
    }

    mutating func press() {
        if phase == .ready { phase = .running }
        holding = true
        wantsJump = 0.12
    }

    mutating func release() { holding = false }

    mutating func step(_ dt: Double) {
        guard phase == .running else { return }
        spare = min(0.25, spare + dt)
        while spare >= 1.0 / 120, phase == .running { spare -= 1.0 / 120; tick(1.0 / 120) }
    }

    private mutating func tick(_ dt: Double) {
        distance += speed * dt
        let x = distance + Self.me
        wantsJump -= dt
        sinceRoof = onRoof ? 0 : sinceRoof + dt
        if wantsJump > 0, onRoof || (sinceRoof < 0.07 && vy > 0) {
            vy = -178; onRoof = false; wantsJump = 0; sinceRoof = 1
            events.append(.jump)
        }
        // Holding on goes higher.
        vy += (vy < 0 && holding ? 335 : 540) * dt
        let was = y
        y += vy * dt
        var ground: Double?
        for roof in roofs where x + 4 > roof.x && x - 4 < roof.x + roof.w {
            ground = roof.top
            if let c = roof.chimney, x + 4 > roof.x + c, x - 4 < roof.x + c + Self.chimney.w { ground = roof.top - Self.chimney.h }
        }
        if let ground, vy >= 0, y >= ground {
            if was <= ground + 5 {
                if !onRoof { events.append(.land) }
                y = ground; vy = 0; onRoof = true
            } else { crash() }
        } else { onRoof = false }
        if y > Double(Self.height) + 30 { crash() }
        for r in roofs.indices {
            roofs[r].stars.removeAll { s in
                guard abs(s.x - x) < 11, s.y > y - 34, s.y < y + 4 else { return false }
                stars += 1
                events.append(.star)
                return true
            }
        }
        roofs.removeAll { $0.x + $0.w < distance - 60 }
        while roofs.last!.x < distance + 700 { build() }
    }

    private mutating func crash() {
        guard phase == .running else { return }
        phase = .over
        events.append(.crash)
    }

    /// How far to the next thing to jump, for the self-test's player.
    var nextEdge: Double {
        let x = distance + Self.me
        return roofs.flatMap { r in [r.chimney.map { r.x + $0 - 4 }, r.x + r.w].compactMap { $0 } }.filter { $0 > x }.map { $0 - x }.min() ?? 999
    }

    @MainActor func picture(_ look: OfficeLook, _ t: Double) -> Pixmap {
        let m = Pixmap(Self.width, Self.height), ink = 0x12142a
        for y in 0 ..< Self.height { m.rect(0, y, Self.width, 1, Pixmap.mix(0x141a3f, 0x5b3f7e, Double(y) / Double(Self.height))) }
        for i in 0 ..< 40 { m.rect((i * 97 + 13) % Self.width, (i * 41 + 7) % 84, 1, 1, 0xffffff, 0.35 + 0.35 * sin(t * 2 + Double(i))) }
        m.ellipse(228, 28, 12, 12, 0xfff2c8); m.ellipse(233, 25, 10, 10, 0x232a58)
        // Two rows of far buildings, moving more slowly.
        for (layer, c, slow, base) in [(0, 0x2a2f5e, 0.12, 92), (1, 0x343a70, 0.28, 108)] {
            let shift = distance * slow, first = Int(shift / 34)
            for i in first ..< first + 11 {
                let x = i * 34 - Int(shift), h = (i * 53 + layer * 31) % 38, top = base - h
                m.rect(x, top, 30, Self.height, c)
                for k in 0 ..< 8 where (i * 7 + k * 5 + layer) % 3 == 0 { m.rect(x + 5 + k % 3 * 8, top + 6 + k / 3 * 10, 3, 4, 0xffd873, 0.35) }
            }
        }
        for r in roofs {
            let x = Int(r.x - distance), w = Int(r.w), top = Int(r.top), wall = [0x7a4a68, 0x4a5a8c, 0x8a5a4a, 0x4a7a78][r.look]
            guard x < Self.width, x + w > 0 else { continue }
            m.rect(x, top, w, Self.height, ink); m.rect(x + 1, top + 1, w - 2, 5, Pixmap.mix(wall, 0xffffff, 0.45)); m.rect(x + 3, top + 6, w - 6, Self.height, wall); m.rect(x + 3, top + 6, w - 6, 2, 0, 0.3)
            for (n, k) in stride(from: x + 10, to: x + w - 12, by: 18).enumerated() {
                for row in 0 ..< 3 { m.rect(k, top + 13 + row * 15, 8, 9, ink); m.rect(k + 1, top + 14 + row * 15, 6, 7, (n * 5 + row * 3 + r.look) % 4 == 0 ? 0xffe08a : 0x2c3560) }
            }
            if let c = r.chimney {
                let cx = x + Int(c), h = Int(Self.chimney.h)
                m.rect(cx - 1, top - h, 12, h + 1, ink); m.rect(cx, top - h + 1, 10, h - 1, 0xc4604a); m.rect(cx, top - h + 1, 10, 3, 0xe88a6a)
                for i in 0 ..< 3 { let q = (t * 0.6 + Double(i) / 3).truncatingRemainder(dividingBy: 1); m.ellipse(cx + 5 + Int(q * 7), top - h - 3 - Int(q * 14), 2, 2, 0xd8d8f0, 0.4 * (1 - q)) }
            }
            for s in r.stars {
                let sx = Int(s.x - distance), sy = Int(s.y) + Int((1.5 * sin(t * 5 + s.x)).rounded())
                m.rect(sx - 1, sy - 4, 3, 9, 0xffd84d); m.rect(sx - 4, sy - 1, 9, 3, 0xffd84d); m.rect(sx - 2, sy - 2, 5, 5, 0xffec9a)
            }
        }
        var pose = OfficeSprites.Pose()
        pose.facing = OfficeFacing.right.rawValue
        if phase == .running { pose.step = onRoof ? 1 + Int(distance / 11) % 2 : 1 }
        if phase == .running, !onRoof { pose.armUp = 1 }
        if phase == .over { pose.blink = true }
        m.blit(OfficeSprites.person(look, pose), Int(Self.me) - 11, Int(y.rounded()) - 30)
        return m
    }
}

@MainActor
extension OfficeStore {
    static let arcadeSpot = CGPoint(x: OfficePlan.left(2) + 94, y: 110)
    static func isAtArcade(_ p: CGPoint) -> Bool { abs(p.x - arcadeSpot.x) < 16 && abs(p.y - arcadeSpot.y) < 4 }
    /// The team's best, and whose it is.
    var arcadeBest: (score: Int, name: String?)? {
        best("arcade")
    }
    func best(_ key: String) -> (score: Int, name: String?)? {
        play.records[key].map { r in (Int(r.v[0]), r.who == myID() ? "you" : r.who.flatMap { walkers[$0]?.person.name }) }
    }
    var someoneAtArcade: Bool {
        walkers.values.contains { $0.person.room == 2 && !$0.isWalking && Self.isAtArcade($0.position) }
    }

    func arcadePress() {
        if play.run.phase == .over {
            // Not at once: the click that lost the game mustn't start the next.
            guard Date().timeIntervalSinceReferenceDate - play.runEnded > 0.6 else { return }
            play.run = RooftopRun(seed: .random(in: 1 ... .max))
        }
        play.run.press()
    }

    func arcadeStep(_ t: Double) {
        play.run.step(max(0, min(0.1, t - play.runStep)))
        play.runStep = t
        for e in play.run.events {
            switch e {
            case .jump: OfficeSounds.hop()
            case .star: OfficeSounds.star()
            case .land: break
            case .crash:
                OfficeSounds.rim()
                play.runEnded = t
                arcadeScore(play.run.score)
            }
        }
        play.run.events = []
    }

    /// A finished game: kept if it's the team's best. The score is also the count, so the highest always wins.
    func arcadeScore(_ score: Int) {
        play.beatBest = keepBest("arcade", score)
        if play.beatBest { OfficeSounds.cheer() }
    }
    func keepBest(_ key: String, _ score: Int) -> Bool {
        guard let me = myID(), score > (best(key)?.score ?? 0) else { return false }
        let record = OfficeRecord(key: key, n: score, by: me, v: [Double(score)], who: me)
        play.records[key] = record
        send(OfficeSignal(kind: "set", from: me, record: record))
        return true
    }
}

struct OfficeArcadeView: View {
    @EnvironmentObject private var office: OfficeStore

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Text("Rooftop Run").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                Text(best).font(.system(size: 11)).foregroundStyle(.white.opacity(0.5))
                Spacer()
                Button { office.screen = nil } label: {
                    Image(systemName: "xmark").font(.system(size: 11, weight: .semibold)).foregroundStyle(.white)
                        .frame(width: 26, height: 26).background(Circle().fill(Color.white.opacity(0.14))).contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help("Close (Esc)")
                .accessibilityLabel("Close")
            }
            TimelineView(.animation) { context in
                let t = context.date.timeIntervalSinceReferenceDate, run = office.play.run
                ZStack {
                    if let image = run.picture(look, t).image() { Image(decorative: image, scale: 1).interpolation(.none).resizable() }
                    VStack {
                        HStack {
                            Text("\(run.score)").font(.system(size: 24, weight: .bold, design: .rounded).monospacedDigit()).foregroundStyle(.white)
                            Spacer()
                            Label("\(run.stars)", systemImage: "star.fill").font(.system(size: 14, weight: .bold, design: .rounded)).foregroundStyle(.yellow)
                        }
                        Spacer()
                    }
                    .padding(14)
                    if run.phase != .running {
                        VStack(spacing: 6) {
                            Text(run.phase == .ready ? "Jump from roof to roof" : office.play.beatBest ? "New team best: \(run.score)!" : "You got \(run.score)")
                                .font(.system(size: 20, weight: .bold, design: .rounded))
                            Text(run.phase == .ready ? "Click or press space to jump, hold to jump higher" : "Click or press space to play again").font(.system(size: 12, weight: .medium)).opacity(0.75)
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 20).padding(.vertical, 14)
                        .background(RoundedRectangle(cornerRadius: 12).fill(Color.black.opacity(0.75)))
                    }
                }
                .onChange(of: context.date) { _, now in office.arcadeStep(now.timeIntervalSinceReferenceDate) }
            }
            .aspectRatio(CGSize(width: RooftopRun.width, height: RooftopRun.height), contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { v in if !office.play.arcadeHeld { office.play.arcadeHeld = true; office.arcadePress() } }
                .onEnded { _ in office.play.arcadeHeld = false; office.play.run.release() })
            .accessibilityLabel("Rooftop Run game")
        }
        .padding(14)
    }

    private var look: OfficeLook {
        office.myID().flatMap { office.walkers[$0] }.map { OfficeLook(id: $0.person.id, shirt: $0.person.shirt) } ?? OfficeLook(id: UUID(), shirt: 0xff5c8a)
    }
    private var best: String { office.arcadeBest.map { "Team best: \($0.score)" + ($0.name.map { " by \($0)" } ?? "") } ?? "No team best yet" }
}

/// The board or the game, over the office.
struct OfficeScreenView: View {
    @EnvironmentObject private var office: OfficeStore

    var body: some View {
        if let screen = office.screen {
            ZStack {
                Color.black.opacity(0.8).contentShape(Rectangle()).onTapGesture { if !office.isPlayingGame { office.screen = nil } }
                Group {
                    switch screen {
                    case .board(let room): OfficeBoardView(room: room)
                    case .arcade: OfficeArcadeView()
                    case .game(let game, _): OfficeGameView(game: game)
                    }
                }
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color(white: 0.06)).onTapGesture {})
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(0.14)))
                .padding(18)
            }
            .clipShape(RoundedRectangle(cornerRadius: 10))
        }
    }
}

extension OfficeSounds {
    static func hop() { make("office-hop", 0.14, 0.16) { t, _, _ in sin(2 * .pi * (300 + 1500 * t) * t) * exp(-t * 16) } }
    static func star() { make("office-star", 0.13, 0.3) { t, _, _ in sin(2 * .pi * (t < 0.07 ? 988 : 1319) * t) * exp(-t * 10) } }
}
