import CoreHaptics
import UIKit

final class Haptics {
    private var engine: CHHapticEngine?
    private let supports = CHHapticEngine.capabilitiesForHardware().supportsHaptics

    init() {
        guard supports else { return }
        engine = try? CHHapticEngine()
        engine?.isAutoShutdownEnabled = true
        engine?.resetHandler = { [weak self] in try? self?.engine?.start() }
        try? engine?.start()
    }

    private func play(_ events: [CHHapticEvent]) {
        guard supports, let engine else {
            UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
            return
        }
        do {
            try engine.start()
            let pattern = try CHHapticPattern(events: events, parameters: [])
            let player = try engine.makePlayer(with: pattern)
            try player.start(atTime: CHHapticTimeImmediate)
        } catch { }
    }

    private func transient(_ t: Double, _ intensity: Float, _ sharp: Float) -> CHHapticEvent {
        CHHapticEvent(eventType: .hapticTransient, parameters: [
            CHHapticEventParameter(parameterID: .hapticIntensity, value: intensity),
            CHHapticEventParameter(parameterID: .hapticSharpness, value: sharp)
        ], relativeTime: t)
    }

    private func continuous(_ t: Double, _ d: Double, _ intensity: Float, _ sharp: Float) -> CHHapticEvent {
        CHHapticEvent(eventType: .hapticContinuous, parameters: [
            CHHapticEventParameter(parameterID: .hapticIntensity, value: intensity),
            CHHapticEventParameter(parameterID: .hapticSharpness, value: sharp)
        ], relativeTime: t, duration: d)
    }

    /// وميض البرق: نبضات حادة حسب القرب.
    func lightning(strength: Float) {
        let s = max(0.2, min(1, strength))
        play([transient(0, s, 1), transient(0.07, s * 0.7, 0.9), transient(0.16, s * 0.5, 0.8)])
    }

    /// وصول الرعد: هدير متواصل.
    func thunder(strength: Float, duration: Double) {
        let s = max(0.15, min(1, strength))
        play([transient(0, s, 0.4), continuous(0.02, min(2.5, duration), s * 0.6, 0.1)])
    }

    func sonicBoom() {
        play([transient(0, 1, 0.8), transient(0.11, 1, 0.8), continuous(0.12, 0.6, 0.5, 0.1)])
    }

    func hit() {
        play([transient(0, 1, 0.6), continuous(0.02, 0.25, 0.7, 0.3)])
    }
}
