import SwiftUI
import AudioToolbox

struct GameView: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var totals = HingeTotals()
    @State private var round = BoxRound()
    @State private var count = PillBatch.initial
    @State private var seed = UUID()
    @State private var openness: Float = 1
    @State private var muted = false

    private let ink = Color(red: 0.15, green: 0.23, blue: 0.19)
    private let clay = Color(red: 0.60, green: 0.23, blue: 0.11)
    private let cream = Color(red: 237/255, green: 227/255, blue: 206/255)

    var body: some View {
        VStack(spacing: 0) {
            controls
            ZStack {
                playfield(seed)
                if round.hinge == .closed {
                    outerLid
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            footer
        }
        .foregroundStyle(ink)
        .tint(ink)
        .background(cream.ignoresSafeArea())
        .preferredColorScheme(.light)
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { observe(.waiting, 1) }
        }
        .onHingeChange(isEnabled: scenePhase != .background) { _, context in
            guard scenePhase != .background else { return }
            guard let hinge = context.hinge else {
                observe(.unavailable, 1)
                return
            }
            if hinge.status == .fullyOpen { observe(.open, 1) }
            else if hinge.status == .partiallyOpen {
                observe(.partial, Float(hinge.angle.degrees / 180))
            } else if hinge.status == .closed { observe(.closed, 0) }
            else { observe(.waiting, 1) }
        }
    }

    private func observe(_ state: HingeState, _ fraction: Float) {
        openness = min(1, max(0, fraction))
        totals.observe(state)
        round.observe(state)
    }

    private func playfield(_ generation: UUID) -> some View {
        PhysicsBox(count: count, hinge: round.hinge, openness: openness,
                   active: scenePhase != .background && !round.won) { lid, high, settled in
            guard generation == seed, scenePhase != .background, !round.won else { return }
            round.sample(onLid: lid, tooHigh: high, settled: settled)
            if round.won && !muted { AudioServicesPlaySystemSound(1104) }
        }
        .id(generation)
        .allowsHitTesting(round.hinge == .open && !round.won)
    }

    private func pour(_ number: Int) {
        guard round.hinge == .open else { return }
        round.reset()
        count = number
        seed = UUID()
    }

    private var controls: some View {
        HStack(spacing: 10) {
            Text("01").font(.headline.monospacedDigit())
                .foregroundStyle(cream).padding(.horizontal, 9).padding(.vertical, 5)
                .background(ink, in: RoundedRectangle(cornerRadius: 4))
            Text("随身药盒").font(.headline.bold())
            Spacer(minLength: 0)
            Menu {
                ForEach(PillBatch.range, id: \.self) { n in
                    Button("重新装入 \(n) 颗") { pour(n) }
                }
            } label: {
                HStack(spacing: 4) {
                    Text("\(count) 颗").monospacedDigit()
                    Image(systemName: "chevron.down").font(.caption2)
                }.frame(minHeight: 44)
            }.disabled(round.hinge != .open)
            Button { muted.toggle() } label: {
                Image(systemName: muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    .frame(width: 40, height: 44)
            }.accessibilityLabel(muted ? "开启音效" : "静音")
            Button { pour(count) } label: {
                Image(systemName: "arrow.counterclockwise")
                    .frame(width: 40, height: 44)
            }
            .accessibilityLabel("重新装入")
            .disabled(round.hinge != .open)
        }
        .font(.subheadline.bold()).lineLimit(1).minimumScaleFactor(0.7)
        .padding(.horizontal, 14)
    }

    private var advice: String {
        if round.won { return "合得上！展开后可重新装入" }
        switch round.hinge {
        case .waiting: return "请轻折后展开设备"
        case .unavailable: return "未检测到铰链，请在 iPhone Duo 上试玩"
        case .closed:
            if !round.checking { return "展开药盒，开始整理" }
            if round.onLid > 0 { return "盒盖还有药片，向盒体一侧轻倾" }
            if round.tooHigh > 0 { return "药片顶盖了，轻晃或展开调整" }
            return "等药片落稳…"
        case .partial: return "慢慢合拢，让药片从左盖滑回右盒"
        case .open:
            if round.onLid > 0 { return "左边可以暂放，试试向右倾斜" }
            if round.tooHigh > 0 { return "有药片叠高了，拖开或轻轻晃动" }
            return "拖动或倾斜整理，合上手机试试"
        }
    }

    private var footer: some View {
        VStack(spacing: 5) {
            if round.hinge != .closed {
                Text(advice).font(.subheadline.bold())
                    .foregroundStyle(round.tooHigh > 0 && !round.won ? clay : ink)
                    .lineLimit(2)
            }
            HStack {
                Text("累计打开 \(totals.openings) 次")
                Spacer(minLength: 14)
                Text("累计合拢 \(totals.closings) 次")
            }
            .font(.caption.monospacedDigit()).lineLimit(1).minimumScaleFactor(0.7)
        }.padding(.horizontal, 18).padding(.vertical, 8)
    }

    private var outerLid: some View {
        VStack(spacing: 16) {
            Image(systemName: round.won ? "checkmark.seal.fill" : "pills.fill")
                .font(.system(size: 46))
            Text(round.won ? "合得上！" : "随身药盒").font(.largeTitle.bold())
            Text(advice).font(.headline).multilineTextAlignment(.center)
                .padding(.horizontal, 18)
        }
        .foregroundStyle(cream)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(ink, in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 13).stroke(cream.opacity(0.55), lineWidth: 2).padding(9))
        .padding(10)
        .background(cream)
    }
}
