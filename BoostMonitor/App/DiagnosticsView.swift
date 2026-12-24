import SwiftUI
import UIKit

// MARK: - Ergebnis

/// Ergebnis einer einmaligen, rein lesenden Diagnose-Abfrage. `nil` bedeutet:
/// Das Fahrzeug hat darauf nicht geantwortet, nicht "kein Fehler".
struct DiagnosticReport: Sendable {
    var date = Date()
    var monitorStatus: MonitorStatus?
    var distanceSinceClearKm: Int?
    var distanceWithLampKm: Int?
    var storedCodes: [String]?
    var pendingCodes: [String]?
}

enum DiagnosticsError: Error, Sendable {
    case notReady
    case busy
    case interrupted

    var message: String {
        switch self {
        case .notReady: return "Keine Verbindung zum Fahrzeug. Verbinde den Adapter und schalte die Zündung ein."
        case .busy: return "Es läuft bereits eine Abfrage."
        case .interrupted: return "Die Verbindung wurde während der Abfrage unterbrochen."
        }
    }
}

/// Kurze Beschreibungen gängiger Codes.
enum TroubleCodeCatalog {
    static let fallback = "Herstellerspezifische Prüfung per Werkstatt/VCDS/OBDeleven empfohlen"

    private static let descriptions: [String: String] = [
        "P0100": "Luftmassenmesser: Stromkreis fehlerhaft",
        "P0101": "Luftmassenmesser: Signal unplausibel",
        "P0102": "Luftmassenmesser: Signal zu niedrig",
        "P0103": "Luftmassenmesser: Signal zu hoch",
        "P0104": "Luftmassenmesser: Signal sporadisch",
        "P0115": "Kühlmittel-Temperatursensor: Stromkreis fehlerhaft",
        "P0116": "Kühlmittel-Temperatursensor: Signal unplausibel",
        "P0117": "Kühlmittel-Temperatursensor: Signal zu niedrig",
        "P0118": "Kühlmittel-Temperatursensor: Signal zu hoch",
        "P0128": "Motor wird nicht warm genug, oft ein hängendes Thermostat",
        "P0171": "Gemisch zu mager (Bank 1)",
        "P0172": "Gemisch zu fett (Bank 1)",
        "P0173": "Gemischregelung fehlerhaft (Bank 2)",
        "P0174": "Gemisch zu mager (Bank 2)",
        "P0234": "Ladedruck zu hoch (Overboost)",
        "P0299": "Ladedruck zu niedrig (Underboost)",
        "P0300": "Zündaussetzer auf wechselnden Zylindern",
        "P0301": "Zündaussetzer Zylinder 1",
        "P0302": "Zündaussetzer Zylinder 2",
        "P0303": "Zündaussetzer Zylinder 3",
        "P0304": "Zündaussetzer Zylinder 4",
        "P0305": "Zündaussetzer Zylinder 5",
        "P0306": "Zündaussetzer Zylinder 6",
        "P0401": "Abgasrückführung: Durchfluss zu gering",
        "P0420": "Katalysator: Wirkung unter dem Sollwert (Bank 1)",
        "P0562": "Bordspannung zu niedrig",
        "P2015": "Saugrohrklappen: Positionssensor unplausibel (Bank 1)"
    ]

    static func description(for code: String) -> String {
        descriptions[code] ?? fallback
    }
}

// MARK: - Ansicht

/// Liest den Fehlerspeicher einmalig auf Knopfdruck. Es wird nichts gelöscht.
struct DiagnosticsView: View {
    @Environment(TelemetryManager.self) private var manager
    @State private var report: DiagnosticReport?
    @State private var errorText: String?
    @State private var isReading = false

    private var accent: Color { manager.config.accentColor }

    private var canRead: Bool {
        manager.dataSourceMode == .obd2 && manager.adapterState.phase == .live && !isReading
    }

    var body: some View {
        Form {
            readSection
            if let report {
                statusSection(report)
                readinessSection(report)
                codeSection("Gespeicherte Fehlercodes (Modus 03)", codes: report.storedCodes)
                codeSection("Schwebende Fehlercodes (Modus 07)", codes: report.pendingCodes)
            }
        }
        .dashFont(16)
        .scrollContentBackground(.hidden)
        .background(Theme.Colors.background)
        .navigationTitle("Diagnose")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var readSection: some View {
        Section {
            Button {
                read()
            } label: {
                HStack {
                    Label("Fehlerspeicher auslesen", systemImage: "stethoscope")
                    Spacer()
                    if isReading { ProgressView() }
                }
            }
            .disabled(!canRead)
            if manager.dataSourceMode != .obd2 {
                Text("Die Diagnose braucht den OBD2-Adapter als Datenquelle.")
                    .foregroundStyle(Theme.Colors.textSecondary)
            } else if manager.adapterState.phase != .live {
                Text(DiagnosticsError.notReady.message)
                    .foregroundStyle(Theme.Colors.textSecondary)
            }
            if let errorText {
                Text(errorText)
                    .foregroundStyle(Theme.Colors.statusCritical)
            }
        } footer: {
            Text("Nur lesend: Die App löscht keine Fehler. Die Live-Werte pausieren während der Abfrage kurz.")
        }
        .listRowBackground(Theme.Colors.card)
    }

    private func statusSection(_ report: DiagnosticReport) -> some View {
        Section {
            if let status = report.monitorStatus {
                LabeledContent("Motorkontrollleuchte") {
                    Text(status.isMalfunctionLampOn ? "AN" : "Aus")
                        .foregroundStyle(
                            status.isMalfunctionLampOn ? Theme.Colors.statusCritical : Theme.Colors.statusNormal
                        )
                }
                LabeledContent("Anzahl laut Steuergerät", value: "\(status.storedCodeCount)")
            } else {
                LabeledContent("Motorkontrollleuchte", value: "keine Antwort")
            }
            LabeledContent("Seit Fehlerlöschen", value: distanceText(report.distanceSinceClearKm))
            LabeledContent("Mit leuchtender MIL", value: distanceText(report.distanceWithLampKm))
        } header: {
            Text("Status · \(report.date.formatted(date: .omitted, time: .shortened))")
        }
        .listRowBackground(Theme.Colors.card)
    }

    private func readinessSection(_ report: DiagnosticReport) -> some View {
        let status = report.monitorStatus
        let monitors = status?.readiness ?? []

        return Section {
            if monitors.isEmpty {
                Text("Das Fahrzeug meldet keine Readiness-Monitore.")
                    .foregroundStyle(Theme.Colors.textSecondary)
            }
            ForEach(monitors) { monitor in
                LabeledContent(monitor.name) {
                    Label(
                        monitor.isReady ? "Bereit" : "Offen",
                        systemImage: monitor.isReady ? "checkmark.circle.fill" : "clock"
                    )
                    .foregroundStyle(monitor.isReady ? Theme.Colors.statusNormal : Theme.Colors.statusCaution)
                }
            }
        } header: {
            Text(monitors.isEmpty ? "Readiness" : "Readiness · \(status?.isCompressionIgnition == true ? "Diesel" : "Otto")")
        } footer: {
            Text("„Offen“ heißt: Die Selbstprüfung ist seit dem letzten Löschen noch nicht durchgelaufen.")
        }
        .listRowBackground(Theme.Colors.card)
    }

    private func codeSection(_ title: String, codes: [String]?) -> some View {
        Section(title) {
            if let codes {
                if codes.isEmpty {
                    Label("Keine Codes gemeldet", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(Theme.Colors.statusNormal)
                }
                ForEach(codes, id: \.self) { code in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(code)
                            .dashFont(18, .value)
                            .foregroundStyle(accent)
                        Text(TroubleCodeCatalog.description(for: code))
                            .dashFont(13)
                            .foregroundStyle(Theme.Colors.textSecondary)
                    }
                }
            } else {
                Text("Keine Antwort vom Fahrzeug")
                    .foregroundStyle(Theme.Colors.textSecondary)
            }
        }
        .listRowBackground(Theme.Colors.card)
    }

    private func distanceText(_ kilometers: Int?) -> String {
        kilometers.map { "\($0) km" } ?? "nicht unterstützt"
    }

    private func read() {
        isReading = true
        errorText = nil
        Task {
            let result = await manager.readDiagnostics()
            isReading = false
            switch result {
            case .success(let newReport):
                report = newReport
            case .failure(let error):
                report = nil
                errorText = error.message
            }
        }
    }
}

// MARK: - Interne Adapter-Diagnose

/// Abfragerate, Protokoll und die letzten Zeilen der Roh-Kommunikation. Alles liegt
/// nur im Arbeitsspeicher, es wird keine Datei angelegt.
struct AdapterDiagnosticsPanel: View {
    @Environment(TelemetryManager.self) private var manager
    @State private var snapshot = AdapterDiagnostics()
    @State private var didCopy = false

    private static let timeFormat = Date.FormatStyle()
        .hour(.twoDigits(amPM: .omitted))
        .minute(.twoDigits)
        .second(.twoDigits)
        .secondFraction(.fractional(2))

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            LabeledContent("Abfragerate", value: "\(TelemetryMetric.format(snapshot.requestsPerSecond, digits: 1)) Hz")
            LabeledContent(
                "Ø Antwortzeit",
                value: snapshot.averageResponseMilliseconds.map { "\(Int($0.rounded())) ms" } ?? "––"
            )
            LabeledContent("Protokoll") {
                Text(snapshot.protocolName ?? "––")
                    .lineLimit(2)
                    .multilineTextAlignment(.trailing)
            }
            Button("Protokoll neu abfragen (ATDP)") {
                manager.requestAdapterProtocol()
            }
            .buttonStyle(.borderless)
            .disabled(manager.adapterState.phase != .live)

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    if snapshot.lines.isEmpty {
                        Text("Noch keine Kommunikation.")
                    }
                    // Neueste Zeile oben.
                    ForEach(snapshot.lines.reversed()) { line in
                        Text(text(of: line))
                            .foregroundStyle(line.isSent ? manager.config.accentColor : Theme.Colors.textSecondary)
                    }
                }
                .font(.system(size: 11, design: .monospaced))
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: 220)

            HStack {
                Button(didCopy ? "Kopiert" : "In Zwischenablage kopieren") {
                    UIPasteboard.general.string = snapshot.lines.map(text(of:)).joined(separator: "\n")
                    didCopy = true
                }
                Spacer()
                Button("Leeren", role: .destructive) {
                    manager.clearAdapterTrace()
                    snapshot.lines = []
                }
            }
            .buttonStyle(.borderless)
        }
        .task {
            while !Task.isCancelled {
                snapshot = await manager.adapterDiagnostics()
                do {
                    try await Task.sleep(for: .seconds(1))
                } catch {
                    return
                }
                didCopy = false
            }
        }
    }

    private func text(of line: AdapterTraceLine) -> String {
        "\(line.date.formatted(Self.timeFormat)) \(line.isSent ? "TX" : "RX") \(line.text)"
    }
}
