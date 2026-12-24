import SwiftUI

/// Aufzeichnung starten und stoppen, Logs teilen und löschen.
struct RecordingView: View {
    @Environment(TelemetryManager.self) private var manager
    @AppStorage(CSVDialect.storageKey) private var dialect = CSVDialect.german
    @State private var viewedFile: CSVLogFile?

    private var logger: CSVDataLogger { manager.logger }
    private var accent: Color { manager.config.accentColor }

    var body: some View {
        Form {
            controlSection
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
