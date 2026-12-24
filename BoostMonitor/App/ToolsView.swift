import SwiftUI

// MARK: - Werkzeuge

/// Sammelstelle für Diagnose, Aufzeichnungen, Timer und Adapter-Diagnose.
struct ToolsView: View {
    @Environment(TelemetryManager.self) private var manager
    @State private var isExpertOpen = false

    var body: some View {
        NavigationStack {
            Form {
                Section(tr(.vehicle)) {
                    link(tr(.toolDiagnostics), tr(.toolDiagnosticsSubtitle), "stethoscope") {
                        DiagnosticsView()
                    }
                    link(tr(.toolTimer), tr(.toolTimerSubtitle), "stopwatch") {
                        AccelerationTimerView()
                    }
                }
                .listRowBackground(Theme.Colors.card)

                Section(tr(.data)) {
                    link(
                        tr(.toolRecording),
                        manager.logger.isRecording ? tr(.recordingActive) : tr(.toolRecordingSubtitle),
                        "record.circle"
                    ) {
                        RecordingView()
                    }
                }
                .listRowBackground(Theme.Colors.card)

                Section {
                    DisclosureGroup(isExpanded: $isExpertOpen.animation(.easeInOut(duration: 0.25))) {
                        link(tr(.adapterDiagnostics), tr(.adapterDiagnosticsSubtitle), "antenna.radiowaves.left.and.right") {
                            AdapterToolView()
                        }
                    } label: {
                        Label(tr(.expert), systemImage: "wrench.adjustable")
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
                    Text(tr(.onlyWithAdapter))
                        .foregroundStyle(Theme.Colors.textSecondary)
                }
            }
            .listRowBackground(Theme.Colors.card)
        }
        .dashFont(16)
        .scrollContentBackground(.hidden)
        .background(Theme.Colors.background)
        .navigationTitle(tr(.adapterDiagnostics))
        .navigationBarTitleDisplayMode(.inline)
    }
}
