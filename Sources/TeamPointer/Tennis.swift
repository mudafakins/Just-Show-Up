import AppKit
import SwiftUI

// Tennis for two people in a room, everyone else watching. Same set-up as ping pong:
// the first player (side A) is the referee and runs the ball, the score and the serve;
// the second player (side B) sends where they stand and when they swing.
//
// The court, in court units: x across (-0.5 … 0.5 is in), y along (0 = A's baseline,
// `length` = B's baseline, net in the middle), z up.

enum Court {
    static let length = 2.2
    static var net: Double { length / 2 }
    static let netHeight = 0.07
    static let serviceDepth = 0.55
    static let gravity = 2.4
    static let reach = 0.17
    static let reachHeight = 0.45
    static let swingTime = 0.28
    static let runSpeed = 1.5
    static let winningScore = 11
}

struct CourtPoint { var x, y, z: Double }

@MainActor
final class TennisGame: ObservableObject {
    enum Phase: String { case lobby, serving, playing, over }

    weak var host: GameStore?

    @Published var a: UUID?       // near side for A, referee
    @Published var b: UUID?
    @Published var scoreA = 0
    @Published var scoreB = 0
    @Published var phase: Phase = .lobby
    @Published var winner: UUID?
    @Published var server: UUID?

    var ball = CourtPoint(x: 0, y: 0.2, z: 0.3)
    var velocity = CourtPoint(x: 0, y: 0, z: 0)
    var posA = CourtPoint(x: 0.1, y: -0.15, z: 0)
    var posB = CourtPoint(x: -0.1, y: Court.length + 0.15, z: 0)
    /// Where my mouse is asking my player to go.
    private var target: CourtPoint?
    var swingA: Date?
    var swingB: Date?
    private var lastHitter: UUID?
    private var bounces = 0
    private var rallyHits = 0
    private var pointOverAt: Date?
    private var ballReceivedAt = Date()
    private var lastFromReferee = Date.distantPast
    private var lastSent = Date.distantPast
    private var lastTableSent = Date.distantPast
    private var tick: Timer?
    private var lastStep = Date()
    private var pointsPlayed = 0

    var me: UUID? { host?.me }
    var isReferee: Bool { me != nil && a == me }
    var isB: Bool { me != nil && b == me }
    var isPlayer: Bool { isReferee || isB }
    /// Players see themselves at the bottom; B sees the court turned round.
    var viewFromB: Bool { isB }

    // MARK: Seats

    func play() {
        guard let host, let me, host.isInRoom(), !isPlayer else { return }
        if a == nil {
            a = me; host.send(GameMessage(t: .tennisSeat, side: "A"), true)
        } else if b == nil {
            b = me; host.send(GameMessage(t: .tennisSeat, side: "B"), true)
        } else { return }
        seatsChanged()
    }

    func leaveTable() {
        guard isPlayer, let me else { return }
        host?.send(GameMessage(t: .tennisLeave), true)
        playerLeft(me)
    }

    func playAgain() {
        guard isPlayer, phase == .over, a != nil, b != nil else { return }
        if isReferee { startMatch() } else { host?.send(GameMessage(t: .tennisAgain), true) }
    }

    private func seatsChanged() {
        if isReferee, b != nil, phase == .lobby || phase == .over { startMatch() }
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
        placeBallWithServer()
        sendTable()
    }

    private func placeBallWithServer() {
        let p = server == a ? posA : posB
        ball = CourtPoint(x: p.x + 0.07, y: p.y, z: 0.32)
        velocity = CourtPoint(x: 0, y: 0, z: 0)
    }

    private func playerLeft(_ id: UUID) {
        guard id == a || id == b else { return }
        let other = id == a ? b : a
        if phase == .playing || phase == .serving, let other { winner = other; phase = .over }
        else if phase != .over { phase = .lobby }
        if id == a { a = nil }
        if id == b { b = nil }
        if a == nil, b == nil { phase = .lobby; winner = nil; scoreA = 0; scoreB = 0 }
        if a == nil, let other = b { a = other; b = nil; swap(&scoreA, &scoreB); swap(&posA, &posB); posA.y = Court.length - posA.y; posB.y = Court.length - posB.y }
        if isReferee { sendTable() }
        if a == nil, b == nil { tick?.invalidate(); tick = nil }
    }

    func peersChanged() {
        guard let host else { return }
        let peers = host.roomPeers()
        for id in [a, b].compactMap({ $0 }) where id != me && !peers.contains(id) { playerLeft(id) }
        if !host.isInRoom() { a = nil; b = nil; phase = .lobby; winner = nil; tick?.invalidate(); tick = nil }
    }

    // MARK: Messages

    func receive(_ m: GameMessage, from user: UUID) {
        switch m.t {
        case .tennisSeat:
            if m.side == "A" {
                if a == nil || a == user { a = user }
                else if let current = a, user.uuidString < current.uuidString { a = user; if b == nil { b = current } }
                else if b == nil { b = user }
            } else if b == nil || b == user { b = user }
            if a == b { b = nil }
            seatsChanged()
        case .tennisTable:
            a = m.left; b = m.right; scoreA = m.scoreL ?? 0; scoreB = m.scoreR ?? 0
            winner = m.winner; server = m.server
            phase = Phase(rawValue: m.phase ?? "lobby") ?? .lobby
            lastFromReferee = Date()
            startTicking()
        case .tennisBall:
            guard !isReferee, let bx = m.bx, let by = m.by, let bz = m.bz else { return }
            ball = CourtPoint(x: bx, y: by, z: bz)
            velocity = CourtPoint(x: m.vx ?? 0, y: m.vy ?? 0, z: m.vz ?? 0)
            if let x = m.x, let y = m.y { posA = CourtPoint(x: x, y: y, z: 0) }
            if m.swinging == true, swingA.map({ Date().timeIntervalSince($0) > Court.swingTime }) ?? true { swingA = Date() }
            ballReceivedAt = Date(); lastFromReferee = Date()
        case .tennisPlayer:
            guard user == b, let x = m.x, let y = m.y else { return }
            posB = CourtPoint(x: x, y: y, z: 0)
        case .tennisSwing:
            guard user == b else { return }
            if let x = m.x, let y = m.y { posB = CourtPoint(x: x, y: y, z: 0) }
            swingB = Date()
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
        host?.send(GameMessage(t: .tennisTable, left: a, right: b, scoreL: scoreA, scoreR: scoreB,
                               phase: phase.rawValue, winner: winner, server: server), true)
    }

    // MARK: Me

    /// The pointer moved over the court; my player runs there (within my half).
    func pointer(at p: CourtPoint) {
        guard isPlayer else { return }
        let y: Double = isReferee ? min(max(p.y, -0.4), Court.net - 0.12) : min(max(p.y, Court.net + 0.12), Court.length + 0.4)
        target = CourtPoint(x: min(max(p.x, -0.8), 0.8), y: y, z: 0)
    }

    func swing() {
        guard isPlayer, phase == .serving || phase == .playing else { return }
        if isReferee {
            if swingA.map({ Date().timeIntervalSince($0) < Court.swingTime }) == true { return }
            swingA = Date()
        } else {
            if swingB.map({ Date().timeIntervalSince($0) < Court.swingTime }) == true { return }
            swingB = Date()
            host?.send(GameMessage(t: .tennisSwing, y: posB.y, x: posB.x), true)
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
        moveMe(dt)
        if isReferee {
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

    private func moveMe(_ dt: Double) {
        guard let target, isPlayer else { return }
        var p = isReferee ? posA : posB
        let dx = target.x - p.x, dy = target.y - p.y
        let d = hypot(dx, dy)
        let stepLen = min(d, Court.runSpeed * dt)
        if d > 0.0001 { p.x += dx / d * stepLen; p.y += dy / d * stepLen }
        if isReferee { posA = p } else { posB = p }
    }

    private func swinging(_ start: Date?, _ now: Date) -> Bool {
        start.map { now.timeIntervalSince($0) < Court.swingTime } ?? false
    }

    private func refereeStep(_ dt: Double, _ now: Date) {
        switch phase {
        case .serving:
            placeBallWithServer()
            let serverSwung = server == a ? swinging(swingA, now) : swinging(swingB, now)
            if serverSwung, let server {
                hit(by: server, toward: server == a ? Court.net + Court.serviceDepth : Court.net - Court.serviceDepth, serve: true)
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
            host?.send(GameMessage(t: .tennisBall, vx: velocity.x, vy: velocity.y, y: posA.y, x: posA.x,
                                   bz: ball.z, vz: velocity.z, swinging: swinging(swingA, now))
                .with(bx: ball.x, by: ball.y), false)
        }
        if now.timeIntervalSince(lastTableSent) > 1 { sendTable() }
    }

    private var pendingPointTo: UUID?

    private func physics(_ dt: Double) {
        let prevY = ball.y
        ball.x += velocity.x * dt
        ball.y += velocity.y * dt
        velocity.z -= Court.gravity * dt
        ball.z += velocity.z * dt
        let hitter = lastHitter
        let receiver = hitter == a ? b : a
        // The net
        if (prevY - Court.net) * (ball.y - Court.net) < 0, ball.z < Court.netHeight {
            velocity = CourtPoint(x: 0, y: -velocity.y * 0.15, z: 0)
            ball.y = prevY
            return endPoint(winner: receiver)
        }
        // Bounce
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
        // Gone far past everyone after a good bounce
        if bounces >= 1, ball.y < -1 || ball.y > Court.length + 1 || abs(ball.x) > 1.4 { endPoint(winner: hitter) }
    }

    private func tryHit(_ player: UUID?, pos: CourtPoint, swing: Date?, now: Date) {
        guard let player, let start = swing, now.timeIntervalSince(start) < Court.swingTime, lastHitter != player else { return }
        let racket = CourtPoint(x: pos.x + 0.07, y: pos.y, z: 0)
        let dx = ball.x - racket.x, dy = ball.y - racket.y
        guard hypot(dx, dy) < Court.reach, ball.z < Court.reachHeight else { return }
        // Early swing (ball still in front) pulls it one way, late the other.
        let timing = (now.timeIntervalSince(start) / Court.swingTime) - 0.5
        let deep = player == a ? Court.length - 0.35 : 0.35
        hit(by: player, toward: deep, serve: false, angle: timing * 0.9 - dx * 1.5)
    }

    private func hit(by player: UUID, toward ty: Double, serve: Bool, angle: Double = 0) {
        let from = ball
        let tx: Double
        if serve { tx = -(from.x) * 0.5 + Double.random(in: -0.08 ... 0.08) }
        else { tx = max(-0.46, min(0.46, from.x * 0.3 + angle + Double.random(in: -0.05 ... 0.05))) }
        rallyHits += 1
        let time = max(0.62, 1.05 * pow(0.96, Double(rallyHits)))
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

    func isSwinging(_ id: UUID?, _ now: Date) -> Bool {
        id == a ? swinging(swingA, now) : swinging(swingB, now)
    }

    #if DEBUG
    /// For the self-test: a pretend player B who runs to the ball and swings.
    func debugAddBot(_ id: UUID) {
        b = id
        seatsChanged()
        let timer = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.b == id else { return }
                let goal = CourtPoint(x: self.ball.x - 0.07, y: max(Court.net + 0.3, min(self.ball.y, Court.length + 0.2)), z: 0)
                let dx = goal.x - self.posB.x, dy = goal.y - self.posB.y, d = hypot(dx, dy)
                let s = min(d, Court.runSpeed / 30)
                if d > 0.001 { self.posB.x += dx / d * s; self.posB.y += dy / d * s }
                let near = hypot(self.ball.x - (self.posB.x + 0.07), self.ball.y - self.posB.y) < 0.12
                let mustServe = self.phase == .serving && self.server == id && Int.random(in: 0 ..< 40) == 0
                if near || mustServe, !self.swinging(self.swingB, Date()) { self.swingB = Date() }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
    }
    #endif
}

extension GameMessage {
    func with(bx: Double, by: Double) -> GameMessage {
        var m = self; m.bx = bx; m.by = by; return m
    }
}

// MARK: - The court on screen

/// Turns court points into screen points: a simple perspective seen from behind
/// the near baseline (A's, or B's for player B).
struct CourtProjection {
    let size: CGSize
    let flipped: Bool
    private let c = 1.6
    private var nearY: Double { size.height * 0.92 }
    private var farY: Double { size.height * 0.16 }
    private var k: Double { (nearY - farY) / (1 / (c - 0.45) - 1 / (Court.length + 0.45 + c)) }
    private var horizon: Double { nearY - k / (c - 0.45) }
    private var widthPx: Double { size.width * 0.62 }

    func point(_ p: CourtPoint) -> CGPoint {
        let x = flipped ? -p.x : p.x
        let y = flipped ? Court.length - p.y : p.y
        let s = (c - 0.45 + 0.45) / (y + c)
        let groundY = horizon + k / (y + c)
        return CGPoint(x: size.width / 2 + x * widthPx * s, y: groundY - p.z * size.height * 0.55 * s)
    }

    func scale(atY y: Double) -> Double {
        let yy = flipped ? Court.length - y : y
        return (c) / (yy + c)
    }

    /// From the screen back to the ground (for the mouse).
    func ground(_ q: CGPoint) -> CourtPoint {
        let yy = k / max(1, q.y - horizon) - c
        let s = c / (yy + c)
        let xx = (q.x - size.width / 2) / (widthPx * s)
        return flipped ? CourtPoint(x: -xx, y: Court.length - yy, z: 0) : CourtPoint(x: xx, y: yy, z: 0)
    }
}

struct TennisView: View {
    @EnvironmentObject private var tennis: TennisGame

    var body: some View {
        VStack(spacing: 10) {
            scoreLine
            court
            controls
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 18)
    }

    private var host: GameStore? { tennis.host }

    private var scoreLine: some View {
        HStack {
            name(tennis.viewFromB ? tennis.b : tennis.a, leading: true)
            Spacer()
            Text(tennis.viewFromB ? "\(tennis.scoreB)  :  \(tennis.scoreA)" : "\(tennis.scoreA)  :  \(tennis.scoreB)")
                .font(.system(size: 22, weight: .bold, design: .monospaced))
                .foregroundStyle(.white)
            Spacer()
            name(tennis.viewFromB ? tennis.a : tennis.b, leading: false)
        }
        .frame(height: 26)
    }

    private func name(_ id: UUID?, leading: Bool) -> some View {
        HStack(spacing: 6) {
            if let id, let host {
                Circle().fill(host.colorFor(id)).frame(width: 8, height: 8)
                Text(id == tennis.me ? "You" : host.nameFor(id)).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                if tennis.server == id, tennis.phase == .serving || tennis.phase == .playing {
                    Circle().fill(Color(red: 0.85, green: 0.95, blue: 0.3)).frame(width: 6, height: 6).help("Serving")
                }
            } else {
                Text("Empty seat").font(.system(size: 13)).foregroundStyle(.white.opacity(0.35))
            }
        }
        .frame(width: 150, alignment: leading ? .leading : .trailing)
    }

    private var court: some View {
        GeometryReader { geo in
            let proj = CourtProjection(size: geo.size, flipped: tennis.viewFromB)
            TimelineView(.animation) { context in
                Canvas { ctx, size in
                    draw(ctx: ctx, proj: proj, now: context.date)
                }
            }
            .background(RoundedRectangle(cornerRadius: 12).fill(Color(red: 0.05, green: 0.09, blue: 0.07)))
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.white.opacity(0.1)))
            .overlay { overlayMessage }
            .onContinuousHover(coordinateSpace: .local) { phase in
                if case .active(let p) = phase { tennis.pointer(at: proj.ground(p)) }
            }
            .onTapGesture { tennis.swing() }
        }
        .aspectRatio(1.35, contentMode: .fit)
    }

    private func draw(ctx: GraphicsContext, proj: CourtProjection, now: Date) {
        let p = { (x: Double, y: Double) in proj.point(CourtPoint(x: x, y: y, z: 0)) }
        // Surround and court
        var surround = Path()
        for (k, q) in [p(-0.85, -0.45), p(0.85, -0.45), p(0.85, Court.length + 0.45), p(-0.85, Court.length + 0.45)].enumerated() { k == 0 ? surround.move(to: q) : surround.addLine(to: q) }
        surround.closeSubpath()
        ctx.fill(surround, with: .color(Color(red: 0.12, green: 0.3, blue: 0.2)))
        var court = Path()
        for (k, q) in [p(-0.5, 0), p(0.5, 0), p(0.5, Court.length), p(-0.5, Court.length)].enumerated() { k == 0 ? court.move(to: q) : court.addLine(to: q) }
        court.closeSubpath()
        ctx.fill(court, with: .color(Color(red: 0.16, green: 0.48, blue: 0.3)))
        // Lines
        let white = GraphicsContext.Shading.color(.white.opacity(0.9))
        func line(_ a: CGPoint, _ b: CGPoint) { var l = Path(); l.move(to: a); l.addLine(to: b); ctx.stroke(l, with: white, lineWidth: 1.6) }
        ctx.stroke(court, with: white, lineWidth: 1.6)
        for y in [Court.net - Court.serviceDepth, Court.net + Court.serviceDepth] { line(p(-0.5, y), p(0.5, y)) }
        line(p(0, Court.net - Court.serviceDepth), p(0, Court.net + Court.serviceDepth))
        line(p(0, 0), p(0, 0.04)); line(p(0, Court.length), p(0, Court.length - 0.04))

        let b = tennis.ballNow(now)
        let ballFar = tennis.viewFromB ? b.y < Court.net : b.y > Court.net
        // Players and ball behind the net first, then the net, then the near side.
        let farPlayer = tennis.viewFromB ? (tennis.a, tennis.posA) : (tennis.b, tennis.posB)
        let nearPlayer = tennis.viewFromB ? (tennis.b, tennis.posB) : (tennis.a, tennis.posA)
        if let id = farPlayer.0 { drawPlayer(ctx, proj, id, farPlayer.1, now) }
        if ballFar { drawBall(ctx, proj, b) }
        // Net
        let netL = proj.point(CourtPoint(x: -0.6, y: Court.net, z: 0)), netR = proj.point(CourtPoint(x: 0.6, y: Court.net, z: 0))
        let netTopL = proj.point(CourtPoint(x: -0.6, y: Court.net, z: Court.netHeight)), netTopR = proj.point(CourtPoint(x: 0.6, y: Court.net, z: Court.netHeight))
        var net = Path(); net.move(to: netL); net.addLine(to: netR); net.addLine(to: netTopR); net.addLine(to: netTopL); net.closeSubpath()
        ctx.fill(net, with: .color(.black.opacity(0.45)))
        line(netTopL, netTopR)
        if !ballFar { drawBall(ctx, proj, b) }
        if let id = nearPlayer.0 { drawPlayer(ctx, proj, id, nearPlayer.1, now) }
    }

    private func drawBall(_ ctx: GraphicsContext, _ proj: CourtProjection, _ b: CourtPoint) {
        guard tennis.phase == .serving || tennis.phase == .playing else { return }
        let s = proj.scale(atY: b.y)
        let shadow = proj.point(CourtPoint(x: b.x, y: b.y, z: 0))
        ctx.fill(Path(ellipseIn: CGRect(x: shadow.x - 6 * s, y: shadow.y - 2.5 * s, width: 12 * s, height: 5 * s)), with: .color(.black.opacity(0.35)))
        let c = proj.point(b)
        let r = 5 * s
        ctx.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)), with: .color(Color(red: 0.88, green: 0.97, blue: 0.35)))
    }

    private func drawPlayer(_ ctx: GraphicsContext, _ proj: CourtProjection, _ id: UUID, _ pos: CourtPoint, _ now: Date) {
        let color = host?.colorFor(id) ?? .pink
        let s = proj.scale(atY: pos.y)
        let feet = proj.point(pos)
        ctx.fill(Path(ellipseIn: CGRect(x: feet.x - 11 * s, y: feet.y - 3 * s, width: 22 * s, height: 6 * s)), with: .color(.black.opacity(0.35)))
        // Body and head
        let body = CGRect(x: feet.x - 6 * s, y: feet.y - 30 * s, width: 12 * s, height: 26 * s)
        ctx.fill(Path(roundedRect: body, cornerRadius: 6 * s), with: .color(color))
        ctx.fill(Path(ellipseIn: CGRect(x: feet.x - 5.5 * s, y: feet.y - 42 * s, width: 11 * s, height: 11 * s)), with: .color(Color(white: 0.92)))
        // Racket on the player's right (screen side flips for the far player)
        let racketSide = proj.point(CourtPoint(x: pos.x + 0.07, y: pos.y, z: 0)).x > feet.x ? 1.0 : -1.0
        let swing = tennis.isSwinging(id, now)
        let arm = CGPoint(x: feet.x + racketSide * 6 * s, y: feet.y - 22 * s)
        let angle = swing ? -0.2 : -1.1
        let tip = CGPoint(x: arm.x + racketSide * cos(angle) * 16 * s, y: arm.y + sin(angle) * 16 * s)
        var handle = Path(); handle.move(to: arm); handle.addLine(to: tip)
        ctx.stroke(handle, with: .color(.white.opacity(0.85)), lineWidth: 2 * s)
        ctx.stroke(Path(ellipseIn: CGRect(x: tip.x - 5 * s, y: tip.y - 6 * s, width: 10 * s, height: 12 * s)), with: .color(.white.opacity(0.9)), lineWidth: 1.6 * s)
    }

    @ViewBuilder private var overlayMessage: some View {
        if host?.isInRoom() != true {
            message("Join a room to play tennis with your teammates.")
        } else if tennis.phase == .over, let w = tennis.winner {
            message(w == tennis.me ? "You win! 🎾" : "\(host?.nameFor(w) ?? "Teammate") wins!")
        } else if tennis.a == nil || tennis.b == nil {
            message(tennis.isPlayer ? "Waiting for someone to join…" : "Two players needed. Click Play to take a side.")
        } else if tennis.phase == .serving, tennis.server == tennis.me {
            message("Your serve: click to serve")
        }
    }

    private func message(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(.white.opacity(0.85))
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(Capsule().fill(Color.black.opacity(0.7)))
            .allowsHitTesting(false)
    }

    private var controls: some View {
        HStack(spacing: 10) {
            if tennis.isPlayer {
                if tennis.phase == .over, tennis.a != nil, tennis.b != nil { pill("Play again", true, tennis.playAgain) }
                pill("Leave court", false, tennis.leaveTable)
                Text("Move with the mouse, click to swing. First to \(Court.winningScore).")
                    .font(.system(size: 11)).foregroundStyle(.white.opacity(0.45))
            } else if host?.isInRoom() == true {
                if tennis.a == nil || tennis.b == nil { pill("Play", true, tennis.play) }
                Text(tennis.a != nil && tennis.b != nil ? "Watching" : "Anyone else in the room can watch.")
                    .font(.system(size: 11)).foregroundStyle(.white.opacity(0.45))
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
