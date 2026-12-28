import Foundation

// MARK: - Tempo-Messpunkt

/// Ein tatsächlich gelesener Tempowert (`010D`) mit monotonem Zeitstempel.
struct SpeedSample: Codable, Hashable, Sendable {
    let kmh: Double
    /// Sekunden seit dem Gerätestart, unabhängig von Uhrumstellungen.
    let uptime: TimeInterval
}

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
    /// Kurzzeit-Kraftstofftrimm Bank 1 in Prozent.
    var shortFuelTrim: Double? = nil
    /// Langzeit-Kraftstofftrimm Bank 1 in Prozent.
    var longFuelTrim: Double? = nil
    /// Motorlaufzeit seit Start in Sekunden.
    var runTime: Double? = nil
    /// Tankfüllstand in Prozent.
    var fuelLevel: Double? = nil
    /// Katalysatortemperatur Bank 1 Sensor 1 in °C.
    var catalystTemperature: Double? = nil
    /// Spannung am Steuergerät in Volt.
    var moduleVoltage: Double? = nil
    /// Soll-Lambda (Äquivalenzverhältnis).
    var commandedLambda: Double? = nil
    /// Kraftstoffverbrauch in L/h.
    var fuelRate: Double? = nil
    /// Wunsch-Drehmoment in Prozent.
    var demandTorque: Double? = nil
    /// Ist-Drehmoment in Prozent.
    var actualTorque: Double? = nil
    /// DPF-Rußmasse in Gramm.
    var dpfSootMass: Double? = nil
    /// DPF-Beladung in Prozent.
    var dpfLoadPercent: Double? = nil
    /// DPF-Differenzdruck in hPa.
    var dpfDiffPressure: Double? = nil
    /// DPF-Temperatur in °C.
    var dpfTemperature: Double? = nil
    /// Strecke seit der letzten Regeneration in km.
    var dpfRegenDistance: Double? = nil
    /// Zeit seit der letzten Regeneration in Minuten.
    var dpfRegenTime: Double? = nil
    /// 1 während einer Regeneration, sonst 0.
    var dpfRegenActive: Double? = nil
    /// Abgastemperatur Bank 1 in °C.
    var exhaustGasTemperature1: Double? = nil
    /// Abgastemperatur Bank 2 in °C.
    var exhaustGasTemperature2: Double? = nil
    /// Ist-Lambda Bank 1.
    var lambdaActual1: Double? = nil
    /// Ist-Lambda Bank 2.
    var lambdaActual2: Double? = nil
    /// Zündrücknahme der Klopfregelung in Grad.
    var knockRetard: Double? = nil
    /// Zündaussetzer-Zähler.
    var misfireCount: Double? = nil
    /// Letzter `010D`-Messpunkt für den Beschleunigungs-Timer.
    var speedSample: SpeedSample? = nil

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
            case .shortFuelTrim: return shortFuelTrim
            case .longFuelTrim: return longFuelTrim
            case .runTime: return runTime
            case .fuelLevel: return fuelLevel
            case .catalystTemp: return catalystTemperature
            case .moduleVoltage: return moduleVoltage
            case .commandedLambda: return commandedLambda
            case .fuelRate: return fuelRate
            case .demandTorque: return demandTorque
            case .actualTorque: return actualTorque
            case .dpfSootMass: return dpfSootMass
            case .dpfLoadPercent: return dpfLoadPercent
            case .dpfDiffPressure: return dpfDiffPressure
            case .dpfTemp: return dpfTemperature
            case .dpfRegenDistance: return dpfRegenDistance
            case .dpfRegenTime: return dpfRegenTime
            case .dpfRegenActive: return dpfRegenActive
            case .exhaustGasTemp1: return exhaustGasTemperature1
            case .exhaustGasTemp2: return exhaustGasTemperature2
            case .lambdaActual1: return lambdaActual1
            case .lambdaActual2: return lambdaActual2
            case .knockRetard: return knockRetard
            case .misfireCount: return misfireCount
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
            case .shortFuelTrim: shortFuelTrim = newValue
            case .longFuelTrim: longFuelTrim = newValue
            case .runTime: runTime = newValue
            case .fuelLevel: fuelLevel = newValue
            case .catalystTemp: catalystTemperature = newValue
            case .moduleVoltage: moduleVoltage = newValue
            case .commandedLambda: commandedLambda = newValue
            case .fuelRate: fuelRate = newValue
            case .demandTorque: demandTorque = newValue
            case .actualTorque: actualTorque = newValue
            case .dpfSootMass: dpfSootMass = newValue
            case .dpfLoadPercent: dpfLoadPercent = newValue
            case .dpfDiffPressure: dpfDiffPressure = newValue
            case .dpfTemp: dpfTemperature = newValue
            case .dpfRegenDistance: dpfRegenDistance = newValue
            case .dpfRegenTime: dpfRegenTime = newValue
            case .dpfRegenActive: dpfRegenActive = newValue
            case .exhaustGasTemp1: exhaustGasTemperature1 = newValue
            case .exhaustGasTemp2: exhaustGasTemperature2 = newValue
            case .lambdaActual1: lambdaActual1 = newValue
            case .lambdaActual2: lambdaActual2 = newValue
            case .knockRetard: knockRetard = newValue
            case .misfireCount: misfireCount = newValue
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
    private var minimumDate: Date
    private var maximumDate: Date

    init(_ value: Double, at date: Date = Date()) {
        minimum = value
        maximum = value
        minimumDate = date
        maximumDate = date
    }

    /// Mit `hold` fällt ein Extremwert nach dieser Zeit auf den aktuellen Wert zurück.
    mutating func include(_ value: Double, at date: Date, hold: TimeInterval?) {
        if value <= minimum || hold.map({ date.timeIntervalSince(minimumDate) > $0 }) == true {
            minimum = value
            minimumDate = date
        }
        if value >= maximum || hold.map({ date.timeIntervalSince(maximumDate) > $0 }) == true {
            maximum = value
            maximumDate = date
        }
    }
}

/// Min/Max-Werte aller Messgrößen seit dem letzten Zurücksetzen.
struct TelemetryPeaks: Codable, Hashable, Sendable {
    private var values: [TelemetryMetric: TelemetryPeak] = [:]

    var isEmpty: Bool { values.isEmpty }

    subscript(metric: TelemetryMetric) -> TelemetryPeak? {
        values[metric]
    }

    mutating func include(_ data: CarTelemetryData, hold: TimeInterval? = nil) {
        for metric in TelemetryMetric.allCases {
            guard let value = data[metric] else { continue }
            if var peak = values[metric] {
                peak.include(value, at: data.timestamp, hold: hold)
                values[metric] = peak
            } else {
                values[metric] = TelemetryPeak(value, at: data.timestamp)
            }
        }
    }

    mutating func reset() {
        values.removeAll()
    }

    mutating func reset(_ metric: TelemetryMetric) {
        values[metric] = nil
    }
}

// MARK: - Verbindungsstatus

struct TelemetryConnection: Codable, Hashable, Sendable {
    var isConnected: Bool
    var isSimulated: Bool

    static let disconnected = TelemetryConnection(isConnected: false, isSimulated: false)

    var title: String {
        switch (isConnected, isSimulated) {
        case (true, true): return tr(.simulationActive)
        case (true, false): return tr(.connected)
        case (false, _): return tr(.notConnected)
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
        case .caution: return tr(.levelCaution)
        case .critical: return tr(.levelCritical)
        }
    }
}

struct TelemetryWarning: Codable, Hashable, Sendable {
    var level: TelemetryWarningLevel
    /// Kurze Warnmeldung, leer bei `normal`.
    var message: String

    static let none = TelemetryWarning(level: .normal, message: "")
}
