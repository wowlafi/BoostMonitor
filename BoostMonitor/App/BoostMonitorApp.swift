import SwiftUI

@main
struct BoostMonitorApp: App {
    @State private var manager: TelemetryManager

    init() {
        let manager = TelemetryManager()
        // Kurzbefehle arbeiten mit demselben Manager wie die Oberfläche.
        AppIntentBridge.shared.register(manager)
        _manager = State(initialValue: manager)
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(manager)
                .preferredColorScheme(.dark)
        }
    }
}
