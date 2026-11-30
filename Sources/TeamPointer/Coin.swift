import AppKit
import SwiftUI

// A realistic ₹1 coin toss: flicked up, tumbling under gravity, bouncing on a table
// with a clink, wobbling and settling. Sounds are generated here, no audio files.

/// Coin sounds, made from noise and the ringing pitches of a small steel disc.
@MainActor
enum CoinSounds {
    private static let rate = 44_100
    private static var playing: [NSSound] = []
    private static var cache: [String: Data] = [:]

    static func flick() { play("flick", volume: 0.55) { flickSamples() } }
    static func whoosh() { play("whoosh", volume: 0.25) { whooshSamples() } }
    static func clink(_ strength: Double) { play("clink\(Int(strength * 10))", volume: Float(0.35 + 0.45 * strength)) { clinkSamples(strength) } }

    private static func play(_ key: String, volume: Float, make: () -> [Double]) {
        guard Sounds.isEnabled else { return }
        let data = cache[key] ?? {
            let d = Sounds.wav(make().map { Int16(max(-1, min(1, $0)) * 30_000) }, rate: rate)
            cache[key] = d
            return d
        }()
        guard let sound = NSSound(data: data) else { return }
        sound.volume = volume
        playing.removeAll { !$0.isPlaying }
        playing.append(sound)
        sound.play()
    }

    private static func noise(_ n: Int) -> [Double] {
        var seed: UInt32 = 0x9E3779B9
        return (0 ..< n).map { _ in seed = seed &* 1_664_525 &+ 1_013_904_223; return Double(seed) / Double(UInt32.max) * 2 - 1 }
    }

    /// A thumbnail snapping off the coin: a sharp tick with a little ring.
    private static func flickSamples() -> [Double] {
        let n = Int(0.09 * Double(rate))
        let hiss = noise(n)
        return (0 ..< n).map { i in
            let t = Double(i) / Double(rate)
            let tick = hiss[i] * exp(-t * 180) * 0.9
            let ring = sin(2 * .pi * 4_200 * t) * exp(-t * 60) * 0.25
            return tick + ring
        }
    }

    /// Air past a spinning coin: soft filtered noise that swells and fades.
    private static func whooshSamples() -> [Double] {
        let n = Int(1.1 * Double(rate))
        let raw = noise(n)
        var low = 0.0
        return (0 ..< n).map { i in
            let t = Double(i) / Double(n)
            low += (raw[i] - low) * 0.06
            let flutter = 0.6 + 0.4 * sin(2 * .pi * 14 * t * 1.1)
            return low * sin(.pi * t) * flutter * 1.4
        }
    }

    /// Steel on a hard table: inharmonic partials that ring down.
    private static func clinkSamples(_ strength: Double) -> [Double] {
        let length = 0.25 + 0.45 * strength
        let n = Int(length * Double(rate))
        let hiss = noise(n)
        let partials: [(Double, Double, Double)] = [(2_340, 1.0, 9), (3_910, 0.7, 13), (6_080, 0.45, 20), (8_150, 0.3, 28), (11_200, 0.18, 40)]
        return (0 ..< n).map { i in
            let t = Double(i) / Double(rate)
            var s = hiss[i] * exp(-t * 400) * 0.6
            for (f, a, d) in partials { s += sin(2 * .pi * f * t) * a * exp(-t * d / max(strength, 0.3)) }
            return s * 0.32
        }
    }
}

/// The toss over time: height, spin, wobble and the moments it hits the table.
struct CoinToss {
    static let duration = 2.2
    static let airTime = 1.25
    static let turns = 8.0

    let heads: Bool

    struct Frame {
        var height: Double      // 0 on the table, 1 at the top
        var angle: Double       // degrees about the horizontal axis
        var tilt: Double        // degrees of wobble about the other axis
    }

    func frame(at t: Double) -> Frame {
        let end = 360 * Self.turns + (heads ? 0 : 180)
        if t <= Self.airTime {
            // Up and down under gravity, spinning a little slower as it goes.
            let p = t / Self.airTime
            let height = 4 * p * (1 - p)
            let spin = 1 - pow(1 - p, 1.4)
            // Land a little short of flat so the bounce finishes the turn.
            return Frame(height: height, angle: (end - 70) * spin, tilt: 0)
        }
        let after = t - Self.airTime
        if after < 0.32 {
            // One small bounce while it rolls flat.
            let p = after / 0.32
            return Frame(height: 0.11 * 4 * p * (1 - p), angle: end - 70 * (1 - p) * (1 - p), tilt: 0)
        }
        // Settling: a wobble round the edge that dies away.
        let s = after - 0.32
        let amp = 16 * exp(-s * 5.5)
        return Frame(height: 0, angle: end + amp * 0.35 * sin(s * 30), tilt: amp * cos(s * 34))
    }

    /// When it touches the table, and how hard.
    static let impacts: [(Double, Double)] = [(airTime, 1.0), (airTime + 0.32, 0.45)]
}

struct RealisticCoinView: View {
    let toss: CoinToss?
    let startedAt: Date?
    let size: CGFloat

    var body: some View {
        TimelineView(.animation) { context in
            let t = startedAt.map { context.date.timeIntervalSince($0) } ?? CoinToss.duration
            let f = (toss ?? CoinToss(heads: true)).frame(at: min(t, CoinToss.duration))
            let rise = f.height * size * 0.95
            // Resting low in the frame leaves room for the toss above it.
            let rest = size * 0.55
            ZStack {
                // The shadow on the table: small and soft high up, sharp when down.
                Ellipse()
                    .fill(Color.black.opacity(0.75 - 0.5 * f.height))
                    .frame(width: size * (0.95 - 0.45 * f.height), height: size * (0.22 - 0.1 * f.height))
                    .blur(radius: 3 + 14 * f.height)
                    .offset(y: rest + size * 0.48)
                CoinBody(angle: f.angle, tilt: f.tilt, size: size)
                    .scaleEffect(1 + 0.22 * f.height)
                    .offset(y: rest - rise)
            }
        }
    }
}

/// A thick steel coin turned to `angle` degrees: face, ridged edge, moving sheen.
private struct CoinBody: View {
    let angle: Double
    let tilt: Double
    let size: CGFloat

    var body: some View {
        let a = angle.truncatingRemainder(dividingBy: 360)
        let norm = a < 0 ? a + 360 : a
        let showingTails = norm > 90 && norm < 270
        let rad = angle * .pi / 180
        // How much of the edge shows (most when the coin is side-on).
        let edge = abs(sin(rad)) * size * 0.075
        let squash = max(abs(cos(rad)), 0.02)
        ZStack {
            // The ridged edge, as a darker steel band under the face.
            ForEach(0 ..< 6, id: \.self) { i in
                Circle()
                    .fill(LinearGradient(colors: [Color(white: 0.62), Color(white: 0.38), Color(white: 0.55)], startPoint: .leading, endPoint: .trailing))
                    .overlay(Circle().strokeBorder(Color(white: 0.3), style: StrokeStyle(lineWidth: 1.2, dash: [1, 1.6])))
                    .frame(width: size, height: size)
                    .scaleEffect(x: 1, y: squash)
                    .offset(y: edge * Double(i) / 5)
            }
            CoinFace(tails: showingTails, sheen: angle, size: size)
                .frame(width: size, height: size)
                .scaleEffect(x: 1, y: squash)
        }
        .rotation3DEffect(.degrees(tilt), axis: (x: 0, y: 1, z: 0), perspective: 0.5)
        .frame(width: size, height: size)
    }
}

/// One face of a ₹1 coin. Heads: भारत INDIA with a lotus. Tails: ₹ and a big 1.
/// (The real coin shows the national emblem, whose use is restricted by law, so
/// heads uses the national flower instead.)
private struct CoinFace: View {
    let tails: Bool
    let sheen: Double
    let size: CGFloat

    private var raised: Color { Color(white: 0.86) }

    var body: some View {
        ZStack {
            // Brushed steel with a highlight that slides round as it spins.
            Circle().fill(RadialGradient(colors: [Color(white: 0.93), Color(white: 0.74), Color(white: 0.56)],
                                         center: UnitPoint(x: 0.38, y: 0.32), startRadius: 2, endRadius: size * 0.62))
            Circle().fill(AngularGradient(colors: [.white.opacity(0), .white.opacity(0.45), .white.opacity(0), .white.opacity(0.25), .white.opacity(0)],
                                          center: .center, angle: .degrees(sheen * 0.6)))
                .blendMode(.screen)
            // Raised rim
            Circle().strokeBorder(Color(white: 0.95), lineWidth: size * 0.035).padding(size * 0.03)
            Circle().strokeBorder(Color(white: 0.45).opacity(0.7), lineWidth: 1).padding(size * 0.068)
            Group { if tails { tailsSide } else { headsSide } }
                .foregroundStyle(LinearGradient(colors: [Color(white: 0.97), Color(white: 0.7)], startPoint: .top, endPoint: .bottom))
                .shadow(color: .black.opacity(0.45), radius: 0, x: 0.8, y: 1)
                .shadow(color: .white.opacity(0.6), radius: 0, x: -0.5, y: -0.6)
        }
        .clipShape(Circle())
    }

    private var tailsSide: some View {
        VStack(spacing: -size * 0.04) {
            Text("₹").font(.system(size: size * 0.2, weight: .semibold))
            Text("1").font(.system(size: size * 0.46, weight: .bold, design: .rounded))
            Text("2024").font(.system(size: size * 0.075, weight: .semibold)).padding(.top, size * 0.03)
        }
    }

    private var headsSide: some View {
        VStack(spacing: size * 0.02) {
            Text("भारत").font(.system(size: size * 0.11, weight: .bold))
            Lotus().frame(width: size * 0.36, height: size * 0.24)
            Text("INDIA").font(.system(size: size * 0.09, weight: .bold)).tracking(size * 0.012)
            Text("2024").font(.system(size: size * 0.06, weight: .semibold))
        }
    }
}

private struct Lotus: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        let base = CGPoint(x: r.midX, y: r.maxY)
        for (angle, length, width) in [(-62.0, 0.75, 0.2), (-32.0, 0.9, 0.22), (0.0, 1.0, 0.24), (32.0, 0.9, 0.22), (62.0, 0.75, 0.2)] {
            let h = r.height * length
            let w = r.width * width
            let petal = Path { q in
                q.move(to: .zero)
                q.addQuadCurve(to: CGPoint(x: 0, y: -h), control: CGPoint(x: w, y: -h * 0.55))
                q.addQuadCurve(to: .zero, control: CGPoint(x: -w, y: -h * 0.55))
            }
            p.addPath(petal, transform: CGAffineTransform(translationX: base.x, y: base.y).rotated(by: angle * .pi / 180))
        }
        p.addRoundedRect(in: CGRect(x: r.minX + r.width * 0.15, y: r.maxY - r.height * 0.06, width: r.width * 0.7, height: r.height * 0.08), cornerSize: CGSize(width: 2, height: 2))
        return p
    }
}
