import AppKit
import SwiftUI

// Games for the people in my room: a shared coin flip, and ping pong for two players
// while everyone else in the room watches. Everything travels over the room's data
// channel (topic "games"); nobody runs a server.
//
// Ping pong: the left player's app is the referee. It moves the ball, keeps the score
// and sends the table about 30 times a second. The right player sends their paddle
// position. Watchers draw whatever the referee last sent, moving the ball along its
// path between updates so it doesn't jump.

/// One message on the "games" channel. Only the fields a kind needs are set.
struct GameMessage: Codable {
    enum Kind: String, Codable {
        /// Someone flipped the coin.
        case coin
        /// "I'm taking this side" (left or right paddle).
        case seat
        /// From the referee: who sits where, the score and the phase.
        case table
        /// From the referee, ~30 a second: ball and left paddle.
        case ball
        /// From the right player, ~30 a second: their paddle.
        case paddle
        /// A player left the table.
        case leave
        /// A player asked for a rematch.
        case again
        // Tennis: the same ideas, its own table.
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

/// The size of the ping pong table, in table units (width 1).
enum Table {
    static let height = 0.6
    static let paddleHeight = 0.15
    static let paddleWidth = 0.014
    static let paddleInset = 0.035
    static let ball = 0.013
    static let winningScore = 11
    static let startSpeed = 0.55
    static let maxSpeed = 1.5
}

@MainActor
final class GameStore: ObservableObject {
    enum Tab: String, CaseIterable { case coin = "Coin Flip", pong = "Ping Pong", tennis = "Tennis", office = "Office" }
    /// The tennis table, sharing this store's hooks.
    let tennis = TennisGame()

    /// The virtual office (the whole team, not just my room).
    let office = OfficeStore()

    init() { tennis.host = self }
    enum Phase: String { case lobby, serving, playing, over }

    @Published var tab: Tab = .coin {
        didSet { if tab != oldValue { GamesWindow.shared.fit(tab, office: office.style) } }
    }

    // Coin
    @Published var coinHeads = true
    @Published var flipStartedAt: Date?
    @Published var flipBy: String?
    /// The coin has landed (the caption shows the result).
    @Published var flipLanded = true
    private var lastFlipID: String?

    // Ping pong (shared)
    @Published var left: UUID?
    @Published var right: UUID?
    @Published var scoreL = 0
    @Published var scoreR = 0
    @Published var phase: Phase = .lobby
    @Published var winner: UUID?
    /// Ball and paddles, in table units. Paddles are the centre y.
    var ball = CGPoint(x: 0.5, y: Table.height / 2)
    var velocity = CGVector(dx: 0, dy: 0)
    var paddleL = Table.height / 2
    var paddleR = Table.height / 2
    /// When the last ball update arrived (watchers and the right player move the ball on from here).
    private var ballReceivedAt = Date()
    private var lastBallFromReferee = Date.distantPast
    private var serveAt = Date.distantFuture
    private var serveTowardLeft = false
    private var tick: Timer?
    private var lastSent = Date.distantPast
    private var lastTableSent = Date.distantPast

    // Hooks from the team
    var myID: () -> UUID? = { nil }
    var roomPeers: () -> Set<UUID> = { [] }
    var isInRoom: () -> Bool = { false }
    var nameFor: (UUID) -> String = { _ in "Teammate" }
    var colorFor: (UUID) -> Color = { _ in .pink }
    var send: (GameMessage, Bool) -> Void = { _, _ in }
    var openWindow: () -> Void = {}

    var me: UUID? { myID() }
    var isReferee: Bool { me != nil && left == me }
    var isRightPlayer: Bool { me != nil && right == me }
    var isPlayer: Bool { isReferee || isRightPlayer }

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

    // MARK: Ping pong — seats

    func play() {
        guard let me, isInRoom(), !isPlayer else { return }
        if left == nil {
            left = me
            send(GameMessage(t: .seat, side: "L"), true)
        } else if right == nil {
            right = me
            send(GameMessage(t: .seat, side: "R"), true)
        } else { return }
        seatsChanged()
    }

    func leaveTable() {
        guard isPlayer, let me else { return }
        send(GameMessage(t: .leave), true)
        playerLeft(me)
    }

    func playAgain() {
        guard isPlayer, phase == .over else { return }
        if isReferee { startMatch() } else { send(GameMessage(t: .again), true) }
    }

    /// Both seats taken: the referee starts the match.
    private func seatsChanged() {
        // Someone just sat down: with both seats full, a new match begins.
        if isReferee, right != nil, phase == .lobby || phase == .over { startMatch() }
        startTicking()
    }

    private func startMatch() {
        scoreL = 0; scoreR = 0; winner = nil
        paddleL = Table.height / 2; paddleR = Table.height / 2
        serve(towardLeft: Bool.random())
        sendTable()
    }

    private func serve(towardLeft: Bool) {
        phase = .serving
        ball = CGPoint(x: 0.5, y: Table.height / 2)
        velocity = .zero
        serveTowardLeft = towardLeft
        serveAt = Date().addingTimeInterval(0.9)
    }

    private func playerLeft(_ id: UUID) {
        guard id == left || id == right else { return }
        let other = id == left ? right : left
        if phase == .playing || phase == .serving, let other {
            winner = other
            phase = .over
        } else if phase != .over {
            phase = .lobby
        }
        if id == left { left = nil }
        if id == right { right = nil }
        if left == nil, right == nil { phase = .lobby; winner = nil; scoreL = 0; scoreR = 0 }
        // The right player takes over as referee when the left one leaves.
        if left == nil, let r = right { left = r; right = nil; swap(&scoreL, &scoreR) }
        if isReferee { sendTable() }
        stopTickingIfIdle()
    }

    /// Someone dropped out of the room.
    func peersChanged() {
        tennis.peersChanged()
        let peers = roomPeers()
        for id in [left, right].compactMap({ $0 }) where id != me && !peers.contains(id) {
            playerLeft(id)
        }
        if !isInRoom() {
            left = nil; right = nil; phase = .lobby; winner = nil
            stopTickingIfIdle()
        }
    }

    // MARK: Messages

    func receive(_ data: Data, from user: UUID) {
        guard let m = try? JSONDecoder().decode(GameMessage.self, from: data) else { return }
        switch m.t {
        case .tennisSeat, .tennisTable, .tennisBall, .tennisPlayer, .tennisSwing, .tennisLeave, .tennisAgain:
            tennis.receive(m, from: user)
        case .coin:
            guard let heads = m.heads, let id = m.flip else { return }
            tab = .coin
            openWindow()
            startFlip(heads: heads, by: nameFor(user), id: id, mine: false)
        case .seat:
            if m.side == "L" {
                if left == nil || left == user {
                    left = user
                } else if let current = left, user.uuidString < current.uuidString {
                    // Both claimed left at once: the lower id keeps it, the other moves right.
                    left = user
                    if right == nil { right = current }
                } else if right == nil {
                    right = user
                }
            } else if right == nil || right == user {
                right = user
            }
            if left == right { right = nil }
            seatsChanged()
        case .table:
            // The referee's word is final.
            left = m.left; right = m.right
            scoreL = m.scoreL ?? 0; scoreR = m.scoreR ?? 0
            winner = m.winner
            phase = Phase(rawValue: m.phase ?? "lobby") ?? .lobby
            lastBallFromReferee = Date()
            startTicking()
            stopTickingIfIdle()
        case .ball:
            guard !isReferee, let bx = m.bx, let by = m.by else { return }
            ball = CGPoint(x: bx, y: by)
            velocity = CGVector(dx: m.vx ?? 0, dy: m.vy ?? 0)
            if let y = m.y { paddleL = y }
            ballReceivedAt = Date()
            lastBallFromReferee = Date()
        case .paddle:
            guard user == right, let y = m.y else { return }
            paddleR = y
        case .leave:
            playerLeft(user)
        case .again:
            if isReferee, phase == .over { startMatch() }
        }
    }

    private func sendTable() {
        lastTableSent = Date()
        send(GameMessage(t: .table, left: left, right: right, scoreL: scoreL, scoreR: scoreR,
                         phase: phase.rawValue, winner: winner), true)
    }

    // MARK: My paddle

    /// The pointer moved over the table (y in table units).
    func pointer(at y: Double) {
        let clamped = min(max(y, Table.paddleHeight / 2), Table.height - Table.paddleHeight / 2)
        if isReferee { paddleL = clamped } else if isRightPlayer { paddleR = clamped }
    }

    // MARK: The clock

    private func startTicking() {
        guard tick == nil, left != nil || right != nil else { return }
        let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.step() }
        }
        RunLoop.main.add(timer, forMode: .common)
        tick = timer
    }

    private func stopTickingIfIdle() {
        if left == nil, right == nil { tick?.invalidate(); tick = nil }
    }

    private var lastStep = Date()

    private func step() {
        let now = Date()
        let dt = min(now.timeIntervalSince(lastStep), 0.05)
        lastStep = now

        if isReferee {
            refereeStep(dt: dt, now: now)
        } else {
            if isRightPlayer, now.timeIntervalSince(lastSent) > 1.0 / 30 {
                lastSent = now
                send(GameMessage(t: .paddle, y: paddleR), false)
            }
            // The referee went quiet mid-game: call it.
            if phase == .playing || phase == .serving, now.timeIntervalSince(lastBallFromReferee) > 4, let l = left {
                playerLeft(l)
            }
        }
        objectWillChange.send()
    }

    private func refereeStep(dt: Double, now: Date) {
        if phase == .serving, now >= serveAt {
            let angle = Double.random(in: -0.5 ... 0.5)
            let dir = serveTowardLeft ? -1.0 : 1.0
            velocity = CGVector(dx: dir * cos(angle) * Table.startSpeed, dy: sin(angle) * Table.startSpeed)
            phase = .playing
            sendTable()
        }
        if phase == .playing {
            var b = ball
            b.x += velocity.dx * dt
            b.y += velocity.dy * dt
            let r = Table.ball
            // Walls
            if b.y < r { b.y = r; velocity.dy = abs(velocity.dy) }
            if b.y > Table.height - r { b.y = Table.height - r; velocity.dy = -abs(velocity.dy) }
            // Paddles
            let leftFace = Table.paddleInset + Table.paddleWidth / 2
            let rightFace = 1 - Table.paddleInset - Table.paddleWidth / 2
            if velocity.dx < 0, b.x - r <= leftFace, b.x - r >= leftFace - 0.03, abs(b.y - paddleL) <= Table.paddleHeight / 2 + r {
                bounce(&b, off: paddleL, toRight: true); b.x = leftFace + r
            }
            if velocity.dx > 0, b.x + r >= rightFace, b.x + r <= rightFace + 0.03, abs(b.y - paddleR) <= Table.paddleHeight / 2 + r {
                bounce(&b, off: paddleR, toRight: false); b.x = rightFace - r
            }
            ball = b
            // Points
            if b.x < -0.02 { point(toLeft: false) } else if b.x > 1.02 { point(toLeft: true) }
        }
        if now.timeIntervalSince(lastSent) > 1.0 / 30 {
            lastSent = now
            send(GameMessage(t: .ball, bx: ball.x, by: ball.y, vx: velocity.dx, vy: velocity.dy, y: paddleL), false)
        }
        // Repeat the table now and then, so late arrivals and lost updates catch up.
        if now.timeIntervalSince(lastTableSent) > 1 { sendTable() }
    }

    private func bounce(_ b: inout CGPoint, off paddle: Double, toRight: Bool) {
        let speed = min(hypot(velocity.dx, velocity.dy) * 1.06, Table.maxSpeed)
        let offset = max(-1, min(1, (b.y - paddle) / (Table.paddleHeight / 2)))
        let angle = offset * 0.9  // up to ~50°
        velocity = CGVector(dx: (toRight ? 1 : -1) * cos(angle) * speed, dy: sin(angle) * speed)
        Sounds.play(.unmuted)
    }

    private func point(toLeft: Bool) {
        if toLeft { scoreL += 1 } else { scoreR += 1 }
        if scoreL >= Table.winningScore || scoreR >= Table.winningScore {
            phase = .over
            winner = scoreL > scoreR ? left : right
            ball = CGPoint(x: 0.5, y: Table.height / 2)
            velocity = .zero
        } else {
            // Serve toward whoever just lost the point.
            serve(towardLeft: !toLeft)
        }
        sendTable()
    }

    /// Where to draw the ball now: the referee's own, or the last update moved along its path.
    func ballNow(_ now: Date) -> CGPoint {
        guard !isReferee, phase == .playing else { return ball }
        let t = min(now.timeIntervalSince(ballReceivedAt), 0.15)
        var y = ball.y + velocity.dy * t
        let r = Table.ball
        if y < r { y = 2 * r - y } else if y > Table.height - r { y = 2 * (Table.height - r) - y }
        return CGPoint(x: ball.x + velocity.dx * t, y: y)
    }

    #if DEBUG
    /// For the self-test: a pretend right player who follows the ball (and sometimes misses).
    func debugAddBot(_ id: UUID) {
        right = id
        seatsChanged()
        let timer = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.right == id else { return }
                let target = self.ball.y + sin(Date().timeIntervalSince1970 * 1.3) * 0.06
                self.paddleR += max(-0.012, min(0.012, target - self.paddleR))
            }
        }
        RunLoop.main.add(timer, forMode: .common)
    }
    #endif
}

// MARK: - Window

@MainActor
final class GamesWindow {
    static let shared = GamesWindow()
    private var window: NSWindow?

    func show(_ games: GameStore, activate: Bool = true) {
        if window == nil {
            let w = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 560, height: 540),
                styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
                backing: .buffered, defer: false
            )
            w.title = "Games"
            w.titlebarAppearsTransparent = true
            w.isReleasedWhenClosed = false
            w.backgroundColor = .black
            w.appearance = NSAppearance(named: .darkAqua)
            w.contentView = NSHostingView(rootView: GamesView().environmentObject(games))
            // Tennis: a right click on the court is a lob.
            NSEvent.addLocalMonitorForEvents(matching: .rightMouseDown) { [weak games] event in
                guard let games, event.window === w, games.tab == .tennis, games.tennis.isPlayer else { return event }
                games.tennis.swing(lob: true)
                return nil
            }
            // The office: arrow keys or WASD walk me around.
            NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp]) { [weak games] event in
                guard let games, event.window === w, games.tab == .office,
                      let direction = Self.direction(event.keyCode) else { return event }
                let down = event.type == .keyDown
                if down, !event.modifierFlags.intersection([.command, .control, .option]).isEmpty { return event }
                games.office.key(direction, down: down)
                return nil
            }
            w.setFrameAutosaveName("GamesWindow")
            if !w.setFrameUsingName("GamesWindow") { w.center() }
            // Room for the coin toss (older saved sizes were shorter).
            w.contentMinSize = NSSize(width: 560, height: 540)
            if w.frame.height < 540 + 28 { w.setContentSize(NSSize(width: max(w.frame.width, 560), height: 540)) }
            window = w
            fit(games.tab, office: games.office.style)
        }
        if activate {
            NSApp.activate(ignoringOtherApps: true)
            window?.makeKeyAndOrderFront(nil)
        } else {
            window?.orderFrontRegardless()
        }
    }

    private static func direction(_ keyCode: UInt16) -> OfficeStore.Direction? {
        switch keyCode {
        case 126, 13: .up      // ↑ W
        case 125, 1: .down     // ↓ S
        case 123, 0: .left     // ← A
        case 124, 2: .right    // → D
        default: nil
        }
    }

    /// The office needs a bigger window than the other games. Keeps the top middle in place.
    func fit(_ tab: GameStore.Tab, office: OfficeStyle) {
        guard let window else { return }
        var size = tab == .office ? office.window : NSSize(width: 560, height: 540)
        // On a small screen the picture shrinks to fit.
        if let screen = (window.screen ?? NSScreen.main)?.visibleFrame {
            size = NSSize(width: min(size.width, screen.width - 20), height: min(size.height, screen.height - 40))
        }
        var frame = window.frameRect(forContentRect: NSRect(origin: .zero, size: size))
        frame.origin = NSPoint(x: window.frame.midX - frame.width / 2, y: window.frame.maxY - frame.height)
        if let screen = (window.screen ?? NSScreen.main)?.visibleFrame {
            frame.origin.x = max(screen.minX, min(frame.origin.x, screen.maxX - frame.width))
            frame.origin.y = max(screen.minY, min(frame.origin.y, screen.maxY - frame.height))
        }
        window.contentMinSize = size
        window.setFrame(frame, display: true, animate: window.isVisible)
    }

    var isVisible: Bool { window?.isVisible == true }
    var nsWindow: NSWindow? { window }
}

// MARK: - Views

struct GamesView: View {
    @EnvironmentObject private var games: GameStore

    var body: some View {
        VStack(spacing: 14) {
            Picker("", selection: $games.tab) {
                ForEach(GameStore.Tab.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 400)
            .padding(.top, 34)

            switch games.tab {
            case .coin: CoinView()
            case .pong: PongView()
            case .tennis: TennisView().environmentObject(games.tennis)
            case .office: OfficeView().environmentObject(games.office)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black)
        .preferredColorScheme(.dark)
    }
}

private struct CoinView: View {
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

            Text(games.isInRoom() ? "Everyone in your room sees the flip." : "Only you see it. Join a room to flip for everyone.")
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.45))
            Spacer(minLength: 0)
        }
        .padding(.bottom, 20)
    }

    private func progress(at date: Date) -> Double {
        guard let start = games.flipStartedAt else { return 1 }
        return min(1, date.timeIntervalSince(start) / GameStore.flipDuration)
    }

    private func angle(at date: Date) -> Double {
        let p = progress(at: date)
        let eased = 1 - pow(1 - p, 3)
        let end = 360.0 * 6 + (games.coinHeads ? 0 : 180)
        return games.flipStartedAt == nil ? 0 : end * eased
    }

    private var caption: String {
        guard let by = games.flipBy else { return "Heads or tails?" }
        if !games.flipLanded { return "\(by) flipped…" }
        return "\(by) flipped: \(games.coinHeads ? "Heads" : "Tails")"
    }
}

private struct CoinFace: View {
    let tails: Bool

    var body: some View {
        ZStack {
            Circle()
                .fill(LinearGradient(colors: [Color(red: 1, green: 0.86, blue: 0.4), Color(red: 0.85, green: 0.6, blue: 0.15)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
            Circle()
                .strokeBorder(Color(red: 0.7, green: 0.48, blue: 0.1), lineWidth: 6)
                .padding(8)
            VStack(spacing: 2) {
                Text(tails ? "T" : "H")
                    .font(.system(size: 58, weight: .heavy, design: .rounded))
                Text(tails ? "TAILS" : "HEADS")
                    .font(.system(size: 12, weight: .bold))
                    .tracking(2)
            }
            .foregroundStyle(Color(red: 0.45, green: 0.3, blue: 0.05))
            // The back of the coin is seen upside down while it turns.
            .scaleEffect(x: 1, y: tails ? -1 : 1)
        }
    }
}

private struct PongView: View {
    @EnvironmentObject private var games: GameStore

    var body: some View {
        VStack(spacing: 10) {
            scoreLine
            table
            controls
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 18)
    }

    private var scoreLine: some View {
        HStack {
            player(games.left, alignment: .leading)
            Spacer()
            Text("\(games.scoreL)  :  \(games.scoreR)")
                .font(.system(size: 22, weight: .bold, design: .monospaced))
                .foregroundStyle(.white)
            Spacer()
            player(games.right, alignment: .trailing)
        }
        .frame(height: 26)
    }

    private func player(_ id: UUID?, alignment: HorizontalAlignment) -> some View {
        HStack(spacing: 6) {
            if let id {
                Circle().fill(games.colorFor(id)).frame(width: 8, height: 8)
                Text(id == games.me ? "You" : games.nameFor(id))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
            } else {
                Text("Empty seat")
                    .font(.system(size: 13))
                    .foregroundStyle(.white.opacity(0.35))
            }
        }
        .frame(width: 150, alignment: alignment == .leading ? .leading : .trailing)
    }

    private var table: some View {
        GeometryReader { geo in
            let scale = geo.size.width
            TimelineView(.animation) { context in
                Canvas { ctx, size in
                    // Centre line
                    var line = Path()
                    line.move(to: CGPoint(x: size.width / 2, y: 6))
                    line.addLine(to: CGPoint(x: size.width / 2, y: size.height - 6))
                    ctx.stroke(line, with: .color(.white.opacity(0.18)), style: StrokeStyle(lineWidth: 2, dash: [6, 8]))
                    // Paddles
                    for (x, y, id) in [(Table.paddleInset, games.paddleL, games.left), (1 - Table.paddleInset, games.paddleR, games.right)] where id != nil {
                        let rect = CGRect(x: (x - Table.paddleWidth / 2) * scale, y: (y - Table.paddleHeight / 2) * scale,
                                          width: Table.paddleWidth * scale, height: Table.paddleHeight * scale)
                        ctx.fill(Path(roundedRect: rect, cornerRadius: rect.width / 2), with: .color(games.colorFor(id!)))
                    }
                    // Ball
                    if games.phase == .playing || games.phase == .serving {
                        let b = games.ballNow(context.date)
                        let r = Table.ball * scale
                        ctx.fill(Path(ellipseIn: CGRect(x: b.x * scale - r, y: b.y * scale - r, width: r * 2, height: r * 2)), with: .color(.white))
                    }
                }
            }
            .background(RoundedRectangle(cornerRadius: 12).fill(Color(white: 0.06)))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.white.opacity(0.1)))
            .overlay { overlayMessage }
            .onContinuousHover(coordinateSpace: .local) { phase in
                if case .active(let p) = phase { games.pointer(at: p.y / scale) }
            }
        }
        .aspectRatio(1 / Table.height, contentMode: .fit)
    }

    @ViewBuilder private var overlayMessage: some View {
        if !games.isInRoom() {
            message("Join a room to play ping pong with your teammates.")
        } else if games.phase == .over, let w = games.winner {
            message(w == games.me ? "You win! 🏓" : "\(games.nameFor(w)) wins!")
        } else if games.left == nil || games.right == nil {
            message(games.isPlayer ? "Waiting for someone to join…" : "Two players needed. Click Play to take a paddle.")
        }
    }

    private func message(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(.white.opacity(0.8))
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(Capsule().fill(Color.black.opacity(0.7)))
    }

    private var controls: some View {
        HStack(spacing: 10) {
            if games.isPlayer {
                if games.phase == .over, games.left != nil, games.right != nil {
                    pill("Play again", primary: true, action: games.playAgain)
                }
                pill("Leave table", primary: false, action: games.leaveTable)
                Text("Move your mouse up and down over the table. First to \(Table.winningScore).")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.45))
            } else if games.isInRoom() {
                if games.left == nil || games.right == nil {
                    pill("Play", primary: true, action: games.play)
                }
                Text(games.left != nil && games.right != nil ? "Watching" : "Anyone else in the room can watch.")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.45))
            }
        }
        .frame(height: 30)
    }

    private func pill(_ title: String, primary: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(primary ? .black : .white)
                .padding(.horizontal, 14)
                .frame(height: 28)
                .background(Capsule().fill(primary ? Color.white : Color.white.opacity(0.12)))
        }
        .buttonStyle(.plain)
    }
}
