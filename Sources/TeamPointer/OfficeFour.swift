import SwiftUI

// Four in a row at the table in Room 1: two play, anyone in the office can watch. The two
// seats and the moves are shared records, so someone who comes later sees the game as it
// stands. Only the player whose turn it is may add a move.

/// The moves so far, as shared: who began (0 or 1), then the column of every disc.
struct FourGame: Equatable {
    static let columns = 7, rows = 6
    var starter = 0, moves: [Int] = []
    /// By column from the left, then row from the bottom: 0 or 1, whose disc it is.
    private(set) var stacks = [[Int]](repeating: [], count: columns)
    /// The four (or more) in a row, once there are.
    private(set) var line: [(c: Int, r: Int)] = []

    static func == (a: FourGame, b: FourGame) -> Bool { a.starter == b.starter && a.moves == b.moves }

    init(starter: Int = 0) { self.starter = starter }
    init?(_ v: [Double]) {
        guard let first = v.first, first == 0 || first == 1, v.count <= 1 + Self.columns * Self.rows, v.allSatisfy({ $0 >= 0 && $0 < Double(Self.columns) && $0 == $0.rounded() }) else { return nil }
        self.init(starter: Int(first))
        for c in v.dropFirst() { guard drop(Int(c)) else { return nil } }
    }
    var shared: [Double] { [Double(starter)] + moves.map(Double.init) }

    var turn: Int { (starter + moves.count) % 2 }
    var winner: Int? { line.first.map { stacks[$0.c][$0.r] } }
    var isOver: Bool { !line.isEmpty || moves.count == Self.columns * Self.rows }

    mutating func drop(_ c: Int) -> Bool {
        guard !isOver, stacks.indices.contains(c), stacks[c].count < Self.rows else { return false }
        let who = turn, r = stacks[c].count
        stacks[c].append(who)
        moves.append(c)
        func mine(_ x: Int, _ y: Int) -> Bool { stacks.indices.contains(x) && stacks[x].indices.contains(y) && stacks[x][y] == who }
        for (dx, dy) in [(1, 0), (0, 1), (1, 1), (1, -1)] {
            var run = [(c: c, r: r)]
            for s in [1, -1] { var x = c + dx * s, y = r + dy * s; while mine(x, y) { run.append((c: x, r: y)); x += dx * s; y += dy * s } }
            if run.count >= 4 { line += run }
        }
        return true
    }
}

@MainActor
extension OfficeStore {
    var four: FourGame { play.records["four"].flatMap { FourGame($0.v) } ?? FourGame() }

    /// Who sits on a side: they have to be in the room.
    func fourSeat(_ side: Int) -> UUID? {
        play.records["four\(side == 0 ? "A" : "B")"]?.who.flatMap { walkers[$0]?.person.room == 2 ? $0 : nil }
    }
    var myFourSide: Int? { myID().flatMap { me in [0, 1].first { fourSeat($0) == me } } }

    func sitAtFour() {
        guard let me = myID(), myRoom == 2, myFourSide == nil, let side = [0, 1].first(where: { fourSeat($0) == nil }) else { return }
        // A game nobody is playing, or a finished one, makes room for a new one.
        if four.isOver || (fourSeat(1 - side) == nil && !four.moves.isEmpty) { newFour() }
        change("four\(side == 0 ? "A" : "B")", [1], who: me)
    }
    func leaveFour() {
        guard let me = myID() else { return }
        for key in ["fourA", "fourB"] where play.records[key]?.who == me { change(key, [0]) }
    }
    func newFour() { change("four", [Double(1 - four.starter)]) }

    func dropFour(_ c: Int) {
        var g = four
        guard let side = myFourSide, g.turn == side, fourSeat(1 - side) != nil, g.drop(c) else { return }
        change("four", g.shared)
    }

    /// The board changed, by me or a teammate.
    func fourMoved() {
        play.fourSince = clock.timeIntervalSinceReferenceDate
        guard screen == .game(.four, 2), !four.moves.isEmpty else { return }
        soundsDue.append((play.fourSince + 0.3, { OfficeSounds.click() }))
        if four.winner != nil { soundsDue.append((play.fourSince + 0.5, { OfficeSounds.cheer() })) }
    }
}

struct OfficeFourView: View {
    @EnvironmentObject private var office: OfficeStore
    @State private var column: Int?
    static let discs = [Color(red: 1, green: 0.42, blue: 0.4), Color(red: 0.24, green: 0.78, blue: 0.7)]

    var body: some View {
        // Seats empty when someone leaves the room, which no message says.
        TimelineView(.periodic(from: .now, by: 0.25)) { _ in content }
    }

    private var content: some View {
        let game = office.four, mine = office.myFourSide
        return VStack(spacing: 12) {
            HStack {
                player(0, game)
                Spacer()
                Text(status(game, mine)).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white.opacity(0.85))
                Spacer()
                player(1, game)
            }
            .frame(height: 24)
            board(game, mine)
            HStack(spacing: 10) {
                if mine != nil {
                    if game.isOver { pill("Play again", true) { office.newFour() } }
                    pill("Leave the table", false) { office.leaveFour() }
                } else if office.fourSeat(0) == nil || office.fourSeat(1) == nil {
                    pill("Play", true) { office.sitAtFour() }
                    Text("Two play, anyone can watch.").font(.system(size: 11)).foregroundStyle(.white.opacity(0.45))
                } else {
                    Text("Watching").font(.system(size: 11)).foregroundStyle(.white.opacity(0.45))
                }
            }
            .frame(height: 30)
        }
        .frame(width: 470)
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
    private func player(_ side: Int, _ g: FourGame) -> some View {
        HStack(spacing: 6) {
            Circle().fill(Self.discs[side]).frame(width: 12, height: 12)
            Text(name(side)).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white.opacity(office.fourSeat(side) == nil ? 0.35 : 1)).lineLimit(1)
        }
        .frame(width: 130, alignment: side == 0 ? .leading : .trailing)
    }

    private func board(_ g: FourGame, _ mine: Int?) -> some View {
        let cell = 62.0, may = mine == g.turn && !g.isOver && office.fourSeat(0) != nil && office.fourSeat(1) != nil
        return TimelineView(.animation) { context in
            Canvas { canvas, size in
                let t = context.date.timeIntervalSinceReferenceDate
                func disc(_ x: Double, _ y: Double, _ side: Int, _ alpha: Double = 1) {
                    let box = CGRect(x: x - 24, y: y - 24, width: 48, height: 48)
                    canvas.fill(Path(ellipseIn: box), with: .color(Self.discs[side].opacity(alpha)))
                    canvas.stroke(Path(ellipseIn: box.insetBy(dx: 8, dy: 8)), with: .color(.black.opacity(0.18 * alpha)), lineWidth: 3)
                }
                func at(_ c: Int, _ r: Int) -> CGPoint { CGPoint(x: 18 + (Double(c) + 0.5) * cell, y: 56 + (Double(FourGame.rows - 1 - r) + 0.5) * cell) }
                if may, let column, let mine, g.stacks[column].count < FourGame.rows { disc(at(column, 0).x, 26, mine, 0.75) }
                // The falling disc is behind the wood, seen through the holes.
                let wood = CGRect(x: 14, y: 52, width: cell * 7 + 8, height: cell * 6 + 8)
                canvas.fill(Path(roundedRect: wood, cornerRadius: 14), with: .color(Color(red: 0.13, green: 0.09, blue: 0.08)))
                let age = t - office.play.fourSince
                for c in 0 ..< FourGame.columns { for r in g.stacks[c].indices {
                    var p = at(c, r)
                    if c == g.moves.last, r == g.stacks[c].count - 1 { p.y = min(p.y, 26 + 1500 * age * age) }
                    disc(p.x, p.y, g.stacks[c][r])
                } }
                var front = Path(roundedRect: wood, cornerRadius: 14)
                for c in 0 ..< FourGame.columns { for r in 0 ..< FourGame.rows { let p = at(c, r); front.addEllipse(in: CGRect(x: p.x - 24, y: p.y - 24, width: 48, height: 48)) } }
                canvas.fill(front, with: .linearGradient(Gradient(colors: [Color(red: 0.72, green: 0.48, blue: 0.3), Color(red: 0.56, green: 0.35, blue: 0.21)]), startPoint: wood.origin, endPoint: CGPoint(x: wood.minX, y: wood.maxY)), style: FillStyle(eoFill: true))
                if age > 0.5 { for s in g.line { let p = at(s.c, s.r); canvas.stroke(Path(ellipseIn: CGRect(x: p.x - 24, y: p.y - 24, width: 48, height: 48)), with: .color(.white.opacity(0.65 + 0.35 * sin(t * 6))), lineWidth: 4) } }
            }
        }
        .frame(width: 470, height: 440)
        .contentShape(Rectangle())
        .onContinuousHover(coordinateSpace: .local) { phase in
            if case .active(let p) = phase { column = Self.column(p.x, cell) } else { column = nil }
        }
        .onTapGesture(coordinateSpace: .local) { p in if let c = Self.column(p.x, cell) { office.dropFour(c) } }
        .accessibilityLabel("Four in a row board")
    }
    private static func column(_ x: Double, _ cell: Double) -> Int? { let c = Int(((x - 18) / cell).rounded(.down)); return (0 ..< FourGame.columns).contains(c) ? c : nil }

    private func pill(_ title: String, _ primary: Bool, _ action: @escaping () -> Void) -> some View { OfficePill(title: title, primary: primary, action: action) }
}

struct OfficePill: View {
    let title: String, primary: Bool, action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(primary ? .black : .white)
                .padding(.horizontal, 14).frame(height: 28).background(Capsule().fill(primary ? Color.white : Color.white.opacity(0.12)))
        }
        .buttonStyle(.plain)
    }
}
