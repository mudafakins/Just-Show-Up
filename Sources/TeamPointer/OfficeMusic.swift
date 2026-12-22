import AVFoundation

// The music players in the virtual office: three original tunes, written out as notes and
// played by a small synthesiser. Everyone in a room is at the same place in the tune.

struct OfficeTune {
    let name: String, emoji: String
    let tempo: Double
    /// One chord a bar, as MIDI notes, bass first.
    let chords: [[Int]]
    /// Melody: beat, MIDI note, length in beats.
    let melody: [(Double, Int, Double)]
    /// Beats in a bar with a soft drum, and with a brushed one.
    var drum: [Double] = [], brush: [Double] = []
    /// How long a pad or a plucked note rings.
    var ring = 2.4

    var seconds: Double { Double(chords.count) * 4 * 60 / tempo }

    static let all = [
        OfficeTune(name: "Sunny Desk", emoji: "☀️", tempo: 92,
                   chords: [[48, 64, 67, 71], [45, 60, 64, 67], [41, 60, 65, 69], [43, 59, 62, 67], [48, 64, 67, 71], [52, 59, 64, 67], [41, 60, 65, 69], [43, 59, 65, 67],
                            [45, 60, 64, 67], [40, 59, 64, 67], [41, 60, 65, 69], [48, 60, 64, 67], [50, 60, 65, 69], [43, 59, 62, 67], [41, 60, 65, 69], [43, 59, 65, 67]],
                   melody: [(0, 76, 1), (1.5, 79, 0.5), (2, 83, 1.5), (4, 81, 1), (5.5, 79, 0.5), (6, 76, 1.5), (8, 77, 1), (9, 81, 1), (10.5, 84, 1.5), (13, 83, 1), (14, 79, 2),
                            (16, 76, 0.5), (16.5, 79, 0.5), (17, 84, 2), (20, 83, 1), (21.5, 79, 1.5), (24, 81, 1.5), (26, 77, 1), (27, 76, 1), (28, 74, 3),
                            (32, 72, 1), (33.5, 76, 0.5), (34, 81, 2), (36, 79, 1), (37.5, 76, 1.5), (40, 77, 1), (41, 79, 0.5), (41.5, 81, 2), (44, 79, 1), (45.5, 76, 2),
                            (48, 77, 1), (49, 81, 1), (50, 86, 1.5), (52, 83, 1), (53.5, 81, 0.5), (54, 79, 2), (56, 81, 1), (57.5, 77, 0.5), (58, 76, 1.5), (60, 74, 1), (61, 71, 1), (62, 74, 2)],
                   drum: [0, 2.5], brush: [1, 3]),
        OfficeTune(name: "Slow Tide", emoji: "🌊", tempo: 66,
                   chords: [[41, 57, 60, 64], [38, 57, 60, 65], [46, 58, 62, 65], [36, 58, 60, 64], [41, 57, 60, 64], [45, 55, 60, 64], [46, 58, 62, 69], [36, 55, 60, 64], [43, 58, 62, 65], [41, 57, 60, 69]],
                   melody: [(0, 72, 3), (3, 69, 1), (4, 74, 3), (8, 77, 2), (10, 74, 2), (12, 72, 3), (15.5, 70, 0.5), (16, 69, 3), (20, 76, 2), (22, 72, 2), (24, 74, 1.5), (26, 77, 2),
                            (28, 79, 3), (32, 77, 2), (34, 74, 2), (36, 72, 3.5)],
                   ring: 4.2),
        OfficeTune(name: "Night Lights", emoji: "🌙", tempo: 78,
                   chords: [[45, 55, 60, 64], [50, 57, 60, 65], [43, 59, 65, 69], [48, 59, 64, 67], [41, 57, 60, 64], [50, 57, 60, 65], [40, 56, 62, 67], [45, 55, 60, 64],
                            [45, 55, 60, 64], [50, 57, 60, 65], [43, 59, 65, 69], [48, 59, 64, 71]],
                   melody: [(0.67, 76, 0.7), (1.33, 79, 1), (3, 76, 1), (4.67, 77, 0.7), (5.33, 74, 2), (8.67, 71, 0.7), (9.33, 74, 0.7), (10, 77, 1.5), (12, 76, 2.5),
                            (16.67, 72, 0.7), (17.33, 76, 1), (19, 72, 1), (20.67, 74, 0.7), (21.33, 77, 2), (24.67, 80, 1), (26, 76, 1.5), (28, 72, 3),
                            (32.67, 81, 0.7), (33.33, 79, 1), (35, 76, 1), (36.67, 77, 0.7), (37.33, 81, 2), (40.67, 79, 0.7), (41.33, 77, 0.7), (42, 74, 1.5), (44, 71, 3)],
                   drum: [0, 1.67, 2.67], brush: [0.67, 1, 1.67, 2.67, 3, 3.67], ring: 2.8),
    ]

    static let rate = 22_050

    /// The whole tune once. Notes ringing past the end carry on at the start, so it loops cleanly.
    func render() -> [Float] {
        let rate = Double(Self.rate), n = Int(seconds * rate), beat = 60 / tempo
        var out = [Float](repeating: 0, count: n)
        func add(_ at: Double, _ length: Double, _ wave: (Double) -> Double) {
            let from = Int(at * beat * rate)
            for i in 0 ..< Int(length * rate) { out[(from + i) % n] += Float(wave(Double(i) / rate)) }
        }
        func pitch(_ note: Int) -> Double { 440 * pow(2, Double(note - 69) / 12) }
        for (bar, chord) in chords.enumerated() {
            let at = Double(bar) * 4
            for (k, note) in chord.enumerated() {
                let w = 2 * Double.pi * pitch(note), long = 4 * beat + 0.8
                if k == 0 {
                    add(at, long) { t in (sin(w * t) + 0.25 * sin(2 * w * t)) * min(1, t * 40) * exp(-t * 0.9) * min(1, (long - t) * 3) * 0.2 }
                } else {
                    // A soft electric piano, the notes rolled slightly.
                    add(at + Double(k) * 0.03, long) { t in
                        (sin(w * t + 0.5 * exp(-t * 5) * sin(2 * w * t)) + 0.18 * sin(w * 1.003 * t)) * min(1, t * 60) * exp(-t / ring * 1.6) * min(1, (long - t) * 3) * 0.085
                    }
                }
            }
            for b in drum { add(at + b, 0.22) { t in sin(2 * .pi * (52 * t + 1.1 * (1 - exp(-t * 32)))) * exp(-t * 17) * 0.24 } }
            var seed: UInt32 = 0x9E3779B9 &+ UInt32(bar), low = 0.0
            for b in brush {
                add(at + b, 0.09) { t in
                    seed = seed &* 1_664_525 &+ 1_013_904_223
                    let hiss = Double(seed) / Double(UInt32.max) * 2 - 1
                    low += (hiss - low) * 0.35
                    return (hiss - low) * exp(-t * 48) * 0.035
                }
            }
        }
        for (at, note, length) in melody {
            let w = 2 * Double.pi * pitch(note), long = length * beat + 0.9
            add(at, long) { t in (sin(w * t) + 0.3 * exp(-t * 7) * sin(3 * w * t) + 0.12 * sin(2 * w * t)) * min(1, t * 90) * exp(-t / ring * 1.9) * min(1, (long - t) * 4) * 0.13 }
        }
        let peak = out.map(abs).max() ?? 1
        return out.map { $0 / max(peak, 0.01) * 0.85 }
    }
}

/// Plays the tune of the room I'm in, only on this Mac.
@MainActor
final class OfficeMusic {
    static let mutedKey = "officeMusicMuted"
    /// What should be heard now, and how loud: also for the self-test.
    private(set) var tune = 0, loudness: Float = 0
    static let normal: Float = 0.3, underTalk: Float = 0.07

    private var player: AVAudioPlayer?, playing = 0
    /// The self-test plays without a sound.
    var isSilentTest = false
    var heard: (tune: Int, at: Double, volume: Float)? { player.flatMap { $0.isPlaying ? (playing, $0.currentTime, $0.volume) : nil } }
    private var ready: [Int: Data] = [:], making: Set<Int> = []

    /// Called on every step. `tune` 0 is silence; `started` is when it was put on.
    func play(_ tune: Int, started: Double, now: Double, talking: Bool, dt: Double) {
        self.tune = tune
        loudness = tune == 0 ? 0 : talking ? Self.underTalk : Self.normal
        guard OfficeSounds.isOn else { return }
        if playing != tune, let old = player {
            // Fade the last one out first.
            old.volume -= Float(dt) * 0.8
            if old.volume > 0.005 { return }
            silence()
        }
        guard tune > 0 else { return }
        if player == nil {
            guard let data = ready[tune] else { prepare(tune); return }
            guard let p = try? AVAudioPlayer(data: data) else { return }
            p.numberOfLoops = -1
            p.volume = 0
            let at = (now - started).truncatingRemainder(dividingBy: p.duration)
            p.currentTime = at < 0 ? at + p.duration : at
            p.play()
            player = p
            playing = tune
        }
        guard let player, !isSilentTest else { return }
        let gap = loudness - player.volume, most = Float(dt) * (gap < 0 ? 0.9 : 0.25)
        player.volume += max(-most, min(most, gap))
    }

    /// Stops at once: my office closed.
    func silence() {
        player?.stop()
        player = nil
        playing = 0
    }

    private func prepare(_ tune: Int) {
        guard making.insert(tune).inserted, OfficeTune.all.indices.contains(tune - 1) else { return }
        let score = OfficeTune.all[tune - 1]
        Task { [weak self] in
            let data = await Task.detached(priority: .utility) { Sounds.wav(score.render().map { Int16(max(-1, min(1, $0)) * 30_000) }, rate: OfficeTune.rate) }.value
            self?.ready[tune] = data
        }
    }
}
