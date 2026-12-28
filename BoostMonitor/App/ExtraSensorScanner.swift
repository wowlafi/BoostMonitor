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
    private(set) var total = 0
    /// Angehakte Treffer, je Messwert höchstens einer.
    private(set) var selection: Set<String> = []
    @ObservationIgnored private var task: Task<Void, Never>?

    var selectedTemplates: [ExtraPIDTemplate] {
        hits.filter { selection.contains($0.id) }.map(\.template)
    }

    func start(manager: TelemetryManager, brand: VehicleBrandGroup) {
        guard !isRunning else { return }
        isRunning = true
        outcome = .none
        hits = []
        selection = []
        checked = 0
        total = 0
        task = Task { [weak self] in
            await self?.run(manager: manager, brand: brand)
            self?.isRunning = false
        }
    }

    /// Wirkt sofort in der Anzeige. Die laufende Abfrage endet nach höchstens rund
    /// einer Sekunde, danach werden Header und Live-Polling wiederhergestellt.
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

    private func add(_ hit: ExtraSensorHit) {
        let isFirstOfMetric = !hits.contains { $0.template.targetMetric == hit.template.targetMetric }
        hits.append(hit)
        if isFirstOfMetric {
            selection.insert(hit.id)
        }
    }

    private func run(manager: TelemetryManager, brand: VehicleBrandGroup) async {
        if manager.dataSourceMode == .simulation {
            await runSimulation(brand: brand)
            return
        }
        guard await manager.beginExtraScan() else {
            if !Task.isCancelled { outcome = .notReady }
            return
        }
        // Gilt für jeden Ausgang: Header zurücksetzen und Live-Polling fortsetzen.
        defer { manager.endExtraScan() }
        guard !Task.isCancelled else { return }

        let allowsHeaders = await manager.supportsElevenBitHeaders()
        // Was das Auto schon als Standardwert meldet, muss nicht gesucht werden.
        let reportsOilTemp = manager.supportedMetrics?.contains(.oilTemp) == true
        let templates = PIDTemplateCatalog.templates(for: brand).filter { template in
            if template.canHeader != nil { return allowsHeaders }
            return !(template.command == "015C" && reportsOilTemp)
        }
        total = templates.count

        var ambientBar = manager.profile.ambientPressureFallbackBar
        if !Task.isCancelled,
           let payloads = await manager.probeExtra(command: StandardPID.ambientPressure.request),
           let kPa = OBD2HexParser.value(of: .ambientPressure, in: payloads) {
            ambientBar = kPa / 100
        }

        for template in templates {
            guard !Task.isCancelled else { return }
            let payloads = await manager.probeExtra(
                command: template.command,
                canHeader: template.canHeader,
                responseHeader: template.responseHeader
            )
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

    /// Zwei Beispieltreffer mit reinen Standard-Abfragen.
    private func runSimulation(brand: VehicleBrandGroup) async {
        let templates = PIDTemplateCatalog.templates(for: brand)
        let demo = ["std-oil-temp": 74.0, "std-boost": 0.02]
        total = templates.count
        for template in templates {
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
