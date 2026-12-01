import AppKit
import SwiftUI

// Tennis for two people in a room (everyone else watching), or against the computer.
// Same set-up as ping pong: the first player (side A) is the referee and runs the
// ball, the score, the serve and the computer player; the second player (side B)
// sends where they stand and when they swing.
//
// The court, in court units: x across (-0.5 … 0.5 is in), y along (0 = A's baseline,
// `length` = B's baseline, net in the middle), z up.

enum Court {
    static let length = 2.2
    static var net: Double { length / 2 }
    static let netHeight = 0.07
    static let serviceDepth = 0.55
    static let gravity = 2.4
    static let reach = 0.2
    static let reachHeight = 0.5
    static let swingTime = 0.3
    static let runSpeed = 2.1
    static let winningScore = 11
    /// The seat id the computer player sits in (the same on every Mac and PC).
    static let computer = UUID(uuidString: "C0C0C0C0-0000-4000-8000-000000000001")!
}

struct CourtPoint { var x, y, z: Double }

/// How well the computer plays.
enum ComputerLevel: String, CaseIterable, Identifiable {
    case easy = "Easy", medium = "Medium", hard = "Hard"
    var id: String { rawValue }
    var speed: Double { switch self { case .easy: 0.55; case .medium: 0.8; case .hard: 1.0 } }
    var reaction: Double { switch self { case .easy: 0.35; case .medium: 0.2; case .hard: 0.1 } }
    var miss: Double { switch self { case .easy: 0.25; case .medium: 0.12; case .hard: 0.05 } }
    var lob: Double { switch self { case .easy: 0.05; case .medium: 0.2; case .hard: 0.35 } }
    var aim: Double { switch self { case .easy: 0.15; case .medium: 0.28; case .hard: 0.4 } }
}

@MainActor
final class TennisGame: ObservableObject {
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

    var ball = CourtPoint(x: 0, y: 0.2, z: 0.2)
    var velocity = CourtPoint(x: 0, y: 0, z: 0)
    var posA = CourtPoint(x: 0.1, y: -0.15, z: 0)
    var posB = CourtPoint(x: -0.1, y: Court.length + 0.15, z: 0)
    /// When each player last moved (to show them running).
    var movedA = Date.distantPast
    var movedB = Date.distantPast
    private var target: CourtPoint?
    var swingA: Date?
    var swingB: Date?
    private var lobA = false
    private var lobB = false
    private var lastHitter: UUID?
    private var bounces = 0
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
    private var cpuGoal = CourtPoint(x: 0, y: Court.length + 0.15, z: 0)
    private var cpuNextLook = Date.distantPast
    private var cpuWillMiss = false
    private var cpuDecidedFor = -1
    private var cpuServeAt: Date?

    var me: UUID? { host?.me }
    var isReferee: Bool { me != nil && a == me }
    var isB: Bool { me != nil && b == me }
    var isPlayer: Bool { isReferee || isB }
    var vsComputer: Bool { b == Court.computer }
    /// Players see themselves at the bottom; B sees the court turned round.
    var viewFromB: Bool { isB }

    func name(_ id: UUID) -> String {
        id == Court.computer ? "Computer (\(level.rawValue))" : id == me ? "You" : host?.nameFor(id) ?? "Teammate"
    }

    func color(_ id: UUID) -> Color {
        id == Court.computer ? Color(red: 0.75, green: 0.75, blue: 0.78) : host?.colorFor(id) ?? .pink
    }

    // MARK: Seats

    func play() {
        guard let host, let me, host.isInRoom(), !isPlayer else { return }
        if a == nil {
            a = me; host.send(GameMessage(t: .tennisSeat, side: "A"), true)
        } else if b == nil || vsComputer {
            b = me; host.send(GameMessage(t: .tennisSeat, side: "B"), true)
        } else { return }
        seatsChanged(newPlayer: true)
    }

    /// I play the computer: I take side A, it takes side B. Works outside a room too.
    func playComputer(_ level: ComputerLevel) {
        guard let me, a == nil || a == me, b == nil || vsComputer else { return }
        self.level = level
        a = me
        b = Court.computer
        host?.send(GameMessage(t: .tennisSeat, side: "A"), true)
        startMatch()
        startTicking()
    }

    func leaveTable() {
        guard isPlayer, let me else { return }
        host?.send(GameMessage(t: .tennisLeave), true)
        if vsComputer { b = nil }
        playerLeft(me)
    }

    func playAgain() {
        guard isPlayer, phase == .over, a != nil, b != nil else { return }
        if isReferee { startMatch() } else { host?.send(GameMessage(t: .tennisAgain), true) }
    }

    private func seatsChanged(newPlayer: Bool) {
        if isReferee, b != nil, newPlayer || phase == .lobby || phase == .over { startMatch() }
        startTicking()
    }

    private func startMatch() {
        scoreA = 0; scoreB = 0; winner = nil; pointsPlayed = 0
        posA = CourtPoint(x: 0.1, y: -0.15, z: 0)
        posB = CourtPoint(x: -0.1, y: Court.length + 0.15, z: 0)
        newServe()
    }

    /// Serve changes every two points.
    private func newServe() {
        server = (pointsPlayed / 2) % 2 == 0 ? a : b
        phase = .serving
        lastHitter = nil; bounces = 0; rallyHits = 0
        cpuServeAt = server == Court.computer ? Date().addingTimeInterval(.random(in: 0.9 ... 1.5)) : nil
        placeBallWithServer()
        sendTable()
    }

    private func placeBallWithServer() {
        let p = server == a ? posA : posB
        ball = CourtPoint(x: p.x + 0.06, y: p.y, z: 0.2)
        velocity = CourtPoint(x: 0, y: 0, z: 0)
    }

    private func playerLeft(_ id: UUID) {
        guard id == a || id == b else { return }
        let other = id == a ? b : a
        if phase == .playing || phase == .serving, let other, other != Court.computer { winner = other; phase = .over }
        else if phase != .over { phase = .lobby }
        if id == a { a = nil }
        if id == b { b = nil }
        if a == nil, b == Court.computer { b = nil }
        if a == nil, b == nil { phase = .lobby; winner = nil; scoreA = 0; scoreB = 0 }
        if a == nil, let other = b {
            a = other; b = nil; swap(&scoreA, &scoreB); swap(&posA, &posB)
            posA.y = Court.length - posA.y; posB.y = Court.length - posB.y
        }
        if isReferee { sendTable() }
        if a == nil, b == nil { tick?.invalidate(); tick = nil }
    }

    func peersChanged() {
        guard let host else { return }
        let peers = host.roomPeers()
        for id in [a, b].compactMap({ $0 }) where id != me && id != Court.computer && !peers.contains(id) { playerLeft(id) }
        // Out of a room, only my game against the computer carries on.
        if !host.isInRoom(), !(a == me && vsComputer) {
            a = nil; b = nil; phase = .lobby; winner = nil; tick?.invalidate(); tick = nil
        }
    }

    // MARK: Messages

    func receive(_ m: GameMessage, from user: UUID) {
        switch m.t {
        case .tennisSeat:
            if m.side == "A" {
                if a == nil || a == user { a = user }
                else if let current = a, user.uuidString < current.uuidString { a = user; if b == nil { b = current } }
                else if b == nil || vsComputer { b = user }
            } else if b == nil || b == user || vsComputer { b = user }
            if a == b { b = nil }
            seatsChanged(newPlayer: true)
        case .tennisTable:
            a = m.left; b = m.right; scoreA = m.scoreL ?? 0; scoreB = m.scoreR ?? 0
            winner = m.winner; server = m.server
            if let raw = m.side, let l = ComputerLevel(rawValue: raw) { level = l }
            phase = Phase(rawValue: m.phase ?? "lobby") ?? .lobby
            lastFromReferee = Date()
            startTicking()
        case .tennisBall:
            guard !isReferee, let bx = m.bx, let by = m.by, let bz = m.bz else { return }
            ball = CourtPoint(x: bx, y: by, z: bz)
            velocity = CourtPoint(x: m.vx ?? 0, y: m.vy ?? 0, z: m.vz ?? 0)
            if let x = m.x, let y = m.y {
                if hypot(x - posA.x, y - posA.y) > 0.002 { movedA = Date() }
                posA = CourtPoint(x: x, y: y, z: 0)
            }
            // When B is the computer, the referee sends its spot and swing too.
            if vsComputer, let x = m.cx, let y = m.cy {
                if hypot(x - posB.x, y - posB.y) > 0.002 { movedB = Date() }
                posB = CourtPoint(x: x, y: y, z: 0)
                if m.lob == true, !swinging(swingB, Date()) { swingB = Date() }
            }
            if m.swinging == true, !swinging(swingA, Date()) { swingA = Date() }
            ballReceivedAt = Date(); lastFromReferee = Date()
        case .tennisPlayer:
            guard user == b, let x = m.x, let y = m.y else { return }
            if hypot(x - posB.x, y - posB.y) > 0.002 { movedB = Date() }
            posB = CourtPoint(x: x, y: y, z: 0)
        case .tennisSwing:
            guard user == b else { return }
            if let x = m.x, let y = m.y { posB = CourtPoint(x: x, y: y, z: 0) }
            swingB = Date(); lobB = m.lob == true
        case .tennisLeave:
            playerLeft(user)
        case .tennisAgain:
            if isReferee, phase == .over { startMatch() }
        default:
            break
        }
    }

    private func sendTable() {
        lastTableSent = Date()
        host?.send(GameMessage(t: .tennisTable, side: vsComputer ? level.rawValue : nil, left: a, right: b, scoreL: scoreA, scoreR: scoreB,
                               phase: phase.rawValue, winner: winner, server: server), true)
    }

    // MARK: Me

    /// The pointer moved over the court; my player runs there (within my half).
    func pointer(at p: CourtPoint) {
        guard isPlayer else { return }
        let y: Double = isReferee ? min(max(p.y, -0.4), Court.net - 0.12) : min(max(p.y, Court.net + 0.12), Court.length + 0.4)
        target = CourtPoint(x: min(max(p.x, -0.8), 0.8), y: y, z: 0)
    }

    /// Click: a normal shot. Right click or Shift-click: a lob.
    func swing(lob: Bool) {
        guard isPlayer, phase == .serving || phase == .playing else { return }
        let now = Date()
        if isReferee {
            if swinging(swingA, now) { return }
            swingA = now; lobA = lob
        } else {
            if swinging(swingB, now) { return }
            swingB = now; lobB = lob
            host?.send(GameMessage(t: .tennisSwing, y: posB.y, x: posB.x, lob: lob), true)
        }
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

    private func step() {
        let now = Date()
        let dt = min(now.timeIntervalSince(lastStep), 0.05)
        lastStep = now
        moveMe(dt, now)
        if isReferee {
            if vsComputer { computerStep(dt, now) }
            refereeStep(dt, now)
        } else {
            if isB, now.timeIntervalSince(lastSent) > 1.0 / 30 {
                lastSent = now
                host?.send(GameMessage(t: .tennisPlayer, y: posB.y, x: posB.x), false)
            }
            if phase == .playing || phase == .serving, now.timeIntervalSince(lastFromReferee) > 4, let ref = a { playerLeft(ref) }
        }
        objectWillChange.send()
    }

    private func moveMe(_ dt: Double, _ now: Date) {
        guard let target, isPlayer else { return }
        var p = isReferee ? posA : posB
        if run(&p, to: target, speed: Court.runSpeed, dt: dt) { if isReferee { movedA = now } else { movedB = now } }
        if isReferee { posA = p } else { posB = p }
    }

    @discardableResult
    private func run(_ p: inout CourtPoint, to goal: CourtPoint, speed: Double, dt: Double) -> Bool {
        let dx = goal.x - p.x, dy = goal.y - p.y
        let d = hypot(dx, dy)
        guard d > 0.004 else { return false }
        let stepLen = min(d, speed * dt)
        p.x += dx / d * stepLen; p.y += dy / d * stepLen
        return true
    }

    func swinging(_ start: Date?, _ now: Date) -> Bool {
        start.map { now.timeIntervalSince($0) < Court.swingTime } ?? false
    }

    // MARK: The computer player (side B, run by the referee)

    private func computerStep(_ dt: Double, _ now: Date) {
        let cpu = Court.computer
        let comingToMe = phase == .playing && lastHitter != nil && lastHitter != cpu
        if now >= cpuNextLook {
            cpuNextLook = now.addingTimeInterval(level.reaction)
            if comingToMe, velocity.y > 0.01 {
                // Where will the ball be when it reaches a good hitting depth?
                let depth = max(Court.net + 0.35, min(Court.length + 0.25, ball.y + velocity.y * 0.9))
                let t = max(0, (depth - ball.y) / velocity.y)
                let x = ball.x + velocity.x * t + Double.random(in: -0.05 ... 0.05) * (1.2 - level.speed)
                cpuGoal = CourtPoint(x: x - 0.06, y: depth, z: 0)
            } else {
                cpuGoal = CourtPoint(x: 0, y: Court.length + 0.15, z: 0)
            }
        }
        if run(&posB, to: cpuGoal, speed: Court.runSpeed * level.speed, dt: dt) { movedB = now }

        if phase == .serving, server == cpu, let at = cpuServeAt, now >= at {
            cpuServeAt = nil
            swingB = now; lobB = false
        }
        guard comingToMe, !swinging(swingB, now) else { return }
        if cpuDecidedFor != rallyHits {
            cpuDecidedFor = rallyHits
            cpuWillMiss = Double.random(in: 0 ... 1) < level.miss
        }
        guard !cpuWillMiss else { return }
        let racket = CourtPoint(x: posB.x + 0.06, y: posB.y, z: 0)
        if hypot(ball.x - racket.x, ball.y - racket.y) < Court.reach * 0.75, ball.z < Court.reachHeight {
            swingB = now
            // Lob when the other player has come in to the net.
            let nearNet = posA.y > Court.net - 0.5
            lobB = Double.random(in: 0 ... 1) < (nearNet ? level.lob * 2 : level.lob * 0.3)
        }
    }

    // MARK: The referee

    private func refereeStep(_ dt: Double, _ now: Date) {
        switch phase {
        case .serving:
            placeBallWithServer()
            let serverSwung = server == a ? swinging(swingA, now) : swinging(swingB, now)
            if serverSwung, let server {
                hit(by: server, lob: false, serve: true)
                phase = .playing
                sendTable()
            }
        case .playing:
            if let at = pointOverAt {
                if now >= at { pointOverAt = nil; finishPoint() }
            } else {
                physics(dt)
                tryHit(a, pos: posA, swing: swingA, lob: lobA, now: now)
                tryHit(b, pos: posB, swing: swingB, lob: lobB, now: now)
            }
        default:
            break
        }
        if now.timeIntervalSince(lastSent) > 1.0 / 30 {
            lastSent = now
            var m = GameMessage(t: .tennisBall, bx: ball.x, by: ball.y, vx: velocity.x, vy: velocity.y, y: posA.y, x: posA.x,
                                bz: ball.z, vz: velocity.z, swinging: swinging(swingA, now))
            if vsComputer { m.cx = posB.x; m.cy = posB.y; m.lob = swinging(swingB, now) }
            host?.send(m, false)
        }
        if now.timeIntervalSince(lastTableSent) > 1 { sendTable() }
    }

    private func physics(_ dt: Double) {
        let prevY = ball.y
        ball.x += velocity.x * dt
        ball.y += velocity.y * dt
        velocity.z -= Court.gravity * dt
        ball.z += velocity.z * dt
        let hitter = lastHitter
        let receiver = hitter == a ? b : a
        if (prevY - Court.net) * (ball.y - Court.net) < 0, ball.z < Court.netHeight {
            velocity = CourtPoint(x: 0, y: -velocity.y * 0.15, z: 0)
            ball.y = prevY
            return endPoint(winner: receiver)
        }
        if ball.z <= 0, velocity.z < 0 {
            ball.z = 0
            velocity.z = -velocity.z * 0.62
            velocity.x *= 0.85; velocity.y *= 0.85
            bounces += 1
            let onReceiverSide = hitter == a ? ball.y > Court.net : ball.y < Court.net
            let inside = abs(ball.x) <= 0.5 && ball.y >= 0 && ball.y <= Court.length
            if bounces == 1, !(inside && onReceiverSide) { return endPoint(winner: receiver) }
            if bounces >= 2 { return endPoint(winner: hitter) }
        }
        if bounces >= 1, ball.y < -1 || ball.y > Court.length + 1 || abs(ball.x) > 1.4 { endPoint(winner: hitter) }
    }

    private func tryHit(_ player: UUID?, pos: CourtPoint, swing: Date?, lob: Bool, now: Date) {
        guard let player, let start = swing, now.timeIntervalSince(start) < Court.swingTime, lastHitter != player else { return }
        let racket = CourtPoint(x: pos.x + 0.06, y: pos.y, z: 0)
        let dx = ball.x - racket.x, dy = ball.y - racket.y
        guard hypot(dx, dy) < Court.reach, ball.z < Court.reachHeight else { return }
        // Early swing pulls it one way, late the other.
        let timing = (now.timeIntervalSince(start) / Court.swingTime) - 0.5
        var aimX: Double?
        if player == Court.computer {
            let away = posA.x > 0 ? -1.0 : 1.0
            aimX = away * level.aim + Double.random(in: -0.1 ... 0.1)
        }
        hit(by: player, lob: lob, serve: false, angle: timing * 0.9 - dx * 1.5, aimX: aimX)
    }

    private func hit(by player: UUID, lob: Bool, serve: Bool, angle: Double = 0, aimX: Double? = nil) {
        let from = ball
        let towardB = player == a
        let ty: Double
        let time: Double
        if serve {
            ty = towardB ? Court.net + Court.serviceDepth : Court.net - Court.serviceDepth
            time = 0.95
        } else if lob {
            ty = towardB ? Court.length - 0.18 : 0.18
            time = max(1.2, 1.6 * pow(0.98, Double(rallyHits)))
        } else {
            ty = towardB ? Court.length - 0.35 : 0.35
            // Arcade: every hit in a rally is a little quicker.
            time = max(0.48, 0.95 * pow(0.95, Double(rallyHits)))
        }
        let tx: Double
        if serve { tx = -(from.x) * 0.5 + Double.random(in: -0.08 ... 0.08) }
        else if let aimX { tx = max(-0.46, min(0.46, aimX)) }
        else { tx = max(-0.46, min(0.46, from.x * 0.3 + angle + Double.random(in: -0.05 ... 0.05))) }
        rallyHits += 1
        let z0 = max(from.z, 0.12)
        velocity = CourtPoint(x: (tx - from.x) / time, y: (ty - from.y) / time,
                              z: (0.5 * Court.gravity * time * time - z0) / time)
        ball.z = z0
        lastHitter = player
        bounces = 0
        Sounds.play(.unmuted)
    }

    private func endPoint(winner: UUID?) {
        guard pointOverAt == nil else { return }
        pendingPointTo = winner
        pointOverAt = Date().addingTimeInterval(0.8)
    }

    private func finishPoint() {
        if pendingPointTo == a { scoreA += 1 } else { scoreB += 1 }
        pointsPlayed += 1
        if scoreA >= Court.winningScore || scoreB >= Court.winningScore {
            phase = .over
            winner = scoreA > scoreB ? a : b
            sendTable()
        } else {
            newServe()
        }
    }

    /// Where to draw the ball: the referee's own, or the last update carried forward.
    func ballNow(_ now: Date) -> CourtPoint {
        guard !isReferee, phase == .playing else { return ball }
        let t = min(now.timeIntervalSince(ballReceivedAt), 0.15)
        return CourtPoint(x: ball.x + velocity.x * t, y: ball.y + velocity.y * t,
                          z: max(0, ball.z + velocity.z * t - 0.5 * Court.gravity * t * t))
    }

    func swingStart(_ id: UUID?) -> Date? { id == a ? swingA : swingB }
    func lastMoved(_ id: UUID?) -> Date { id == a ? movedA : movedB }
}

// MARK: - The court on screen

/// Turns court points into points on the (low-resolution) picture: a simple
/// perspective seen from behind the near baseline (A's, or B's for player B).
struct CourtProjection {
    let size: CGSize
    let flipped: Bool
    private let c = 1.6
    private var nearY: Double { size.height * 0.95 }
    private var farY: Double { size.height * 0.2 }
    private var k: Double { (nearY - farY) / (1 / (c - 0.45) - 1 / (Court.length + 0.45 + c)) }
    private var horizon: Double { nearY - k / (c - 0.45) }
    private var widthPx: Double { size.width * 0.62 }

    func point(_ p: CourtPoint) -> CGPoint {
        let x = flipped ? -p.x : p.x
        let y = flipped ? Court.length - p.y : p.y
        let s = c / (y + c)
        return CGPoint(x: size.width / 2 + x * widthPx * s, y: horizon + k / (y + c) - p.z * size.height * 0.55 * s)
    }

    func scale(atY y: Double) -> Double {
        let yy = flipped ? Court.length - y : y
        return c / (yy + c)
    }

    /// From the picture back to the ground (for the mouse).
    func ground(_ q: CGPoint) -> CourtPoint {
        let yy = k / max(1, q.y - horizon) - c
        let s = c / (yy + c)
        let xx = (q.x - size.width / 2) / (widthPx * s)
        return flipped ? CourtPoint(x: -xx, y: Court.length - yy, z: 0) : CourtPoint(x: xx, y: yy, z: 0)
    }
}

/// Original pixel art for the court, players and score, drawn into a small picture
/// that's then shown with big square pixels.
enum PixelTennis {
    static let width = 256
    static let height = 190

    /// A player, 12 × 14 pixels. h hair, s skin, b shirt (their colour), d shirt shade,
    /// w shorts, k shoes. The racket is drawn separately.
    static let stand = [
        "....hhhh....", "...hhhhhh...", "...hssssh...", "....ssss....", "...bbbbbb...", "..bbbbbbbb..", "..sbbddbbs..",
        "..sbbbbbbs..", "...bbbbbb...", "...wwwwww...", "...ww..ww...", "...ss..ss...", "...ss..ss...", "...kk..kk...",
    ]
    static let runA = Array(stand.prefix(10)) + ["..ww....ww..", "..ss....ss..", ".ss......ss.", ".kk......kk."]
    static let runB = Array(stand.prefix(10)) + ["....wwww....", "....s..s....", "....s..s....", "....kk.kk..."]

    static let digits: [Character: [String]] = [
        "0": ["###", "#.#", "#.#", "#.#", "###"], "1": [".#.", "##.", ".#.", ".#.", "###"], "2": ["###", "..#", "###", "#..", "###"],
        "3": ["###", "..#", ".##", "..#", "###"], "4": ["#.#", "#.#", "###", "..#", "..#"], "5": ["###", "#..", "###", "..#", "###"],
        "6": ["###", "#..", "###", "#.#", "###"], "7": ["###", "..#", ".#.", ".#.", ".#."], "8": ["###", "#.#", "###", "#.#", "###"],
        "9": ["###", "#.#", "###", "..#", "###"],
    ]

    private static func rgb(_ r: Int, _ g: Int, _ b: Int) -> CGColor {
        CGColor(srgbRed: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, alpha: 1)
    }

    @MainActor
    static func render(_ t: TennisGame, now: Date) -> CGImage? {
        guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        ctx.setShouldAntialias(false)
        ctx.setAllowsAntialiasing(false)
        // Draw top-down like the screen.
        ctx.translateBy(x: 0, y: CGFloat(height)); ctx.scaleBy(x: 1, y: -1)
        let proj = CourtProjection(size: CGSize(width: width, height: height), flipped: t.viewFromB)
        let px: (Int, Int, Int, Int, CGColor) -> Void = { x, y, w, h, c in ctx.setFillColor(c); ctx.fill(CGRect(x: x, y: y, width: w, height: h)) }
        func poly(_ pts: [(Double, Double)], _ c: CGColor) {
            ctx.beginPath()
            for (i, p) in pts.enumerated() {
                let q = proj.point(CourtPoint(x: p.0, y: p.1, z: 0))
                let r = CGPoint(x: q.x.rounded(), y: q.y.rounded())
                if i == 0 { ctx.move(to: r) } else { ctx.addLine(to: r) }
            }
            ctx.closePath(); ctx.setFillColor(c); ctx.fillPath()
        }
        func line(_ a: CGPoint, _ b: CGPoint, _ c: CGColor) {
            // A pixel line (Bresenham), so lines stay one crisp pixel wide.
            var x0 = Int(a.x.rounded()), y0 = Int(a.y.rounded())
            let x1 = Int(b.x.rounded()), y1 = Int(b.y.rounded())
            let dx = abs(x1 - x0), sx = x0 < x1 ? 1 : -1, dy = -abs(y1 - y0), sy = y0 < y1 ? 1 : -1
            var err = dx + dy
            ctx.setFillColor(c)
            while true {
                ctx.fill(CGRect(x: x0, y: y0, width: 1, height: 1))
                if x0 == x1 && y0 == y1 { break }
                let e2 = 2 * err
                if e2 >= dy { err += dy; x0 += sx }
                if e2 <= dx { err += dx; y0 += sy }
            }
        }
        func ground(_ x: Double, _ y: Double) -> CGPoint { proj.point(CourtPoint(x: x, y: y, z: 0)) }

        // Dark backdrop with a dotted crowd, clay surround, green court, white lines.
        px(0, 0, width, height, rgb(10, 16, 13))
        let crowdBottom = Int(ground(0, t.viewFromB ? -0.45 : Court.length + 0.45).y) - 2
        for row in stride(from: 0, to: max(0, crowdBottom), by: 4) {
            for col in stride(from: (row / 4) % 2 * 3, to: width, by: 6) { px(col, row, 2, 2, rgb(30, 38, 52)) }
        }
        poly([(-0.85, -0.45), (0.85, -0.45), (0.85, Court.length + 0.45), (-0.85, Court.length + 0.45)], rgb(150, 82, 46))
        poly([(-0.5, 0), (0.5, 0), (0.5, Court.length), (-0.5, Court.length)], rgb(46, 140, 74))
        let white = rgb(240, 240, 235)
        let lines: [((Double, Double), (Double, Double))] = [
            ((-0.5, 0), (0.5, 0)), ((0.5, 0), (0.5, Court.length)), ((0.5, Court.length), (-0.5, Court.length)), ((-0.5, Court.length), (-0.5, 0)),
            ((-0.5, Court.net - Court.serviceDepth), (0.5, Court.net - Court.serviceDepth)),
            ((-0.5, Court.net + Court.serviceDepth), (0.5, Court.net + Court.serviceDepth)),
            ((0, Court.net - Court.serviceDepth), (0, Court.net + Court.serviceDepth)), ((0, 0), (0, 0.05)), ((0, Court.length), (0, Court.length - 0.05)),
        ]
        for (p, q) in lines { line(ground(p.0, p.1), ground(q.0, q.1), white) }

        let b = t.ballNow(now)
        let ballFar = t.viewFromB ? b.y < Court.net : b.y > Court.net
        let far: (UUID?, CourtPoint) = t.viewFromB ? (t.a, t.posA) : (t.b, t.posB)
        let near: (UUID?, CourtPoint) = t.viewFromB ? (t.b, t.posB) : (t.a, t.posA)
        func drawBall() {
            guard t.phase == .serving || t.phase == .playing else { return }
            let size = proj.scale(atY: b.y) > 0.75 ? 3 : 2
            let shadow = proj.point(CourtPoint(x: b.x, y: b.y, z: 0))
            px(Int(shadow.x) - size / 2 - 1, Int(shadow.y), size + 2, 1, rgb(20, 60, 34))
            let c = proj.point(b)
            px(Int(c.x) - size / 2, Int(c.y) - size, size, size, rgb(226, 248, 92))
        }
        if let id = far.0 { player(t, proj, id, far.1, now, px) }
        if ballFar { drawBall() }
        // Net: dotted mesh, white tape, grey posts.
        // Seen from side B the court is mirrored, so sort the posts into screen left and right.
        let p1 = ground(-0.6, Court.net), p2 = ground(0.6, Court.net)
        let (nl, nr) = p1.x <= p2.x ? (p1, p2) : (p2, p1)
        let top = Int(proj.point(CourtPoint(x: -0.6, y: Court.net, z: Court.netHeight)).y.rounded())
        let netHeight = max(4, Int(nl.y.rounded()) - top)
        for x in Int(nl.x) ... Int(nr.x) { for y in top ..< top + netHeight where (x + y) % 2 == 0 { px(x, y, 1, 1, rgb(20, 24, 22)) } }
        px(Int(nl.x), top - 1, Int(nr.x - nl.x) + 1, 2, white)
        px(Int(nl.x) - 1, top - 2, 2, netHeight + 2, rgb(90, 90, 96))
        px(Int(nr.x), top - 2, 2, netHeight + 2, rgb(90, 90, 96))
        if !ballFar { drawBall() }
        if let id = near.0 { player(t, proj, id, near.1, now, px) }

        // Score in blocky digits: the near player's on the left.
        let (left, right) = t.viewFromB ? (t.scoreB, t.scoreA) : (t.scoreA, t.scoreB)
        number(String(format: "%02d", left), x: 8, y: 6, px)
        number(String(format: "%02d", right), x: width - 8 - 14, y: 6, px)
        return ctx.makeImage()
    }

    private static func number(_ s: String, x: Int, y: Int, _ px: (Int, Int, Int, Int, CGColor) -> Void) {
        for (i, ch) in s.enumerated() {
            guard let rows = digits[ch] else { continue }
            for (r, row) in rows.enumerated() {
                for (k, cell) in row.enumerated() where cell == "#" { px(x + i * 8 + k * 2, y + r * 2, 2, 2, rgb(255, 255, 255)) }
            }
        }
    }

    @MainActor
    private static func player(_ t: TennisGame, _ proj: CourtProjection, _ id: UUID, _ pos: CourtPoint, _ now: Date,
                               _ px: (Int, Int, Int, Int, CGColor) -> Void) {
        let scale = proj.scale(atY: pos.y) > 0.75 ? 2 : 1
        let feet = proj.point(pos)
        let shirt = NSColor(t.color(id)).usingColorSpace(.sRGB) ?? .systemPink
        func shade(_ k: CGFloat) -> CGColor { CGColor(srgbRed: shirt.redComponent * k, green: shirt.greenComponent * k, blue: shirt.blueComponent * k, alpha: 1) }
        let palette: [Character: CGColor] = [
            "h": rgb(64, 41, 26), "s": rgb(242, 194, 153), "b": shade(1), "d": shade(0.7), "w": rgb(242, 242, 242), "k": rgb(38, 38, 46),
        ]
        let running = now.timeIntervalSince(t.lastMoved(id)) < 0.12
        let frame = running ? (Int(now.timeIntervalSince1970 * 8) % 2 == 0 ? runA : runB) : stand
        let w = 12 * scale, h = 14 * scale
        let x0 = Int(feet.x.rounded()) - w / 2, y0 = Int(feet.y.rounded()) - h
        px(x0 + scale, Int(feet.y), w - 2 * scale, max(1, scale), rgb(16, 52, 28))
        for (r, row) in frame.enumerated() {
            for (k, cell) in row.enumerated() { if let c = palette[cell] { px(x0 + k * scale, y0 + r * scale, scale, scale, c) } }
        }
        // Racket on the player's right as seen on screen: wind-up, hit, follow-through.
        let side = proj.point(CourtPoint(x: pos.x + 0.06, y: pos.y, z: 0)).x >= feet.x ? 1 : -1
        let hand = (x: x0 + (side > 0 ? 10 : 1) * scale, y: y0 + 7 * scale)
        var head: (x: Int, y: Int)
        if let start = t.swingStart(id), now.timeIntervalSince(start) < Court.swingTime {
            let p = now.timeIntervalSince(start) / Court.swingTime
            if p < 0.3 { head = (hand.x + side * scale, hand.y - 6 * scale) }
            else if p < 0.6 { head = (hand.x + side * 5 * scale, hand.y - scale) }
            else { head = (hand.x - side * 9 * scale, hand.y - 3 * scale) }
        } else {
            head = (hand.x + side * 3 * scale, hand.y - 4 * scale)
        }
        let white = rgb(245, 245, 245)
        for i in 0 ... 4 { px(hand.x + (head.x - hand.x) * i / 6, hand.y + (head.y - hand.y) * i / 6, scale, scale, white) }
        for (dx, dy) in [(0, -2), (1, -2), (-1, -1), (2, -1), (-1, 0), (2, 0), (-1, 1), (2, 1), (0, 2), (1, 2)] {
            px(head.x + dx * scale, head.y + dy * scale, scale, scale, white)
        }
    }
}

struct TennisView: View {
    @EnvironmentObject private var tennis: TennisGame
    @State private var level: ComputerLevel = .medium

    var body: some View {
        VStack(spacing: 10) {
            names
            court
            controls
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 18)
    }

    private var host: GameStore? { tennis.host }

    private var names: some View {
        HStack {
            name(tennis.viewFromB ? tennis.b : tennis.a, leading: true)
            Spacer()
            name(tennis.viewFromB ? tennis.a : tennis.b, leading: false)
        }
        .frame(height: 22)
    }

    private func name(_ id: UUID?, leading: Bool) -> some View {
        HStack(spacing: 6) {
            if let id {
                Circle().fill(tennis.color(id)).frame(width: 8, height: 8)
                Text(tennis.name(id)).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                if tennis.server == id, tennis.phase == .serving || tennis.phase == .playing {
                    Circle().fill(Color(red: 0.85, green: 0.95, blue: 0.3)).frame(width: 6, height: 6).help("Serving")
                }
            } else {
                Text("Empty seat").font(.system(size: 13)).foregroundStyle(.white.opacity(0.35))
            }
        }
        .frame(maxWidth: .infinity, alignment: leading ? .leading : .trailing)
    }

    private var court: some View {
        GeometryReader { geo in
            TimelineView(.animation) { context in
                if let image = PixelTennis.render(tennis, now: context.date) {
                    Image(decorative: image, scale: 1)
                        .interpolation(.none)
                        .resizable()
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.white.opacity(0.1)))
            .overlay { overlayMessage }
            .onContinuousHover(coordinateSpace: .local) { phase in
                if case .active(let p) = phase {
                    let q = CGPoint(x: p.x / geo.size.width * Double(PixelTennis.width), y: p.y / geo.size.height * Double(PixelTennis.height))
                    tennis.pointer(at: CourtProjection(size: CGSize(width: PixelTennis.width, height: PixelTennis.height), flipped: tennis.viewFromB).ground(q))
                }
            }
            .onTapGesture { tennis.swing(lob: NSEvent.modifierFlags.contains(.shift)) }
        }
        .aspectRatio(Double(PixelTennis.width) / Double(PixelTennis.height), contentMode: .fit)
    }

    @ViewBuilder private var overlayMessage: some View {
        if tennis.phase == .over, let w = tennis.winner {
            message(w == tennis.me ? "You win! 🎾" : "\(tennis.name(w)) wins!")
        } else if tennis.a == nil || tennis.b == nil {
            message(tennis.isPlayer ? "Waiting for someone to join…"
                    : host?.isInRoom() == true ? "Click Play, or play the computer." : "Play the computer, or join a room to play a teammate.")
        } else if tennis.phase == .serving, tennis.server == tennis.me {
            message("Your serve: click to serve")
        }
    }

    private func message(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 13, weight: .bold, design: .monospaced))
            .foregroundStyle(.white.opacity(0.9))
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 4).fill(Color.black.opacity(0.75)))
            .allowsHitTesting(false)
    }

    private var controls: some View {
        HStack(spacing: 10) {
            if tennis.isPlayer {
                if tennis.phase == .over, tennis.a != nil, tennis.b != nil { pill("Play again", true, tennis.playAgain) }
                pill("Leave court", false, tennis.leaveTable)
                Text("Click: shot · Right click or ⇧-click: lob · First to \(Court.winningScore)")
                    .font(.system(size: 11)).foregroundStyle(.white.opacity(0.45))
            } else {
                if host?.isInRoom() == true, tennis.a == nil || tennis.b == nil || tennis.vsComputer {
                    pill("Play", true, tennis.play)
                }
                if tennis.a == nil, tennis.b == nil {
                    Picker("", selection: $level) {
                        ForEach(ComputerLevel.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented).labelsHidden().frame(width: 190)
                    pill("Play vs Computer", host?.isInRoom() != true) { tennis.playComputer(level) }
                } else if tennis.a != nil, tennis.b != nil {
                    Text("Watching").font(.system(size: 11)).foregroundStyle(.white.opacity(0.45))
                }
            }
        }
        .frame(height: 30)
    }

    private func pill(_ title: String, _ primary: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(primary ? .black : .white)
                .padding(.horizontal, 14).frame(height: 28)
                .background(Capsule().fill(primary ? Color.white : Color.white.opacity(0.12)))
        }
        .buttonStyle(.plain)
    }
}
