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

struct Puzzle {
    private(set) var slots: [Piece: Slot] = [:]
    private(set) var attempts = 0
    private(set) var lid = 0
    private(set) var note = ""
    var won: Bool { lid == 100 }
    var conflict: Piece? {
        Piece.allCases.first { p in slots[p].map { p.height > $0.clearance } ?? false }
    }

    mutating func place(_ p: Piece, at s: Slot?) {
        guard lid == 0 else { return }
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

    mutating func fold(_ value: Double) {
        guard !won else { return }
        note = ""
        if value < 25 { lid = 0; return }
        if value < 75 {
            lid = 50
            note = conflict == nil ? "半合预览 · 继续合拢试试" : "半合预览 · 看看药瓶上方"
            return
        }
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
