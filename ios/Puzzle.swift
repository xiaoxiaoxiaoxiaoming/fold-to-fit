import Foundation

enum PillKind: CaseIterable {
    case disc, capsule, triangle, star, oblong
}

enum PillBatch {
    static let range = 15...20
    static let initial = 18

    static func kinds(count: Int) -> [PillKind] {
        precondition(range.contains(count))
        // Keep a mix in every pour without prescribing any positions.
        var pills: [PillKind] = [.disc, .disc, .disc, .capsule, .capsule, .star, .triangle, .oblong]
        // Sample without replacement to cap the total footprint at high counts.
        let bag: [PillKind] = [.disc, .disc, .capsule, .capsule, .capsule, .capsule,
                               .triangle, .triangle, .triangle, .oblong, .oblong, .oblong, .star, .star]
        pills += bag.shuffled().prefix(count - pills.count)
        return pills.shuffled()
    }
}

enum HingeState { case waiting, unavailable, open, partial, closed }

// Persist totals only. An endpoint from a previous session cannot start a movement.
struct HingeTotals {
    private static let openKey = "hinge.openings"
    private static let closeKey = "hinge.closings"
    private let store: UserDefaults
    private var endpoint: HingeState?
    private(set) var openings: Int
    private(set) var closings: Int

    init(store: UserDefaults = .standard) {
        self.store = store
        openings = store.integer(forKey: Self.openKey)
        closings = store.integer(forKey: Self.closeKey)
    }

    mutating func observe(_ state: HingeState) {
        switch state {
        case .waiting, .unavailable:
            endpoint = nil
        case .partial:
            break
        case .open, .closed:
            guard endpoint != state else { return }
            if endpoint == .closed {
                openings += 1
                store.set(openings, forKey: Self.openKey)
            } else if endpoint == .open {
                closings += 1
                store.set(closings, forKey: Self.closeKey)
            }
            endpoint = state
        }
    }
}

struct PillCheck {
    let minX: Float
    let top: Float
    let speed: Float
    let spin: Float
    // Metres in the local frame. Allow 1 mm of solver jitter at the seam.
    var onLid: Bool { minX < -0.001 }
    var high: Bool { top > 0.055 }
    var settled: Bool { speed < 0.045 && spin < 1.0 }
}

// The hinge authorizes a check. The outcome comes from the 3D bodies, never slots.
struct BoxRound {
    private(set) var hinge: HingeState = .waiting
    private(set) var onLid = 0
    private(set) var tooHigh = 0
    private(set) var checks = 0
    private(set) var won = false
    private(set) var checking = false
    private var armed = false
    private var clearSamples = 0

    mutating func observe(_ state: HingeState) {
        guard state != hinge else { return }
        hinge = state
        guard !won else { return }
        clearSamples = 0
        switch state {
        case .waiting, .unavailable:
            armed = false
            checking = false
        case .open:
            armed = true
            checking = false
        case .partial:
            break
        case .closed:
            if armed {
                checks += 1
                armed = false
                checking = true
            }
        }
    }

    mutating func sample(onLid: Int, tooHigh: Int, settled: Bool) {
        guard !won else { return }
        self.onLid = onLid
        self.tooHigh = tooHigh
        guard checking && hinge == .closed else { return }
        // Guard against momentary clearance while a pill is bouncing.
        clearSamples = onLid == 0 && tooHigh == 0 && settled ? clearSamples + 1 : 0
        if clearSamples >= 3 {
            won = true
            checking = false
        }
    }

    mutating func reset() {
        guard hinge == .open else { return }
        self = BoxRound()
        observe(.open)
    }
}
