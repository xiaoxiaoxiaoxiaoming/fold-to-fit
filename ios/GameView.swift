import SwiftUI
import AudioToolbox

struct GameView: View {
    @State private var puzzle = Puzzle()
    @State private var selected: Piece?
    @State private var moving: Piece?
    @State private var delta = CGSize.zero
    private var progress: Double { Double(puzzle.lid) }
    @State private var hint = false
    @State private var muted = false
    private let ink = Color(red: 0.06, green: 0.28, blue: 0.26)
    private let coral = Color(red: 0.83, green: 0.28, blue: 0.16)

    var body: some View {
        GeometryReader { geo in
            let unit = max(36, min(108, (geo.size.width - 46) / 4.5, (geo.size.height - 224) / 5))
            VStack(spacing: 8) {
                HStack {
                    Text("合得上！").font(.title.bold())
                    Spacer()
                    Button { muted.toggle() } label: {
                        Image(systemName: muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                            .frame(width: 44, height: 44)
                    }
                    Button(puzzle.won ? "再玩一次" : "重开") {
                        puzzle.restart()
                        selected = nil
                        moving = nil
                        hint = false
                    }.disabled(!puzzle.canRestart)
                }
                Text("01   /   明明放进去了").font(.headline).frame(maxWidth: .infinity, alignment: .leading)
                Spacer(minLength: 0)
                HStack(spacing: 0) {
                    Text("浅格 · 1").frame(width: 2 * unit)
                    Spacer().frame(width: unit / 2)
                    Text("深格 · 3").frame(width: 2 * unit)
                        .foregroundColor(hint ? coral : ink)
                }.font(.subheadline.bold())
                board(unit)
                Spacer(minLength: 0)
                HStack {
                    Text(message).font(.subheadline.bold()).minimumScaleFactor(0.7).lineLimit(1)
                    if puzzle.attempts >= 2 && puzzle.canEdit {
                        Button("提示") { hint.toggle() }.foregroundColor(coral)
                    }
                }.frame(height: 32)
                Label(status, systemImage: "iphone")
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1).minimumScaleFactor(0.7)
                    .padding(.vertical, 10).padding(.horizontal, 16)
                    .background(ink.opacity(0.09), in: Capsule())
            }
            .padding(.horizontal, 18)
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .foregroundColor(ink).tint(ink)
        .background(Color(red: 0.97, green: 0.96, blue: 0.91).ignoresSafeArea())
        .preferredColorScheme(.light)
        .onHingeChange { _, context in
            guard let hinge = context.hinge else {
                observe(.unavailable)
                return
            }
            if hinge.status == .fullyOpen { observe(.open) }
            else if hinge.status == .partiallyOpen { observe(.partial) }
            else if hinge.status == .closed { observe(.closed) }
            else { observe(.waiting) }
        }
    }

    private var status: String {
        switch puzzle.hinge {
        case .waiting: return "正在读取铰链状态"
        case .unavailable: return "未检测到铰链 · 需要 iPhone Duo"
        case .open: return puzzle.won ? "已展开 · 可以再玩一次" : "已展开 · 可以摆放"
        case .partial: return "半合 · 完全展开后可调整"
        case .closed: return puzzle.won ? "已合拢 · 挑战成功" : "已合拢 · 请完全展开"
        }
    }

    private var message: String {
        if puzzle.won { return puzzle.note }
        switch puzzle.hinge {
        case .waiting: return "请轻折后展开设备"
        case .unavailable: return "此关需要通过设备开合来试盖"
        case .partial:
            return puzzle.conflict == nil ? "半合预览 · 尚未判定" : "半合预览 · 看看药瓶上方"
        case .closed: return puzzle.note.isEmpty ? "展开设备，开始收纳" : puzzle.note
        case .open:
            if hint { return "右边更深，试试把高的东西放过去" }
            if let p = selected { return p.title + " · 点目标左上格，或拖回托盘" }
            return puzzle.note.isEmpty ? "拖动物品入格，再合上设备试试" : puzzle.note
        }
    }

    private func observe(_ state: HingeState) {
        guard state != puzzle.hinge else { return }
        selected = nil
        moving = nil
        delta = .zero
        hint = false
        let wasWon = puzzle.won
        withAnimation(.easeOut(duration: 0.18)) {
            puzzle.update(state)
        }
        if !wasWon && puzzle.won && !muted { AudioServicesPlaySystemSound(1104) }
    }

    private func board(_ u: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 16).fill(ink.opacity(0.08))
                .frame(width: u * 4.5, height: u * 1.6).offset(y: u * 3.4)
            Capsule().fill(ink.opacity(0.35)).frame(width: 5, height: u * 2.7)
                .position(x: u * 2.25, y: u * 1.5)
            ForEach(0..<12, id: \.self) { i in
                let x = i % 4, y = i / 4
                RoundedRectangle(cornerRadius: 11)
                    .fill(x < 2 ? Color.orange.opacity(0.23) : Color.teal.opacity(0.3))
                    .overlay(RoundedRectangle(cornerRadius: 11)
                        .stroke(hint && x >= 2 ? coral : .clear, lineWidth: 2))
                    .frame(width: u - 4, height: u - 4)
                    .position(x: (CGFloat(x) + (x < 2 ? 0.5 : 1)) * u, y: (CGFloat(y) + 0.5) * u)
                    .onTapGesture {
                        if let p = selected, puzzle.canEdit {
                            puzzle.place(p, at: Slot(x: x, y: y))
                            selected = nil
                        }
                    }
            }
            ForEach(Piece.allCases, id: \.self) { p in
                token(p, u).zIndex(moving == p ? 2 : 0)
            }
            if progress > 0 {
                cover(u).allowsHitTesting(false).zIndex(3)
            }
        }
        .frame(width: u * 4.5, height: u * 5, alignment: .topLeading)
    }

    private func cover(_ u: CGFloat) -> some View {
        let width = u * 2.25 * CGFloat(progress / 100)
        return HStack(spacing: 0) {
            ForEach(0..<2, id: \.self) { side in
                if side == 1 { Spacer(minLength: 0) }
                RoundedRectangle(cornerRadius: 12)
                    .fill(ink.opacity(puzzle.won ? 1 : 0.16))
                    .frame(width: width)
            }
        }.frame(width: u * 4.5, height: u * 3)
        .overlay {
            if puzzle.won {
                Label("合得上！", systemImage: "checkmark.circle.fill")
                    .font(.title.bold()).foregroundColor(.white)
            }
        }
    }

    private func token(_ p: Piece, _ u: CGFloat) -> some View {
        let s = puzzle.slots[p]
        let w = s == nil ? u * 1.36 : CGFloat(p.width) * u
        let h = s == nil ? u * 1.45 : CGFloat(p.rows) * u
        let x = s.map { (CGFloat($0.x) + ($0.x < 2 ? 0 : 0.5)) * u + w / 2 }
            ?? (CGFloat(p.rawValue) * 1.5 + 0.75) * u
        let y = s.map { CGFloat($0.y) * u + h / 2 } ?? 4.2 * u
        let blocked = progress >= 50 && puzzle.conflict == p
        let active = selected == p || moving == p
        return VStack(spacing: 2) {
            Image(systemName: ["cross.vial.fill", "pills.fill", "shippingbox.fill"][p.rawValue])
                .font(.system(size: min(h * 0.4, u * 0.48)))
                .foregroundColor(p == .bottle ? coral : ink)
            Text(p.title + " · " + String(p.height))
                .font(.system(size: 13, weight: .bold)).lineLimit(1).minimumScaleFactor(0.6)
        }
        .frame(width: w - 8, height: h - 8)
        .background(.white, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12)
            .stroke(blocked ? coral : (active ? ink : .clear), lineWidth: 3))
        .shadow(color: ink.opacity(0.15), radius: 3, y: 3)
        .position(x: x, y: y)
        .offset(moving == p ? delta : .zero)
        .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .onChanged { event in
                guard puzzle.canEdit, moving == nil || moving == p else { return }
                moving = p
                delta = event.translation
            }
            .onEnded { event in
                guard moving == p else { return }
                moving = nil
                delta = .zero
                guard puzzle.canEdit else { return }
                let d = event.translation
                if abs(d.width) + abs(d.height) < 6 {
                    selected = selected == p ? nil : p
                    return
                }
                selected = nil
                let cx = (x + d.width) / u, cy = (y + d.height) / u
                puzzle.drop(p, cx: Double(cx), cy: Double(cy))
            })
    }
}
