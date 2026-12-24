import AppKit
import SwiftUI

// The games in the office's rooms. Room 1 has a coin on a stand, Room 2 four in a row
// (OfficeFour.swift), darts (OfficeDarts.swift) and table tennis: click one, walk there, and the view zooms in to play it
// in place (OfficeZoom.swift). Coin and table tennis themselves (Games.swift, TableTennis.swift) travel over the
// call, so everyone in the room can play or watch.

enum OfficeGame: String, CaseIterable, Hashable {
    case coin, tableTennis, four, darts

    static func all(in room: Int) -> [OfficeGame] { room == 1 ? [.coin] : room == 2 ? [.tableTennis, .four, .darts] : [] }

    var title: String {
        switch self {
        case .coin: "Coin Flip"
        case .tableTennis: "Table Tennis"
        case .four: "Four in a Row"
        case .darts: "Darts"
        }
    }

    /// Where people stand: the players first, then room to watch. From the room's left edge.
    private var places: [(x: Double, y: Double)] {
        switch self {
        case .coin: [(187, 226), (157, 230)]
        case .tableTennis: [(100, 211), (50, 170), (50, 152), (100, 130)]
        case .four: [(152, 230), (212, 230), (172, 210), (192, 210)]
        case .darts: [(42, 110), (58, 110)]
        }
    }
    func spots(_ room: Int) -> [CGPoint] { places.map { CGPoint(x: Double(OfficePlan.left(room)) + $0.x, y: $0.y) } }

    /// `x` from the room's left edge.
    static func at(_ x: Double, _ y: Double, _ room: Int) -> OfficeGame? {
        switch room {
        case 1: x >= 164 && x < 180 && y >= 200 && y < 233 ? .coin : nil
        case 2: x >= 160 && x < 205 && y >= 186 && y < 233 ? .four : x >= 72 && x < 128 && y >= 134 && y < 193 ? .tableTennis : x >= 20 && x < 68 && y >= 9 && y < 58 ? .darts : nil
        default: nil
        }
    }

    /// Someone standing at a table's end looks at it.
    static func facing(at p: CGPoint, room: Int) -> OfficeFacing? {
        guard room > 0 else { return nil }
        if OfficePlan.treeSpots(room).contains(where: { hypot($0.x - p.x, $0.y - p.y) < 1.5 }) { return room == 3 ? .right : .down }
        for game in all(in: room) {
            for (i, s) in game.spots(room).enumerated() where hypot(s.x - p.x, s.y - p.y) < 1.5 {
                switch game {
                case .darts: return .up
                case .coin: return i == 0 ? .left : .right
                case .tableTennis: return [.up, .right, .right, .down][i]
                case .four: return [.right, .left, .down, .down][i]
                }
            }
        }
        return nil
    }
}

@MainActor
extension OfficeStore {
    /// Closing a game, or leaving its room, also gives up my side of the table.
    func leaveGame(_ game: OfficeGame) {
        switch game {
        case .coin, .darts: break
        case .four: leaveFour()
        case .tableTennis: if games?.tableTennis.isPlayer == true { games?.tableTennis.leaveTable() }
        }
    }

    var isPlayingGame: Bool {
        switch screen {
        case .game(.tableTennis, _): games?.tableTennis.isPlayer == true
        case .game(.four, _): myFourSide != nil
        default: false
        }
    }

    func gameHint(_ game: OfficeGame) -> String {
        guard let games else { return "" }
        let seats: [UUID?]
        switch game {
        case .coin: return "Click to flip a coin for everyone here"
        case .tableTennis: seats = [games.tableTennis.a, games.tableTennis.b]
        case .four: seats = [fourSeat(0), fourSeat(1)]
        case .darts: return "Click to play darts" + (dartsBest.map { " · team best: \($0.score)" + ($0.name.map { " by \($0)" } ?? "") } ?? "")
        }
        let names = seats.compactMap { $0 }.map { $0 == Pong.computer ? "the computer" : walkers[$0]?.person.name ?? games.nameFor($0) }
        switch names.count {
        case 2: return "\(names[0]) and \(names[1]) are playing · click to watch"
        case 1: return "\(names[0]) is waiting for someone to play \(game.title.lowercased()) with · click to join"
        default: return "Click to play \(game.title.lowercased())"
        }
    }

    /// A teammate flipped the coin. My view never jumps there by itself: a note offers to
    /// watch, and I'm told how it landed.
    func showFlip(by name: String, heads: Bool) {
        if myRoom == 1, screen == .game(.coin, 1) { return }
        if myRoom == 1 { coinInvite = name }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(GameStore.flipDuration))
            coinInvite = nil
            if screen != .game(.coin, 1) { say("\(name) flipped: \(heads ? "Heads" : "Tails")") }
        }
    }
}

// MARK: - Pictures

@MainActor
enum OfficeGameArt {
    private static let ink = 0x2a1a24

    /// 14 × 28: a stand with a cushion; the coin is drawn live.
    static let stand: Pixmap = {
        let m = Pixmap(14, 28)
        m.rect(5, 14, 4, 11, 0xab8659); m.rect(5, 14, 1, 11, 0xd6b588); m.rect(2, 24, 10, 3, 0x8a6d4c)
        m.soft(1, 10, 12, 5, 0x6c8562); m.rect(2, 10, 10, 1, 0x9db592)
        return m.outlined(0x5c4a3c)
    }()

    /// 46 × 44: a big one that stands on the floor; the discs are drawn live.
    static let fourTable: Pixmap = {
        let m = Pixmap(46, 44), c = 0xd6b588
        for x in [3, 38] { m.rect(x, 30, 5, 12, 0xab8659); m.rect(x - 2, 40, 9, 3, 0xab8659) }
        m.soft(1, 1, 44, 36, c); m.rect(3, 1, 40, 1, 0xebd4ae); m.rect(1, 34, 44, 3, 0xab8659)
        if OfficeChristmas.isOn { m.rect(1, 34, 44, 3, OfficeCabin.red); for x in stride(from: 3, to: 44, by: 6) { m.rect(x, 34, 3, 3, 0xfbf1df) } }
        return m.outlined(0x5c4a3c)
    }()
    static func fourLive(_ m: Pixmap, _ x: Int, _ top: Int, _ g: FourGame, waiting one: Bool, _ t: Double) {
        for c in 0 ..< FourGame.columns { for r in 0 ..< FourGame.rows {
            let won = g.line.contains { $0.c == c && $0.r == r } && Int(t * 3) % 2 == 0
            m.rect(x + 3 + c * 6, top + 3 + (FourGame.rows - 1 - r) * 5, 4, 4, r < g.stacks[c].count ? (won ? 0xffffff : g.stacks[c][r] == 0 ? discs[0] : discs[1]) : 0x5c4a3c)
        } }
        if one { waiting(m, x + 23, top - 13, 0xff6b66, t) }
    }

    /// 48 × 48: a dartboard on the wall, in a round surround.
    static let darts: Pixmap = {
        let m = Pixmap(48, 48)
        m.ellipse(24, 24, 23, 23, 0xebd4ae); m.ellipse(24, 24, 20, 20, 0x4a433d); m.ellipse(24, 24, 17, 17, 0xf2e6c8)
        for y in 6 ..< 43 { for x in 6 ..< 43 {
            let dx = Double(x - 24) + 0.5, dy = Double(y - 24) + 0.5, d = hypot(dx, dy)
            guard d <= 17 else { continue }
            let odd = Int((atan2(dy, dx) + .pi) / (.pi / 10) + 0.5) % 2 == 0, ring = d > 15 || (d > 8.5 && d < 10.5)
            if ring { m.rect(x, y, 1, 1, odd ? 0xb5524a : 0x6c8562) } else if odd { m.rect(x, y, 1, 1, 0x3a3440) }
        } }
        m.ellipse(24, 24, 3, 3, 0x6c8562); m.rect(23, 23, 2, 2, 0xb5524a)
        m.rect(29, 16, 3, 1, 0xffb03a); m.rect(32, 14, 2, 2, 0xffffff)
        if OfficeChristmas.isOn { for i in 0 ..< 16 { let a = Double(i) * .pi / 8; m.ellipse(24 + Int((cos(a) * 21).rounded()), 24 + Int((sin(a) * 21).rounded()), 1, 1, i % 2 == 0 ? OfficeCabin.red : OfficeCabin.green) } }
        return m.outlined(0x5c4a3c)
    }()

    static func coin(_ m: Pixmap, _ x: Int, _ top: Int, _ games: GameStore?, _ now: Date) {
        var up = 0, wide = 4
        if let start = games?.flipStartedAt {
            let q = now.timeIntervalSince(start) / GameStore.flipDuration
            if q >= 0, q < 1 {
                up = Int(24 * 4 * q * (1 - q))
                wide = max(1, Int((4 * abs(cos(q * 26))).rounded()))
            }
        }
        let cx = x + 7, cy = top + 6 - up
        m.ellipse(cx, cy, wide + 1, 5, ink); m.ellipse(cx, cy, wide, 4, 0xc9d2de)
        if wide > 2 { m.rect(cx - 1, cy - 2, 1, 4, 0x7f8ba0); m.rect(cx - 2, cy - 3, 2, 1, 0xffffff) }
    }

    static func score(_ m: Pixmap, _ cx: Int, _ y: Int, _ a: Int, _ b: Int) {
        let l = "\(a)", r = "\(b)", wide = (l.count + r.count) * 4 + 7, x = cx - wide / 2
        m.soft(x, y, wide, 9, 0x22284a)
        m.text(l, x + 2, y + 2, 0xffd84d); m.rect(x + 3 + l.count * 4, y + 4, 2, 1, 0xffffff); m.text(r, x + 6 + l.count * 4, y + 2, 0xffd84d)
    }

    static func waiting(_ m: Pixmap, _ cx: Int, _ y: Int, _ c: Int, _ t: Double) {
        m.soft(cx - 7, y, 14, 11, ink); m.soft(cx - 6, y + 1, 12, 9, 0xffffff); m.rect(cx - 1, y + 10, 2, 2, ink)
        m.rect(cx - 1, y + 6 - Int(4 * abs(sin(t * 4))), 3, 3, Pixmap.mix(c, 0x804000, 0.2))
    }
}
