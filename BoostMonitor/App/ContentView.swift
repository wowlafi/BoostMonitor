import SwiftUI

struct ContentView: View {
    @Environment(TelemetryManager.self) private var manager

    var body: some View {
        NavigationStack {
            List {
                statusSection
                controlSection
                tileSection
                currentValuesSection
                peakSection
            }
            .navigationTitle("BoostMonitor")
        }
    }

    // MARK: Status

    private var statusSection: some View {
        Section("Status") {
            LabeledContent("Verbindung", value: manager.connection.title)
            LabeledContent(
                "Live Activity",
                value: manager.isLiveActivityActive ? "Aktiv" : "Aus"
            )
            LabeledContent("Warnstatus") {
                Text(manager.warning.level.title)
                    .foregroundStyle(warningColor)
            }
            if !manager.warning.message.isEmpty {
                Label(manager.warning.message, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(warningColor)
            }
            if let errorMessage = manager.errorMessage {
                VStack(alignment: .leading, spacing: 8) {
                    Text(errorMessage)
                        .foregroundStyle(.red)
                    Button("Meldung ausblenden") {
                        manager.clearError()
                    }
                }
            }
        }
    }

    private var warningColor: Color {
        switch manager.warning.level {
        case .normal: return .green
        case .caution: return .orange
        case .critical: return .red
        }
    }

    // MARK: Steuerung

    private var controlSection: some View {
        Section("Steuerung") {
            Button(manager.isRunning ? "Simulation stoppen" : "Simulation starten") {
                if manager.isRunning {
                    manager.stopSimulation()
                } else {
                    manager.startSimulation()
                }
            }
            Button(manager.isLiveActivityActive ? "Live Activity stoppen" : "Live Activity starten") {
                if manager.isLiveActivityActive {
                    manager.endLiveActivity()
                } else {
                    manager.startLiveActivity()
                }
            }
            Button("Peaks zurücksetzen", role: .destructive) {
                manager.resetPeaks()
            }
            .disabled(manager.peaks.isEmpty)
        }
    }

    // MARK: Kachel

    private var tileSection: some View {
        @Bindable var manager = manager

        return Section("CarPlay-Kachel") {
            Picker("Layout", selection: $manager.displaySettings.tileLayout) {
                ForEach(TileLayout.allCases) { layout in
                    Text(layout.title).tag(layout)
                }
            }
            Picker("Akzentfarbe", selection: $manager.displaySettings.accentTheme) {
                ForEach(AccentTheme.allCases) { theme in
                    Text(theme.title).tag(theme)
                }
            }
            Picker("Druck", selection: $manager.displaySettings.pressureUnit) {
                ForEach(PressureUnit.allCases) { unit in
                    Text(unit.symbol).tag(unit)
                }
            }
            Picker("Temperatur", selection: $manager.displaySettings.temperatureUnit) {
                ForEach(TemperatureUnit.allCases) { unit in
                    Text(unit.symbol).tag(unit)
                }
            }
        }
    }

    // MARK: Werte

    private var currentValuesSection: some View {
        Section("Aktuelle Werte") {
            ForEach(TelemetryMetric.allCases) { metric in
                LabeledContent(metric.title) {
                    Text(currentText(for: metric))
                        .monospacedDigit()
                }
            }
        }
    }

    private var peakSection: some View {
        Section("Peak-Werte (Min / Max)") {
            ForEach(TelemetryMetric.allCases) { metric in
                LabeledContent(metric.title) {
                    Text(peakText(for: metric))
                        .monospacedDigit()
                }
            }
        }
    }

    private func currentText(for metric: TelemetryMetric) -> String {
        guard let current = manager.current else { return "–" }
        return manager.displaySettings.formatted(current[metric], for: metric)
    }

    private func peakText(for metric: TelemetryMetric) -> String {
        guard let peak = manager.peaks[metric] else { return "–" }
        let settings = manager.displaySettings
        let minimum = settings.formattedValue(peak.minimum, for: metric)
        let maximum = settings.formatted(peak.maximum, for: metric)
        return "\(minimum) / \(maximum)"
    }
}
