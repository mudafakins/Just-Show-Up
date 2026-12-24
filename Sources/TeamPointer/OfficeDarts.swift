import SwiftUI

// Darts in Room 2, on the wall: three darts a round. The aim sways round the pointer; a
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

extension OfficeSounds {
    static func thud() { make("office-thud", 0.22, 0.16) { t, hiss, low in (sin(2 * .pi * 150 * t) + low * 1.5 + hiss * 0.2) * exp(-t * 38) } }
}
