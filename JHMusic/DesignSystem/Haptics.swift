import UIKit

enum Haptics {
    @MainActor
    static func light() {
        let gen = UIImpactFeedbackGenerator(style: .light)
        gen.prepare()
        gen.impactOccurred()
    }

    @MainActor
    static func medium() {
        let gen = UIImpactFeedbackGenerator(style: .medium)
        gen.prepare()
        gen.impactOccurred()
    }

    @MainActor
    static func heavy() {
        let gen = UIImpactFeedbackGenerator(style: .heavy)
        gen.prepare()
        gen.impactOccurred()
    }

    @MainActor
    static func selection() {
        let gen = UISelectionFeedbackGenerator()
        gen.prepare()
        gen.selectionChanged()
    }

    @MainActor
    static func success() {
        let gen = UINotificationFeedbackGenerator()
        gen.prepare()
        gen.notificationOccurred(.success)
    }

    @MainActor
    static func warning() {
        let gen = UINotificationFeedbackGenerator()
        gen.prepare()
        gen.notificationOccurred(.warning)
    }

    /// Repeating strong haptic burst when the commuter reaches their bus/train stop.
    @MainActor
    static func arrivalAlert() {
        let heavy = UIImpactFeedbackGenerator(style: .heavy)
        let notif = UINotificationFeedbackGenerator()
        heavy.prepare()
        notif.prepare()

        Task { @MainActor in
            for pulse in 0..<5 {
                if pulse % 2 == 0 {
                    notif.notificationOccurred(.warning)
                } else {
                    heavy.impactOccurred(intensity: 1.0)
                }
                try? await Task.sleep(nanoseconds: 280_000_000)
            }
        }
    }
}
