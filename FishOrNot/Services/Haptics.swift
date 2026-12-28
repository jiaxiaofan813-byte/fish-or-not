import CoreHaptics
import UIKit

/// Touch feedback written for the ice: a crack, a line paying out, a bite. Falls back to the standard taps where Core Haptics is missing.
@MainActor
final class Haptics {
    enum Pattern { case press, crack, line, nibble, strike, refuse, tick, threshold, stamp, danger, done }
    static let shared = Haptics()
    private var engine: CHHapticEngine?
    private let supported = CHHapticEngine.capabilitiesForHardware().supportsHaptics

    func prepare() {
        guard supported, engine == nil else { return }
        engine = try? CHHapticEngine()
        engine?.isAutoShutdownEnabled = true
        engine?.resetHandler = { [weak self] in Task { @MainActor in try? self?.engine?.start() } }
        try? engine?.start()
    }

    func play(_ pattern: Pattern) {
        prepare()
        guard supported, let engine else { fallback(pattern); return }
        do {
            let player = try engine.makePlayer(with: CHHapticPattern(events: Self.events(pattern), parameters: []))
            try engine.start()
            try player.start(atTime: CHHapticTimeImmediate)
        } catch { fallback(pattern) }
    }

    private static func hit(_ time: Double, _ intensity: Float, _ sharpness: Float) -> CHHapticEvent {
        .init(eventType: .hapticTransient, parameters: [.init(parameterID: .hapticIntensity, value: intensity), .init(parameterID: .hapticSharpness, value: sharpness)], relativeTime: time)
    }
    private static func hum(_ time: Double, _ duration: Double, _ intensity: Float, _ sharpness: Float) -> CHHapticEvent {
        .init(eventType: .hapticContinuous, parameters: [.init(parameterID: .hapticIntensity, value: intensity), .init(parameterID: .hapticSharpness, value: sharpness)], relativeTime: time, duration: duration)
    }
    private static func events(_ pattern: Pattern) -> [CHHapticEvent] {
        switch pattern {
        case .press: return [hit(0, 0.45, 0.35)]
        case .crack: return [hit(0, 1, 0.9), hit(0.05, 0.5, 1), hit(0.09, 0.7, 0.7), hum(0.1, 0.32, 0.35, 0.1)]
        case .line: return (0..<7).map { hit(Double($0) * 0.045, 0.22 + Float($0) * 0.02, 0.8) }
        case .nibble: return [hit(0, 0.4, 0.6), hit(0.12, 0.3, 0.6)]
        case .strike: return [hit(0, 1, 0.6), hum(0.02, 0.3, 0.8, 0.3), hit(0.12, 0.9, 0.5), hit(0.2, 0.8, 0.5), hit(0.29, 1, 0.4)]
        case .refuse: return [hit(0, 0.5, 0.1), hum(0.05, 0.3, 0.25, 0.05)]
        case .tick: return [hit(0, 0.35, 0.9)]
        case .threshold: return [hit(0, 0.9, 0.5), hit(0.07, 0.5, 0.8)]
        case .stamp: return [hit(0, 1, 0.2), hum(0.01, 0.12, 0.5, 0.1)]
        case .danger: return [hit(0, 1, 0.5), hit(0.14, 1, 0.5), hit(0.28, 1, 0.5)]
        case .done: return [hit(0, 0.5, 0.5), hit(0.1, 0.8, 0.7)]
        }
    }
    private func fallback(_ pattern: Pattern) {
        switch pattern {
        case .tick: UISelectionFeedbackGenerator().selectionChanged()
        case .danger: UINotificationFeedbackGenerator().notificationOccurred(.error)
        case .done: UINotificationFeedbackGenerator().notificationOccurred(.success)
        case .press, .line, .nibble, .refuse: UIImpactFeedbackGenerator(style: .light).impactOccurred()
        case .crack, .strike, .threshold, .stamp: UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
        }
    }
}
