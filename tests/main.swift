import Foundation

for n in PillBatch.range {
    for _ in 0..<20 {
        let batch = PillBatch.kinds(count: n)
        precondition(batch.count == n)
        precondition(PillKind.allCases.allSatisfy { batch.contains($0) })
    }
}
precondition(PillBatch.initial == 18)
precondition(PillCheck(minX: -0.044, top: 0.036, speed: 0, spin: 0).onLid)
precondition(!PillCheck(minX: 0, top: 0.055, speed: 0, spin: 0).high)
precondition(PillCheck(minX: 0, top: 0.056, speed: 0, spin: 0).high)
precondition(!PillCheck(minX: 0, top: 0.036, speed: 0.12, spin: 0).settled)
precondition(!PillCheck(minX: 0, top: 0.036, speed: 0, spin: 3).settled)
var round = BoxRound()
func settle(_ lid: Int, _ high: Int, samples: Int = 3) {
    for _ in 0..<samples { round.sample(onLid: lid, tooHigh: high, settled: true) }
}
round.observe(.closed)
settle(0, 0)
precondition(!round.won && round.checks == 0)
round.observe(.open)
round.observe(.partial)
settle(0, 0)
precondition(!round.won && round.checks == 0)
round.observe(.closed)
settle(2, 0)
round.observe(.closed)
round.observe(.partial)
round.observe(.closed)
settle(0, 2)
precondition(round.checks == 1 && round.checking && !round.won)
round.observe(.open)
precondition(!round.checking && round.tooHigh == 2)
round.observe(.waiting)
round.observe(.closed)
settle(0, 0)
precondition(round.checks == 1 && !round.won)
round.observe(.open)
round.observe(.closed)
settle(0, 0, samples: 2)
settle(0, 1)
for _ in 0..<4 { round.sample(onLid: 0, tooHigh: 0, settled: false) }
settle(0, 0, samples: 2)
precondition(!round.won)
settle(0, 0, samples: 1)
precondition(round.won && round.checks == 2)
round.reset()
precondition(round.won)
round.observe(.open)
round.reset()
precondition(!round.won && round.checks == 0 && round.hinge == .open)

func checkHingeTotals() {
    let suite = "FoldToFit.Tests." + UUID().uuidString
    let store = UserDefaults(suiteName: suite)!
    defer { store.removePersistentDomain(forName: suite) }
    var totals = HingeTotals(store: store)
    func send(_ states: HingeState...) {
        for state in states { totals.observe(state) }
    }
    send(.partial, .closed, .closed, .partial, .closed)
    precondition(totals.openings == 0 && totals.closings == 0)
    send(.partial, .partial, .open, .open, .partial, .open)
    precondition(totals.openings == 1 && totals.closings == 0)
    send(.closed, .closed, .partial, .closed, .open)
    precondition(totals.openings == 2 && totals.closings == 1)
    send(.waiting, .partial, .closed, .unavailable, .open)
    precondition(totals.openings == 2 && totals.closings == 1)
    var restored = HingeTotals(store: store)
    restored.observe(.open)
    restored.observe(.closed)
    precondition(restored.openings == 2 && restored.closings == 2)
}
checkHingeTotals()
print("Batch, closure, retry and local hinge totals checks passed")
