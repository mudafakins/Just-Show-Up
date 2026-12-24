import SwiftUI

// Four in a row at the table in Room 2: two play, anyone in the office can watch. The two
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
