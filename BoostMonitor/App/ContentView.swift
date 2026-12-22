import SwiftUI

struct ContentView: View {
    @Environment(TelemetryManager.self) private var manager

    var body: some View {
        NavigationStack {
            List {
                statusSection
                controlSection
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
        return metric.formatted(current[metric])
    }

    private func peakText(for metric: TelemetryMetric) -> String {
        guard let peak = manager.peaks[metric] else { return "–" }
        return "\(metric.formattedValue(peak.minimum)) / \(metric.formatted(peak.maximum))"
    }
}
