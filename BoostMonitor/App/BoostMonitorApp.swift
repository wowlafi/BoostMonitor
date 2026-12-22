import SwiftUI

@main
struct BoostMonitorApp: App {
    @State private var manager = TelemetryManager()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(manager)
                .preferredColorScheme(.dark)
        }
    }
}
