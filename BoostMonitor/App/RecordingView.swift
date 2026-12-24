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
        .navigationTitle("Aufzeichnung")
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
                    logger.isRecording ? "Aufzeichnung stoppen" : "Aufzeichnung starten",
                    systemImage: logger.isRecording ? "stop.circle.fill" : "record.circle"
                )
                .foregroundStyle(logger.isRecording ? Theme.Colors.statusCritical : accent)
            }
            if logger.isRecording, let start = logger.startDate {
                LabeledContent("Läuft seit") {
                    Text(start, style: .timer)
                        .monospacedDigit()
                }
                LabeledContent("Zeilen", value: "\(logger.rowCount)")
            }
            Picker("CSV-Format", selection: $dialect) {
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
            Text("Eine Datei entsteht nur, wenn du die Aufnahme startest. Trennt die Verbindung, endet die Aufnahme. Nicht gelieferte Werte bleiben leer. Ein geändertes Format gilt ab der nächsten Aufnahme.")
        }
        .listRowBackground(Theme.Colors.card)
    }

    private var fileSection: some View {
        Section {
            let files = logger.files.filter { $0.url.lastPathComponent != logger.activeURL?.lastPathComponent }
            if files.isEmpty {
                Text("Noch keine Aufzeichnungen.")
                    .foregroundStyle(Theme.Colors.textSecondary)
            }
            ForEach(files) { file in
                row(file)
                    .swipeActions {
                        Button("Löschen", role: .destructive) {
                            logger.delete(file)
                        }
                    }
            }
        } header: {
            Text("Logs")
        } footer: {
            Text("Antippen zeigt die Kurven. Zum Löschen nach links wischen.")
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
                        .dateTime.day().month().year().hour().minute().locale(Locale(identifier: "de_DE"))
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
            .accessibilityHint("Zeigt die Kurven an")
            ShareLink(item: file.url) {
                Image(systemName: "square.and.arrow.up")
                    .frame(width: 34, height: 34)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Log teilen")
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
