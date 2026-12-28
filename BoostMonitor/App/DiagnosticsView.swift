import SwiftUI
import UIKit

// MARK: - Ergebnis

/// Ergebnis einer einmaligen Diagnose-Abfrage. `nil` bedeutet: Das Fahrzeug hat
/// darauf nicht geantwortet, nicht "kein Fehler".
struct DiagnosticReport: Sendable {
    var date = Date()
    var monitorStatus: MonitorStatus?
    var distanceSinceClearKm: Int?
    var distanceWithLampKm: Int?
    /// Eine Karte je Steuergerät, ohne Köpfe eine einzige Gesamtabfrage.
    var ecus: [ECUReport] = []
}

struct DiagnosticOutcome: Sendable {
    var report: DiagnosticReport
    /// Nur nach einem Löschbefehl gesetzt.
    var clearResult: ClearCodesResult?
}

enum DiagnosticsError: Error, Sendable {
    case notReady
    case busy
    case interrupted

    var message: String {
        switch self {
        case .notReady: return tr(.diagNotReady)
        case .busy: return tr(.diagBusy)
        case .interrupted: return tr(.diagInterrupted)
        }
    }
}

/// Kurze Beschreibungen gängiger Codes.
enum TroubleCodeCatalog {
    static var fallback: String { tr(.diagCodeFallback) }

    private static let descriptions: [String: L10n] = [
        "P0100": L10n("Luftmassenmesser: Stromkreis fehlerhaft", "Mass air flow sensor: circuit fault"),
        "P0101": L10n("Luftmassenmesser: Signal unplausibel", "Mass air flow sensor: implausible signal"),
        "P0102": L10n("Luftmassenmesser: Signal zu niedrig", "Mass air flow sensor: signal too low"),
        "P0103": L10n("Luftmassenmesser: Signal zu hoch", "Mass air flow sensor: signal too high"),
        "P0104": L10n("Luftmassenmesser: Signal sporadisch", "Mass air flow sensor: intermittent signal"),
        "P0115": L10n("Kühlmittel-Temperatursensor: Stromkreis fehlerhaft", "Coolant temperature sensor: circuit fault"),
        "P0116": L10n("Kühlmittel-Temperatursensor: Signal unplausibel", "Coolant temperature sensor: implausible signal"),
        "P0117": L10n("Kühlmittel-Temperatursensor: Signal zu niedrig", "Coolant temperature sensor: signal too low"),
        "P0118": L10n("Kühlmittel-Temperatursensor: Signal zu hoch", "Coolant temperature sensor: signal too high"),
        "P0128": L10n("Motor wird nicht warm genug, oft ein hängendes Thermostat", "Engine does not warm up enough, often a stuck thermostat"),
        "P0171": L10n("Gemisch zu mager (Bank 1)", "Mixture too lean (bank 1)"),
        "P0172": L10n("Gemisch zu fett (Bank 1)", "Mixture too rich (bank 1)"),
        "P0173": L10n("Gemischregelung fehlerhaft (Bank 2)", "Fuel trim fault (bank 2)"),
        "P0174": L10n("Gemisch zu mager (Bank 2)", "Mixture too lean (bank 2)"),
        "P0234": L10n("Ladedruck zu hoch (Overboost)", "Boost too high (overboost)"),
        "P0299": L10n("Ladedruck zu niedrig (Underboost)", "Boost too low (underboost)"),
        "P0300": L10n("Zündaussetzer auf wechselnden Zylindern", "Random misfire across cylinders"),
        "P0301": L10n("Zündaussetzer Zylinder 1", "Misfire cylinder 1"),
        "P0302": L10n("Zündaussetzer Zylinder 2", "Misfire cylinder 2"),
        "P0303": L10n("Zündaussetzer Zylinder 3", "Misfire cylinder 3"),
        "P0304": L10n("Zündaussetzer Zylinder 4", "Misfire cylinder 4"),
        "P0305": L10n("Zündaussetzer Zylinder 5", "Misfire cylinder 5"),
        "P0306": L10n("Zündaussetzer Zylinder 6", "Misfire cylinder 6"),
        "P0401": L10n("Abgasrückführung: Durchfluss zu gering", "Exhaust gas recirculation: flow too low"),
        "P0420": L10n("Katalysator: Wirkung unter dem Sollwert (Bank 1)", "Catalyst efficiency below threshold (bank 1)"),
        "P0562": L10n("Bordspannung zu niedrig", "System voltage too low"),
        "P2015": L10n("Saugrohrklappen: Positionssensor unplausibel (Bank 1)", "Intake manifold flap: position sensor implausible (bank 1)")
    ]

    static func description(for code: String) -> String {
        descriptions[code]?.text ?? fallback
    }
}

// MARK: - Ansicht

/// Liest den Fehlerspeicher auf Knopfdruck. Gelöscht wird nur nach zwei Bestätigungen
/// und nur bei stehendem Motor.
struct DiagnosticsView: View {
    @Environment(TelemetryManager.self) private var manager
    @State private var report: DiagnosticReport?
    @State private var failure: DiagnosticsError?
    @State private var clearResult: ClearCodesResult?
    @State private var isBusy = false
    @State private var freezeFrame: FreezeFrame?
    @State private var freezeFailure: DiagnosticsError?
    @State private var isReadingFreezeFrame = false
    @State private var isAskingToClear = false
    @State private var isAskingAgain = false
    @State private var openCards: Set<String> = []

    private var accent: Color { manager.config.accentColor }

    private var canRead: Bool {
        manager.dataSourceMode == .obd2 && manager.adapterState.phase == .live && !isBusy && !isReadingFreezeFrame
    }

    private var canClear: Bool {
        manager.canClearTroubleCodes && !isBusy && !isReadingFreezeFrame
    }

    var body: some View {
        Form {
            readSection
            if let report {
                statusSection(report)
                ForEach(report.ecus) { ecu in
                    ecuSection(ecu)
                }
            }
            freezeFrameSection
            if let report {
                readinessSection(report)
            }
            clearSection
        }
        .dashFont(16)
        .scrollContentBackground(.hidden)
        // Platz für die durchscheinende Tab-Leiste, damit sie nichts verdeckt.
        .safeAreaPadding(.bottom, 72)
        .background(Theme.Colors.background)
        .navigationTitle(tr(.diagTitle))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { manager.setDiagnosticsScreen(visible: true) }
        .onDisappear { manager.setDiagnosticsScreen(visible: false) }
        .confirmationDialog(
            tr(.clearQuestion),
            isPresented: $isAskingToClear,
            titleVisibility: .visible
        ) {
            Button(tr(.next), role: .destructive) {
                // Der erste Dialog muss erst geschlossen sein.
                Task {
                    try? await Task.sleep(for: .milliseconds(400))
                    isAskingAgain = true
                }
            }
            Button(tr(.cancel), role: .cancel) {}
        } message: {
            Text(tr(.clearExplanation))
        }
        .alert(tr(.lastWarning), isPresented: $isAskingAgain) {
            Button(tr(.clearNow), role: .destructive) {
                clear()
            }
            Button(tr(.cancel), role: .cancel) {}
        } message: {
            Text(tr(.clearConsequence))
        }
    }

    private var readSection: some View {
        Section {
            Button {
                read()
            } label: {
                HStack {
                    Label(tr(.readCodes), systemImage: "stethoscope")
                    Spacer()
                    if isBusy { ProgressView() }
                }
            }
            .disabled(!canRead)
            if manager.dataSourceMode != .obd2 {
                Text(tr(.diagNeedsAdapter))
                    .foregroundStyle(Theme.Colors.textSecondary)
            } else if manager.adapterState.phase != .live {
                Text(DiagnosticsError.notReady.message)
                    .foregroundStyle(Theme.Colors.textSecondary)
            }
            if let failure {
                Text(failure.message)
                    .foregroundStyle(Theme.Colors.statusCritical)
            }
        } footer: {
            Text(tr(.readFooter))
        }
        .listRowBackground(Theme.Colors.card)
    }

    private func statusSection(_ report: DiagnosticReport) -> some View {
        Section {
            if let status = report.monitorStatus {
                LabeledContent(tr(.mil)) {
                    Text(status.isMalfunctionLampOn ? tr(.milOn) : tr(.off))
                        .foregroundStyle(
                            status.isMalfunctionLampOn ? Theme.Colors.statusCritical : Theme.Colors.statusNormal
                        )
                }
                LabeledContent(tr(.codeCountECU), value: "\(status.storedCodeCount)")
            } else {
                LabeledContent(tr(.mil), value: tr(.noAnswerLower))
            }
            LabeledContent(tr(.sinceClear), value: distanceText(report.distanceSinceClearKm))
            LabeledContent(tr(.withMIL), value: distanceText(report.distanceWithLampKm))
        } header: {
            Text("Status · \(report.date.formatted(date: .omitted, time: .shortened))")
        }
        .listRowBackground(Theme.Colors.card)
    }

    private func ecuSection(_ ecu: ECUReport) -> some View {
        Section(ecu.header.isEmpty ? ecu.name : "\(ecu.name) · \(ecu.header)") {
            if ecu.codeCount > 0 {
                DisclosureGroup(isExpanded: Binding(
                    get: { openCards.contains(ecu.id) },
                    set: { isOpen in
                        if isOpen {
                            openCards.insert(ecu.id)
                        } else {
                            openCards.remove(ecu.id)
                        }
                    }
                )) {
                    codeRows(tr(.storedCodes), codes: ecu.storedCodes)
                    codeRows(tr(.pendingCodes), codes: ecu.pendingCodes)
                } label: {
                    Label(tr(.faultCount(ecu.codeCount)), systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(Theme.Colors.statusCritical)
                }
            } else if ecu.storedCodes != nil {
                Label(tr(.noFaults), systemImage: "checkmark.circle.fill")
                    .foregroundStyle(Theme.Colors.statusNormal)
                if ecu.pendingCodes == nil {
                    note(tr(.pendingNoAnswer))
                }
            } else if ecu.pendingCodes != nil {
                note(tr(.storedNoAnswer))
            } else {
                note(tr(.noUsableAnswer))
            }
        }
        .listRowBackground(Theme.Colors.card)
    }

    // MARK: Freeze-Frame

    private var freezeFrameSection: some View {
        Section {
            Button {
                readFreezeFrame()
            } label: {
                HStack {
                    Label(tr(.freezeRead), systemImage: "camera.metering.center.weighted")
                    Spacer()
                    if isReadingFreezeFrame { ProgressView() }
                }
            }
            .disabled(!canRead)
            if let freezeFrame {
                if let code = freezeFrame.code {
                    VStack(alignment: .leading, spacing: 3) {
                        LabeledContent(tr(.freezeCode)) {
                            Text(code)
                                .dashFont(18, .value)
                                .foregroundStyle(accent)
                        }
                        note(TroubleCodeCatalog.description(for: code))
                    }
                }
                ForEach(freezeFrame.entries, id: \.pid) { entry in
                    LabeledContent(title(of: entry), value: valueText(of: entry))
                }
                if freezeFrame.didFail {
                    note(tr(.freezeNoAnswer))
                } else if freezeFrame.isEmpty {
                    note(tr(.freezeNone))
                }
            }
            if let freezeFailure {
                note(freezeFailure.message)
            }
        } footer: {
            Text(tr(.freezeFooter))
        }
        .listRowBackground(Theme.Colors.card)
    }

    private func metric(of pid: StandardPID) -> TelemetryMetric? {
        switch pid {
        case .engineLoad: return .engineLoad
        case .coolantTemperature: return .coolantTemp
        case .engineRPM: return .rpm
        case .vehicleSpeed: return .speed
        case .intakeAirTemperature: return .intakeTemp
        default: return nil
        }
    }

    private func title(of entry: FreezeFrame.Entry) -> String {
        metric(of: entry.pid)?.title ?? tr(.freezeManifold)
    }

    /// Der Saugrohrdruck ist absolut, darum ohne die Umrechnung des Ladedrucks.
    private func valueText(of entry: FreezeFrame.Entry) -> String {
        metric(of: entry.pid).map { manager.displaySettings.formatted(entry.value, for: $0) }
            ?? "\(TelemetryMetric.format(entry.value, digits: 0)) kPa"
    }

    private func readFreezeFrame() {
        isReadingFreezeFrame = true
        freezeFailure = nil
        freezeFrame = nil
        Task { @MainActor in
            let result = await manager.readFreezeFrame()
            isReadingFreezeFrame = false
            switch result {
            case .success(let frame): freezeFrame = frame
            case .failure(let error): freezeFailure = error
            }
        }
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .dashFont(13)
            .foregroundStyle(Theme.Colors.textSecondary)
    }

    @ViewBuilder
    private func codeRows(_ title: String, codes: [String]?) -> some View {
        Text(title)
            .dashFont(13, .value)
        if let codes {
            if codes.isEmpty {
                note(tr(.nothing))
            }
            ForEach(codes, id: \.self) { code in
                VStack(alignment: .leading, spacing: 3) {
                    Text(code)
                        .dashFont(18, .value)
                        .foregroundStyle(accent)
                    note(TroubleCodeCatalog.description(for: code))
                }
            }
        } else {
            note(tr(.noAnswer))
        }
    }

    private func readinessSection(_ report: DiagnosticReport) -> some View {
        let status = report.monitorStatus
        let monitors = status?.readiness ?? []

        return Section {
            if monitors.isEmpty {
                Text(tr(.noMonitors))
                    .foregroundStyle(Theme.Colors.textSecondary)
            }
            ForEach(monitors) { monitor in
                LabeledContent(monitor.name) {
                    Label(
                        monitor.isReady ? tr(.ready) : tr(.open),
                        systemImage: monitor.isReady ? "checkmark.circle.fill" : "clock"
                    )
                    .foregroundStyle(monitor.isReady ? Theme.Colors.statusNormal : Theme.Colors.statusCaution)
                }
            }
        } header: {
            Text(monitors.isEmpty ? "Readiness" : "Readiness · \(status?.isCompressionIgnition == true ? "Diesel" : tr(.sparkIgnition))")
        } footer: {
            Text(tr(.openExplanation))
        }
        .listRowBackground(Theme.Colors.card)
    }

    private var clearSection: some View {
        Section {
            Button {
                isAskingToClear = true
            } label: {
                Label(tr(.clearCodes), systemImage: "trash")
                    .dashFont(16, .value)
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 46)
                    .background(Theme.Colors.statusCritical, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(!canClear)
            .opacity(canClear ? 1 : 0.35)
            if !manager.canClearTroubleCodes {
                note(tr(.clearOnlyStopped))
            }
            if let clearResult {
                Text(message(for: clearResult))
                    .foregroundStyle(color(for: clearResult))
            }
        } header: {
            Label(tr(.expertMode04), systemImage: "wrench.adjustable")
        }
        .listRowBackground(Theme.Colors.card)
    }

    private func message(for result: ClearCodesResult) -> String {
        switch result {
        case .cleared(let alsoRejected):
            return alsoRejected ? tr(.clearedPartly) : tr(.cleared)
        case .rejected:
            return tr(.clearRejected)
        case .noAnswer:
            return tr(.clearNoAnswer)
        case .engineNotStopped:
            return tr(.clearNotStopped)
        }
    }

    private func color(for result: ClearCodesResult) -> Color {
        switch result {
        case .cleared(let alsoRejected):
            return alsoRejected ? Theme.Colors.statusCaution : Theme.Colors.statusNormal
        case .rejected, .engineNotStopped:
            return Theme.Colors.statusCritical
        case .noAnswer:
            return Theme.Colors.statusCaution
        }
    }

    private func distanceText(_ kilometers: Int?) -> String {
        kilometers.map { "\($0) km" } ?? tr(.notSupported)
    }

    private func read() {
        perform { await manager.readDiagnostics() }
    }

    private func clear() {
        // Der Motor kann während der Rückfragen gestartet worden sein.
        guard manager.canClearTroubleCodes else {
            clearResult = .engineNotStopped
            return
        }
        // Modus 04 löscht auch die Momentaufnahme.
        freezeFrame = nil
        freezeFailure = nil
        perform { await manager.clearTroubleCodes() }
    }

    private func perform(
        _ job: @escaping @MainActor () async -> Result<DiagnosticOutcome, DiagnosticsError>
    ) {
        isBusy = true
        failure = nil
        clearResult = nil
        Task { @MainActor in
            let result = await job()
            isBusy = false
            switch result {
            case .success(let outcome):
                report = outcome.report
                clearResult = outcome.clearResult
            case .failure(let error):
                report = nil
                failure = error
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
            LabeledContent(tr(.pollRate), value: "\(TelemetryMetric.format(snapshot.requestsPerSecond, digits: 1)) Hz")
            LabeledContent(
                tr(.responseTime),
                value: snapshot.averageResponseMilliseconds.map { "\(Int($0.rounded())) ms" } ?? "––"
            )
            LabeledContent(tr(.protocolLabel)) {
                Text(snapshot.protocolName ?? "––")
                    .lineLimit(2)
                    .multilineTextAlignment(.trailing)
            }
            Button(tr(.queryProtocol)) {
                manager.requestAdapterProtocol()
            }
            .buttonStyle(.borderless)
            .disabled(manager.adapterState.phase != .live)

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    if snapshot.lines.isEmpty {
                        Text(tr(.noTraffic))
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
                Button(didCopy ? tr(.copied) : tr(.copyClipboard)) {
                    UIPasteboard.general.string = snapshot.lines.map(text(of:)).joined(separator: "\n")
                    didCopy = true
                }
                Spacer()
                Button(tr(.clearTrace), role: .destructive) {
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
