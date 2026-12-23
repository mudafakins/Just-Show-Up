import SwiftUI

// Darts in Room 2, on a stand: three darts a round. The aim sways round the pointer; a
// click throws. Only the team's best round is shared.

struct DartsRound {
    struct Dart { let x: Double, y: Double, at: Double; var score: Int { DartsRound.score(x, y) } }
    /// Where they stuck; the board's middle is (0, 0), its outer ring at 1.
    var darts: [Dart] = []
    var total: Int { darts.reduce(0) { $0 + $1.score } }
    static let flight = 0.22
    /// The numbers clockwise from the top.
    static let numbers = [20, 1, 18, 4, 13, 6, 10, 15, 2, 17, 3, 19, 7, 16, 8, 11, 14, 9, 12, 5]
    static let bull = 0.055, outerBull = 0.12, triple = 0.56 ... 0.66, double = 0.9 ... 1.0

    static func score(_ x: Double, _ y: Double) -> Int {
        let r = hypot(x, y)
        if r <= bull { return 50 }
        if r <= outerBull { return 25 }
        guard r <= 1 else { return 0 }
        let turn = (atan2(x, -y) / (2 * .pi) + 1 + 0.025).truncatingRemainder(dividingBy: 1)
        return numbers[Int(turn * 20) % 20] * (triple.contains(r) ? 3 : double.contains(r) ? 2 : 1)
    }
    /// How far a hand sways from where it points.
    static func sway(_ t: Double) -> (x: Double, y: Double) { (0.13 * sin(t * 2.3) + 0.07 * sin(t * 5.1 + 1), 0.13 * cos(t * 1.9) + 0.07 * sin(t * 4.3)) }
}

@MainActor
extension OfficeStore {
    var dartsBest: (score: Int, name: String?)? { best("darts") }

    func throwDart(_ x: Double, _ y: Double) {
        let t = clock.timeIntervalSinceReferenceDate
        if let last = play.darts.darts.last, t - last.at < (play.darts.darts.count == 3 ? 1.2 : 0.45) { return }
        if play.darts.darts.count == 3 { play.darts = DartsRound(); play.beatDarts = false; return }
        play.darts.darts.append(.init(x: x, y: y, at: t))
        OfficeSounds.toss()
        soundsDue.append((t + DartsRound.flight, { OfficeSounds.thud() }))
        if play.darts.darts.count == 3 {
            play.beatDarts = keepBest("darts", play.darts.total)
            if play.beatDarts { soundsDue.append((t + 0.5, { OfficeSounds.cheer() })) }
        }
    }
}

struct OfficeDartsView: View {
    @EnvironmentObject private var office: OfficeStore
    @State private var pointer = CGPoint.zero
    private static let side = 460.0, radius = 176.0

    var body: some View {
        VStack(spacing: 8) {
            TimelineView(.animation) { context in
                let t = context.date.timeIntervalSinceReferenceDate, round = office.play.darts
                Canvas { canvas, size in draw(canvas, round, t) }
                    .overlay(alignment: .bottom) { caption(round, t) }
            }
            .frame(width: Self.side, height: Self.side)
            .contentShape(Rectangle())
            .onContinuousHover(coordinateSpace: .local) { phase in
                if case .active(let p) = phase { pointer = CGPoint(x: (p.x - Self.side / 2) / Self.radius, y: (p.y - Self.side / 2) / Self.radius) }
            }
            .onTapGesture {
                let s = DartsRound.sway(Date().timeIntervalSinceReferenceDate)
                office.throwDart(pointer.x + s.x, pointer.y + s.y)
            }
            .accessibilityLabel("Dartboard")
            Text(office.dartsBest.map { "Team best: \($0.score)" + ($0.name.map { " by \($0)" } ?? "") } ?? "No team best yet")
                .font(.system(size: 12)).foregroundStyle(.white.opacity(0.55))
        }
    }

    @ViewBuilder private func caption(_ round: DartsRound, _ t: Double) -> some View {
        let done = round.darts.count == 3 && t - round.darts[2].at > 0.5
        Text(done ? (office.play.beatDarts ? "New team best: \(round.total)! Click to play again" : "You got \(round.total). Click to play again")
            : round.darts.isEmpty ? "Your aim sways: click to throw, three darts" : round.darts.map { "\($0.score)" }.joined(separator: " + ") + " = \(round.total)")
            .font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
            .padding(.horizontal, 12).padding(.vertical, 5).background(Capsule().fill(Color.black.opacity(0.8)))
            .allowsHitTesting(false)
    }

    private func draw(_ canvas: GraphicsContext, _ round: DartsRound, _ t: Double) {
        let c = CGPoint(x: Self.side / 2, y: Self.side / 2), R = Self.radius
        func circle(_ r: Double) -> Path { Path(ellipseIn: CGRect(x: c.x - r * R, y: c.y - r * R, width: 2 * r * R, height: 2 * r * R)) }
        canvas.fill(circle(1.22), with: .color(Color(red: 0.14, green: 0.12, blue: 0.13)))
        let light = Color(red: 0.95, green: 0.9, blue: 0.78), dark = Color(red: 0.2, green: 0.18, blue: 0.19), red = Color(red: 0.85, green: 0.27, blue: 0.3), green = Color(red: 0.2, green: 0.58, blue: 0.4)
        for i in 0 ..< 20 {
            let a = Angle.degrees(Double(i) * 18 - 99), b = Angle.degrees(Double(i) * 18 - 81)
            func ring(_ from: Double, _ to: Double, _ colour: Color) {
                var p = Path()
                p.addArc(center: c, radius: to * R, startAngle: a, endAngle: b, clockwise: false)
                p.addArc(center: c, radius: from * R, startAngle: b, endAngle: a, clockwise: true)
                p.closeSubpath()
                canvas.fill(p, with: .color(colour)); canvas.stroke(p, with: .color(.white.opacity(0.25)), lineWidth: 0.7)
            }
            let plain = i % 2 == 0 ? dark : light, bright = i % 2 == 0 ? red : green
            ring(0, 1, plain); ring(DartsRound.triple.lowerBound, DartsRound.triple.upperBound, bright); ring(DartsRound.double.lowerBound, DartsRound.double.upperBound, bright)
            let mid = Angle.degrees(Double(i) * 18 - 90).radians
            canvas.draw(Text("\(DartsRound.numbers[i])").font(.system(size: 15, weight: .bold, design: .rounded)).foregroundStyle(.white), at: CGPoint(x: c.x + cos(mid) * R * 1.11, y: c.y + sin(mid) * R * 1.11))
        }
        canvas.fill(circle(DartsRound.outerBull), with: .color(green)); canvas.fill(circle(DartsRound.bull), with: .color(red))
        for d in round.darts {
            let q = min(1, (t - d.at) / DartsRound.flight), big = 1 + (1 - q) * 2.2
            let p = CGPoint(x: c.x + d.x * R, y: c.y + d.y * R + (1 - q) * 150 - sin(.pi * q) * 26)
            var dart = Path(); dart.move(to: p); dart.addLine(to: CGPoint(x: p.x + 11 * big, y: p.y + 17 * big))
            canvas.stroke(dart, with: .color(Color(red: 0.85, green: 0.88, blue: 0.95)), style: StrokeStyle(lineWidth: 3.5 * big, lineCap: .round))
            var tail = Path(); tail.move(to: CGPoint(x: p.x + 11 * big, y: p.y + 17 * big)); tail.addLine(to: CGPoint(x: p.x + 23 * big, y: p.y + 24 * big)); tail.addLine(to: CGPoint(x: p.x + 17 * big, y: p.y + 32 * big)); tail.closeSubpath()
            canvas.fill(tail, with: .color(Color(red: 1, green: 0.55, blue: 0.2)))
        }
        if round.darts.count < 3 {
            let s = DartsRound.sway(t), p = CGPoint(x: c.x + (pointer.x + s.x) * R, y: c.y + (pointer.y + s.y) * R)
            canvas.stroke(Path(ellipseIn: CGRect(x: p.x - 11, y: p.y - 11, width: 22, height: 22)), with: .color(.black.opacity(0.6)), lineWidth: 5)
            canvas.stroke(Path(ellipseIn: CGRect(x: p.x - 11, y: p.y - 11, width: 22, height: 22)), with: .color(.yellow), lineWidth: 2.5)
            canvas.fill(Path(ellipseIn: CGRect(x: p.x - 2.5, y: p.y - 2.5, width: 5, height: 5)), with: .color(.yellow))
        }
    }
}

extension OfficeSounds {
    static func thud() { make("office-thud", 0.22, 0.16) { t, hiss, low in (sin(2 * .pi * 150 * t) + low * 1.5 + hiss * 0.2) * exp(-t * 38) } }
}
