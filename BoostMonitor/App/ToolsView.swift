import SwiftUI

// MARK: - Werkzeuge

/// Sammelstelle für Diagnose, Aufzeichnungen, Timer und Adapter-Diagnose.
struct ToolsView: View {
    @Environment(TelemetryManager.self) private var manager

    var body: some View {
        NavigationStack {
            Form {
                Section("Fahrzeug") {
                    link("Diagnose & Fehlerspeicher", "Steuergeräte, Readiness, Fehlercodes", "stethoscope") {
                        DiagnosticsView()
                    }
                    link("Beschleunigungs-Timer", "0–100 und 100–200 km/h", "stopwatch") {
                        AccelerationTimerView()
                    }
                }
                .listRowBackground(Theme.Colors.card)

                Section("Daten") {
                    link(
                        "Aufzeichnung & Logs",
                        manager.logger.isRecording ? "Aufnahme läuft" : "CSV aufnehmen, ansehen und teilen",
                        "record.circle"
                    ) {
                        RecordingView()
                    }
                    link("Adapter-Diagnose", "Abfragerate, Protokoll, Rohdaten (nur im Speicher)", "antenna.radiowaves.left.and.right") {
                        AdapterToolView()
                    }
                }
                .listRowBackground(Theme.Colors.card)
            }
            .dashFont(16)
            .scrollContentBackground(.hidden)
            .background(Theme.Colors.background)
            .navigationTitle("Tools")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private func link<Destination: View>(
        _ title: String,
        _ subtitle: String,
        _ symbol: String,
        @ViewBuilder destination: @escaping () -> Destination
    ) -> some View {
        NavigationLink {
            destination()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .dashFont(20)
                    .foregroundStyle(manager.config.accentColor)
                    .frame(width: 32)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                    Text(subtitle)
                        .dashFont(12)
                        .foregroundStyle(Theme.Colors.textSecondary)
                }
            }
        }
    }
}

private struct AdapterToolView: View {
    @Environment(TelemetryManager.self) private var manager

    var body: some View {
        Form {
            Section {
                if manager.dataSourceMode == .obd2 {
                    AdapterDiagnosticsPanel()
                } else {
                    Text("Nur mit dem OBD2-Adapter als Quelle.")
                        .foregroundStyle(Theme.Colors.textSecondary)
                }
            }
            .listRowBackground(Theme.Colors.card)
        }
        .dashFont(16)
        .scrollContentBackground(.hidden)
        .background(Theme.Colors.background)
        .navigationTitle("Adapter-Diagnose")
        .navigationBarTitleDisplayMode(.inline)
    }
}
