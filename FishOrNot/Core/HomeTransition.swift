import Foundation

enum HomeTransitionOutcome { case fish, escape }

/// The reveal, in order: through the hole, line down, then a bite or a fish that swims off.
enum HomeTransitionPhase: Equatable {
    case idle, pressed, dive, lineDown
    case approach, strike, haul
    case inspect, turnAway, refreeze

    var underwater: Bool { self != .idle && self != .pressed }
}

struct HomeTransitionStep: Equatable {
    let phase: HomeTransitionPhase
    let milliseconds: Int

    /// Plays while the answer is being worked out, so it never adds waiting time.
    static let reveal: [Self] = [.init(phase: .pressed, milliseconds: 80), .init(phase: .dive, milliseconds: 430), .init(phase: .lineDown, milliseconds: 330)]

    static func ending(for outcome: HomeTransitionOutcome) -> [Self] {
        switch outcome {
        case .fish: return [.init(phase: .approach, milliseconds: 430), .init(phase: .strike, milliseconds: 320), .init(phase: .haul, milliseconds: 390)]
        case .escape: return [.init(phase: .inspect, milliseconds: 470), .init(phase: .turnAway, milliseconds: 260), .init(phase: .refreeze, milliseconds: 420)]
        }
    }
}
