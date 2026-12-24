import AppKit
import SwiftUI

// Games and boards open in a small pop-up right beside the thing itself, over the
// office. The rest of the office stays in view and goes on; a click beside the pop-up,
// Esc or walking off closes it.

/// The court in the snow: from court points to the floor plan. Players see themselves at the near end.
enum OfficeCourt {
    static let far = 272.0, near = 356.0, rise = 60.0

    static func point(_ p: CourtPoint, flipped: Bool) -> CGPoint {
        let along = flipped ? Court.length - p.y : p.y, across = flipped ? -p.x : p.x
        let y = near - along * (near - far) / Court.length
        return CGPoint(x: 280 + across * 2 * half(y), y: y - p.z * rise)
    }
    private static func half(_ y: Double) -> Double { 42 + (y - far) * 20 / 86 }
}

@MainActor
extension OfficeStore {
    /// In the middle of something a stray click or key mustn't end.
    var isBusyPlaying: Bool { isPlayingGame || (screen == .arcade && play.run.phase == .running) }

    /// A key while a pop-up is open; false if it means nothing here.
    func popupKey(_ code: UInt16, down: Bool, again: Bool, walk: Direction?) -> Bool {
        guard let screen else { return false }
        if code == 53 { if down { self.screen = nil }; return true }
        if screen == .arcade, [49, 126, 13].contains(code) {
            if !down { play.run.release() } else if !again { arcadePress() }
            return true
        }
        if case .game(.coin, _) = screen, code == 49 { if down, !again { games?.flipCoin() }; return true }
        guard let walk else { return false }
        if down {
            // Walking off, unless that would spoil a game.
            if isBusyPlaying { return true }
            self.screen = nil
        }
        key(walk, down: down)
        return true
    }

    // MARK: On the court

    /// Someone playing tennis, where they are on the court; nil if they aren't.
    func onCourt(_ w: Walker, _ t: Double) -> Walker? {
        guard myRoom == 3, w.person.room == 3, w.path.isEmpty, let g = games?.tennis, let a = g.a, let b = g.b, w.person.id == a || w.person.id == b else { return nil }
        let isA = w.person.id == a
        var out = w
        out.position = OfficeCourt.point(isA ? g.posA : g.posB, flipped: g.viewFromB)
        out.sits = false
        out.isWalking = Date().timeIntervalSince(g.lastMoved(w.person.id)) < 0.12
        out.walked = t * 70
        out.facing = isA != g.viewFromB ? .up : .down
        return out
    }

    /// The computer, while it plays someone here.
    func computerPlayer(_ t: Double) -> Walker? {
        guard let g = games?.tennis, g.vsComputer else { return nil }
        let person = OfficePerson(id: Court.computer, name: "Computer", shirt: 0xc3c9d6, room: 3)
        return onCourt(Walker(person: person, position: .zero, goal: .zero), t)
    }
}

// MARK: - The pop-up

struct OfficeScreenView: View {
    @EnvironmentObject private var office: OfficeStore

    var body: some View {
        GeometryReader { geo in
            if let screen = office.screen {
                let size = Self.size(screen), at = Self.place(screen, size, in: geo.size)
                OfficePopup(screen: screen)
                    .frame(width: size.width, height: size.height)
                    .position(x: at.midX, y: at.midY)
                    .id("\(screen)")
                    .transition(.scale(scale: 0.9).combined(with: .opacity))
            }
        }
        .animation(.easeOut(duration: 0.15), value: office.screen)
    }

    static func size(_ screen: OfficeScreen) -> CGSize {
        switch screen {
        case .board: CGSize(width: 444, height: 306)
        case .arcade: CGSize(width: 414, height: 266)
        case .game(.coin, _): CGSize(width: 224, height: 268)
        case .game(.four, _): CGSize(width: 252, height: 334)
        case .game(.darts, _): CGSize(width: 306, height: 354)
        case .game(.tennis, _): CGSize(width: 372, height: 368)
        }
    }

    /// What it's about, on the floor plan.
    static func thing(_ screen: OfficeScreen) -> CGRect {
        switch screen {
        case .board(let room): let b = OfficePlan.board(room); return CGRect(x: b.x - 3, y: b.y - 3, width: b.w + 6, height: b.h + 6)
        case .arcade: return CGRect(x: OfficePlan.left(2) + 74, y: 58, width: 40, height: 40)
        case .game(.coin, let room): return CGRect(x: OfficePlan.left(room) + 48, y: 198, width: 40, height: 34)
        case .game(.four, let room): return CGRect(x: OfficePlan.left(room) + 48, y: 188, width: 82, height: 44)
        case .game(.darts, let room): return CGRect(x: OfficePlan.left(room) + 20, y: 9, width: 48, height: 48)
        case .game(.tennis, _): return CGRect(x: 222, y: 270, width: 116, height: 92)
        }
    }

    /// Right beside it, on the side with more space, and always wholly in the picture.
    static func place(_ screen: OfficeScreen, _ size: CGSize, in area: CGSize) -> CGRect {
        let s = area.width / Double(IslandScenery.width), r = thing(screen), gap = 8.0
        let left = (r.minX + Double(IslandScenery.left)) * s, right = (r.maxX + Double(IslandScenery.left)) * s, middle = (r.midY + Double(IslandScenery.top)) * s
        let x = area.width - right > left ? right + gap : left - gap - size.width
        return CGRect(x: max(gap, min(area.width - size.width - gap, x)), y: max(gap, min(area.height - size.height - gap, middle - size.height / 2)), width: size.width, height: size.height)
    }
}

private struct OfficePopup: View {
    let screen: OfficeScreen
    @EnvironmentObject private var office: OfficeStore
    @EnvironmentObject private var games: GameStore
    /// The pen on the board; nil is the rubber.
    @State private var pen: Int? = 0
    @State private var sureToWipe = false

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                title(name)
                Spacer(minLength: 4)
                if case .board(let room) = screen { tools(room) }
                if screen == .arcade { quiet(best(office.arcadeBest)) }
                if case .game(.darts, _) = screen { quiet(best(office.dartsBest)) }
                round("xmark", office.isPlayingGame ? "Leave the game (Esc)" : "Close (Esc)", on: false) { office.screen = nil }
            }
            .frame(height: 24)
            switch screen {
            case .board(let room): OfficeBoardSurface(room: room, colour: pen).clipShape(RoundedRectangle(cornerRadius: 8))
            case .arcade: OfficeArcadeGame().clipShape(RoundedRectangle(cornerRadius: 8))
            case .game(.coin, _): coin
            case .game(.four, _): OfficeFourTable(); fourPlayers
            case .game(.darts, _): OfficeDartboard(); title(dartsScore)
            case .game(.tennis, _): OfficeTennisPopup().environmentObject(games.tennis)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color(white: 0.05)))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(0.22)))
        .shadow(color: .black.opacity(0.5), radius: 14, y: 5)
        .contentShape(Rectangle())
        .onTapGesture {}
    }

    private var name: String {
        switch screen {
        case .board: "Whiteboard"
        case .arcade: "Rooftop Run"
        case .game(let game, _): game.title
        }
    }

    private var coin: some View {
        VStack(spacing: 8) {
            RealisticCoinView(toss: games.flipStartedAt == nil ? nil : CoinToss(heads: games.coinHeads), startedAt: games.flipStartedAt, size: 76)
                .frame(maxWidth: .infinity).frame(height: 158)
                .contentShape(Rectangle()).onTapGesture { games.flipCoin() }
            title(games.flipBy.map { games.flipLanded ? "\($0) flipped: \(games.coinHeads ? "Heads" : "Tails")" : "\($0) flipped…" } ?? "Heads or tails?")
            HStack { OfficePill(title: "Flip", primary: true) { games.flipCoin() } }
        }
    }

    private func title(_ s: String) -> some View { Text(s).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white).lineLimit(1) }
    private func quiet(_ s: String) -> some View { Text(s).font(.system(size: 11)).foregroundStyle(.white.opacity(0.6)).lineLimit(1) }
    private func best(_ b: (score: Int, name: String?)?) -> String { b.map { "Team best: \($0.score)" + ($0.name.map { " by \($0)" } ?? "") } ?? "No team best yet" }

    @ViewBuilder private func tools(_ room: Int) -> some View {
        ForEach(OfficeBoard.colours.indices, id: \.self) { i in
            let name = ["White", "Yellow", "Pink", "Green", "Blue"][i] + " pen"
            Button { pen = i } label: {
                Circle().fill(OfficeBoardSurface.shade(OfficeBoard.colours[i])).frame(width: 16, height: 16).padding(4)
                    .overlay(Circle().strokeBorder(Color.white.opacity(pen == i ? 0.9 : 0), lineWidth: 2)).contentShape(Circle())
            }
            .buttonStyle(.plain).accessibilityLabel(name).help(name)
        }
        round("eraser.fill", "Rub out a line", on: pen == nil) { pen = nil }
        round("trash.fill", "Wipe the whole board", on: false) { sureToWipe = true }
            .confirmationDialog("Wipe the whole board for everyone?", isPresented: $sureToWipe) {
                Button("Wipe Board", role: .destructive) { office.wipe(room) }
            }
    }

    // MARK: Four in a row

    private var fourPlayers: some View {
        let g = office.four, mine = office.myFourSide
        return VStack(spacing: 6) {
            HStack { player(0); Spacer(); player(1) }
            HStack {
                title(status(g, mine))
                Spacer()
                if mine != nil, g.isOver { OfficePill(title: "Play again", primary: true) { office.newFour() } }
                else if mine == nil, office.fourSeat(0) == nil || office.fourSeat(1) == nil { OfficePill(title: "Play", primary: true) { office.sitAtFour() } }
            }
            .frame(height: 28)
        }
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
                .frame(width: 26, height: 26).background(Circle().fill(Color.white.opacity(on ? 0.9 : 0.14))).contentShape(Circle())
        }
        .buttonStyle(.plain).help(help).accessibilityLabel(help)
    }
}

private struct OfficeTennisPopup: View {
    @EnvironmentObject private var tennis: TennisGame

    var body: some View {
        let both = tennis.a != nil && tennis.b != nil, inRoom = tennis.host?.isInRoom() == true
        VStack(spacing: 8) {
            HStack {
                // Mine on the left, as my end is nearest.
                name(tennis.viewFromB ? tennis.b : tennis.a); Spacer(); name(tennis.viewFromB ? tennis.a : tennis.b)
            }
            .frame(height: 16)
            OfficeTennisCourt()
            HStack(spacing: 6) {
                Text(status(both, inRoom)).font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.75)).lineLimit(1)
                Spacer(minLength: 0)
                if tennis.isPlayer {
                    if tennis.phase == .over, both { OfficePill(title: "Play again", primary: true, action: tennis.playAgain) }
                } else {
                    if inRoom, !both || tennis.vsComputer { OfficePill(title: "Play", primary: true, action: tennis.play) }
                    if tennis.a == nil, tennis.b == nil {
                        Menu("Computer") { ForEach(ComputerLevel.allCases) { level in Button(level.rawValue) { tennis.playComputer(level) } } }
                            .menuStyle(.button).buttonStyle(.bordered).fixedSize().help("Play the computer")
                    }
                }
            }
            .frame(height: 28)
        }
    }

    private func name(_ id: UUID?) -> some View {
        HStack(spacing: 5) {
            if let id {
                Circle().fill(tennis.color(id)).frame(width: 8, height: 8)
                Text(tennis.name(id)).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
            } else { Text("Empty seat").font(.system(size: 12)).foregroundStyle(.white.opacity(0.4)) }
        }
    }

    private func status(_ both: Bool, _ inRoom: Bool) -> String {
        if tennis.phase == .over, let w = tennis.winner { return w == tennis.me ? "You win! 🎾" : "\(tennis.name(w)) wins!" }
        if !both { return tennis.isPlayer ? "Waiting for someone to join…" : tennis.a != nil ? "\(tennis.name(tennis.a!)) is waiting" : inRoom ? "Play a teammate" : "The call is connecting" }
        if !tennis.isPlayer { return "Watching" }
        if tennis.phase == .serving, tennis.server == tennis.me { return "Your serve: click to serve" }
        return "Click: shot · right click: lob · first to \(Court.winningScore)"
    }
}

private struct OfficeTennisCourt: View {
    @EnvironmentObject private var tennis: TennisGame

    var body: some View {
        GeometryReader { geo in
            TimelineView(.animation) { context in
                if let image = PixelTennis.render(tennis, now: context.date) { Image(decorative: image, scale: 1).interpolation(.none).resizable() }
            }
            .contentShape(Rectangle())
            .onContinuousHover(coordinateSpace: .local) { phase in
                if case .active(let p) = phase {
                    let q = CGPoint(x: p.x / geo.size.width * Double(PixelTennis.width), y: p.y / geo.size.height * Double(PixelTennis.height))
                    tennis.pointer(at: CourtProjection(size: CGSize(width: PixelTennis.width, height: PixelTennis.height), flipped: tennis.viewFromB).ground(q))
                }
            }
            .onTapGesture { tennis.swing(lob: NSEvent.modifierFlags.contains(.shift)) }
        }
        .aspectRatio(Double(PixelTennis.width) / Double(PixelTennis.height), contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .accessibilityLabel("Tennis court")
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
        .aspectRatio(184.0 / 182, contentMode: .fit)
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
        .aspectRatio(1, contentMode: .fit)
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
            Canvas { canvas, _ in
                for line in office.play.boards[room].ordered {
                    var path = Path()
                    for i in stride(from: 0, to: line.p.count, by: 2) {
                        let p = CGPoint(x: Double(line.p[i]) * sx, y: Double(line.p[i + 1]) * sy)
                        if i == 0 { path.move(to: p); if line.p.count == 2 { path.addLine(to: CGPoint(x: p.x + 0.1, y: p.y)) } } else { path.addLine(to: p) }
                    }
                    canvas.stroke(path, with: .color(Self.shade(OfficeBoard.colours[line.c])), style: StrokeStyle(lineWidth: max(2, 6 * sx), lineCap: .round, lineJoin: .round))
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
    static let discs = [0xf2543d, 0xffc53d]

    /// The four in a row table at four times the detail, with the disc that's falling and the one in my hand.
    static func fourClose(_ g: FourGame, hover: Int?, age: Double, _ t: Double) -> Pixmap {
        let m = Pixmap(184, 182), blue = 0x2f55d4, top = 32
        func at(_ c: Int, _ r: Int) -> (x: Int, y: Int) { (8 + c * 24 + 12, top + 10 + (FourGame.rows - 1 - r) * 21 + 9) }
        func disc(_ x: Int, _ y: Int, _ side: Int, _ alpha: Double = 1) {
            m.ellipse(x, y, 9, 9, discs[side], alpha); m.ellipse(x, y, 6, 6, Pixmap.mix(discs[side], 0x401020, 0.2), alpha); m.ellipse(x, y, 5, 5, discs[side], alpha)
        }
        for x in [12, 152] { m.rect(x, top + 118, 20, 50, 0x1c1a3a); m.rect(x + 2, top + 118, 16, 48, 0xffc53d); m.rect(x - 8, top + 160, 36, 14, 0x1c1a3a); m.rect(x - 6, top + 162, 32, 10, 0xffc53d) }
        m.soft(0, top, 184, 148, 0x1c1a3a); m.soft(2, top + 2, 180, 144, blue); m.rect(6, top + 3, 172, 3, 0x7fa6ff); m.rect(3, top + 136, 178, 9, 0x20409f)
        for c in 0 ..< FourGame.columns { for r in 0 ..< FourGame.rows { let p = at(c, r); m.ellipse(p.x, p.y, 10, 10, 0x20409f); m.ellipse(p.x, p.y, 9, 9, 0x111c4a) } }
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
        m.ellipse(96, 96, 95, 95, 0x2a1a24); m.ellipse(96, 96, 92, 92, 0xffc53d); m.ellipse(96, 96, 86, 86, 0x1c1a3a)
        for y in 20 ..< 172 { for x in 20 ..< 172 {
            let dx = (Double(x) - c) / R, dy = (Double(y) - c) / R, r = hypot(dx, dy)
            guard r <= 1 else { continue }
            let turn = (atan2(dx, -dy) / (2 * .pi) + 1.025).truncatingRemainder(dividingBy: 1), odd = Int(turn * 20) % 2 == 0
            let colour: Int
            if r <= DartsRound.bull { colour = 0xe0404a } else if r <= DartsRound.outerBull { colour = 0x3f9c60 }
            else if DartsRound.triple.contains(r) || DartsRound.double.contains(r) { colour = odd ? 0xe0404a : 0x3f9c60 }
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

    /// The racket of someone on the court: at rest, drawn back, hitting, following through.
    static func racket(_ m: Pixmap, _ x: Int, _ y: Int, side: Int, swing: Double?) {
        let hand = (x: x + side * 8, y: y - 11), head: (x: Int, y: Int)
        switch swing {
        case .some(let q) where q < 0.3: head = (hand.x + side * 2, hand.y - 11)
        case .some(let q) where q < 0.6: head = (hand.x + side * 10, hand.y - 1)
        case .some: head = (hand.x - side * 14, hand.y - 6)
        case nil: head = (hand.x + side * 4, hand.y - 8)
        }
        for i in 0 ... 6 { m.rect(hand.x + (head.x - hand.x) * i / 8, hand.y + (head.y - hand.y) * i / 8, 2, 2, 0x8a5a34) }
        m.ellipse(head.x, head.y, 5, 5, 0x1c1a3a); m.ellipse(head.x, head.y, 4, 4, 0xffc53d); m.ellipse(head.x, head.y, 3, 3, 0xe8f4ff)
        for i in -2 ... 2 where i % 2 == 0 { m.rect(head.x + i, head.y - 2, 1, 5, 0x9ab0d0) }
    }
}
