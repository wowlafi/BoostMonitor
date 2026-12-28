import SwiftUI

/// Aufzeichnung starten und stoppen, Logs teilen und löschen.
struct RecordingView: View {
    @Environment(TelemetryManager.self) private var manager
    @AppStorage(CSVDialect.storageKey) private var dialect = CSVDialect.german
    @AppStorage(RecordingScope.storageKey) private var scope = RecordingScope.all
    @AppStorage(RecordingScope.selectionKey) private var selectionText = RecordingScope.defaultSelection
    @State private var isScopeOpen = false
    @State private var viewedFile: CSVLogFile?

    private var logger: CSVDataLogger { manager.logger }
    private var accent: Color { manager.config.accentColor }

    var body: some View {
        Form {
            controlSection
            scopeSection
            fileSection
        }
        .dashFont(16)
        .scrollContentBackground(.hidden)
        .background(Theme.Colors.background)
        .navigationTitle(tr(.recordingTitle))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { logger.reload() }
        .sheet(item: $viewedFile) { file in
            CSVLogViewerView(file: file)
        }
    }

    private var controlSection: some View {
        Section {
            Button {
                manager.toggleRecording()
            } label: {
                Label(
                    logger.isRecording ? tr(.stopRecording) : tr(.startRecording),
                    systemImage: logger.isRecording ? "stop.circle.fill" : "record.circle"
                )
                .foregroundStyle(logger.isRecording ? Theme.Colors.statusCritical : accent)
            }
            if logger.isRecording, let start = logger.startDate {
                LabeledContent(tr(.runningFor)) {
                    Text(start, style: .timer)
                        .monospacedDigit()
                }
                LabeledContent(tr(.rows), value: "\(logger.rowCount)")
            }
            Picker(tr(.csvFormat), selection: $dialect) {
                ForEach(CSVDialect.allCases) { option in
                    Text(option.title).tag(option)
                }
            }
            .pickerStyle(.menu)
            if let errorMessage = logger.errorMessage {
                Text(errorMessage)
                    .foregroundStyle(Theme.Colors.statusCritical)
            }
        } footer: {
            Text(tr(.recordingFooter))
        }
        .listRowBackground(Theme.Colors.card)
    }

    private var selectableMetrics: [TelemetryMetric] {
        let columns = CSVLogFormat.allMetrics
        return TelemetryMetric.allCases.filter { columns.contains($0) }
    }

    /// Während einer Aufnahme gesperrt, die Spalten der Datei stehen dann fest.
    private var scopeSection: some View {
        Section {
            DisclosureGroup(isExpanded: $isScopeOpen) {
                Picker(tr(.recordingScope), selection: $scope) {
                    ForEach(RecordingScope.allCases) { option in
                        Text(option.title).tag(option)
                    }
                }
                .pickerStyle(.inline)
                .labelsHidden()
                .disabled(logger.isRecording)
                if scope == .custom {
                    customSelection
                }
            } label: {
                LabeledContent(tr(.recordingScope), value: scope.title)
            }
        } footer: {
            Text(logger.isRecording ? tr(.scopeLocked) : tr(.scopeFooter))
        }
        .listRowBackground(Theme.Colors.card)
    }

    @ViewBuilder
    private var customSelection: some View {
        let selection = RecordingScope.decode(selectionText)
        HStack(spacing: 24) {
            Button(tr(.scopeSelectAll)) {
                selectionText = RecordingScope.encode(Set(selectableMetrics))
            }
            Button(tr(.scopeSelectNone)) {
                selectionText = ""
            }
            Spacer()
            Text("\(selection.count) / \(selectableMetrics.count)")
                .monospacedDigit()
                .foregroundStyle(Theme.Colors.textSecondary)
        }
        // Ohne eigenen Stil würde die ganze Zeile beide Knöpfe auslösen.
        .buttonStyle(.borderless)
        .disabled(logger.isRecording)

        ForEach(selectableMetrics) { metric in
            let isSelected = selection.contains(metric)
            Button {
                var updated = selection
                if isSelected {
                    updated.remove(metric)
                } else {
                    updated.insert(metric)
                }
                selectionText = RecordingScope.encode(updated)
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(isSelected ? accent : Theme.Colors.textInactive)
                    Text(metric.title)
                        .foregroundStyle(Theme.Colors.textPrimary)
                }
            }
            .disabled(logger.isRecording)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
        }
    }

    private var fileSection: some View {
        Section {
            let files = logger.files.filter { $0.url.lastPathComponent != logger.activeURL?.lastPathComponent }
            if files.isEmpty {
                Text(tr(.noRecordings))
                    .foregroundStyle(Theme.Colors.textSecondary)
            }
            ForEach(files) { file in
                row(file)
                    .swipeActions {
                        Button(tr(.delete), role: .destructive) {
                            logger.delete(file)
                        }
                    }
            }
        } header: {
            Text("Logs")
        } footer: {
            Text(tr(.logsFooter))
        }
        .listRowBackground(Theme.Colors.card)
    }

    private func row(_ file: CSVLogFile) -> some View {
        HStack {
            Button {
                viewedFile = file
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(file.date.formatted(
                        .dateTime.day().month().year().hour().minute().locale(LanguageCenter.shared.language.locale)
                    ))
                    .foregroundStyle(Theme.Colors.textPrimary)
                    Text("\(file.profile) · \(durationText(file.duration)) · \(sizeText(file.size))")
                        .dashFont(12)
                        .foregroundStyle(Theme.Colors.textSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            // Ohne eigenen Stil würde die ganze Zeile auch das Teilen auslösen.
            .buttonStyle(.borderless)
            .accessibilityHint(tr(.showsCurves))
            ShareLink(item: file.url) {
                Image(systemName: "square.and.arrow.up")
                    .frame(width: 34, height: 34)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(tr(.shareLog))
        }
    }

    private func durationText(_ duration: TimeInterval) -> String {
        let total = Int(duration.rounded())
        return String(format: "%d:%02d min", total / 60, total % 60)
    }

    private func sizeText(_ bytes: Int) -> String {
        Int64(bytes).formatted(.byteCount(style: .file))
    }
}
