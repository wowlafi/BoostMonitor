import SwiftUI
import UIKit

struct ContentView: View {
    @Environment(TelemetryManager.self) private var manager
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(SettingsKey.keepDisplayAwake) private var keepDisplayAwake = false
    /// Startet `true`, damit auch das erste Öffnen zählt.
    @State private var wasInBackground = true

    var body: some View {
        TabView {
            Tab("Cockpit", systemImage: "gauge.with.needle") {
                DashboardView()
            }
            Tab(tr(.tabHistory), systemImage: "chart.xyaxis.line") {
                ChartsView()
            }
            Tab("Tools", systemImage: "wrench.and.screwdriver") {
                ToolsView()
            }
            Tab("Setup", systemImage: "gearshape") {
                SettingsView()
            }
        }
        .tint(manager.config.accentColor)
        .environment(\.typography, manager.config.typography)
        // Erfasst auch System-Elemente wie Picker, Buttons und Listenzeilen.
        .fontDesign(manager.config.fontStyle.design)
        .fontWidth(manager.config.fontStyle.width)
        // Datums- und Zeitformate folgen der Menüsprache.
        .environment(\.locale, manager.config.appLanguage.locale)
        .onChange(of: keepDisplayAwake, initial: true) { _, keepAwake in
            UIApplication.shared.isIdleTimerDisabled = keepAwake
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            switch phase {
            case .active:
                manager.setAppInBackground(false)
                UIApplication.shared.isIdleTimerDisabled = keepDisplayAwake
                if wasInBackground {
                    wasInBackground = false
                    manager.appDidEnterForeground()
                }
            case .background:
                wasInBackground = true
                manager.setAppInBackground(true)
            default:
                break
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willTerminateNotification)) { _ in
            manager.endRecording()
        }
    }
}
