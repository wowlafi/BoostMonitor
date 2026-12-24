import Foundation

// MARK: - Messdatensatz

/// Ein Satz Messwerte zu einem Zeitpunkt. `nil` bedeutet: Das Fahrzeug liefert
/// diesen Wert nicht.
struct CarTelemetryData: Codable, Hashable, Sendable {
    var timestamp: Date
    /// Relativer Ladedruck in bar (negativ = Unterdruck im Saugrohr).
    var boostPressure: Double?
    /// Öldruck in bar.
    var oilPressure: Double?
    /// Öltemperatur in °C.
    var oilTemperature: Double?
    /// Wassertemperatur in °C.
    var coolantTemperature: Double?
    /// Motordrehzahl in Umdrehungen pro Minute.
    var engineRPM: Double?
    /// Ansauglufttemperatur in °C.
    var intakeAirTemperature: Double?
    /// Batteriespannung in Volt.
    var batteryVoltage: Double?
    /// Geschwindigkeit in km/h.
    var speed: Double? = nil
    /// Berechnete Motorlast in Prozent.
    var engineLoad: Double? = nil
    /// Kraftstoff-/Raildruck in bar.
    var railPressure: Double? = nil
    /// Getriebeöltemperatur in °C, nur über Sonder-PID.
    var transmissionTemperature: Double? = nil
    /// Berechneter Gang, 0 = Leerlauf.
    var gear: Double? = nil
    /// Luftmasse in g/s.
    var massAirFlow: Double? = nil
    /// Drosselklappenstellung in Prozent.
    var throttlePosition: Double? = nil
    /// Zündzeitpunkt in Grad vor OT.
    var timingAdvance: Double? = nil
    /// Außentemperatur in °C.
    var ambientTemperature: Double? = nil

    subscript(metric: TelemetryMetric) -> Double? {
        get {
            switch metric {
            case .boost: return boostPressure
            case .oilPressure: return oilPressure
            case .oilTemp: return oilTemperature
            case .coolantTemp: return coolantTemperature
            case .rpm: return engineRPM
            case .intakeTemp: return intakeAirTemperature
            case .voltage: return batteryVoltage
            case .speed: return speed
            case .engineLoad: return engineLoad
            case .railPressure: return railPressure
            case .transmissionTemp: return transmissionTemperature
            case .gear: return gear
            case .massAirFlow: return massAirFlow
            case .throttlePosition: return throttlePosition
            case .timingAdvance: return timingAdvance
            case .ambientTemp: return ambientTemperature
            }
        }
        set {
            switch metric {
            case .boost: boostPressure = newValue
            case .oilPressure: oilPressure = newValue
            case .oilTemp: oilTemperature = newValue
            case .coolantTemp: coolantTemperature = newValue
            case .rpm: engineRPM = newValue
            case .intakeTemp: intakeAirTemperature = newValue
            case .voltage: batteryVoltage = newValue
            case .speed: speed = newValue
            case .engineLoad: engineLoad = newValue
            case .railPressure: railPressure = newValue
            case .transmissionTemp: transmissionTemperature = newValue
            case .gear: gear = newValue
            case .massAirFlow: massAirFlow = newValue
            case .throttlePosition: throttlePosition = newValue
            case .timingAdvance: timingAdvance = newValue
            case .ambientTemp: ambientTemperature = newValue
            }
        }
    }

    /// `false`, sobald ein Messwert NaN oder unendlich ist.
    var isValid: Bool {
        TelemetryMetric.allCases.allSatisfy { self[$0]?.isFinite ?? true }
    }
}

// MARK: - Peak-Werte

/// Kleinster und größter gemessener Wert einer Messgröße.
struct TelemetryPeak: Codable, Hashable, Sendable {
    private(set) var minimum: Double
    private(set) var maximum: Double

    init(_ value: Double) {
        minimum = value
        maximum = value
    }

    mutating func include(_ value: Double) {
        minimum = min(minimum, value)
        maximum = max(maximum, value)
    }
}

/// Min/Max-Werte aller Messgrößen seit dem letzten Zurücksetzen.
struct TelemetryPeaks: Codable, Hashable, Sendable {
    private var values: [TelemetryMetric: TelemetryPeak] = [:]

    var isEmpty: Bool { values.isEmpty }

    subscript(metric: TelemetryMetric) -> TelemetryPeak? {
        values[metric]
    }

    mutating func include(_ data: CarTelemetryData) {
        for metric in TelemetryMetric.allCases {
            guard let value = data[metric] else { continue }
            if var peak = values[metric] {
                peak.include(value)
                values[metric] = peak
            } else {
                values[metric] = TelemetryPeak(value)
            }
        }
    }

    mutating func reset() {
        values.removeAll()
    }
}

// MARK: - Verbindungsstatus

struct TelemetryConnection: Codable, Hashable, Sendable {
    var isConnected: Bool
    var isSimulated: Bool

    static let disconnected = TelemetryConnection(isConnected: false, isSimulated: false)

    var title: String {
        switch (isConnected, isSimulated) {
        case (true, true): return "Simulation aktiv"
        case (true, false): return "Verbunden"
        case (false, _): return "Nicht verbunden"
        }
    }
}

// MARK: - Warnstatus

enum TelemetryWarningLevel: Int, Codable, Comparable, Hashable, Sendable {
    case normal = 0
    case caution = 1
    case critical = 2

    static func < (lhs: TelemetryWarningLevel, rhs: TelemetryWarningLevel) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    var title: String {
        switch self {
        case .normal: return "Normal"
        case .caution: return "Achtung"
        case .critical: return "Kritisch"
        }
    }
}

struct TelemetryWarning: Codable, Hashable, Sendable {
    var level: TelemetryWarningLevel
    /// Kurze Warnmeldung, leer bei `normal`.
    var message: String

    static let none = TelemetryWarning(level: .normal, message: "")
}
