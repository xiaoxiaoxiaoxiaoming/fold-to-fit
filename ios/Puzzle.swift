enum Piece: Int, CaseIterable {
    case bottle, strip, box
    var title: String { ["高药瓶", "药板", "小药盒"][rawValue] }
    var height: Int { self == .bottle ? 3 : 1 }
    var width: Int { self == .strip ? 2 : 1 }
    var rows: Int { self == .bottle ? 2 : 1 }
}

struct Slot: Equatable {
    let x, y: Int
    var clearance: Int { x < 2 ? 1 : 3 }
}

enum HingeState { case waiting, unavailable, open, partial, closed }

struct Puzzle {
    private(set) var hinge: HingeState = .waiting
    private var armed = false
    private var lastClosedLid = 0
    private(set) var checks = 0
    var canEdit: Bool { hinge == .open && !won }
    var canRestart: Bool { hinge == .open }

    mutating func restart() {
        guard canRestart else { return }
        self = Puzzle()
        update(.open)
    }
    private(set) var slots: [Piece: Slot] = [:]
    private(set) var attempts = 0
    private(set) var lid = 0
    private(set) var note = ""
    var won: Bool { lid == 100 }
    var conflict: Piece? {
        Piece.allCases.first { p in slots[p].map { p.height > $0.clearance } ?? false }
    }

    mutating func drop(_ p: Piece, cx: Double, cy: Double) {
        guard canEdit else { return }
        if cy >= 3.4 && cy <= 5 && cx >= 0 && cx < 4.5 {
            place(p, at: nil)
            return
        }
        guard (0..<4.5).contains(cx), (0..<3.0).contains(cy) else {
            note = "放不下，换个位置试试"
            return
        }
        guard !(2.0..<2.5).contains(cx) else {
            note = "铰链处不能放物品"
            return
        }
        let col = Int((cx - (cx >= 2.5 ? 0.5 : 0) - Double(p.width) / 2).rounded())
        let row = Int((cy - Double(p.rows) / 2).rounded())
        place(p, at: Slot(x: col, y: row))
    }

    mutating func place(_ p: Piece, at s: Slot?) {
        guard canEdit else { return }
        note = ""
        guard let s = s else { slots[p] = nil; return }
        guard s.x >= 0, s.y >= 0, s.x + p.width <= 4, s.y + p.rows <= 3
        else { note = "放不下，换个位置试试"; return }
        guard s.x != 1 || p.width == 1 else { note = "中间要留给盒子开合"; return }
        for (q, t) in slots where p != q {
            if s.x < t.x + q.width && t.x < s.x + p.width &&
                s.y < t.y + q.rows && t.y < s.y + p.rows {
                note = "这里已经有东西了"; return
            }
        }
        slots[p] = s
    }

    // Only a fully open device arms a new close. Partial motion never re-arms it.
    mutating func update(_ state: HingeState) {
        guard hinge != state else { return }
        hinge = state
        guard !won else { return }
        switch state {
        case .waiting, .unavailable:
            armed = false
            lid = 0
            return
        case .open:
            lastClosedLid = 0
            armed = true
            lid = 0
            return
        case .partial:
            lid = 50
            return
        case .closed:
            guard armed else {
                lid = lastClosedLid
                return
            }
            armed = false
            checks += 1
        }
        defer { lastClosedLid = lid }
        if let missing = Piece.allCases.first(where: { slots[$0] == nil }) {
            lid = 50
            note = "还有" + missing.title + "没放进去"
        } else if let p = conflict {
            lid = 85
            attempts += 1
            note = p.title + "顶住了，这里太浅"
        } else {
            lid = 100
            note = "合得上！"
        }
    }
}
