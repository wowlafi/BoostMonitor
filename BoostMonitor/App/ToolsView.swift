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

                SessionRangeSection()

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

// MARK: - Min / Max der Sitzung

/// Eigene View, damit neue Messwerte nicht die ganze Liste neu aufbauen. Die Werte
/// liegen nur im Arbeitsspeicher.
private struct SessionRangeSection: View {
    @Environment(TelemetryManager.self) private var manager
    @State private var isOpen = false

    private static let metrics: [TelemetryMetric] = [
        .voltage, .boost, .coolantTemp, .oilTemp, .oilPressure, .transmissionTemp, .intakeTemp, .rpm,
        .dpfTemp, .dpfDiffPressure, .exhaustGasTemp1, .exhaustGasTemp2,
        .lambdaActual1, .lambdaActual2, .knockRetard, .misfireCount
    ]

    var body: some View {
        Section {
            DisclosureGroup(isExpanded: $isOpen.animation(.easeInOut(duration: 0.25))) {
                content
            } label: {
                Label(tr(.sessionRange), systemImage: "arrow.up.and.down")
            }
        }
        .listRowBackground(Theme.Colors.card)
    }

    @ViewBuilder
    private var content: some View {
        let range = manager.sessionRange
        let shown = Self.metrics.filter { range[$0] != nil }

        if shown.isEmpty {
            Text(tr(.sessionRangeEmpty))
                .foregroundStyle(Theme.Colors.textSecondary)
        } else {
            Grid(alignment: .trailing, horizontalSpacing: 12, verticalSpacing: 8) {
                GridRow {
                    Text("")
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text("Min")
                    Text("Max")
                }
                .dashFont(12)
                .foregroundStyle(Theme.Colors.textSecondary)
                ForEach(shown) { metric in
                    if let peak = range[metric] {
                        row(metric, peak: peak)
                    }
                }
            }
            Button(tr(.sessionRangeReset), systemImage: "arrow.counterclockwise") {
                manager.resetSessionRange()
            }
        }
        Text(tr(.sessionRangeHint))
            .dashFont(12)
            .foregroundStyle(Theme.Colors.textSecondary)
    }

    private func row(_ metric: TelemetryMetric, peak: TelemetryPeak) -> some View {
        let settings = manager.displaySettings

        return GridRow {
            Text("\(metric.title) (\(settings.unitSymbol(for: metric)))")
                .dashFont(13)
                .lineLimit(2)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(settings.formattedValue(peak.minimum, for: metric))
                .dashFont(16, .value)
            Text(settings.formattedValue(peak.maximum, for: metric))
                .dashFont(16, .value)
        }
        .monospacedDigit()
        .accessibilityElement(children: .combine)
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
