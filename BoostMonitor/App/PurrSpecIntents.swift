import AppIntents
import Foundation
import UIKit

// MARK: - Brücke zur laufenden App

/// Reicht den `TelemetryManager` der App an die Kurzbefehle weiter. Alles läuft im
/// App-Prozess, es braucht weder App Groups noch Entitlements.
@MainActor
final class AppIntentBridge {
    static let shared = AppIntentBridge()

    private var manager: TelemetryManager?

    private init() {}

    func register(_ manager: TelemetryManager) {
        self.manager = manager
    }

    /// Wartet kurz, bis die App nach dem Öffnen bereit und im Vordergrund ist. Erst
    /// dann darf iOS eine Live Activity starten.
    func readyManager() async throws -> TelemetryManager {
        for _ in 0..<50 {
            if let manager, UIApplication.shared.applicationState == .active {
                return manager
            }
            try await Task.sleep(for: .milliseconds(100))
        }
        guard let manager else { throw PurrSpecIntentError.notReady }
        return manager
    }
}

struct PurrSpecIntentError: Error, CustomLocalizedStringResourceConvertible {
    let message: String

    var localizedStringResource: LocalizedStringResource { "\(message)" }

    static var notReady: PurrSpecIntentError { PurrSpecIntentError(message: tr(.intentNotReady)) }
}

// MARK: - Aktionen

struct StartLiveActivityIntent: AppIntent {
    static let title: LocalizedStringResource = "Live Activity starten"
    static let description = IntentDescription("Öffnet PurrSpec und startet die Live Activity für CarPlay.")
    static let openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult {
        let manager = try await AppIntentBridge.shared.readyManager()
        manager.startLiveActivity()
        guard manager.isLiveActivityActive else {
            throw PurrSpecIntentError(message: manager.errorMessage ?? tr(.intentNotReady))
        }
        return .result()
    }
}

struct StopLiveActivityIntent: AppIntent {
    static let title: LocalizedStringResource = "Live Activity beenden"
    static let description = IntentDescription("Beendet die laufende Live Activity von PurrSpec.")
    static let openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult {
        let manager = try await AppIntentBridge.shared.readyManager()
        manager.endLiveActivity()
        return .result()
    }
}

/// Entspricht dem Knopf „Aufnahme“: ein ausdrücklicher Start durch den Nutzer.
struct StartRecordingIntent: AppIntent {
    static let title: LocalizedStringResource = "CSV-Aufnahme starten"
    static let description = IntentDescription("Startet die CSV-Aufnahme der Live-Werte in PurrSpec.")
    static let openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult {
        let manager = try await AppIntentBridge.shared.readyManager()
        if !manager.logger.isRecording {
            manager.toggleRecording()
        }
        guard manager.logger.isRecording else {
            throw PurrSpecIntentError(message: manager.logger.errorMessage ?? tr(.intentNotReady))
        }
        return .result()
    }
}

struct StopRecordingIntent: AppIntent {
    static let title: LocalizedStringResource = "CSV-Aufnahme stoppen"
    static let description = IntentDescription("Stoppt die laufende CSV-Aufnahme in PurrSpec.")
    static let openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult {
        let manager = try await AppIntentBridge.shared.readyManager()
        manager.endRecording()
        return .result()
    }
}

// MARK: - Kurzbefehle

struct PurrSpecShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: StartLiveActivityIntent(),
            phrases: ["Live Activity in \(.applicationName) starten"],
            shortTitle: "Live Activity starten",
            systemImageName: "car.fill"
        )
        AppShortcut(
            intent: StopLiveActivityIntent(),
            phrases: ["Live Activity in \(.applicationName) beenden"],
            shortTitle: "Live Activity beenden",
            systemImageName: "car"
        )
        AppShortcut(
            intent: StartRecordingIntent(),
            phrases: ["Aufnahme in \(.applicationName) starten"],
            shortTitle: "CSV-Aufnahme starten",
            systemImageName: "record.circle"
        )
        AppShortcut(
            intent: StopRecordingIntent(),
            phrases: ["Aufnahme in \(.applicationName) stoppen"],
            shortTitle: "CSV-Aufnahme stoppen",
            systemImageName: "stop.circle"
        )
    }
}
