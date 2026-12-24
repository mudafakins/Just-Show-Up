import SwiftUI

// Table tennis for two people in a room (everyone else watching), or against the computer.
// The first player (side A) is the referee and runs the ball, the score, the serve and the
// computer player; the second player (side B) sends where their bat is and when they swing.
//
// The table, in units of its width: x across (-0.5 … 0.5 is on it), y along (0 = A's end,
// `length` = B's end, net in the middle), z up from the table top.

enum Pong {
    static let length = 1.8
    static var net: Double { length / 2 }
    static let netHeight = 0.1
    static let gravity = 2.4
    static let bounce = 0.85, drag = 0.95
    static let reach = 0.2
    static let reachHeight = 0.55
    /// How far below the table top the ball is out of play.
    static let floor = -0.35
    static let swingTime = 0.3
    static let batSpeed = 4.0
    static let winningScore = 11
    /// The seat id the computer player sits in (the same on every Mac and PC).
    static let computer = UUID(uuidString: "C0C0C0C0-0000-4000-8000-000000000001")!
}

struct PongPoint { var x, y, z: Double }

/// How well the computer plays.
enum ComputerLevel: String, CaseIterable, Identifiable {
    case easy = "Easy", medium = "Medium", hard = "Hard"
    var id: String { rawValue }
    var speed: Double { switch self { case .easy: 0.55; case .medium: 0.8; case .hard: 1.0 } }
    var reaction: Double { switch self { case .easy: 0.35; case .medium: 0.2; case .hard: 0.1 } }
    var miss: Double { switch self { case .easy: 0.25; case .medium: 0.16; case .hard: 0.08 } }
    var aim: Double { switch self { case .easy: 0.12; case .medium: 0.24; case .hard: 0.36 } }
}

@MainActor
final class TableTennisGame: ObservableObject {
    /// The time; the self-test plays whole matches with a faster one.
    static var time: () -> Date = { Date() }
    private func clock() -> Date { Self.time() }

    enum Phase: String { case lobby, serving, playing, over }

    weak var host: GameStore?

    @Published var a: UUID?       // the referee's side
    @Published var b: UUID?
    @Published var scoreA = 0
    @Published var scoreB = 0
    @Published var phase: Phase = .lobby
    @Published var winner: UUID?
    @Published var server: UUID?
    @Published var level: ComputerLevel = .medium

    var ball = PongPoint(x: 0, y: 0.2, z: 0.2)
    var velocity = PongPoint(x: 0, y: 0, z: 0)
    var posA = PongPoint(x: 0.1, y: -0.12, z: 0)
    var posB = PongPoint(x: -0.1, y: Pong.length + 0.12, z: 0)
    /// When each player last moved (to show them running).
    var movedA = Date.distantPast
    var movedB = Date.distantPast
    private var target: PongPoint?
    var swingA: Date?
    var swingB: Date?
    private var lastHitter: UUID?
    /// Bounces on the hitter's own side (a serve's first) and on the other.
    private var bouncesHere = 0, bouncesThere = 0
    private var isServe = false
    private var rallyHits = 0
    private var pointOverAt: Date?
    private var pendingPointTo: UUID?
    private var ballReceivedAt = Date()
    private var lastFromReferee = Date.distantPast
    private var lastSent = Date.distantPast
    private var lastTableSent = Date.distantPast
    private var tick: Timer?
    private var lastStep = Date()
    private var pointsPlayed = 0

    // The computer player's thinking.
    private var cpuGoal = PongPoint(x: 0, y: Pong.length + 0.12, z: 0)
    private var cpuNextLook = Date.distantPast
    private var cpuWillMiss = false
    private var cpuDecidedFor = -1
    private var cpuServeAt: Date?

    var me: UUID? { host?.me }
    var isReferee: Bool { me != nil && a == me }
    var isB: Bool { me != nil && b == me }
    var isPlayer: Bool { isReferee || isB }
    var vsComputer: Bool { b == Pong.computer }
    /// Players see themselves at the bottom; B sees the table turned round.
    var viewFromB: Bool { isB }

    func name(_ id: UUID) -> String {
        id == Pong.computer ? "Computer (\(level.rawValue))" : id == me ? "You" : host?.nameFor(id) ?? "Teammate"
    }

    func color(_ id: UUID) -> Color {
        id == Pong.computer ? Color(red: 0.75, green: 0.75, blue: 0.78) : host?.colorFor(id) ?? .pink
    }

    // MARK: Seats

    func play() {
        guard let host, let me, host.isInRoom(), !isPlayer else { return }
        if a == nil {
            a = me; host.send(GameMessage(t: .pongSeat, side: "A"), true)
        } else if b == nil || vsComputer {
            b = me; host.send(GameMessage(t: .pongSeat, side: "B"), true)
        } else { return }
        seatsChanged(newPlayer: true)
    }

    /// I play the computer: I take side A, it takes side B. Works outside a room too.
    func playComputer(_ level: ComputerLevel) {
        guard let me, a == nil || a == me, b == nil || vsComputer else { return }
        self.level = level
        a = me
        b = Pong.computer
        host?.send(GameMessage(t: .pongSeat, side: "A"), true)
        startMatch()
        startTicking()
    }

    func leaveTable() {
        guard isPlayer, let me else { return }
        host?.send(GameMessage(t: .pongLeave), true)
        if vsComputer { b = nil }
        playerLeft(me)
    }

    func playAgain() {
        guard isPlayer, phase == .over, a != nil, b != nil else { return }
        if isReferee { startMatch() } else { host?.send(GameMessage(t: .pongAgain), true) }
    }

    private func seatsChanged(newPlayer: Bool) {
        if isReferee, b != nil, newPlayer || phase == .lobby || phase == .over { startMatch() }
        startTicking()
    }

    private func startMatch() {
        scoreA = 0; scoreB = 0; winner = nil; pointsPlayed = 0
        posA = PongPoint(x: 0.1, y: -0.12, z: 0)
        posB = PongPoint(x: -0.1, y: Pong.length + 0.12, z: 0)
        newServe()
    }

    /// Serve changes every two points.
    private func newServe() {
        server = (pointsPlayed / 2) % 2 == 0 ? a : b
        phase = .serving
        lastHitter = nil; bouncesHere = 0; bouncesThere = 0; isServe = false; rallyHits = 0
        cpuServeAt = server == Pong.computer ? clock().addingTimeInterval(.random(in: 0.9 ... 1.5)) : nil
        placeBallWithServer()
        sendTable()
    }

    private func placeBallWithServer() {
        let p = server == a ? posA : posB
        ball = PongPoint(x: p.x, y: server == a ? -0.1 : Pong.length + 0.1, z: 0.216)
        velocity = PongPoint(x: 0, y: 0, z: 0)
    }

    private func playerLeft(_ id: UUID) {
        guard id == a || id == b else { return }
        let other = id == a ? b : a
        if phase == .playing || phase == .serving, let other, other != Pong.computer { winner = other; phase = .over }
        else if phase != .over { phase = .lobby }
        if id == a { a = nil }
        if id == b { b = nil }
        if a == nil, b == Pong.computer { b = nil }
        if a == nil, b == nil { phase = .lobby; winner = nil; scoreA = 0; scoreB = 0 }
        if a == nil, let other = b {
            a = other; b = nil; swap(&scoreA, &scoreB); swap(&posA, &posB)
            posA.y = Pong.length - posA.y; posB.y = Pong.length - posB.y
        }
        if isReferee { sendTable() }
        if a == nil, b == nil { tick?.invalidate(); tick = nil }
    }

    func peersChanged() {
        guard let host else { return }
        let peers = host.roomPeers()
        for id in [a, b].compactMap({ $0 }) where id != me && id != Pong.computer && !peers.contains(id) { playerLeft(id) }
        // Out of a room, only my game against the computer carries on.
        if !host.isInRoom(), !(a == me && vsComputer) {
            a = nil; b = nil; phase = .lobby; winner = nil; tick?.invalidate(); tick = nil
        }
    }

    // MARK: Messages

    func receive(_ m: GameMessage, from user: UUID) {
        switch m.t {
        case .pongSeat:
            if m.side == "A" {
                if a == nil || a == user { a = user }
                else if let current = a, user.uuidString < current.uuidString { a = user; if b == nil { b = current } }
                else if b == nil || vsComputer { b = user }
            } else if b == nil || b == user || vsComputer { b = user }
            if a == b { b = nil }
            seatsChanged(newPlayer: true)
        case .pongTable:
            a = m.left; b = m.right; scoreA = m.scoreL ?? 0; scoreB = m.scoreR ?? 0
            winner = m.winner; server = m.server
            if let raw = m.side, let l = ComputerLevel(rawValue: raw) { level = l }
            phase = Phase(rawValue: m.phase ?? "lobby") ?? .lobby
            lastFromReferee = clock()
            startTicking()
        case .pongBall:
            guard !isReferee, let bx = m.bx, let by = m.by, let bz = m.bz else { return }
            if phase == .playing, let vy = m.vy, let vz = m.vz, host?.office.isAtTableTennis == true {
                if vy * velocity.y < 0 || (velocity.y == 0 && vy != 0) { PongSounds.bat() } else if velocity.z < 0, vz > 0 { PongSounds.table() }
            }
            ball = PongPoint(x: bx, y: by, z: bz)
            velocity = PongPoint(x: m.vx ?? 0, y: m.vy ?? 0, z: m.vz ?? 0)
            if let x = m.x, let y = m.y {
                if hypot(x - posA.x, y - posA.y) > 0.002 { movedA = clock() }
                posA = PongPoint(x: x, y: y, z: 0)
            }
            // When B is the computer, the referee sends its spot and swing too.
            if vsComputer, let x = m.cx, let y = m.cy {
                if hypot(x - posB.x, y - posB.y) > 0.002 { movedB = clock() }
                posB = PongPoint(x: x, y: y, z: 0)
                if m.swingingB == true, !swinging(swingB, clock()) { swingB = clock() }
            }
            if m.swinging == true, !swinging(swingA, clock()) { swingA = clock() }
            ballReceivedAt = clock(); lastFromReferee = clock()
        case .pongPlayer:
            guard user == b, let x = m.x, let y = m.y else { return }
            if hypot(x - posB.x, y - posB.y) > 0.002 { movedB = clock() }
            posB = PongPoint(x: x, y: y, z: 0)
        case .pongSwing:
            guard user == b else { return }
            if let x = m.x, let y = m.y { posB = PongPoint(x: x, y: y, z: 0) }
            swingB = clock()
        case .pongLeave:
            playerLeft(user)
        case .pongAgain:
            if isReferee, phase == .over { startMatch() }
        default:
            break
        }
    }

    private func sendTable() {
        lastTableSent = clock()
        host?.send(GameMessage(t: .pongTable, side: vsComputer ? level.rawValue : nil, left: a, right: b, scoreL: scoreA, scoreR: scoreB,
                               phase: phase.rawValue, winner: winner, server: server), true)
    }

    // MARK: Me

    /// The pointer moved over the table; my bat follows it, round my end.
    func pointer(at p: PongPoint) {
        guard isPlayer else { return }
        let back = min(max(isReferee ? p.y : Pong.length - p.y, -0.4), 0.3)
        target = PongPoint(x: min(max(p.x, -0.8), 0.8), y: isReferee ? back : Pong.length - back, z: 0)
    }

    /// Click: hit the ball.
    func swing() {
        guard isPlayer, phase == .serving || phase == .playing else { return }
        let now = clock()
        if isReferee {
            if swinging(swingA, now) { return }
            swingA = now
        } else {
            if swinging(swingB, now) { return }
            swingB = now
            host?.send(GameMessage(t: .pongSwing, y: posB.y, x: posB.x), true)
        }
        PongSounds.swish()
    }

    // MARK: Clock

    private func startTicking() {
        guard tick == nil, a != nil || b != nil else { return }
        let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.step() }
        }
        RunLoop.main.add(timer, forMode: .common)
        tick = timer
    }

    func step() {
        let now = clock()
        let dt = min(now.timeIntervalSince(lastStep), 0.05)
        lastStep = now
        moveMe(dt, now)
        if isReferee {
            if vsComputer { computerStep(dt, now) }
            refereeStep(dt, now)
        } else {
            if isB, now.timeIntervalSince(lastSent) > 1.0 / 30 {
                lastSent = now
                host?.send(GameMessage(t: .pongPlayer, y: posB.y, x: posB.x), false)
            }
            if phase == .playing || phase == .serving, now.timeIntervalSince(lastFromReferee) > 4, let ref = a { playerLeft(ref) }
        }
        objectWillChange.send()
    }

    private func moveMe(_ dt: Double, _ now: Date) {
        guard let target, isPlayer else { return }
        var p = isReferee ? posA : posB
        if run(&p, to: target, speed: Pong.batSpeed, dt: dt) { if isReferee { movedA = now } else { movedB = now } }
        if isReferee { posA = p } else { posB = p }
    }

    @discardableResult
    private func run(_ p: inout PongPoint, to goal: PongPoint, speed: Double, dt: Double) -> Bool {
        let dx = goal.x - p.x, dy = goal.y - p.y
        let d = hypot(dx, dy)
        guard d > 0.004 else { return false }
        let stepLen = min(d, speed * dt)
        p.x += dx / d * stepLen; p.y += dy / d * stepLen
        return true
    }

    func swinging(_ start: Date?, _ now: Date) -> Bool {
        start.map { now.timeIntervalSince($0) < Pong.swingTime } ?? false
    }

    // MARK: The computer player (side B, run by the referee)

    private func computerStep(_ dt: Double, _ now: Date) {
        let cpu = Pong.computer
        let comingToMe = phase == .playing && lastHitter != nil && lastHitter != cpu
        if now >= cpuNextLook {
            cpuNextLook = now.addingTimeInterval(level.reaction)
            if comingToMe, velocity.y > 0.01 {
                // Where will the ball be when it comes off the table?
                let depth = Pong.length + 0.1, t = max(0, (depth - ball.y) / velocity.y)
                cpuGoal = PongPoint(x: ball.x + velocity.x * t + Double.random(in: -0.05 ... 0.05) * (1.2 - level.speed), y: depth, z: 0)
            } else {
                cpuGoal = PongPoint(x: 0, y: Pong.length + 0.12, z: 0)
            }
        }
        if run(&posB, to: cpuGoal, speed: Pong.batSpeed * 0.5 * level.speed, dt: dt) { movedB = now }

        if phase == .serving, server == cpu, let at = cpuServeAt, now >= at {
            cpuServeAt = nil
            swingB = now
        }
        guard comingToMe, !swinging(swingB, now) else { return }
        if cpuDecidedFor != rallyHits {
            cpuDecidedFor = rallyHits
            cpuWillMiss = Double.random(in: 0 ... 1) < level.miss
        }
        guard !cpuWillMiss else { return }
        if bouncesThere > 0, hypot(ball.x - posB.x, ball.y - posB.y) < Pong.reach * 0.75, ball.z < Pong.reachHeight { swingB = now }
    }

    // MARK: The referee

    private func refereeStep(_ dt: Double, _ now: Date) {
        switch phase {
        case .serving:
            placeBallWithServer()
            let serverSwung = server == a ? swinging(swingA, now) : swinging(swingB, now)
            if serverSwung, let server {
                serve(by: server)
                phase = .playing
                sendTable()
            }
        case .playing:
            if let at = pointOverAt {
                if now >= at { pointOverAt = nil; finishPoint() }
            } else {
                physics(dt)
                tryHit(a, pos: posA, swing: swingA, now: now)
                tryHit(b, pos: posB, swing: swingB, now: now)
            }
        default:
            break
        }
        if now.timeIntervalSince(lastSent) > 1.0 / 30 {
            lastSent = now
            var m = GameMessage(t: .pongBall, bx: ball.x, by: ball.y, vx: velocity.x, vy: velocity.y, y: posA.y, x: posA.x,
                                bz: ball.z, vz: velocity.z, swinging: swinging(swingA, now))
            if vsComputer { m.cx = posB.x; m.cy = posB.y; m.swingingB = swinging(swingB, now) }
            host?.send(m, false)
        }
        if now.timeIntervalSince(lastTableSent) > 1 { sendTable() }
    }

    private func physics(_ dt: Double) {
        let prevY = ball.y
        ball.x += velocity.x * dt
        ball.y += velocity.y * dt
        velocity.z -= Pong.gravity * dt
        ball.z += velocity.z * dt
        let hitter = lastHitter, receiver = hitter == a ? b : a
        if (prevY - Pong.net) * (ball.y - Pong.net) < 0, ball.z < Pong.netHeight, ball.z > Pong.floor, abs(ball.x) < 0.6 {
            velocity = PongPoint(x: 0, y: -velocity.y * 0.1, z: 0)
            ball.y = prevY
            return endPoint(winner: receiver)
        }
        let isOverTable = abs(ball.x) <= 0.51 && ball.y >= -0.01 && ball.y <= Pong.length + 0.01
        if ball.z <= 0, velocity.z < 0, isOverTable, ball.z > -0.12 {
            ball.z = 0
            velocity.z = -velocity.z * Pong.bounce
            velocity.x *= Pong.drag; velocity.y *= Pong.drag
            PongSounds.table()
            if (hitter == a) == (ball.y > Pong.net) { bouncesThere += 1 } else { bouncesHere += 1 }
            // A serve bounces once on the server's side first; anything else only on the other.
            if bouncesHere > (isServe ? 1 : 0) { return endPoint(winner: receiver) }
            if isServe, bouncesThere == 1, bouncesHere == 0 { return endPoint(winner: receiver) }
            if bouncesThere >= 2 { return endPoint(winner: hitter) }
        }
        if ball.z < Pong.floor || ball.y < -1.2 || ball.y > Pong.length + 1.2 || abs(ball.x) > 1.5 { endPoint(winner: bouncesThere > 0 ? hitter : receiver) }
    }

    private func tryHit(_ player: UUID?, pos: PongPoint, swing: Date?, now: Date) {
        // Only once it has bounced on my side.
        guard let player, let start = swing, now.timeIntervalSince(start) < Pong.swingTime, lastHitter != player, bouncesThere == 1 else { return }
        let dx = ball.x - pos.x, dy = ball.y - pos.y
        guard hypot(dx, dy) < Pong.reach, ball.z < Pong.reachHeight else { return }
        // Early swing pulls it one way, late the other; so does hitting it off the middle of the bat.
        let timing = (now.timeIntervalSince(start) / Pong.swingTime) - 0.5
        let tx = player == Pong.computer ? (posA.x > 0 ? -1.0 : 1.0) * level.aim + Double.random(in: -0.08 ... 0.08)
            : ball.x * 0.3 + timing * 0.7 + dx * 1.6 + Double.random(in: -0.04 ... 0.04)
        hit(by: player, to: max(-0.44, min(0.44, tx)))
    }

    /// Down on my own side, over the net, and down on the other.
    private func serve(by player: UUID) {
        let way = player == a ? 1.0 : -1.0
        velocity = PongPoint(x: (-ball.x * 0.6 + .random(in: -0.12 ... 0.12) - ball.x) / 1.05, y: 1.404 * way, z: -0.29)
        begin(player, isServe: true)
    }

    private func hit(by player: UUID, to tx: Double) {
        let from = ball, ty = player == a ? Pong.length - 0.34 : 0.34
        // Every hit in a rally is a little quicker.
        let time = max(0.54, 0.86 * pow(0.96, Double(rallyHits)))
        ball.z = max(from.z, 0.12)
        velocity = PongPoint(x: (tx - from.x) / time, y: (ty - from.y) / time, z: (0.5 * Pong.gravity * time * time - ball.z) / time)
        begin(player, isServe: false)
    }

    private func begin(_ player: UUID, isServe: Bool) {
        rallyHits += 1
        lastHitter = player
        bouncesHere = 0; bouncesThere = 0
        self.isServe = isServe
        PongSounds.bat()
    }

    private func endPoint(winner: UUID?) {
        guard pointOverAt == nil else { return }
        pendingPointTo = winner
        pointOverAt = clock().addingTimeInterval(0.8)
    }

    private func finishPoint() {
        if pendingPointTo == a { scoreA += 1 } else { scoreB += 1 }
        pointsPlayed += 1
        if scoreA >= Pong.winningScore || scoreB >= Pong.winningScore {
            phase = .over
            winner = scoreA > scoreB ? a : b
            sendTable()
        } else {
            newServe()
        }
    }

    /// Where to draw the ball: the referee's own, or the last update carried forward.
    func ballNow(_ now: Date) -> PongPoint {
        guard !isReferee, phase == .playing else { return ball }
        let t = min(now.timeIntervalSince(ballReceivedAt), 0.15)
        return PongPoint(x: ball.x + velocity.x * t, y: ball.y + velocity.y * t,
                          z: { let z = ball.z + velocity.z * t - 0.5 * Pong.gravity * t * t; return ball.z >= 0 && abs(ball.x) < 0.5 && ball.y > 0 && ball.y < Pong.length ? max(0, z) : z }())
    }

    func swingStart(_ id: UUID?) -> Date? { id == a ? swingA : swingB }
    func lastMoved(_ id: UUID?) -> Date { id == a ? movedA : movedB }
}

/// Soft, and only on my own Mac. Whoever isn't the referee hears the ball from its updates.
@MainActor
enum PongSounds {
    static func bat() { play("pong-bat", 0.3) { t, hiss in (sin(2 * .pi * 720 * t) * 0.8 + hiss * 0.3) * exp(-t * 60) } }
    static func table() { play("pong-table", 0.22) { t, hiss in (sin(2 * .pi * 1250 * t) * 0.8 + hiss * 0.2) * exp(-t * 75) } }
    static func swish() { play("pong-swish", 0.05) { t, hiss in hiss * sin(.pi * min(1, t / 0.12)) } }
    private static func play(_ key: String, _ volume: Float, _ wave: @escaping (Double, Double) -> Double) { OfficeSounds.make(key, volume, 0.12) { t, hiss, _ in wave(t, hiss) } }
}
