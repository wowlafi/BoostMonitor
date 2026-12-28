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

    /// Steht oben in der Liste: verfügbar oder bereits eingeschaltet.
    func isListedSensor(_ metric: TelemetryMetric) -> Bool {
        config.isVisible(metric) || sensorState(metric) == .available
    }
}
