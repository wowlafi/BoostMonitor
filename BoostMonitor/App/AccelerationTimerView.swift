import SwiftUI
import UIKit

/// 0–100 und 100–200 km/h über OBD `010D`. Alles bleibt im Arbeitsspeicher.
struct AccelerationTimerView: View {
    @Environment(TelemetryManager.self) private var manager
    @Environment(\.scenePhase) private var scenePhase

    /// Verdeckte Tabs bekommen Phasenwechsel ebenfalls gemeldet.
    @State private var isOnScreen = false

    private var timer: AccelerationTimer { manager.accelerationTimer }
    private var accent: Color { manager.config.accentColor }

    private var isSpeedUnsupported: Bool {
        manager.dataSourceMode == .obd2
            && manager.adapterState.sensors.contains { $0.request == StandardPID.vehicleSpeed.request && !$0.isSupported }
    }

    private var canArm: Bool {
        manager.isRunning && manager.connection.isConnected && !isSpeedUnsupported
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                Picker("Messung", selection: Binding(
                    get: { timer.mode },
                    set: { manager.setAccelerationMode($0) }
                )) {
                    ForEach(AccelerationMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.segmented)

                display
                buttons

                if !manager.isRunning {
                    Button(manager.dataSourceMode == .simulation ? "Simulation starten" : "Adapter verbinden") {
                        manager.toggleDataSource()
                    }
                    .buttonStyle(.bordered)
                }
                if isSpeedUnsupported {
                    Text("Dieses Fahrzeug liefert keine Geschwindigkeit (010D).")
                        .dashFont(13)
                        .foregroundStyle(Theme.Colors.statusCaution)
                }
                if manager.dataSourceMode == .simulation {
                    Text("Simulation: Nach dem Scharfschalten fährt eine Testfahrt los.")
                        .dashFont(12)
                        .foregroundStyle(Theme.Colors.textSecondary)
                }
                Text("OBD2-Messung über 010D (ca. ±0,3–0,8 s Toleranz) · Nur für abgesperrte Strecken")
                    .dashFont(12)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Theme.Colors.textSecondary)

                runList
            }
            .padding(12)
        }
        .background(Theme.Colors.background)
        .navigationTitle("Beschleunigung")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            isOnScreen = true
            manager.setAccelerationScreen(visible: true)
        }
        .onDisappear {
            isOnScreen = false
            manager.setAccelerationScreen(visible: false)
            restoreIdleTimer()
        }
        .onChange(of: scenePhase) { _, phase in
            // Nur im Hintergrund verwerfen, nicht schon beim Kontrollzentrum.
            if isOnScreen {
                manager.setAccelerationScreen(visible: phase != .background)
            }
        }
        // Während einer Messung darf sich das Display nicht sperren.
        .onChange(of: timer.isActive, initial: true) { _, isActive in
            if isActive {
                UIApplication.shared.isIdleTimerDisabled = true
            } else {
                restoreIdleTimer()
            }
        }
    }

    private func restoreIdleTimer() {
        UIApplication.shared.isIdleTimerDisabled = UserDefaults.standard.bool(forKey: SettingsKey.keepDisplayAwake)
    }

    private var display: some View {
        VStack(spacing: 6) {
            Text(statusText)
                .dashFont(16, .value)
                .foregroundStyle(statusColor)
                .multilineTextAlignment(.center)
            TimelineView(.periodic(from: .now, by: 0.05)) { _ in
                Text(timeText)
                    .dashFont(72, .value)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .foregroundStyle(timer.phase == .finished ? accent : Theme.Colors.textPrimary)
            }
            Text(speedText)
                .dashFont(24, .value)
                .monospacedDigit()
                .foregroundStyle(Theme.Colors.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(18)
        .cardSurface(manager.config.cardStyle)
    }

    private var statusText: String {
        switch timer.phase {
        case .ready: return "Bereit"
        case .armed:
            if timer.isWaitingForLaunch {
                return timer.mode == .zeroToHundred ? "Scharf – Gas geben!" : "Scharf – Start bei 100 km/h"
            }
            return timer.mode == .zeroToHundred ? "Scharf – erst anhalten (0 km/h)" : "Scharf – erst unter 100 km/h"
        case .running: return "Läuft"
        case .finished: return "Fertig"
        }
    }

    private var statusColor: Color {
        switch timer.phase {
        case .ready: return Theme.Colors.textSecondary
        case .armed: return Theme.Colors.statusCaution
        case .running, .finished: return Theme.Colors.statusNormal
        }
    }

    private var timeText: String {
        let seconds: TimeInterval
        if let result = timer.result {
            seconds = result
        } else if timer.phase == .running, let start = timer.startUptime {
            seconds = max(ProcessInfo.processInfo.systemUptime - start, 0)
        } else {
            seconds = 0
        }
        return "\(TelemetryMetric.format(seconds, digits: 2)) s"
    }

    private var speedText: String {
        let data = manager.liveData
        guard let speed = data?.speedSample?.kmh ?? data?.speed else { return "–– km/h" }
        return "\(Int(speed.rounded())) km/h"
    }

    private var buttons: some View {
        HStack(spacing: 10) {
            if timer.isActive {
                actionButton("Abbrechen", "xmark", isPrimary: false) {
                    manager.resetAccelerationTimer()
                }
            } else {
                actionButton(timer.phase == .finished ? "Erneut scharf" : "Scharfschalten", "flag.checkered", isPrimary: true) {
                    manager.armAccelerationTimer()
                }
                .disabled(!canArm)
                .opacity(canArm ? 1 : 0.4)
                if timer.phase == .finished {
                    actionButton("Reset", "arrow.counterclockwise", isPrimary: false) {
                        manager.resetAccelerationTimer()
                    }
                }
            }
        }
    }

    private func actionButton(
        _ title: String,
        _ symbol: String,
        isPrimary: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .dashFont(16, .value)
                .foregroundStyle(isPrimary ? manager.config.onAccentColor : Theme.Colors.textPrimary)
                .frame(maxWidth: .infinity, minHeight: 50)
                .background(
                    isPrimary ? accent : Theme.Colors.card,
                    in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                )
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var runList: some View {
        if !timer.runs.isEmpty {
            VStack(spacing: 8) {
                HStack {
                    Text("Letzte Versuche")
                        .dashFont(14, .value)
                    Spacer()
                    Button("Löschen", role: .destructive) {
                        manager.clearAccelerationRuns()
                    }
                    .dashFont(13)
                }
                ForEach(timer.runs) { run in
                    HStack {
                        Text(run.mode.title)
                        Spacer()
                        Text(run.date.formatted(date: .omitted, time: .shortened))
                            .foregroundStyle(Theme.Colors.textSecondary)
                        Text("\(TelemetryMetric.format(run.seconds, digits: 2)) s")
                            .dashFont(17, .value)
                            .monospacedDigit()
                            .frame(width: 90, alignment: .trailing)
                    }
                    .dashFont(14)
                }
                Text("Die Liste verschwindet beim Beenden der App.")
                    .dashFont(11)
                    .foregroundStyle(Theme.Colors.textSecondary)
            }
            .padding(12)
            .cardSurface(manager.config.cardStyle)
        }
    }
}
