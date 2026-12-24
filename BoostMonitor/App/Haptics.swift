import UIKit

/// Zentrales, dezentes Haptik-Feedback für bewusste Aktionen.
///
/// Der Schalter „Haptik-Feedback“ in den Einstellungen gilt für alles hier. Die
/// Vibration des kritischen Alarms gehört zum Alarm-Schalter und bleibt davon unberührt.
@MainActor
enum Haptics {
    nonisolated static let storageKey = "hapticsEnabled"

    enum Event {
        case selection
        case start
        case stop
        case success
    }

    /// Ohne gespeicherte Wahl ist die Haptik an.
    private static var isEnabled: Bool {
        UserDefaults.standard.object(forKey: storageKey) as? Bool ?? true
    }

    static func play(_ event: Event) {
        guard isEnabled else { return }
        switch event {
        case .selection:
            UISelectionFeedbackGenerator().selectionChanged()
        case .start:
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        case .stop:
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        case .success:
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        }
    }
}
