import Foundation

/// Ob ein Messwert beim aktuellen Fahrzeug überhaupt ankommen kann.
enum SensorState: Equatable, Sendable {
    case available
    /// Das verbundene Auto meldet den Wert nicht.
    case notReported
    /// Es gibt keine Standard-Abfrage, nur eine eigene Sonder-PID.
    case needsCustomPID
}

enum SensorAvailability {
    /// Ohne Standard-PID im OBD2.
    static let withoutStandardPID: Set<TelemetryMetric> = [.oilPressure, .transmissionTemp]

    /// `supported` ist `nil`, solange noch kein Auto erkannt wurde.
    static func state(
        of metric: TelemetryMetric,
        supported: Set<TelemetryMetric>?,
        custom: Set<TelemetryMetric>
    ) -> SensorState {
        if custom.contains(metric) { return .available }
        if supported?.contains(metric) == true { return .available }
        if withoutStandardPID.contains(metric) { return .needsCustomPID }
        return supported == nil ? .available : .notReported
    }
}

extension TelemetryManager {
    /// Vom verbundenen Auto gemeldete Werte, `nil` ohne Erkennung (auch in der Simulation).
    var supportedMetrics: Set<TelemetryMetric>? {
        let sensors = adapterState.sensors
        guard !sensors.isEmpty else { return nil }
        return Set(sensors.filter(\.isSupported).compactMap(\.metric))
    }

    func sensorState(_ metric: TelemetryMetric) -> SensorState {
        SensorAvailability.state(
            of: metric,
            supported: supportedMetrics,
            custom: Set(profile.activeCustomPIDs.map(\.targetMetric))
        )
    }

    /// Werte, die das erkannte Auto nicht liefert. Ohne Erkennung (nicht verbunden,
    /// Simulation) ist die Menge leer.
    var unavailableMetrics: Set<TelemetryMetric> {
        guard supportedMetrics != nil else { return [] }
        return Set(TelemetryMetric.allCases.filter { sensorState($0) != .available })
    }

    /// Design und Layout, wie Cockpit, Verlauf und Kachel sie zeigen.
    var cockpitConfig: DashboardConfig {
        config.omittingUnavailable(unavailableMetrics)
    }

    /// Steht oben in der Liste: verfügbar oder im Cockpit eingeblendet.
    func isListedSensor(_ metric: TelemetryMetric) -> Bool {
        cockpitConfig.isVisible(metric) || sensorState(metric) == .available
    }

    /// Schalter in der Sensorliste. Wer einen nicht gemeldeten Wert einschaltet,
    /// behält ihn auch im Cockpit.
    func setMetric(_ metric: TelemetryMetric, visible: Bool) {
        var updated = config
        let isDead = unavailableMetrics.contains(metric)
        updated.setVisible(visible, for: metric)
        if visible, isDead {
            updated.pin(metric)
        }
        config = updated
    }

    /// Belegt Instrument 1 oder 2 aus der Sicht des Cockpits.
    func setSlot(_ number: Int, to metric: TelemetryMetric) {
        var view = cockpitConfig
        if number == 1 {
            view.setSlot1(metric)
        } else {
            view.setSlot2(metric)
        }
        var updated = config
        updated.adoptSlots(from: view)
        config = updated
    }

    func toggleChartMetric(_ metric: TelemetryMetric) {
        var view = cockpitConfig
        view.toggleChartMetric(metric)
        var updated = config
        updated.adoptChartMetrics(from: view)
        config = updated
    }

    /// Tauscht mit dem Nachbarn, der im Cockpit zu sehen ist.
    func moveInCockpit(_ metric: TelemetryMetric, by offset: Int) {
        let visible = cockpitConfig.visibleMetrics
        guard let index = visible.firstIndex(of: metric), visible.indices.contains(index + offset) else { return }
        var updated = config
        updated.swapOrder(metric, visible[index + offset])
        config = updated
    }
}
