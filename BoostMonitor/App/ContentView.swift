import SwiftUI
import UIKit

struct ContentView: View {
    @Environment(TelemetryManager.self) private var manager
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(SettingsKey.keepDisplayAwake) private var keepDisplayAwake = false

    var body: some View {
        TabView {
            Tab("Dashboard", systemImage: "gauge.with.needle") {
                DashboardView()
            }
            Tab("Verlauf", systemImage: "chart.xyaxis.line") {
                ChartsView()
            }
            Tab("Einstellungen", systemImage: "gearshape") {
                SettingsView()
            }
        }
        .tint(manager.displaySettings.accentTheme.color)
        .onChange(of: keepDisplayAwake, initial: true) { _, keepAwake in
            UIApplication.shared.isIdleTimerDisabled = keepAwake
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                UIApplication.shared.isIdleTimerDisabled = keepDisplayAwake
            }
        }
    }
}
