import Foundation

// MARK: - Messgrößen

/// Alle Messgrößen, die BoostMonitor kennt.
enum TelemetryMetric: String, CaseIterable, Codable, Hashable, Identifiable, Sendable {
    case boostPressure
    case oilPressure
    case oilTemperature
    case coolantTemperature
    case engineRPM
    case intakeAirTemperature
    case batteryVoltage

    var id: String { rawValue }

    var title: String {
        switch self {
        case .boostPressure: return "Ladedruck"
        case .oilPressure: return "Öldruck"
        case .oilTemperature: return "Öltemperatur"
        case .coolantTemperature: return "Wassertemperatur"
        case .engineRPM: return "Drehzahl"
        case .intakeAirTemperature: return "Ansaugluft"
        case .batteryVoltage: return "Batterie"
        }
    }

    var unit: String {
        switch self {
        case .boostPressure, .oilPressure: return "bar"
        case .oilTemperature, .coolantTemperature, .intakeAirTemperature: return "°C"
        case .engineRPM: return "rpm"
        case .batteryVoltage: return "V"
        }
    }

    /// Anzahl der Nachkommastellen in der Anzeige.
    var fractionDigits: Int {
        switch self {
        case .boostPressure: return 2
        case .oilPressure, .batteryVoltage: return 1
        case .oilTemperature, .coolantTemperature, .engineRPM, .intakeAirTemperature: return 0
        }
    }

    /// Zahlenwert ohne Einheit, zum Beispiel "1,25".
    func formattedValue(_ value: Double) -> String {
        // Verhindert die Anzeige "-0,00" bei Werten knapp unter null.
        let scale = pow(10.0, Double(fractionDigits))
        let rounded = (value * scale).rounded() / scale
        let cleaned = rounded == 0 ? 0 : rounded
        return String(
            format: "%.\(fractionDigits)f",
            locale: Locale(identifier: "de_DE"),
            cleaned
        )
    }

    /// Zahlenwert mit Einheit, zum Beispiel "1,25 bar".
    func formatted(_ value: Double) -> String {
        "\(formattedValue(value)) \(unit)"
    }
}

// MARK: - Messdatensatz

/// Ein vollständiger Satz Messwerte zu einem Zeitpunkt.
struct CarTelemetryData: Codable, Hashable, Sendable {
    var timestamp: Date
    /// Relativer Ladedruck in bar (negativ = Unterdruck im Saugrohr).
    var boostPressure: Double
    /// Öldruck in bar.
    var oilPressure: Double
    /// Öltemperatur in °C.
    var oilTemperature: Double
    /// Wassertemperatur in °C.
    var coolantTemperature: Double
    /// Motordrehzahl in Umdrehungen pro Minute.
    var engineRPM: Double
    /// Ansauglufttemperatur in °C.
    var intakeAirTemperature: Double
    /// Batteriespannung in Volt.
    var batteryVoltage: Double

    subscript(metric: TelemetryMetric) -> Double {
        get {
            switch metric {
            case .boostPressure: return boostPressure
            case .oilPressure: return oilPressure
            case .oilTemperature: return oilTemperature
            case .coolantTemperature: return coolantTemperature
            case .engineRPM: return engineRPM
            case .intakeAirTemperature: return intakeAirTemperature
            case .batteryVoltage: return batteryVoltage
            }
        }
        set {
            switch metric {
            case .boostPressure: boostPressure = newValue
            case .oilPressure: oilPressure = newValue
            case .oilTemperature: oilTemperature = newValue
            case .coolantTemperature: coolantTemperature = newValue
            case .engineRPM: engineRPM = newValue
            case .intakeAirTemperature: intakeAirTemperature = newValue
            case .batteryVoltage: batteryVoltage = newValue
            }
        }
    }

    /// `false`, sobald ein Messwert NaN oder unendlich ist.
    var isValid: Bool {
        TelemetryMetric.allCases.allSatisfy { self[$0].isFinite }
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
            let value = data[metric]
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
