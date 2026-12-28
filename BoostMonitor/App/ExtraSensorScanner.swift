import Foundation
import Observation

/// Ein plausibler Treffer mit dem gemessenen Wert in der Basiseinheit.
struct ExtraSensorHit: Identifiable, Sendable {
    let template: ExtraPIDTemplate
    let value: Double

    var id: String { template.id }
}

/// Probiert die Vorlagen der Marke einmal nacheinander aus. Läuft nur auf Knopfdruck.
@MainActor
@Observable
final class ExtraSensorScanner {
    enum Outcome: Equatable {
        case none
        case finished
        case cancelled
        case notReady
        case interrupted
    }

    private(set) var isRunning = false
    private(set) var outcome = Outcome.none
    private(set) var hits: [ExtraSensorHit] = []
    private(set) var checked = 0
    /// Ersatz-Vorlagen, die der Schnellscan nach einem Treffer ausgelassen hat.
    private(set) var skipped = 0
    private(set) var total = 0
    /// Angehakte Treffer, je Messwert höchstens einer.
    private(set) var selection: Set<String> = []
    @ObservationIgnored private var task: Task<Void, Never>?

    var selectedTemplates: [ExtraPIDTemplate] {
        hits.filter { selection.contains($0.id) }.map(\.template)
    }

    /// `checksAll`: jede Vorlage prüfen, auch wenn der Messwert schon gefunden ist.
    func start(
        manager: TelemetryManager,
        brand: VehicleBrandGroup,
        slugs: [String],
        model: String?,
        engine: ScanEngineFilter,
        checksAll: Bool
    ) {
        guard !isRunning else { return }
        isRunning = true
        outcome = .none
        hits = []
        selection = []
        checked = 0
        skipped = 0
        total = 0
        task = Task { [weak self] in
            await self?.run(
                manager: manager, brand: brand, slugs: slugs, model: model, engine: engine, checksAll: checksAll
            )
            self?.isRunning = false
        }
    }

    /// Wirkt sofort in der Anzeige. Die laufende Abfrage endet nach höchstens rund
    /// einer Sekunde (bei „Alle prüfen“ vier), danach werden Header und Live-Polling wiederhergestellt.
    func cancel() {
        guard isRunning else { return }
        task?.cancel()
        outcome = .cancelled
    }

    func toggle(_ hit: ExtraSensorHit) {
        if selection.contains(hit.id) {
            selection.remove(hit.id)
            return
        }
        for other in hits where other.template.targetMetric == hit.template.targetMetric {
            selection.remove(other.id)
        }
        selection.insert(hit.id)
    }

    /// Angehakt wird von selbst nur der erste verlässliche Treffer je Messwert. Community-Codes
    /// und Werte mit Prüfhinweis hakt der Fahrer selbst an.
    private func add(_ hit: ExtraSensorHit) {
        let isDecided = hits.contains {
            $0.template.targetMetric == hit.template.targetMetric
                && ($0.template.isTrusted || selection.contains($0.id))
        }
        hits.append(hit)
        if hit.template.isTrusted, !isDecided {
            selection.insert(hit.id)
        }
    }

    /// Der Schnellscan überspringt Vorlagen, deren Messwert schon einen Treffer hat. Ein
    /// Community-Treffer verdrängt dabei keine verlässliche Vorlage.
    private func isRedundant(_ template: ExtraPIDTemplate, checksAll: Bool) -> Bool {
        !checksAll && hits.contains {
            $0.template.targetMetric == template.targetMetric
                && ($0.template.isTrusted || !template.isTrusted)
        }
    }

    private func run(
        manager: TelemetryManager,
        brand: VehicleBrandGroup,
        slugs: [String],
        model: String?,
        engine: ScanEngineFilter,
        checksAll: Bool
    ) async {
        if manager.dataSourceMode == .simulation {
            await runSimulation(brand: brand, engine: engine, checksAll: checksAll)
            return
        }
        guard await manager.beginExtraScan(thorough: checksAll) else {
            if !Task.isCancelled { outcome = .notReady }
            return
        }
        // Gilt für jeden Ausgang: Header und Antwortfrist zurücksetzen und Live-Polling fortsetzen.
        defer { manager.endExtraScan() }
        guard !Task.isCancelled else { return }

        let allowsHeaders = await manager.supportsElevenBitHeaders()
        // Was das Auto schon als Standardwert meldet, muss nicht gesucht werden.
        let reportsOilTemp = manager.supportedMetrics?.contains(.oilTemp) == true
        let reported = await manager.reportedStandardPIDs()
        let candidates = PIDTemplateCatalog.candidates(for: brand, slugs: slugs, model: model).filter { template in
            guard engine.allows(template.targetMetric) else { return false }
            if template.canHeader != nil { return allowsHeaders }
            // Laut Bitmaske nicht vorhanden: nur im vollen Lauf trotzdem probieren.
            if !checksAll, let pid = template.requiredSupportedPID, !reported.contains(pid) { return false }
            return !(template.command == "015C" && reportsOilTemp)
        }
        let templates = PIDTemplateCatalog.groupedByHeader(candidates, model: model)
        total = templates.count

        var ambientBar = manager.profile.ambientPressureFallbackBar
        if !Task.isCancelled,
           let payloads = await manager.probeExtra(command: StandardPID.ambientPressure.request),
           let kPa = OBD2HexParser.value(of: .ambientPressure, in: payloads) {
            ambientBar = kPa / 100
        }

        // Vorlagen für mehrere Sensoren derselben Antwort brauchen nur eine Abfrage.
        var answers: [[String?]: [[UInt8]]] = [:]
        for template in templates {
            guard !Task.isCancelled else { return }
            if isRedundant(template, checksAll: checksAll) {
                skipped += 1
                continue
            }
            let key = [template.command, template.canHeader, template.responseHeader, template.extendedAddress]
            var payloads = answers[key]
            if payloads == nil {
                payloads = await manager.probeExtra(
                    command: template.command,
                    canHeader: template.canHeader,
                    responseHeader: template.responseHeader,
                    extendedAddress: template.extendedAddress
                )
                answers[key] = payloads ?? []
            }
            guard !Task.isCancelled else { return }
            guard manager.adapterState.phase == .live else {
                outcome = .interrupted
                return
            }
            checked += 1
            if let payloads, let value = template.value(from: payloads, ambientBar: ambientBar) {
                add(ExtraSensorHit(template: template, value: value))
            }
        }
        outcome = .finished
    }

    /// Beispieltreffer mit reinen Standard-Abfragen.
    private func runSimulation(brand: VehicleBrandGroup, engine: ScanEngineFilter, checksAll: Bool) async {
        let templates = PIDTemplateCatalog.groupedByHeader(
            PIDTemplateCatalog.templates(for: brand).filter { engine.allows($0.targetMetric) }
        )
        let demo = ["std-oil-temp": 74.0, "std-boost": 0.02, "std-egt1-s1": 412]
        total = templates.count
        for template in templates {
            if isRedundant(template, checksAll: checksAll) {
                skipped += 1
                continue
            }
            do {
                try await Task.sleep(for: .milliseconds(350))
            } catch {
                return
            }
            checked += 1
            if let value = demo[template.id] {
                add(ExtraSensorHit(template: template, value: value))
            }
        }
        outcome = .finished
    }
}
