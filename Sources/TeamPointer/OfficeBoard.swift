import SwiftUI

// The whiteboard in each room of the virtual office. Everyone draws at once: a board is
// the set of lines drawn since it was last wiped, less those rubbed out, so it doesn't
// matter in which order the messages arrive.

struct OfficeBoard {
    static let width = 1000, height = 590
    static let colours = [0xffffff, 0xffd84d, 0xff6b8f, 0x5fe08a, 0x6bb8ff]
    static let mostLines = 500, mostPoints = 300

    struct Line: Codable, Equatable {
        var id: String
        var by: UUID
        /// Later lines are drawn on top.
        var n: Int
        var c: Int
        /// x, y, x, y…
        var p: [Int]
        /// These points come after the first `at` numbers, while it's still being drawn.
        var at: Int?

        var isSane: Bool {
            !id.isEmpty && id.count <= 40 && n >= 0 && n < 1_000_000_000 && OfficeBoard.colours.indices.contains(c) && p.count % 2 == 0 && p.count >= 2 && p.count <= OfficeBoard.mostPoints * 2 + 2
                && (at ?? 0) >= 0 && p.enumerated().allSatisfy { $1 >= 0 && $1 <= ($0 % 2 == 0 ? OfficeBoard.width : OfficeBoard.height) }
        }
    }

    /// Goes up each time the board is wiped.
    var wipes = 0
    var wipedBy: UUID?
    var lines: [String: Line] = [:]
    /// Lines rubbed out, and by whom.
    var rubbed: [String: UUID] = [:]
    /// Goes up with every change here, for redrawing.
    var version = 0

    var seen: Int { lines.count + rubbed.count }
    var ordered: [Line] { lines.values.sorted { ($0.n, $0.id) < ($1.n, $1.id) } }

    mutating func add(_ line: Line) {
        guard line.isSane, rubbed[line.id] == nil else { return }
        if let at = line.at, at > 0 {
            guard var old = lines[line.id], old.by == line.by, old.p.count == at, at + line.p.count <= Self.mostPoints * 2 + 2 else { return }
            old.p += line.p
            lines[line.id] = old
        } else {
            guard lines[line.id].map({ $0.by == line.by && line.p.count > $0.p.count }) ?? (lines.count < Self.mostLines) else { return }
            var line = line
            line.at = nil
            lines[line.id] = line
        }
        version += 1
    }

    mutating func rub(_ ids: [String], by: UUID) {
        for id in ids where id.count <= 40 && rubbed[id] == nil && rubbed.count < Self.mostLines * 4 { rubbed[id] = by; lines[id] = nil; version += 1 }
    }

    /// True if this is a board that was wiped more often than mine: mine starts afresh.
    mutating func follow(_ wipes: Int, by: UUID?) -> Bool {
        if wipes > self.wipes { self.wipes = wipes; wipedBy = by; lines = [:]; rubbed = [:]; version += 1 }
        return wipes == self.wipes
    }

    /// The lines within reach of the rubber.
    func touched(_ x: Double, _ y: Double, _ reach: Double = 14) -> [String] {
        lines.values.filter { line in
            let p = line.p
            if p.count == 2 { return hypot(Double(p[0]) - x, Double(p[1]) - y) < reach }
            return stride(from: 0, to: p.count - 2, by: 2).contains { i in
                let ax = Double(p[i]), ay = Double(p[i + 1]), bx = Double(p[i + 2]), by = Double(p[i + 3])
                let long = pow(bx - ax, 2) + pow(by - ay, 2)
                let q = long == 0 ? 0 : max(0, min(1, ((x - ax) * (bx - ax) + (y - ay) * (by - ay)) / long))
                return hypot(ax + (bx - ax) * q - x, ay + (by - ay) * q - y) < reach
            }
        }.map(\.id)
    }

    /// A small copy for the wall.
    func small(_ w: Int, _ h: Int) -> Pixmap {
        let m = Pixmap(w, h)
        m.rect(0, 0, w, h, 0x151a30)
        func px(_ v: Int, _ of: Int, _ size: Int) -> Int { min(size - 1, v * size / of) }
        for line in ordered {
            var last: (Int, Int)?
            for i in stride(from: 0, to: line.p.count, by: 2) {
                let to = (px(line.p[i], Self.width, w), px(line.p[i + 1], Self.height, h)), from = last ?? to
                let steps = max(1, abs(to.0 - from.0), abs(to.1 - from.1))
                for s in 0 ... steps { m.rect(from.0 + (to.0 - from.0) * s / steps, from.1 + (to.1 - from.1) * s / steps, 1, 1, Self.colours[line.c]) }
                last = to
            }
        }
        return m
    }
}

/// Kind "board": lines drawn, lines rubbed out, or (with neither) a wipe.
struct OfficeBoardNote: Codable, Equatable {
    var room: Int
    var wipes: Int
    var wipedBy: UUID?
    var lines: [OfficeBoard.Line]?
    var rubbed: [String]?
}

@MainActor
extension OfficeStore {
    private func tell(_ note: OfficeBoardNote) {
        guard let me = myID() else { return }
        send(OfficeSignal(kind: "board", from: me, board: note))
    }

    /// The line I'm drawing: starts it, carries it on, and sends it in pieces.
    func draw(_ room: Int, _ x: Int, _ y: Int, colour: Int) {
        guard let me = myID() else { return }
        let x = max(0, min(OfficeBoard.width, x)), y = max(0, min(OfficeBoard.height, y))
        let t = Date().timeIntervalSinceReferenceDate
        if var pen = play.pen, pen.room == room, let line = play.boards[room].lines[pen.id] {
            let p = line.p
            guard hypot(Double(p[p.count - 2] - x), Double(p[p.count - 1] - y)) >= 4 else { return }
            play.boards[room].add(.init(id: pen.id, by: me, n: line.n, c: colour, p: [x, y], at: p.count))
            if p.count / 2 + 1 >= OfficeBoard.mostPoints {
                // Long lines go on as a new one from the same spot.
                endLine()
                draw(room, x, y, colour: colour)
                return
            }
            if t - pen.sentAt > 0.12 {
                let all = play.boards[room].lines[pen.id]!.p
                tell(.init(room: room, wipes: play.boards[room].wipes, lines: [.init(id: pen.id, by: me, n: line.n, c: colour, p: Array(all[pen.sent...]), at: pen.sent)]))
                pen.sent = all.count
                pen.sentAt = t
                play.pen = pen
            }
        } else {
            guard play.boards[room].lines.count < OfficeBoard.mostLines else { say("The board is full: rub something out first"); return }
            let line = OfficeBoard.Line(id: UUID().uuidString, by: me, n: (play.boards[room].lines.values.map(\.n).max() ?? 0) + 1, c: colour, p: [x, y])
            play.boards[room].add(line)
            play.pen = .init(room: room, id: line.id, sent: 2, sentAt: t)
            tell(.init(room: room, wipes: play.boards[room].wipes, lines: [line]))
        }
    }

    /// Pen up: sends the whole line once more, in case a piece got lost.
    func endLine() {
        guard let pen = play.pen else { return }
        play.pen = nil
        guard let line = play.boards[pen.room].lines[pen.id], line.p.count > 2 else { return }
        tell(.init(room: pen.room, wipes: play.boards[pen.room].wipes, lines: [line]))
    }

    func rub(_ room: Int, _ x: Int, _ y: Int) {
        guard let me = myID() else { return }
        let ids = play.boards[room].touched(Double(x), Double(y))
        guard !ids.isEmpty else { return }
        play.boards[room].rub(ids, by: me)
        tell(.init(room: room, wipes: play.boards[room].wipes, rubbed: ids))
    }

    func wipe(_ room: Int) {
        guard let me = myID() else { return }
        play.pen = nil
        _ = play.boards[room].follow(play.boards[room].wipes + 1, by: me)
        tell(.init(room: room, wipes: play.boards[room].wipes, wipedBy: me))
    }

    func receiveBoard(_ s: OfficeSignal) {
        guard let note = s.board, (1 ... 3).contains(note.room), note.wipes >= 0, note.wipes < 1_000_000_000,
              play.boards[note.room].follow(note.wipes, by: note.wipedBy ?? s.from) else { return }
        (note.lines ?? []).prefix(OfficeBoard.mostLines).forEach { play.boards[note.room].add($0) }
        play.boards[note.room].rub(note.rubbed ?? [], by: s.from)
    }

    /// What I know of the boards, for "hi".
    /// Another team has its own balls, scores and drawings.
    func forgetShared() {
        screen = nil
        balls = (0 ... 3).map { OfficeBall(zone: $0) }
        play.records = [:]
        play.boards = [OfficeBoard](repeating: OfficeBoard(), count: 4)
        play.pen = nil
    }

    var boardsKnown: [Int] { (1 ... 3).flatMap { [play.boards[$0].wipes, play.boards[$0].seen] } }

    /// What someone who said "hi" is missing, in pieces that aren't too big.
    func missedBoards(_ known: [Int], from me: UUID, mine: (UUID?) -> Bool) -> [OfficeSignal] {
        guard known.count == 6 else { return [] }
        return (1 ... 3).flatMap { room -> [OfficeSignal] in
            let b = play.boards[room], wipes = known[room * 2 - 2], seen = known[room * 2 - 1]
            guard b.wipes > wipes || (b.wipes == wipes && b.seen > seen) else { return [] }
            var notes: [OfficeBoardNote] = [], batch: [OfficeBoard.Line] = [], size = 0
            func note(_ lines: [OfficeBoard.Line]?, _ rubbed: [String]?) { notes.append(.init(room: room, wipes: b.wipes, wipedBy: b.wipedBy, lines: lines, rubbed: rubbed)) }
            for line in b.ordered where mine(line.by) && line.id != play.pen?.id {
                batch.append(line)
                size += line.p.count
                if size > 3000 { note(batch, nil); batch = []; size = 0 }
            }
            if !batch.isEmpty { note(batch, nil) }
            let gone = b.rubbed.filter { mine($0.value) }.map(\.key).sorted()
            for i in stride(from: 0, to: gone.count, by: 200) { note(nil, Array(gone[i ..< min(i + 200, gone.count)])) }
            if notes.isEmpty, b.wipes > wipes, mine(b.wipedBy) { note(nil, nil) }
            return notes.map { OfficeSignal(kind: "board", from: me, board: $0) }
        }
    }
}
