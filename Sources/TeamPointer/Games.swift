import AppKit
import SwiftUI

// Games for the people in my room: a shared coin flip, and tennis (Tennis.swift).
// Everything travels over the room's data channel (topic "games"); nobody runs a server.

/// One message on the "games" channel. Only the fields a kind needs are set.
struct GameMessage: Codable {
    enum Kind: String, Codable {
        /// Someone flipped the coin.
        case coin
        // Tennis: who sits where, the score, the ball, and each player's moves.
        case tennisSeat, tennisTable, tennisBall, tennisPlayer, tennisSwing, tennisLeave, tennisAgain
    }

    var t: Kind
    var heads: Bool?
    var flip: String?
    var side: String?
    var left: UUID?
    var right: UUID?
    var scoreL: Int?
    var scoreR: Int?
    var phase: String?
    var winner: UUID?
    var bx: Double?
    var by: Double?
    var vx: Double?
    var vy: Double?
    var y: Double?
    var x: Double?
    var bz: Double?
    var vz: Double?
    var server: UUID?
    var swinging: Bool?
    /// Tennis: the swing is a lob.
    var lob: Bool?
    /// Tennis: where the computer player stands (sent by the referee).
    var cx: Double?
    var cy: Double?
}

@MainActor
final class GameStore: ObservableObject {
    /// The tennis table, sharing this store's hooks.
    let tennis = TennisGame()

    /// The virtual office (the whole team, not just my room).
    let office = OfficeStore()

    init() { tennis.host = self; office.games = self }

    // Coin
    @Published var coinHeads = true
    @Published var flipStartedAt: Date?
    @Published var flipBy: String?
    /// The coin has landed (the caption shows the result).
    @Published var flipLanded = true
    private var lastFlipID: String?

    // Hooks from the team
    var myID: () -> UUID? = { nil }
    var roomPeers: () -> Set<UUID> = { [] }
    var isInRoom: () -> Bool = { false }
    var nameFor: (UUID) -> String = { _ in "Teammate" }
    var colorFor: (UUID) -> Color = { _ in .pink }
    var send: (GameMessage, Bool) -> Void = { _, _ in }
    var openWindow: () -> Void = {}

    var me: UUID? { myID() }

    // MARK: Coin

    func flipCoin() {
        guard flipStartedAt.map({ Date().timeIntervalSince($0) > Self.flipDuration }) ?? true else { return }
        let heads = Bool.random()
        let id = UUID().uuidString
        startFlip(heads: heads, by: me.map(nameFor) ?? "You", id: id, mine: true)
        if isInRoom() { send(GameMessage(t: .coin, heads: heads, flip: id), true) }
    }

    static let flipDuration = CoinToss.duration

    private func startFlip(heads: Bool, by name: String, id: String, mine: Bool) {
        guard id != lastFlipID else { return }
        lastFlipID = id
        coinHeads = heads
        flipBy = mine ? "You" : name
        flipStartedAt = Date()
        flipLanded = false
        CoinSounds.flick()
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(0.05))
            if lastFlipID == id { CoinSounds.whoosh() }
        }
        for (at, strength) in CoinToss.impacts {
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(at))
                if lastFlipID == id { CoinSounds.clink(strength) }
            }
        }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(Self.flipDuration))
            guard lastFlipID == id else { return }
            flipLanded = true
        }
    }

    /// Someone dropped out of the room.
    func peersChanged() {
        tennis.peersChanged()
    }

    // MARK: Messages

    func receive(_ data: Data, from user: UUID) {
        guard let m = try? JSONDecoder().decode(GameMessage.self, from: data) else { return }
        switch m.t {
        case .tennisSeat, .tennisTable, .tennisBall, .tennisPlayer, .tennisSwing, .tennisLeave, .tennisAgain:
            tennis.receive(m, from: user)
        case .coin:
            guard let heads = m.heads, let id = m.flip else { return }
            guard id != lastFlipID else { return }
            startFlip(heads: heads, by: nameFor(user), id: id, mine: false)
            openWindow()
            office.showFlip(by: nameFor(user), heads: heads)
        }
    }
}

// MARK: - Views (shown over the office, see OfficeGames.swift)

struct CoinView: View {
    @EnvironmentObject private var games: GameStore

    var body: some View {
        VStack(spacing: 22) {
            Spacer(minLength: 0)
            RealisticCoinView(toss: games.flipStartedAt == nil ? nil : CoinToss(heads: games.coinHeads),
                              startedAt: games.flipStartedAt, size: 130)
                .frame(width: 300, height: 300)
                .background(alignment: .bottom) {
                    // The table the coin lands on.
                    Ellipse()
                        .fill(RadialGradient(colors: [Color(white: 0.13), Color(white: 0.04), .clear], center: .center, startRadius: 10, endRadius: 170))
                        .frame(width: 360, height: 90)
                        .offset(y: 4)
                }

            Text(caption)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
                .frame(height: 20)

            Button(action: games.flipCoin) {
                Text("Flip")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.black)
                    .frame(width: 120, height: 34)
                    .background(Capsule().fill(Color.white))
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.space, modifiers: [])

            Text(games.isInRoom() ? "Everyone in your room sees the flip." : "Only you see it until the call has connected.")
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.45))
            Spacer(minLength: 0)
        }
        .padding(.bottom, 20)
    }

    private var caption: String {
        guard let by = games.flipBy else { return "Heads or tails?" }
        if !games.flipLanded { return "\(by) flipped…" }
        return "\(by) flipped: \(games.coinHeads ? "Heads" : "Tails")"
    }
}
