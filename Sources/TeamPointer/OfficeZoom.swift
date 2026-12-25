import AppKit
import SwiftUI

// Games and boards are played right where they stand: the view glides in until the thing
// fills most of the window, and there it's drawn in fine detail over the room's own picture.
// Only my view does; everyone else still sees the whole office. Esc, a click beside it or
// walking off glides back out.

/// Where the view is looking, in picture pixels, and how it's getting there.
@MainActor
struct OfficeCamera {
    static let whole = CGRect(x: 0, y: 0, width: IslandScenery.width, height: IslandScenery.height)
    static let time = 0.5

    var from = whole, to = whole
    /// How close in: 0 the whole office, 1 right at the thing.
    var near = (from: 0.0, to: 0.0)
    var since = -100.0
    /// What it looks at, or was looking at while it glides out.
    var on: OfficeScreen?

    private func part(_ t: Double) -> Double { let q = min(1, max(0, (t - since) / Self.time)); return q * q * (3 - 2 * q) }

    func view(_ t: Double) -> CGRect {
        let q = part(t)
        func m(_ a: Double, _ b: Double) -> Double { a + (b - a) * q }
        return CGRect(x: m(from.minX, to.minX), y: m(from.minY, to.minY), width: m(from.width, to.width), height: m(from.height, to.height))
    }
    func nearness(_ t: Double) -> Double { near.from + (near.to - near.from) * part(t) }

    mutating func go(to screen: OfficeScreen?, _ t: Double, atOnce: Bool) {
        from = view(t); near.from = nearness(t)
        to = screen.map(Self.frame) ?? Self.whole; near.to = screen == nil ? 0 : 1
        if let screen { on = screen }
        since = atOnce ? t - 100 : t
    }

    /// The thing itself on the floor plan: where its detailed picture goes.
    static func thing(_ screen: OfficeScreen) -> CGRect {
        switch screen {
        case .board(let room): let b = OfficePlan.board(room); return CGRect(x: b.x, y: b.y, width: b.w, height: b.h)
        case .arcade: return CGRect(x: OfficePlan.left(2) + 74, y: 58, width: 40, height: 40)
        case .game(.coin, let room): return CGRect(x: OfficePlan.left(room) + OfficePlan.coinStand, y: 204, width: 14, height: 28)
        case .game(.four, let room): return CGRect(x: OfficePlan.left(room) + OfficePlan.fourTable, y: 180, width: 46, height: 52)
        case .game(.darts, let room): return CGRect(x: OfficePlan.left(room) + 20, y: 9, width: 48, height: 48)
        case .game(.tableTennis, _): return OfficeTable.close
        }
    }

    /// What the view shows of the picture when it's there.
    private static func frame(_ screen: OfficeScreen) -> CGRect {
        let r = thing(screen), tall: Double, down: Double // how much is seen, and how far below the thing's middle its centre is
        switch screen {
        case .board: (tall, down) = (84, 3)
        case .arcade: (tall, down) = (50, 1.5)
        case .game(.coin, _): (tall, down) = (58, -6)
        case .game(.four, _): (tall, down) = (66, 3)
        case .game(.darts, _): (tall, down) = (68, 3)
        case .game(.tableTennis, _): (tall, down) = (134, 5)
        }
        let wide = tall * whole.width / whole.height
        return CGRect(x: r.midX + Double(IslandScenery.left) - wide / 2, y: r.midY + down + Double(IslandScenery.top) - tall / 2, width: wide, height: tall)
    }

    /// From the floor plan to a view `width` wide.
    static func place(_ r: CGRect, in view: CGRect, width: Double) -> CGRect {
        let k = width / view.width
        return CGRect(x: (r.minX + Double(IslandScenery.left) - view.minX) * k, y: (r.minY + Double(IslandScenery.top) - view.minY) * k, width: r.width * k, height: r.height * k)
    }
}

@MainActor
extension OfficeStore {
    /// In the middle of something a stray click or key mustn't end.
    var isBusyPlaying: Bool { isPlayingGame || (screen == .arcade && play.run.phase == .running) }
    var isAtTableTennis: Bool { if case .game(.tableTennis, _) = screen { true } else { false } }

    /// The view follows whatever I opened or closed.
    func moveCamera() {
        camera.go(to: screen, Date().timeIntervalSinceReferenceDate, atOnce: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        isGliding = true
        let since = camera.since
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(OfficeCamera.time + 0.1))
            if camera.since == since { isGliding = false }
        }
    }

    /// Close up, the thing I'm at is drawn in detail, so its small self and whoever would stand in front of it are left out.
    var closeUp: OfficeScreen? { camera.nearness(Date().timeIntervalSinceReferenceDate) > 0.99 ? camera.on : nil }
    func isInTheWay(_ w: Walker) -> Bool { closeUp == .arcade && w.person.room == 2 && Self.isAtArcade(w.position) }

    /// A key while I'm zoomed in; false if it means nothing here.
    func zoomKey(_ code: UInt16, down: Bool, again: Bool, walk: Direction?) -> Bool {
        guard let screen else { return false }
        if code == 53 { if down { self.screen = nil }; return true }
        if screen == .arcade, [49, 126, 13].contains(code) {
            if !down { play.run.release() } else if !again { arcadePress() }
            return true
        }
        if case .game(.coin, _) = screen, code == 49 { if down, !again { games?.flipCoin() }; return true }
        if isAtTableTennis, code == 49 { if down, !again { games?.tableTennis.swing() }; return true }
        guard let walk else { return false }
        if down {
            // Walking off, unless that would spoil a game.
            if isBusyPlaying { return true }
            self.screen = nil
        }
        key(walk, down: down)
        return true
    }

    // MARK: At the table

    /// Someone playing table tennis, at their end of the table; nil if they aren't.
    func atTable(_ w: Walker) -> Walker? {
        guard myRoom == 2, w.person.room == 2, w.path.isEmpty, let g = games?.tableTennis, let a = g.a, let b = g.b, w.person.id == a || w.person.id == b else { return nil }
        let isA = w.person.id == a, near = isA != g.viewFromB
        var out = w
        out.position = OfficeTable.feet(isA ? g.posA : g.posB, near: near, flipped: g.viewFromB)
        out.sits = false
        out.isWalking = false
        out.facing = near ? .up : .down
        return out
    }

    /// The computer, while it plays someone here.
    func computerPlayer() -> Walker? {
        guard let g = games?.tableTennis, g.vsComputer else { return nil }
        let person = OfficePerson(id: Pong.computer, name: "Computer", shirt: 0xc3c9d6, room: 2)
        return atTable(Walker(person: person, position: .zero, goal: .zero))
    }

    /// Whoever stands at the near end, playing or still waiting, as big as the close-up needs them.
    func nearPlayer(_ t: Double) -> (picture: Pixmap, at: CGPoint)? {
        guard let g = games?.tableTennis else { return nil }
        let waiting: Walker? = OfficeGame.tableTennis.spots(2).first.flatMap { spot in walkers.values.first { $0.person.room == 2 && hypot($0.position.x - spot.x, $0.position.y - spot.y) < 2 } }
        let player = g.a != nil && g.b != nil ? (g.viewFromB ? g.b : g.a).flatMap { walkers[$0] }.flatMap(atTable) : nil
        guard let w = player ?? waiting else { return nil }
        let m = Pixmap(48, 48), x = Int(w.position.x.rounded()) - 24, y = Int(w.position.y.rounded()) - 42
        m.originX = -x; m.originY = -y
        drawPerson(w, m, t)
        return (m, CGPoint(x: x, y: y))
    }
}

// MARK: - What's over the picture

struct OfficeZoomView: View {
    @EnvironmentObject private var office: OfficeStore

    var body: some View {
        GeometryReader { geo in
            TimelineView(.animation(minimumInterval: nil, paused: !office.isGliding)) { _ in
                let t = Date().timeIntervalSinceReferenceDate, near = office.camera.nearness(t), view = office.camera.view(t)
                if let screen = office.screen ?? (near > 0.01 ? office.camera.on : nil) {
                    // Only once the view has all but stopped, so both pictures line up.
                    let shown = min(1, max(0, (near - 0.96) / 0.03)), r = OfficeCamera.place(OfficeCamera.thing(screen), in: view, width: geo.size.width)
                    ZStack(alignment: .topLeading) {
                        surface(screen, r, geo.size)
                        VStack { Spacer(); OfficeZoomBar(screen: screen) }.padding(.bottom, 12).frame(width: geo.size.width, height: geo.size.height)
                    }
                    .opacity(shown)
                    .allowsHitTesting(office.screen != nil && shown > 0.5)
                    .id("\(screen)")
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    @ViewBuilder private func surface(_ screen: OfficeScreen, _ r: CGRect, _ all: CGSize) -> some View {
        switch screen {
        case .board(let room): OfficeBoardSurface(room: room, colour: office.pen).frame(width: r.width, height: r.height).position(x: r.midX, y: r.midY)
        case .arcade: OfficeArcadeClose().frame(width: r.width, height: r.height).position(x: r.midX, y: r.midY)
        case .game(.coin, _): OfficeCoinClose(pixel: r.width / 14).frame(width: r.width, height: r.height).position(x: r.midX, y: r.midY)
        case .game(.four, _): OfficeFourTable().frame(width: r.width, height: r.height).position(x: r.midX, y: r.midY)
        case .game(.darts, _): OfficeDartboard().frame(width: r.width, height: r.height).position(x: r.midX, y: r.midY)
        case .game(.tableTennis, _): OfficeTableClose(table: r).frame(width: all.width, height: all.height)
        }
    }
}

/// The slim bar at the bottom: names, scores and buttons.
private struct OfficeZoomBar: View {
    let screen: OfficeScreen
    @EnvironmentObject private var office: OfficeStore
    @EnvironmentObject private var games: GameStore
    @State private var sureToWipe = false

    var body: some View {
        HStack(spacing: 10) {
            switch screen {
            case .board(let room): title("Whiteboard"); tools(room)
            case .arcade: title("Rooftop Run"); quiet(best(office.arcadeBest))
            case .game(.coin, _):
                title(games.flipBy.map { games.flipLanded ? "\($0) flipped: \(games.coinHeads ? "Heads" : "Tails")" : "\($0) flipped…" } ?? "Heads or tails?")
                OfficePill(title: "Flip", primary: true) { games.flipCoin() }
            case .game(.four, _): four
            case .game(.darts, _): title(dartsScore); quiet(best(office.dartsBest))
            case .game(.tableTennis, _): OfficeTableBar().environmentObject(games.tableTennis)
            }
            round("xmark", office.isPlayingGame ? "Leave the game (Esc)" : "Zoom out (Esc)", on: false) { office.screen = nil }
        }
        .padding(.leading, 16).padding(.trailing, 8)
        .frame(height: 44)
        .background(Capsule().fill(Color.black.opacity(0.88)))
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.18)))
        .contentShape(Capsule())
        .onTapGesture {}
    }

    private func title(_ s: String) -> some View { Text(s).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white).lineLimit(1).fixedSize() }
    private func quiet(_ s: String) -> some View { Text(s).font(.system(size: 11)).foregroundStyle(.white.opacity(0.6)).lineLimit(1).fixedSize() }
    private func best(_ b: (score: Int, name: String?)?) -> String { b.map { "Team best: \($0.score)" + ($0.name.map { " by \($0)" } ?? "") } ?? "No team best yet" }

    @ViewBuilder private func tools(_ room: Int) -> some View {
        ForEach(OfficeBoard.colours.indices, id: \.self) { i in
            let name = ["White", "Yellow", "Pink", "Green", "Blue"][i] + " pen"
            Button { office.pen = i } label: {
                Circle().fill(OfficeBoardSurface.shade(OfficeBoard.colours[i])).frame(width: 16, height: 16).padding(4)
                    .overlay(Circle().strokeBorder(Color.white.opacity(office.pen == i ? 0.9 : 0), lineWidth: 2)).contentShape(Circle())
            }
            .buttonStyle(.plain).accessibilityLabel(name).help(name)
        }
        round("eraser.fill", "Rub out a line", on: office.pen == nil) { office.pen = nil }
        round("trash.fill", "Wipe the whole board", on: false) { sureToWipe = true }
            .confirmationDialog("Wipe the whole board for everyone?", isPresented: $sureToWipe) {
                Button("Wipe Board", role: .destructive) { office.wipe(room) }
            }
    }

    // MARK: Four in a row

    @ViewBuilder private var four: some View {
        let g = office.four, mine = office.myFourSide
        player(0); player(1)
        quiet(status(g, mine))
        if mine != nil, g.isOver { OfficePill(title: "Play again", primary: true) { office.newFour() } }
        else if mine == nil, office.fourSeat(0) == nil || office.fourSeat(1) == nil { OfficePill(title: "Play", primary: true) { office.sitAtFour() } }
    }
    private func status(_ g: FourGame, _ mine: Int?) -> String {
        if let w = g.winner { return w == mine ? "You win!" : "\(name(w)) wins!" }
        if g.isOver { return "A draw" }
        if office.fourSeat(0) == nil || office.fourSeat(1) == nil { return mine == nil ? "Four in a row wins" : "Waiting for someone to join…" }
        return g.turn == mine ? "Your turn" : "\(name(g.turn))'s turn"
    }
    private func name(_ side: Int) -> String {
        guard let id = office.fourSeat(side) else { return "Empty seat" }
        return id == office.myID() ? "You" : office.walkers[id]?.person.name ?? "Teammate"
    }
    private func player(_ side: Int) -> some View {
        HStack(spacing: 5) {
            Circle().fill(OfficeBoardSurface.shade(OfficeGameArt.discs[side])).frame(width: 11, height: 11)
            title(name(side)).opacity(office.fourSeat(side) == nil ? 0.45 : 1)
        }
    }

    private var dartsScore: String {
        let round = office.play.darts, t = office.clock.timeIntervalSinceReferenceDate, done = round.darts.count == 3 && t - round.darts[2].at > 0.5
        if done { return (office.play.beatDarts ? "New team best: \(round.total)!" : "You got \(round.total).") + " Click to play again" }
        return round.darts.isEmpty ? "Click to throw, three darts" : round.darts.map { "\($0.score)" }.joined(separator: " + ") + " = \(round.total)"
    }

    private func round(_ symbol: String, _ help: String, on: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 11, weight: .semibold)).foregroundStyle(on ? Color.black : .white)
                .frame(width: 28, height: 28).background(Circle().fill(Color.white.opacity(on ? 0.9 : 0.14))).contentShape(Circle())
        }
        .buttonStyle(.plain).help(help).accessibilityLabel(help)
    }
}

/// At the top: who's talking or has a hand up while I'm zoomed in, and a coin a teammate is flipping.
struct OfficeNoticeBar: View {
    @EnvironmentObject private var office: OfficeStore

    var body: some View {
        VStack(spacing: 6) {
            if let invite = office.coinInvite {
                Button { office.coinInvite = nil; office.prompt = nil; office.screen = .game(.coin, 1) } label: {
                    note("🪙", "\(invite) is flipping the coin · click to watch")
                }
                .buttonStyle(.plain)
            }
            if office.screen != nil { ForEach(office.heardNow, id: \.self) { note($0.hand ? "✋" : "💬", $0.name + ($0.hand ? " has a hand up" : " is talking")) } }
        }
        .padding(.top, 12)
    }
    private func note(_ emoji: String, _ text: String) -> some View {
        HStack(spacing: 6) { Text(emoji).font(.system(size: 12)); Text(text).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white) }
            .padding(.horizontal, 12).frame(height: 28)
            .background(Capsule().fill(Color.black.opacity(0.88))).overlay(Capsule().strokeBorder(Color.white.opacity(0.18)))
            .contentShape(Capsule())
    }
}

struct OfficeHeard: Hashable { let name: String, hand: Bool }

@MainActor
extension OfficeStore {
    /// The others in my room who are talking or have a hand up; three at most.
    var heardNow: [OfficeHeard] {
        let me = myID(), here = walkers.values.filter { $0.person.room == myRoom && myRoom > 0 && $0.person.id != me }.sorted { $0.person.name < $1.person.name }
        return Array((here.filter(\.person.hand).map { OfficeHeard(name: $0.person.name, hand: true) } + here.filter { $0.person.talking && !$0.person.hand }.map { OfficeHeard(name: $0.person.name, hand: false) }).prefix(3))
    }
}

// MARK: - Table tennis

private struct OfficeTableBar: View {
    @EnvironmentObject private var game: TableTennisGame

    var body: some View {
        let both = game.a != nil && game.b != nil, inRoom = game.host?.isInRoom() == true
        // Mine on the left, as my end is nearest.
        let left = game.viewFromB ? game.b : game.a, right = game.viewFromB ? game.a : game.b
        if both {
            name(left!)
            Text("\(game.viewFromB ? game.scoreB : game.scoreA) : \(game.viewFromB ? game.scoreA : game.scoreB)").font(.system(size: 17, weight: .bold, design: .rounded).monospacedDigit()).foregroundStyle(.white).fixedSize()
            name(right!)
        }
        Text(status(both, inRoom)).font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.7)).lineLimit(1).fixedSize()
        if game.isPlayer {
            if game.phase == .over, both { OfficePill(title: "Play again", primary: true, action: game.playAgain) }
        } else {
            if inRoom, !both || game.vsComputer { OfficePill(title: "Play", primary: true, action: game.play) }
            if game.a == nil, game.b == nil {
                Menu("Computer") { ForEach(ComputerLevel.allCases) { level in Button(level.rawValue) { game.playComputer(level) } } }
                    .menuStyle(.button).buttonStyle(.bordered).fixedSize().help("Play the computer")
            }
        }
    }

    private func name(_ id: UUID) -> some View {
        HStack(spacing: 5) {
            Circle().fill(game.color(id)).frame(width: 9, height: 9)
            Text(game.name(id)).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white).lineLimit(1).fixedSize()
        }
    }

    private func status(_ both: Bool, _ inRoom: Bool) -> String {
        if game.phase == .over, let w = game.winner { return w == game.me ? "You win! 🏓" : "\(game.name(w)) wins!" }
        if !both { return game.isPlayer ? "Waiting for someone to join…" : game.a != nil ? "\(game.name(game.a!)) is waiting" : inRoom ? "Play a teammate" : "The call is connecting" }
        if !game.isPlayer { return "Watching" }
        if game.phase == .serving, let s = game.server { return s == game.me ? "Your serve: click" : "\(game.name(s)) serves" }
        return "Move the mouse, click to hit · first to \(Pong.winningScore)"
    }
}

/// The whole view plays: my bat goes where the pointer is, and a click anywhere hits.
private struct OfficeTableClose: View {
    @EnvironmentObject private var office: OfficeStore
    @EnvironmentObject private var games: GameStore
    let table: CGRect

    var body: some View {
        let game = games.tableTennis
        TimelineView(.animation) { _ in
            if let image = OfficeTableArt.close(game, player: office.nearPlayer(Date().timeIntervalSinceReferenceDate), Date()).image() {
                Image(decorative: image, scale: 1).interpolation(.none).resizable().frame(width: table.width, height: table.height).position(x: table.midX, y: table.midY)
            }
        }
        .contentShape(Rectangle())
        .onContinuousHover(coordinateSpace: .local) { phase in
            if case .active(let p) = phase {
                let k = OfficeTable.close.width / table.width
                game.pointer(at: OfficeTable.over(CGPoint(x: OfficeTable.close.minX + (p.x - table.minX) * k, y: OfficeTable.close.minY + (p.y - table.minY) * k), flipped: game.viewFromB))
            }
        }
        .onTapGesture { if game.isPlayer { game.swing() } else if game.a == nil || game.b == nil { office.screen = nil } }
        .accessibilityLabel("Table tennis table")
    }
}

/// The table in Room 2: from table points to the floor plan. Players see themselves at the near end.
enum OfficeTable {
    static let far = 139.0, near = 181.0, halfFar = 20.0, halfNear = 26.0, rise = 44.0
    static let middle = Double(OfficePlan.left(2) + 100)
    /// What the close-up picture covers: 104 × 118.
    static let close = CGRect(x: middle - 52, y: 100, width: 104, height: 118)

    static func half(_ y: Double) -> Double { halfFar + (y - far) * (halfNear - halfFar) / (near - far) }

    static func point(_ p: PongPoint, flipped: Bool) -> CGPoint {
        let along = flipped ? Pong.length - p.y : p.y, across = flipped ? -p.x : p.x
        let y = near - along * (near - far) / Pong.length
        return CGPoint(x: middle + across * 2 * half(y), y: y - p.z * rise)
    }
    /// The way back, for the pointer.
    static func over(_ q: CGPoint, flipped: Bool) -> PongPoint {
        let along = (near - q.y) / (near - far) * Pong.length, across = (q.x - middle) / (2 * half(min(near + 12, max(far - 12, q.y))))
        return flipped ? PongPoint(x: -across, y: Pong.length - along, z: 0) : PongPoint(x: across, y: along, z: 0)
    }
    /// Players stand a little to the left of their bat.
    static func feet(_ p: PongPoint, near isNear: Bool, flipped: Bool) -> CGPoint {
        let at = point(p, flipped: flipped)
        return CGPoint(x: min(middle + 33, max(middle - 33, at.x + (isNear ? -10 : 10))), y: isNear ? 211 : 134)
    }
}

@MainActor
enum OfficeTableArt {
    private static let line = 0x3e2a20, top = 0x2f7d5a, topLight = 0x3f9470, white = 0xf6f2e6

    private static func paint(_ m: Pixmap, _ k: Int, detailed: Bool) {
        // `k` pixels to one of the plan's; its left top corner is the close-up's.
        let o = OfficeTable.close, cx = Int((OfficeTable.middle - o.minX) * Double(k)), y0 = Int((OfficeTable.far - o.minY) * Double(k)), y1 = Int((OfficeTable.near - o.minY) * Double(k))
        func half(_ y: Int) -> Int { Int((OfficeTable.half(Double(y) / Double(k) + o.minY) * Double(k)).rounded()) }
        let e = detailed ? 2 : 1
        // Legs and the shade under it
        let wood = OfficeChristmas.isOn ? 0x8a5530 : 0xab8659, foot = y1 + 11 * k
        m.ellipse(cx, foot - k, half(y1) - 2 * k, 2 * k, 0x3a1a10)
        for side in [-1, 1] { let x = cx + side * (half(y1) - 5 * k) - (side > 0 ? 3 * k : 0); m.rect(x - e, y1, 3 * k + 2 * e, foot - y1 + e, line); m.rect(x, y1, 3 * k, foot - y1, wood); m.rect(x, y1, k, foot - y1, Pixmap.mix(wood, 0xffffff, 0.2)) }
        m.rect(cx - half(y1) - e, y1, half(y1) * 2 + 2 * e, 4 * k + e, line); m.rect(cx - half(y1), y1, half(y1) * 2, 4 * k, wood); m.rect(cx - half(y1), y1, half(y1) * 2, k, 0x24604a)
        if OfficeChristmas.isOn { for x in stride(from: cx - half(y1) + 2 * k, to: cx + half(y1) - 2 * k, by: 6 * k) { m.rect(x, y1 + 2 * k, 2 * k, k, OfficeCabin.red); m.rect(x + 3 * k, y1 + 2 * k, k, k, 0xe8b84a) } }
        // The top, its white edge and middle line
        m.rect(cx - half(y0) - e, y0 - e, half(y0) * 2 + 2 * e, e, line)
        for y in y0 ..< y1 {
            let h = half(y), edge = y < y0 + e || y >= y1 - e
            m.rect(cx - h - e, y, h * 2 + 2 * e, 1, line)
            m.rect(cx - h, y, h * 2, 1, edge ? white : Pixmap.mix(topLight, top, Double(y - y0) / Double(y1 - y0)))
            if !edge { m.rect(cx - h, y, e, 1, white); m.rect(cx + h - e, y, e, 1, white); m.rect(cx - (detailed ? 1 : 0), y, detailed ? 2 : 1, 1, white, 0.8) }
        }
        if detailed { for i in 0 ..< 3 { for y in y0 + 8 ..< y1 - 8 where y % 2 == 0 { m.rect(cx - half(y) + 24 + i * 46 + (y1 - y) / 4, y, 12, 1, 0xffffff, 0.05) } } }
    }

    private static func net(_ m: Pixmap, _ k: Int, detailed: Bool) {
        let o = OfficeTable.close, cx = Int((OfficeTable.middle - o.minX) * Double(k)), y = Int(((OfficeTable.near + OfficeTable.far) / 2 - o.minY) * Double(k))
        let h = Int((OfficeTable.half((OfficeTable.near + OfficeTable.far) / 2) + 2) * Double(k)), tall = Int(Pong.netHeight * OfficeTable.rise * Double(k))
        m.rect(cx - h, y, h * 2, detailed ? 3 : 1, 0x153a2b, 0.45)
        for yy in y - tall ..< y { for x in cx - h ..< cx + h where detailed ? (x % 4 == 0 || yy % 4 == 0) : (x + yy) % 2 == 0 { m.rect(x, yy, 1, 1, 0x1f2b2a) } }
        m.rect(cx - h, y - tall - (detailed ? 1 : 0), h * 2, detailed ? 4 : 1, 0xffffff)
        for x in [cx - h - k / 2, cx + h - k / 2] { m.rect(x, y - tall - k / 2, k, tall + k, 0x4a4648) }
    }

    /// The table as it stands in the room: the size of the close-up's area, one pixel to one.
    static let small: Pixmap = {
        let m = Pixmap(Int(OfficeTable.close.width), Int(OfficeTable.close.height))
        paint(m, 1, detailed: false); net(m, 1, detailed: false)
        return m
    }()
    /// With two bats and a ball on it, while nobody plays.
    static let resting: Pixmap = {
        let m = Pixmap(small.width, small.height), cx = m.width / 2
        m.copy(from: small)
        for (x, y, c) in [(cx - 15, 70, 0xc23a44), (cx + 7, 48, 0x35302f)] { m.ellipse(x, y, 3, 2, c); m.rect(x + 3, y, 4, 1, 0xd6a56a) }
        m.rect(cx + 2, 72, 2, 2, 0xffffff)
        return m
    }()

    private static let k = 4
    private static let bigTable: Pixmap = { let m = Pixmap(Int(OfficeTable.close.width) * k, Int(OfficeTable.close.height) * k); paint(m, k, detailed: true); return m }()

    /// A bat in someone's hand; `swing` 0 to 1 while they hit.
    private static func bat(_ m: Pixmap, _ x: Int, _ y: Int, _ r: Int, _ c: Int, near: Bool, swing: Double?) {
        let q = swing.map { sin($0 * .pi) } ?? 0, push = Int(q * Double(r) * 0.9), x = x - Int(q * Double(r) * 0.4), y = y + (near ? -push : push), wide = max(r / 2, r - Int(q * Double(r) * 0.35))
        for i in 0 ..< r + 3 { m.rect(x + r / 4 + i / 3 - r / 6, y + r - 3 + i, max(3, r / 3), 1, line); m.rect(x + r / 4 + i / 3 - r / 6 + 1, y + r - 3 + i, max(1, r / 3 - 2), 1, 0xe0b077) }
        m.ellipse(x, y, wide + 1, r + 1, line); m.ellipse(x, y, wide, r, c); m.ellipse(x - wide / 4, y - r / 4, wide / 2, r / 2, 0xffffff, 0.14)
    }

    /// Four times the detail, with the bats, the ball and whoever is at the near end.
    static func close(_ g: TableTennisGame, player: (picture: Pixmap, at: CGPoint)?, _ now: Date) -> Pixmap {
        let m = Pixmap(bigTable.width, bigTable.height), o = OfficeTable.close, flipped = g.viewFromB, both = g.a != nil && g.b != nil
        func at(_ p: PongPoint) -> (x: Int, y: Int) { let q = OfficeTable.point(p, flipped: flipped); return (Int(((q.x - o.minX) * Double(k)).rounded()), Int(((q.y - o.minY) * Double(k)).rounded())) }
        func swing(_ start: Date?) -> Double? { start.map { now.timeIntervalSince($0) / Pong.swingTime }.flatMap { $0 >= 0 && $0 < 1 ? $0 : nil } }
        let b = g.ballNow(now), live = both && (g.phase == .serving || g.phase == .playing), fromMe = flipped ? Pong.length - b.y : b.y
        let nearPos = flipped ? g.posB : g.posA, farPos = flipped ? g.posA : g.posB
        func ball() {
            guard live else { return }
            let r = fromMe > Pong.net ? 4 : 5, p = at(b)
            if abs(b.x) < 0.5, b.y > 0, b.y < Pong.length, b.z > -0.02 { let s = at(PongPoint(x: b.x, y: b.y, z: 0)); m.ellipse(s.x, s.y, r + 1, 2, 0x0d2a1f, 0.45) }
            m.ellipse(p.x, p.y - r, r + 1, r + 1, line); m.ellipse(p.x, p.y - r, r, r, 0xfff4d8); m.ellipse(p.x - 1, p.y - r - 1, r / 2, r / 2, 0xffffff)
        }
        if live, fromMe > Pong.length + 0.03 { ball() } // behind the table
        if both { let p = at(PongPoint(x: farPos.x, y: farPos.y, z: 0.16)); bat(m, p.x, p.y, 14, 0x35302f, near: false, swing: swing(flipped ? g.swingA : g.swingB)) }
        m.blit(bigTable, 0, 0)
        if fromMe > Pong.net, fromMe <= Pong.length + 0.03 { ball() }
        net(m, k, detailed: true)
        if let player { m.blit(player.picture.bigger(k), Int(player.at.x - o.minX) * k, Int(player.at.y - o.minY) * k) }
        if both { let p = at(PongPoint(x: nearPos.x, y: nearPos.y, z: 0.12)); bat(m, p.x, p.y, 19, 0xc23a44, near: true, swing: swing(flipped ? g.swingB : g.swingA)) }
        if fromMe <= Pong.net { ball() }
        if !both { // nobody plays yet
            bat(m, m.width / 2 - 56, 280, 13, 0xc23a44, near: true, swing: nil); bat(m, m.width / 2 + 36, 190, 11, 0x35302f, near: true, swing: nil)
            m.ellipse(m.width / 2 + 10, 292, 6, 5, line); m.ellipse(m.width / 2 + 10, 292, 5, 4, 0xfff4d8)
        }
        return m
    }

    /// The match as it looks from across the room.
    static func live(_ m: Pixmap, _ g: TableTennisGame, _ t: Double) {
        let cx = Int(OfficeTable.middle)
        guard g.a != nil, g.b != nil else { if g.a != nil || g.b != nil { OfficeGameArt.waiting(m, cx, 124, 0xffffff, t) }; return }
        OfficeGameArt.score(m, cx, 187, g.viewFromB ? g.scoreB : g.scoreA, g.viewFromB ? g.scoreA : g.scoreB)
        guard g.phase == .playing || g.phase == .serving else { return }
        let b = g.ballNow(Date()), at = OfficeTable.point(b, flipped: g.viewFromB), shade = OfficeTable.point(PongPoint(x: b.x, y: b.y, z: 0), flipped: g.viewFromB)
        if abs(b.x) < 0.5, b.y > 0, b.y < Pong.length { m.rect(Int(shade.x) - 1, Int(shade.y), 2, 1, 0x0d2a1f, 0.5) }
        m.rect(Int(at.x) - 1, Int(at.y) - 2, 2, 2, 0xffffff)
    }

    /// The small bat of someone at the table.
    static func smallBat(_ m: Pixmap, _ x: Int, _ y: Int, near: Bool, swing: Double?) {
        let q = swing.map { sin($0 * .pi) } ?? 0, bx = x + (near ? 10 : -10) - Int(q * 3) * (near ? 1 : -1), by = y - 14 - Int(q * 4)
        m.rect(bx - 1, by + 2, 2, 4, 0xd6a56a); m.ellipse(bx, by, 4, 4, line); m.ellipse(bx, by, 3, 3, near ? 0xc23a44 : 0x55504e)
    }
}

extension Pixmap {
    /// Every pixel `k` × `k`.
    func bigger(_ k: Int) -> Pixmap {
        let out = Pixmap(width * k, height * k)
        for y in 0 ..< height { for x in 0 ..< width where px[y * width + x] >> 24 != 0 {
            for yy in 0 ..< k { for xx in 0 ..< k { out.px[(y * k + yy) * out.width + x * k + xx] = px[y * width + x] } }
        } }
        return out
    }
}

// MARK: - The other games, close up

/// The coin on its cushion; tossed, it goes up out of view and comes down again.
private struct OfficeCoinClose: View {
    @EnvironmentObject private var games: GameStore
    /// How big one of the plan's pixels is here.
    let pixel: Double

    var body: some View {
        if let image = OfficeGameArt.standClose.image() {
            Image(decorative: image, scale: 1).interpolation(.none).resizable()
                .overlay(alignment: .top) {
                    let size = 12 * pixel
                    RealisticCoinView(toss: games.flipStartedAt == nil ? nil : CoinToss(heads: games.coinHeads), startedAt: games.flipStartedAt, size: size)
                        .frame(width: size * 2, height: size * 2.1)
                        // Its lower edge is on the cushion.
                        .position(x: 7 * pixel, y: 12 * pixel - size * 1.03)
                }
                .contentShape(Rectangle().inset(by: -14 * pixel))
                .onTapGesture { games.flipCoin() }
                .accessibilityLabel("Coin")
        }
    }
}

/// The machine in detail, the game running on its screen.
private struct OfficeArcadeClose: View {
    var body: some View {
        GeometryReader { geo in
            let k = geo.size.width / 160
            if let image = OfficeGameArt.arcadeClose.image() { Image(decorative: image, scale: 1).interpolation(.none).resizable() }
            OfficeArcadeGame().frame(width: 144 * k, height: 81.3 * k).position(x: 80 * k, y: 71 * k)
        }
    }
}

/// The table at a size to play at: click a column to drop a disc.
private struct OfficeFourTable: View {
    @EnvironmentObject private var office: OfficeStore
    @State private var column: Int?

    var body: some View {
        GeometryReader { geo in
            TimelineView(.animation) { context in
                let g = office.four, may = office.myFourSide == g.turn && !g.isOver && office.fourSeat(0) != nil && office.fourSeat(1) != nil
                if let image = OfficeGameArt.fourClose(g, hover: may ? column : nil, age: office.clock.timeIntervalSinceReferenceDate - office.play.fourSince, context.date.timeIntervalSinceReferenceDate).image() {
                    Image(decorative: image, scale: 1).interpolation(.none).resizable()
                }
            }
            .contentShape(Rectangle())
            .onContinuousHover(coordinateSpace: .local) { phase in
                if case .active(let p) = phase { column = Self.column(p.x / geo.size.width) } else { column = nil }
            }
            .onTapGesture(coordinateSpace: .local) { p in if let c = Self.column(p.x / geo.size.width) { office.dropFour(c) } }
        }
        .accessibilityLabel("Four in a row board")
    }
    static func column(_ part: Double) -> Int? { let c = Int(((part * 184 - 8) / 24).rounded(.down)); return (0 ..< FourGame.columns).contains(c) ? c : nil }
}

private struct OfficeDartboard: View {
    @EnvironmentObject private var office: OfficeStore
    @State private var pointer: CGPoint?

    var body: some View {
        GeometryReader { geo in
            let R = geo.size.width * 68 / 192, middle = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
            TimelineView(.animation) { context in
                let t = context.date.timeIntervalSinceReferenceDate
                ZStack {
                    if let image = OfficeGameArt.dartsClose.image() { Image(decorative: image, scale: 1).interpolation(.none).resizable() }
                    Canvas { canvas, _ in OfficeGameArt.darts(canvas, office.play.darts, aim: aim(t), middle: middle, radius: R, t) }
                }
            }
            .contentShape(Rectangle())
            .onContinuousHover(coordinateSpace: .local) { phase in
                if case .active(let p) = phase { pointer = CGPoint(x: (p.x - middle.x) / R, y: (p.y - middle.y) / R) } else { pointer = nil }
            }
            .onTapGesture { if let a = aim(Date().timeIntervalSinceReferenceDate) { office.throwDart(a.x, a.y) } }
        }
        .accessibilityLabel("Dartboard")
    }
    /// The hand sways round the pointer.
    private func aim(_ t: Double) -> CGPoint? {
        let s = DartsRound.sway(t)
        return pointer.map { CGPoint(x: $0.x + s.x, y: $0.y + s.y) }
    }
}

/// The board, to draw on.
struct OfficeBoardSurface: View {
    @EnvironmentObject private var office: OfficeStore
    let room: Int, colour: Int?

    var body: some View {
        GeometryReader { geo in
            let sx = geo.size.width / Double(OfficeBoard.width), sy = geo.size.height / Double(OfficeBoard.height)
            // The lines aren't published, so look at them all the time, like every other close-up.
            TimelineView(.animation) { _ in
                let lines = office.play.boards[room].ordered
                Canvas { canvas, _ in
                    for line in lines {
                        var path = Path()
                        for i in stride(from: 0, to: line.p.count, by: 2) {
                            let p = CGPoint(x: Double(line.p[i]) * sx, y: Double(line.p[i + 1]) * sy)
                            if i == 0 { path.move(to: p); if line.p.count == 2 { path.addLine(to: CGPoint(x: p.x + 0.1, y: p.y)) } } else { path.addLine(to: p) }
                        }
                        canvas.stroke(path, with: .color(Self.shade(OfficeBoard.colours[line.c])), style: StrokeStyle(lineWidth: max(2, 6 * sx), lineCap: .round, lineJoin: .round))
                    }
                }
            }
            .background(Self.shade(0x151a30))
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .local)
                .onChanged { v in
                    let x = Int(v.location.x / sx), y = Int(v.location.y / sy)
                    if let colour { office.draw(room, x, y, colour: colour) } else { office.rub(room, x, y) }
                }
                .onEnded { _ in office.endLine() })
            .accessibilityLabel("Whiteboard")
        }
        .onDisappear { office.endLine() }
    }

    static func shade(_ c: Int) -> Color { Color(red: Double((c >> 16) & 255) / 255, green: Double((c >> 8) & 255) / 255, blue: Double(c & 255) / 255) }
}

/// Rooftop Run.
struct OfficeArcadeGame: View {
    @EnvironmentObject private var office: OfficeStore

    var body: some View {
        TimelineView(.animation) { context in
            let t = context.date.timeIntervalSinceReferenceDate, run = office.play.run
            ZStack {
                if let image = run.picture(look, t).image() { Image(decorative: image, scale: 1).interpolation(.none).resizable() }
                VStack {
                    HStack {
                        Text("\(run.score)").font(.system(size: 20, weight: .bold, design: .rounded).monospacedDigit()).foregroundStyle(.white)
                        Spacer()
                        Label("\(run.stars)", systemImage: "star.fill").font(.system(size: 13, weight: .bold, design: .rounded)).foregroundStyle(.yellow)
                    }
                    Spacer()
                }
                .padding(10)
                if run.phase != .running {
                    VStack(spacing: 5) {
                        Text(run.phase == .ready ? "Jump from roof to roof" : office.play.beatBest ? "New team best: \(run.score)!" : "You got \(run.score)").font(.system(size: 17, weight: .bold, design: .rounded))
                        Text(run.phase == .ready ? "Click or press space, hold to jump higher" : "Click or press space to play again").font(.system(size: 11, weight: .medium)).opacity(0.75)
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16).padding(.vertical, 11)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Color.black.opacity(0.75)))
                }
            }
            .onChange(of: context.date) { _, now in office.arcadeStep(now.timeIntervalSinceReferenceDate) }
        }
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { _ in if !office.play.arcadeHeld { office.play.arcadeHeld = true; office.arcadePress() } }
            .onEnded { _ in office.play.arcadeHeld = false; office.play.run.release() })
        .accessibilityLabel("Rooftop Run game")
    }

    private var look: OfficeLook {
        office.myID().flatMap { office.walkers[$0] }.map { OfficeLook(id: $0.person.id, shirt: $0.person.shirt) } ?? OfficeLook(id: UUID(), shirt: 0xff5c8a)
    }
}

// MARK: - Finer pictures for the pop-ups

extension OfficeGameArt {
    static let discs = [0xd9623f, 0xf4d68a]

    /// The four in a row table at four times the detail, with the disc that's falling and the one in my hand.
    static func fourClose(_ g: FourGame, hover: Int?, age: Double, _ t: Double) -> Pixmap {
        let m = Pixmap(184, 208), wood = 0xd6b588, top = 32
        func at(_ c: Int, _ r: Int) -> (x: Int, y: Int) { (8 + c * 24 + 12, top + 10 + (FourGame.rows - 1 - r) * 21 + 9) }
        func disc(_ x: Int, _ y: Int, _ side: Int, _ alpha: Double = 1) {
            m.ellipse(x, y, 9, 9, discs[side], alpha); m.ellipse(x, y, 6, 6, Pixmap.mix(discs[side], 0x401020, 0.2), alpha); m.ellipse(x, y, 5, 5, discs[side], alpha)
        }
        for x in [12, 152] { m.rect(x, top + 118, 20, 50, 0x5c4a3c); m.rect(x + 2, top + 118, 16, 48, 0xab8659); m.rect(x - 8, top + 160, 36, 14, 0x5c4a3c); m.rect(x - 6, top + 162, 32, 10, 0xab8659) }
        m.soft(0, top, 184, 148, 0x5c4a3c); m.soft(2, top + 2, 180, 144, wood); m.rect(6, top + 3, 172, 3, 0xebd4ae); m.rect(3, top + 136, 178, 9, 0xab8659)
        for c in 0 ..< FourGame.columns { for r in 0 ..< FourGame.rows { let p = at(c, r); m.ellipse(p.x, p.y, 10, 10, 0xab8659); m.ellipse(p.x, p.y, 9, 9, 0x4a3a2e) } }
        for c in 0 ..< FourGame.columns { for r in g.stacks[c].indices {
            let p = at(c, r)
            if c == g.moves.last, r == g.stacks[c].count - 1 {
                let y = 16 + 620 * age * age
                if y < Double(p.y) {
                    // On its way down: seen through the holes.
                    if y < Double(top) { disc(p.x, Int(y), g.stacks[c][r]) } else if let hole = (0 ..< FourGame.rows).min(by: { abs(Double(at(c, $0).y) - y) < abs(Double(at(c, $1).y) - y) }) { disc(p.x, at(c, hole).y, g.stacks[c][r]) }
                    continue
                }
            }
            disc(p.x, p.y, g.stacks[c][r])
        } }
        if age > 0.5 { for s in g.line where Int(t * 4) % 2 == 0 { let p = at(s.c, s.r); m.ellipse(p.x, p.y, 9, 9, 0xffffff); m.ellipse(p.x, p.y, 6, 6, discs[g.stacks[s.c][s.r]]) } }
        if let hover, g.stacks[hover].count < FourGame.rows { disc(at(hover, 0).x, 16 + Int((2 * sin(t * 5)).rounded()), g.turn) }
        return m
    }

    /// The dartboard at four times the detail, with its numbers.
    static let dartsClose: Pixmap = {
        let m = Pixmap(192, 192), c = 95.5, R = 68.0
        m.ellipse(96, 96, 95, 95, 0x2a1a24); m.ellipse(96, 96, 92, 92, 0xebd4ae); m.ellipse(96, 96, 86, 86, 0x4a433d)
        for y in 20 ..< 172 { for x in 20 ..< 172 {
            let dx = (Double(x) - c) / R, dy = (Double(y) - c) / R, r = hypot(dx, dy)
            guard r <= 1 else { continue }
            let turn = (atan2(dx, -dy) / (2 * .pi) + 1.025).truncatingRemainder(dividingBy: 1), odd = Int(turn * 20) % 2 == 0
            let colour: Int
            if r <= DartsRound.bull { colour = 0xb5524a } else if r <= DartsRound.outerBull { colour = 0x6c8562 }
            else if DartsRound.triple.contains(r) || DartsRound.double.contains(r) { colour = odd ? 0xb5524a : 0x6c8562 }
            else { colour = odd ? 0x3a3440 : 0xf2e6c8 }
            m.rect(x, y, 1, 1, colour)
        } }
        for (i, n) in DartsRound.numbers.enumerated() {
            let a = Double(i) / 20 * 2 * .pi, s = "\(n)"
            m.text(s, Int((c + sin(a) * 77).rounded()) - (s.count * 4 - 1) / 2, Int((c - cos(a) * 77).rounded()) - 2, 0xffffff)
        }
        return m
    }()

    /// The darts in it, and my aim.
    static func darts(_ canvas: GraphicsContext, _ round: DartsRound, aim: CGPoint?, middle c: CGPoint, radius R: Double, _ t: Double) {
        for d in round.darts {
            let q = min(1, max(0, (t - d.at) / DartsRound.flight)), big = (1 + (1 - q) * 2.2) * R / 176
            let p = CGPoint(x: c.x + d.x * R, y: c.y + d.y * R + ((1 - q) * 150 - sin(.pi * q) * 26) * R / 176)
            var dart = Path(); dart.move(to: p); dart.addLine(to: CGPoint(x: p.x + 14 * big, y: p.y + 21 * big))
            canvas.stroke(dart, with: .color(Color(red: 0.12, green: 0.1, blue: 0.2)), style: StrokeStyle(lineWidth: 8 * big, lineCap: .round))
            canvas.stroke(dart, with: .color(Color(red: 0.85, green: 0.88, blue: 0.95)), style: StrokeStyle(lineWidth: 4.5 * big, lineCap: .round))
            var tail = Path(); tail.move(to: CGPoint(x: p.x + 13 * big, y: p.y + 19 * big)); tail.addLine(to: CGPoint(x: p.x + 30 * big, y: p.y + 28 * big)); tail.addLine(to: CGPoint(x: p.x + 20 * big, y: p.y + 40 * big)); tail.closeSubpath()
            canvas.fill(tail, with: .color(Color(red: 1, green: 0.55, blue: 0.2))); canvas.stroke(tail, with: .color(Color(red: 0.12, green: 0.1, blue: 0.2)), lineWidth: 1.5)
        }
        if let aim, round.darts.count < 3 {
            let p = CGPoint(x: c.x + aim.x * R, y: c.y + aim.y * R), ring = Path(ellipseIn: CGRect(x: p.x - 11, y: p.y - 11, width: 22, height: 22))
            canvas.stroke(ring, with: .color(.black.opacity(0.7)), lineWidth: 5.5); canvas.stroke(ring, with: .color(.yellow), lineWidth: 2.5)
            canvas.fill(Path(ellipseIn: CGRect(x: p.x - 2.5, y: p.y - 2.5, width: 5, height: 5)), with: .color(.yellow))
        }
    }

    /// The coin's stand at four times the detail: 56 × 112.
    static let standClose: Pixmap = {
        let m = Pixmap(56, 112), wood = OfficeChristmas.isOn ? 0x9a5f38 : 0xab8659, light = Pixmap.mix(wood, 0xffffff, 0.3)
        let cloth = OfficeChristmas.isOn ? 0xa8323a : 0x6c8562, clothLight = Pixmap.mix(cloth, 0xffffff, 0.28)
        m.rect(21, 58, 14, 40, wood); m.rect(22, 58, 3, 40, light); m.ellipse(28, 74, 10, 5, wood); m.ellipse(26, 72, 5, 2, light); m.rect(18, 90, 20, 5, wood)
        m.soft(6, 95, 44, 13, Pixmap.mix(wood, 0x201008, 0.25)); m.rect(8, 96, 40, 2, light)
        m.soft(3, 40, 50, 20, cloth); m.ellipse(28, 45, 24, 6, clothLight); m.ellipse(28, 46, 19, 4, Pixmap.mix(cloth, 0x200810, 0.2))
        m.rect(3, 54, 50, 2, 0xe8b84a); for x in stride(from: 5, to: 52, by: 5) { m.rect(x, 56, 2, 5, 0xe8b84a) }
        return m.outlined(0x3e2a20)
    }()

    /// The arcade machine at four times the detail: 160 × 160, with a dark hole for the game.
    static let arcadeClose: Pixmap = {
        let m = Pixmap(160, 160), wood = 0xd6b588, dark = 0x4a433d, trim = OfficeChristmas.isOn ? OfficeCabin.red : 0xcc8765, other = OfficeChristmas.isOn ? OfficeCabin.green : 0x93ab87
        m.soft(3, 3, 154, 153, wood); m.rect(4, 4, 5, 150, 0xebd4ae); m.rect(150, 4, 5, 150, 0xab8659)
        m.soft(6, 6, 148, 20, dark); m.rect(8, 8, 144, 16, 0x22284a)
        for (i, ch) in "ROOFTOP RUN".enumerated() { let one = Pixmap(4, 5); one.text(String(ch), 0, 0, [0xffd84d, 0xff8fae, 0x7fe0c0][i % 3]); m.blit(one.bigger(2), 37 + i * 8, 11) }
        for i in 0 ..< 4 { m.rect(14 + i * 5, 15, 3, 3, [0xff5c8a, 0xffd84d][i % 2]); m.rect(128 + i * 5, 15, 3, 3, [0xffd84d, 0xff5c8a][i % 2]) }
        m.rect(6, 28, 148, 86, 0x1c1a22); m.rect(6, 28, 148, 2, 0x5f574f)
        m.rect(3, 115, 154, 22, trim); m.rect(3, 115, 154, 3, Pixmap.mix(trim, 0xffffff, 0.35)); m.rect(3, 134, 154, 3, Pixmap.mix(trim, 0x200810, 0.35))
        m.ellipse(34, 128, 10, 4, 0x35302f); m.rect(32, 112, 4, 15, 0xc4cbe0); m.ellipse(34, 110, 6, 6, 0x3e2a20); m.ellipse(34, 110, 5, 5, 0xffd84d); m.rect(31, 107, 2, 2, 0xffffff)
        for (x, c) in [(104, other), (124, 0xffd84d)] { m.ellipse(x, 126, 8, 5, 0x3e2a20); m.ellipse(x, 124, 7, 4, c); m.ellipse(x - 2, 123, 2, 1, 0xffffff) }
        m.rect(60, 142, 40, 12, 0xab8659); m.rect(74, 145, 12, 6, dark); m.rect(79, 146, 2, 4, 0xe8b84a)
        return m.outlined(0x3e2a20)
    }()
}
