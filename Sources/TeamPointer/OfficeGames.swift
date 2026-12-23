import AppKit
import SwiftUI

// The games in the office's rooms. Each room has a coin on a stand and a small tennis
// court; Room 1 has four in a row (OfficeFour.swift) and Room 2 darts (OfficeDarts.swift): click one, walk there, and the game opens over
// the office. Coin and tennis themselves (Games.swift, Tennis.swift) still travel over the
// call, so everyone in the room can play or watch, older versions included.

enum OfficeGame: String, CaseIterable, Hashable {
    case coin, tennis, four, darts

    static func all(in room: Int) -> [OfficeGame] { [.coin, .tennis] + (room == 1 ? [.four] : room == 2 ? [.darts] : []) }

    var title: String {
        switch self {
        case .coin: "Coin Flip"
        case .tennis: "Tennis"
        case .four: "Four in a Row"
        case .darts: "Darts"
        }
    }

    /// Where people stand: the two players' ends first, then room to watch. From the room's left edge.
    private var places: [(x: Double, y: Double)] {
        switch self {
        case .coin: [(58, 76), (30, 76)]
        case .tennis: [(110, 140), (170, 140), (128, 154), (152, 154)]
        case .four: [(20, 144), (70, 144), (36, 154), (60, 154)]
        case .darts: [(62, 146), (76, 146)]
        }
    }
    func spots(_ room: Int) -> [CGPoint] { places.map { CGPoint(x: Double(OfficePlan.left(room)) + $0.x, y: $0.y) } }

    /// `x` from the room's left edge.
    static func at(_ x: Double, _ y: Double, _ room: Int) -> OfficeGame? {
        if x >= 36, x < 52, y >= 50, y < 79 { return .coin }
        if x >= 115, x < 165, y >= 126, y < 149 { return .tennis }
        if room == 1, x >= 28, x < 62, y >= 118, y < 150 { return .four }
        if room == 2, x >= 14, x < 38, y >= 108, y < 149 { return .darts }
        return nil
    }

    /// Someone standing at a table's end looks at it.
    static func facing(at p: CGPoint, room: Int) -> OfficeFacing? {
        guard room > 0 else { return nil }
        if OfficePlan.treeSpots(room).contains(where: { hypot($0.x - p.x, $0.y - p.y) < 1.5 }) { return room == 3 ? .right : .down }
        for game in all(in: room) {
            for (i, s) in game.spots(room).enumerated() where hypot(s.x - p.x, s.y - p.y) < 1.5 {
                if game == .darts { return .left }
                if i > 1 { return .up }
                return (i == 0) == (game == .coin) ? .left : .right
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
        case .tennis: if games?.tennis.isPlayer == true { games?.tennis.leaveTable() }
        }
    }

    var isPlayingGame: Bool {
        switch screen {
        case .game(.tennis, _): games?.tennis.isPlayer == true
        case .game(.four, _): myFourSide != nil
        default: false
        }
    }

    func gameHint(_ game: OfficeGame) -> String {
        guard let games else { return "" }
        let seats: [UUID?]
        switch game {
        case .coin: return "Click to flip a coin for everyone here"
        case .tennis: seats = [games.tennis.a, games.tennis.b]
        case .four: seats = [fourSeat(0), fourSeat(1)]
        case .darts: return "Click to play darts" + (dartsBest.map { " · team best: \($0.score)" + ($0.name.map { " by \($0)" } ?? "") } ?? "")
        }
        let names = seats.compactMap { $0 }.map { $0 == Court.computer ? "the computer" : walkers[$0]?.person.name ?? games.nameFor($0) }
        switch names.count {
        case 2: return "\(names[0]) and \(names[1]) are playing · click to watch"
        case 1: return "\(names[0]) is waiting for someone to play \(game.title.lowercased()) with · click to join"
        default: return "Click to play \(game.title.lowercased())"
        }
    }

    /// A teammate flipped the coin: show it, unless I'm in the middle of something else.
    func showFlip(by name: String, heads: Bool) {
        let room = max(1, myRoom)
        switch screen {
        case nil:
            screen = .game(.coin, room)
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(GameStore.flipDuration + 4))
                // It opened by itself, so it closes by itself; not if I've flipped since.
                if screen == .game(.coin, room), games?.flipBy != "You", games?.flipLanded == true { screen = nil }
            }
        case .game(.coin, _): break
        default:
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(GameStore.flipDuration))
                say("\(name) flipped: \(heads ? "Heads" : "Tails")")
            }
        }
    }
}

// MARK: - The game, over the office

struct OfficeGameView: View {
    let game: OfficeGame
    @EnvironmentObject private var office: OfficeStore
    @EnvironmentObject private var games: GameStore

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Text(game.title).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                Spacer()
                Button { office.screen = nil } label: {
                    Image(systemName: "xmark").font(.system(size: 11, weight: .semibold)).foregroundStyle(.white)
                        .frame(width: 26, height: 26).background(Circle().fill(Color.white.opacity(0.14))).contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help(office.isPlayingGame ? "Leave the game (Esc)" : "Close (Esc)")
                .accessibilityLabel("Close")
            }
            switch game {
            case .coin: CoinView().frame(width: 420, height: 440)
            case .tennis: TennisView().environmentObject(games.tennis)
            case .four: OfficeFourView()
            case .darts: OfficeDartsView()
            }
        }
        .frame(maxWidth: game == .tennis ? .infinity : game == .coin ? 440 : 480)
        .padding(14)
    }
}

// MARK: - Pictures

@MainActor
enum OfficeGameArt {
    private static let ink = 0x2a1a24

    /// Lies flat on the floor: 50 × 23.
    static let court: Pixmap = {
        let m = Pixmap(50, 23)
        m.rect(1, 1, 48, 21, 0x3f8f58); m.rect(4, 3, 42, 17, 0x57ad6c)
        for (x, y, w, h) in [(4, 3, 42, 1), (4, 19, 42, 1), (4, 3, 1, 17), (45, 3, 1, 17), (4, 6, 42, 1), (4, 16, 42, 1), (14, 6, 1, 11), (35, 6, 1, 11), (14, 11, 22, 1)] { m.rect(x, y, w, h, 0xf2fff4) }
        return m.outlined(ink)
    }()

    /// 4 × 25, standing across the court.
    static let net: Pixmap = {
        let m = Pixmap(4, 25)
        for y in 4 ..< 21 { m.rect(1, y, 2, 1, y % 2 == 0 ? 0xffffff : 0xb9c6cc) }
        m.rect(0, 0, 4, 6, ink); m.rect(1, 1, 2, 4, 0xf0d060)
        m.rect(0, 18, 4, 7, ink); m.rect(1, 19, 2, 5, 0xf0d060)
        return m
    }()

    /// 14 × 28: a stand with a cushion; the coin is drawn live.
    static let stand: Pixmap = {
        let m = Pixmap(14, 28)
        m.rect(5, 14, 4, 11, 0x8a5a34); m.rect(5, 14, 1, 11, 0xc98f56); m.rect(2, 24, 10, 3, 0x6e4228)
        m.soft(1, 10, 12, 5, 0xc23a52); m.rect(2, 10, 10, 1, 0xf07a8c)
        return m.outlined(ink)
    }()

    /// 34 × 32: a table with the game standing on it; the discs are drawn live.
    static let fourTable: Pixmap = {
        let m = Pixmap(34, 32)
        m.rect(4, 23, 3, 8, 0x6e4228); m.rect(27, 23, 3, 8, 0x6e4228)
        m.soft(1, 18, 32, 7, 0xa5673c); m.rect(3, 18, 28, 2, 0xc98a58); m.rect(1, 23, 32, 2, 0x7d4a2b)
        m.rect(6, 1, 22, 18, 0xd9a566); m.rect(6, 1, 22, 1, 0xf4cf94); m.rect(5, 17, 3, 3, 0x7d4a2b); m.rect(26, 17, 3, 3, 0x7d4a2b)
        return m.outlined(ink)
    }()
    static func fourLive(_ m: Pixmap, _ x: Int, _ top: Int, _ g: FourGame, waiting one: Bool, _ t: Double) {
        for c in 0 ..< FourGame.columns { for r in 0 ..< FourGame.rows {
            let won = g.line.contains { $0.c == c && $0.r == r } && Int(t * 3) % 2 == 0
            m.rect(x + 7 + c * 3, top + 3 + (FourGame.rows - 1 - r) * 5 / 2, 2, 2, r < g.stacks[c].count ? (won ? 0xffffff : g.stacks[c][r] == 0 ? 0xf0524e : 0x2fb8a6) : 0x4a2a1c)
        } }
        if one { waiting(m, x + 17, top - 13, 0xff6b66, t) }
    }

    /// 24 × 41: a dartboard on a wooden stand.
    static let darts: Pixmap = {
        let m = Pixmap(24, 41)
        m.rect(4, 22, 2, 17, 0x8a5a34); m.rect(18, 22, 2, 17, 0x8a5a34); m.rect(4, 30, 16, 2, 0x6e4228); m.rect(2, 38, 6, 2, 0x6e4228); m.rect(16, 38, 6, 2, 0x6e4228)
        m.ellipse(12, 12, 11, 11, 0x2b2530); m.ellipse(12, 12, 9, 9, 0xf2e6c8)
        for y in 3 ..< 22 { for x in 3 ..< 22 {
            let dx = Double(x - 12), dy = Double(y - 12), d = hypot(dx, dy)
            guard d <= 9.2, Int((atan2(dy, dx) + .pi) / (.pi / 6) + 0.5) % 2 == 0 else { continue }
            m.rect(x, y, 1, 1, d > 8 ? 0xe0404a : 0x3a3440)
        } }
        m.ellipse(12, 12, 2, 2, 0x3f9c60); m.rect(12, 12, 1, 1, 0xe0404a)
        m.rect(15, 7, 2, 1, 0xffb03a); m.rect(17, 6, 2, 1, 0xffffff)
        return m.outlined(ink)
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

    /// The match going on in my room, small: the ball and the score, or a bouncing ball while one waits.
    static func tennisLive(_ m: Pixmap, _ x: Int, _ top: Int, _ g: TennisGame, _ t: Double) {
        if g.a != nil, g.b != nil {
            score(m, x + 25, top - 12, g.scoreA, g.scoreB)
            if g.phase == .playing || g.phase == .serving {
                let along = min(1.1, max(-0.1, g.ball.y / Court.length)), side = min(9, max(-9, g.ball.x * 16))
                m.rect(x + 4 + Int(along * 41), top + 11 + Int(side) - Int(g.ball.z * 14), 2, 2, 0xe6ff4d)
            }
        } else if g.a != nil || g.b != nil { waiting(m, x + 25, top - 13, 0xe6ff4d, t) }
    }

    private static func score(_ m: Pixmap, _ cx: Int, _ y: Int, _ a: Int, _ b: Int) {
        let l = "\(a)", r = "\(b)", wide = (l.count + r.count) * 4 + 7, x = cx - wide / 2
        m.soft(x, y, wide, 9, 0x22284a)
        m.text(l, x + 2, y + 2, 0xffd84d); m.rect(x + 3 + l.count * 4, y + 4, 2, 1, 0xffffff); m.text(r, x + 6 + l.count * 4, y + 2, 0xffd84d)
    }

    private static func waiting(_ m: Pixmap, _ cx: Int, _ y: Int, _ c: Int, _ t: Double) {
        m.soft(cx - 7, y, 14, 11, ink); m.soft(cx - 6, y + 1, 12, 9, 0xffffff); m.rect(cx - 1, y + 10, 2, 2, ink)
        m.rect(cx - 1, y + 6 - Int(4 * abs(sin(t * 4))), 3, 3, Pixmap.mix(c, 0x804000, 0.2))
    }
}
