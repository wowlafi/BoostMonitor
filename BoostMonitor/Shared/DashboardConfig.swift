import Foundation

// MARK: - Messgrößen

/// Physikalische Art einer Messgröße. Sie bestimmt die Einheitenumrechnung.
enum MetricKind: Sendable {
    /// Basiseinheit bar, wahlweise psi.
    case pressure
    /// Basiseinheit °C, wahlweise °F.
    case temperature
    /// Wird nicht umgerechnet.
    case plain
}

/// Skala eines Instruments in der angezeigten Einheit.
struct MetricScale: Hashable, Sendable {
    let minimum: Double
    let maximum: Double
    let majorStep: Double
    let minorDivisions: Int

    init(_ minimum: Double, _ maximum: Double, step: Double, minor: Int) {
        self.minimum = minimum
        self.maximum = maximum
        majorStep = step
        minorDivisions = minor
    }

    func fraction(_ value: Double) -> Double {
        min(max((value - minimum) / (maximum - minimum), 0), 1)
    }
}

/// Alle festen Eigenschaften einer Messgröße an einer Stelle.
struct MetricSpec: Sendable {
    let title: String
    let shortLabel: String
    let symbolName: String
    /// Standard-Einheit (Basiseinheit der Messwerte).
    let unit: String
    let kind: MetricKind
    /// Nachkommastellen in der Basiseinheit.
    let fractionDigits: Int
    /// Skala in der Basiseinheit.
    let scale: MetricScale
    /// Skala in psi bzw. °F. `nil` bei Größen ohne Umrechnung.
    let alternateScale: MetricScale?
    /// Fenstergröße des gleitenden Mittelwerts.
    let smoothingWindow: Int
}

/// Alle Messgrößen, die BoostMonitor kennt.
///
/// Neuer Sensor: hier einen Fall mit seinem `spec` ergänzen und den Messwert in
/// `CarTelemetryData` und `CarTelemetryAttributes.ContentState` hinzufügen.
/// Dashboard, Verlauf und Einstellungen übernehmen ihn automatisch.
enum TelemetryMetric: String, CaseIterable, Codable, Hashable, Identifiable, Sendable {
    case boost
    case oilPressure
    case oilTemp
    case coolantTemp
    case rpm
    case intakeTemp
    case voltage
    case speed
    case engineLoad
    case railPressure
    case transmissionTemp
    /// Aus Drehzahl und Geschwindigkeit berechnet, 0 = Leerlauf ("N").
    case gear
    case massAirFlow
    case throttlePosition
    case timingAdvance
    case ambientTemp
    case shortFuelTrim
    case longFuelTrim
    case runTime
    case fuelLevel
    case catalystTemp
    case moduleVoltage
    case commandedLambda
    case fuelRate
    case demandTorque
    case actualTorque
    case dpfSootMass
    case dpfLoadPercent
    /// Basiseinheit hPa.
    case dpfDiffPressure
    case dpfTemp
    case dpfRegenDistance
    /// Minuten seit der letzten Regeneration.
    case dpfRegenTime
    /// 0 = aus, 1 = an.
    case dpfRegenActive
    case exhaustGasTemp1
    case exhaustGasTemp2
    /// Ist-Lambda Bank 1, Sensor 1 (`0124` / `0134`).
    case lambdaActual1
    /// Ist-Lambda Bank 2, Sensor 1.
    case lambdaActual2
    /// Zündrücknahme durch die Klopfregelung in Grad, nur über Sonder-PID.
    case knockRetard
    /// Zündaussetzer-Zähler, nur über Sonder-PID.
    case misfireCount

    /// In Phase 4.5 neu. Sie sind zunächst ausgeblendet, damit bestehende Layouts gleich bleiben.
    static let addedInPhase45: Set<TelemetryMetric> = [.speed, .engineLoad, .railPressure, .transmissionTemp]

    /// In Phase 5 neu, ebenfalls zunächst ausgeblendet.
    static let addedInPhase5: Set<TelemetryMetric> = [
        .gear, .massAirFlow, .throttlePosition, .timingAdvance, .ambientTemp
    ]

    /// Alle nachträglich ergänzten Werte. Gespeicherte Layouts, die sie noch nicht kennen,
    /// blenden sie aus.
    static var addedLater: Set<TelemetryMetric> {
        addedInPhase45.union(addedInPhase5).union(addedInPhase6).union(exhaustSensors).union(petrolSensors)
    }

    /// Benziner-Werte aus V1.1. Zunächst ausgeblendet und nicht in der Live Activity.
    static let petrolSensors: Set<TelemetryMetric> = [
        .lambdaActual1, .lambdaActual2, .knockRetard, .misfireCount
    ]

    /// Weitere einfache Standard-PIDs aus Phase 6. Sie sind zunächst ausgeblendet und
    /// stehen nicht in der Live Activity, damit deren Datenpaket klein bleibt.
    static let addedInPhase6: Set<TelemetryMetric> = [
        .shortFuelTrim, .longFuelTrim, .runTime, .fuelLevel, .catalystTemp,
        .moduleVoltage, .commandedLambda, .fuelRate, .demandTorque, .actualTorque
    ]

    /// Partikelfilter und Abgastemperaturen. Sie sind zunächst ausgeblendet und werden nur
    /// über eine Sonder-PID abgefragt, die der Extra-Scanner oder der Editor anlegt.
    static let exhaustSensors: Set<TelemetryMetric> = [
        .dpfSootMass, .dpfLoadPercent, .dpfDiffPressure, .dpfTemp, .dpfRegenDistance,
        .dpfRegenTime, .dpfRegenActive, .exhaustGasTemp1, .exhaustGasTemp2
    ]

    /// Reisen nicht in der Live Activity mit, damit deren Datenpaket klein bleibt.
    static let notInLiveActivity: Set<TelemetryMetric> = addedInPhase6.union(exhaustSensors).union(petrolSensors)

    /// Werte, die für die CarPlay-Kachel wählbar sind.
    static var carPlayCapable: [TelemetryMetric] {
        allCases.filter { !notInLiveActivity.contains($0) }
    }

    /// Die vier zusätzlichen Standard-PIDs.
    static let bonusSensors: Set<TelemetryMetric> = [.massAirFlow, .throttlePosition, .timingAdvance, .ambientTemp]

    var id: String { rawValue }

    var spec: MetricSpec {
        switch self {
        case .boost:
            return MetricSpec(
                title: "Ladedruck", shortLabel: "LADE", symbolName: "gauge.with.needle",
                unit: "bar", kind: .pressure, fractionDigits: 2,
                scale: MetricScale(-1, 2, step: 0.5, minor: 5),
                alternateScale: MetricScale(-15, 30, step: 5, minor: 5),
                smoothingWindow: 4
            )
        case .oilPressure:
            return MetricSpec(
                title: "Öldruck", shortLabel: "ÖLDR.", symbolName: "drop.fill",
                unit: "bar", kind: .pressure, fractionDigits: 1,
                scale: MetricScale(0, 7, step: 1, minor: 5),
                alternateScale: MetricScale(0, 100, step: 20, minor: 4),
                smoothingWindow: 4
            )
        case .oilTemp:
            return MetricSpec(
                title: "Öltemperatur", shortLabel: "ÖLT.", symbolName: "thermometer.medium",
                unit: "°C", kind: .temperature, fractionDigits: 0,
                scale: MetricScale(40, 160, step: 20, minor: 4),
                alternateScale: MetricScale(100, 320, step: 40, minor: 4),
                smoothingWindow: 12
            )
        case .coolantTemp:
            return MetricSpec(
                title: "Wassertemperatur", shortLabel: "H₂O", symbolName: "thermometer.and.liquid.waves",
                unit: "°C", kind: .temperature, fractionDigits: 0,
                scale: MetricScale(40, 130, step: 15, minor: 3),
                alternateScale: MetricScale(100, 280, step: 30, minor: 3),
                smoothingWindow: 12
            )
        case .rpm:
            return MetricSpec(
                title: "Drehzahl", shortLabel: "DREHZ.", symbolName: "speedometer",
                unit: "rpm", kind: .plain, fractionDigits: 0,
                scale: MetricScale(0, 8_000, step: 1_000, minor: 5),
                alternateScale: nil,
                smoothingWindow: 4
            )
        case .intakeTemp:
            return MetricSpec(
                title: "Ansaugluft", shortLabel: "LUFT", symbolName: "wind",
                unit: "°C", kind: .temperature, fractionDigits: 0,
                scale: MetricScale(0, 80, step: 20, minor: 4),
                alternateScale: MetricScale(20, 180, step: 40, minor: 4),
                smoothingWindow: 12
            )
        case .voltage:
            return MetricSpec(
                title: "Batterie", shortLabel: "BATT.", symbolName: "minus.plus.batteryblock.fill",
                unit: "V", kind: .plain, fractionDigits: 1,
                scale: MetricScale(10, 16, step: 1, minor: 5),
                alternateScale: nil,
                smoothingWindow: 8
            )
        case .speed:
            return MetricSpec(
                title: "Geschwindigkeit", shortLabel: "TEMPO", symbolName: "car.side",
                unit: "km/h", kind: .plain, fractionDigits: 0,
                scale: MetricScale(0, 300, step: 50, minor: 5),
                alternateScale: nil,
                smoothingWindow: 2
            )
        case .engineLoad:
            return MetricSpec(
                title: "Motorlast", shortLabel: "LAST", symbolName: "engine.combustion",
                unit: "%", kind: .plain, fractionDigits: 0,
                scale: MetricScale(0, 100, step: 20, minor: 4),
                alternateScale: nil,
                smoothingWindow: 4
            )
        case .railPressure:
            return MetricSpec(
                title: "Raildruck", shortLabel: "RAIL", symbolName: "fuelpump.fill",
                unit: "bar", kind: .plain, fractionDigits: 0,
                scale: MetricScale(0, 2_200, step: 500, minor: 5),
                alternateScale: nil,
                smoothingWindow: 4
            )
        case .transmissionTemp:
            return MetricSpec(
                title: "Getriebetemperatur", shortLabel: "GETR.", symbolName: "gearshape.2",
                unit: "°C", kind: .temperature, fractionDigits: 0,
                scale: MetricScale(40, 160, step: 20, minor: 4),
                alternateScale: MetricScale(100, 320, step: 40, minor: 4),
                smoothingWindow: 4
            )
        case .gear:
            return MetricSpec(
                title: "Gang", shortLabel: "GANG", symbolName: "gearshift.layout.sixspeed",
                unit: "", kind: .plain, fractionDigits: 0,
                scale: MetricScale(0, 8, step: 1, minor: 1),
                alternateScale: nil,
                // Gänge dürfen nie gemittelt werden.
                smoothingWindow: 1
            )
        case .massAirFlow:
            return MetricSpec(
                title: "Luftmasse", shortLabel: "MAF", symbolName: "aqi.medium",
                unit: "g/s", kind: .plain, fractionDigits: 1,
                scale: MetricScale(0, 300, step: 50, minor: 5),
                alternateScale: nil,
                smoothingWindow: 2
            )
        case .throttlePosition:
            return MetricSpec(
                title: "Drosselklappe", shortLabel: "DK", symbolName: "pedal.accelerator",
                unit: "%", kind: .plain, fractionDigits: 0,
                scale: MetricScale(0, 100, step: 20, minor: 4),
                alternateScale: nil,
                smoothingWindow: 2
            )
        case .timingAdvance:
            return MetricSpec(
                title: "Zündung vor OT", shortLabel: "ZZP", symbolName: "bolt.fill",
                unit: "°", kind: .plain, fractionDigits: 1,
                scale: MetricScale(-20, 60, step: 20, minor: 4),
                alternateScale: nil,
                smoothingWindow: 2
            )
        case .ambientTemp:
            return MetricSpec(
                title: "Außentemperatur", shortLabel: "AUSSEN", symbolName: "thermometer.sun",
                unit: "°C", kind: .temperature, fractionDigits: 0,
                scale: MetricScale(-20, 50, step: 10, minor: 5),
                alternateScale: MetricScale(0, 120, step: 20, minor: 4),
                smoothingWindow: 4
            )
        case .shortFuelTrim:
            return MetricSpec(
                title: "Kraftstofftrimm kurz", shortLabel: "STFT", symbolName: "plusminus",
                unit: "%", kind: .plain, fractionDigits: 1,
                scale: MetricScale(-30, 30, step: 10, minor: 5),
                alternateScale: nil,
                smoothingWindow: 2
            )
        case .longFuelTrim:
            return MetricSpec(
                title: "Kraftstofftrimm lang", shortLabel: "LTFT", symbolName: "plusminus.circle",
                unit: "%", kind: .plain, fractionDigits: 1,
                scale: MetricScale(-30, 30, step: 10, minor: 5),
                alternateScale: nil,
                smoothingWindow: 1
            )
        case .runTime:
            return MetricSpec(
                title: "Motorlaufzeit", shortLabel: "LAUFZ.", symbolName: "timer",
                unit: "min", kind: .plain, fractionDigits: 0,
                scale: MetricScale(0, 3_600, step: 600, minor: 5),
                alternateScale: nil,
                smoothingWindow: 1
            )
        case .fuelLevel:
            return MetricSpec(
                title: "Tankfüllstand", shortLabel: "TANK", symbolName: "fuelpump",
                unit: "%", kind: .plain, fractionDigits: 0,
                scale: MetricScale(0, 100, step: 25, minor: 5),
                alternateScale: nil,
                smoothingWindow: 8
            )
        case .catalystTemp:
            return MetricSpec(
                title: "Kat-Temperatur", shortLabel: "KAT", symbolName: "flame",
                unit: "°C", kind: .temperature, fractionDigits: 0,
                scale: MetricScale(0, 1_000, step: 200, minor: 4),
                alternateScale: MetricScale(0, 1_800, step: 300, minor: 3),
                smoothingWindow: 2
            )
        case .moduleVoltage:
            return MetricSpec(
                title: "Steuergeräte-Spannung", shortLabel: "ECU V", symbolName: "bolt.car",
                unit: "V", kind: .plain, fractionDigits: 2,
                scale: MetricScale(10, 16, step: 1, minor: 5),
                alternateScale: nil,
                smoothingWindow: 4
            )
        case .commandedLambda:
            return MetricSpec(
                title: "Soll-Lambda", shortLabel: "λ SOLL", symbolName: "aqi.low",
                unit: "λ", kind: .plain, fractionDigits: 3,
                scale: MetricScale(0.5, 1.5, step: 0.25, minor: 5),
                alternateScale: nil,
                smoothingWindow: 1
            )
        case .fuelRate:
            return MetricSpec(
                title: "Kraftstoffverbrauch", shortLabel: "VERBR.", symbolName: "drop.triangle",
                unit: "L/h", kind: .plain, fractionDigits: 1,
                scale: MetricScale(0, 60, step: 10, minor: 5),
                alternateScale: nil,
                smoothingWindow: 2
            )
        case .demandTorque:
            return MetricSpec(
                title: "Wunsch-Drehmoment", shortLabel: "M SOLL", symbolName: "dial.low",
                unit: "%", kind: .plain, fractionDigits: 0,
                scale: MetricScale(-25, 125, step: 25, minor: 5),
                alternateScale: nil,
                smoothingWindow: 2
            )
        case .actualTorque:
            return MetricSpec(
                title: "Ist-Drehmoment", shortLabel: "M IST", symbolName: "dial.high",
                unit: "%", kind: .plain, fractionDigits: 0,
                scale: MetricScale(-25, 125, step: 25, minor: 5),
                alternateScale: nil,
                smoothingWindow: 2
            )
        case .dpfSootMass:
            return MetricSpec(
                title: "DPF-Rußmasse", shortLabel: "RUSS", symbolName: "smoke",
                unit: "g", kind: .plain, fractionDigits: 1,
                scale: MetricScale(0, 60, step: 10, minor: 5),
                alternateScale: nil,
                smoothingWindow: 2
            )
        case .dpfLoadPercent:
            return MetricSpec(
                title: "DPF-Beladung", shortLabel: "DPF %", symbolName: "smoke.fill",
                unit: "%", kind: .plain, fractionDigits: 0,
                scale: MetricScale(0, 100, step: 20, minor: 4),
                alternateScale: nil,
                smoothingWindow: 2
            )
        case .dpfDiffPressure:
            return MetricSpec(
                title: "DPF-Differenzdruck", shortLabel: "DPF Δp", symbolName: "arrow.left.and.right",
                unit: "hPa", kind: .plain, fractionDigits: 0,
                scale: MetricScale(0, 500, step: 100, minor: 5),
                alternateScale: nil,
                smoothingWindow: 2
            )
        case .dpfTemp:
            return MetricSpec(
                title: "DPF-Temperatur", shortLabel: "DPF T", symbolName: "thermometer.high",
                unit: "°C", kind: .temperature, fractionDigits: 0,
                scale: MetricScale(0, 800, step: 200, minor: 4),
                alternateScale: MetricScale(0, 1_500, step: 300, minor: 3),
                smoothingWindow: 2
            )
        case .dpfRegenDistance:
            return MetricSpec(
                title: "Strecke seit Regeneration", shortLabel: "REG km", symbolName: "road.lanes",
                unit: "km", kind: .plain, fractionDigits: 0,
                scale: MetricScale(0, 1_000, step: 200, minor: 4),
                alternateScale: nil,
                smoothingWindow: 1
            )
        case .dpfRegenTime:
            return MetricSpec(
                title: "Zeit seit Regeneration", shortLabel: "REG min", symbolName: "clock.arrow.circlepath",
                unit: "min", kind: .plain, fractionDigits: 0,
                scale: MetricScale(0, 1_000, step: 200, minor: 4),
                alternateScale: nil,
                smoothingWindow: 1
            )
        case .dpfRegenActive:
            return MetricSpec(
                title: "DPF-Regeneration aktiv", shortLabel: "REGEN", symbolName: "arrow.triangle.2.circlepath",
                unit: "", kind: .plain, fractionDigits: 0,
                scale: MetricScale(0, 1, step: 1, minor: 1),
                alternateScale: nil,
                smoothingWindow: 1
            )
        case .exhaustGasTemp1:
            return MetricSpec(
                title: "Abgastemperatur Bank 1", shortLabel: "EGT 1", symbolName: "flame.fill",
                unit: "°C", kind: .temperature, fractionDigits: 0,
                scale: MetricScale(0, 1_000, step: 200, minor: 4),
                alternateScale: MetricScale(0, 1_800, step: 300, minor: 3),
                smoothingWindow: 2
            )
        case .exhaustGasTemp2:
            return MetricSpec(
                title: "Abgastemperatur Bank 2", shortLabel: "EGT 2", symbolName: "flame.fill",
                unit: "°C", kind: .temperature, fractionDigits: 0,
                scale: MetricScale(0, 1_000, step: 200, minor: 4),
                alternateScale: MetricScale(0, 1_800, step: 300, minor: 3),
                smoothingWindow: 2
            )
        case .lambdaActual1:
            return MetricSpec(
                title: "Ist-Lambda Bank 1", shortLabel: "λ 1", symbolName: "aqi.medium",
                unit: "λ", kind: .plain, fractionDigits: 3,
                scale: MetricScale(0.5, 1.5, step: 0.25, minor: 5),
                alternateScale: nil,
                smoothingWindow: 1
            )
        case .lambdaActual2:
            return MetricSpec(
                title: "Ist-Lambda Bank 2", shortLabel: "λ 2", symbolName: "aqi.medium",
                unit: "λ", kind: .plain, fractionDigits: 3,
                scale: MetricScale(0.5, 1.5, step: 0.25, minor: 5),
                alternateScale: nil,
                smoothingWindow: 1
            )
        case .knockRetard:
            return MetricSpec(
                title: "Zündrücknahme (Klopfen)", shortLabel: "KLOPF", symbolName: "waveform.path.ecg",
                unit: "°", kind: .plain, fractionDigits: 1,
                scale: MetricScale(-15, 15, step: 5, minor: 5),
                alternateScale: nil,
                smoothingWindow: 1
            )
        case .misfireCount:
            return MetricSpec(
                title: "Zündaussetzer", shortLabel: "AUSS.", symbolName: "exclamationmark.triangle",
                unit: "", kind: .plain, fractionDigits: 0,
                scale: MetricScale(0, 100, step: 20, minor: 4),
                alternateScale: nil,
                smoothingWindow: 1
            )
        }
    }

    var title: String { title(in: LanguageCenter.shared.language) }
    var shortLabel: String { shortLabel(in: LanguageCenter.shared.language) }

    /// Die Kachel übergibt die Sprache aus ihrem Zustand ausdrücklich.
    func title(in language: AppLanguage) -> String { L10n.metricTitle(self).text(language) }
    func shortLabel(in language: AppLanguage) -> String { L10n.metricShortLabel(self).text(language) }
    var symbolName: String { spec.symbolName }
    var unit: String { spec.unit }
    var fractionDigits: Int { spec.fractionDigits }
    /// Wertebereich in der Basiseinheit.
    var valueRange: ClosedRange<Double> { spec.scale.minimum...spec.scale.maximum }

    /// Zahlenwert ohne Einheit, zum Beispiel "1,25".
    func formattedValue(_ value: Double) -> String {
        switch self {
        case .gear: return Self.gearText(value)
        case .runTime: return Self.durationText(value)
        case .dpfRegenActive: return Self.switchText(value)
        default: return Self.format(value, digits: fractionDigits)
        }
    }

    /// Sekunden als "MM:SS".
    static func durationText(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0, seconds < 1_000_000 else { return "––" }
        let total = Int(seconds.rounded())
        return String(format: "%02d:%02d", total / 60, total % 60)
    }

    /// "An" oder "Aus" für Schaltzustände.
    static func switchText(_ value: Double, language: AppLanguage = LanguageCenter.shared.language) -> String {
        (value >= 0.5 ? L10n.stateOn : L10n.off).text(language)
    }

    /// "N" für den Leerlauf, sonst die Gangnummer.
    static func gearText(_ value: Double) -> String {
        guard value.isFinite, value >= 0.5, value < 20 else { return "N" }
        return String(Int(value.rounded()))
    }

    /// Zahlenwert mit Einheit, zum Beispiel "1,25 bar".
    func formatted(_ value: Double) -> String {
        "\(formattedValue(value)) \(unit)"
    }

    /// Zahlendarstellung der Menüsprache mit fester Anzahl Nachkommastellen.
    static func format(
        _ value: Double,
        digits: Int,
        language: AppLanguage = LanguageCenter.shared.language
    ) -> String {
        let scale = pow(10.0, Double(digits))
        let rounded = (value * scale).rounded() / scale
        // Verhindert die Anzeige "-0,00" bei Werten knapp unter null.
        let cleaned = rounded == 0 ? 0 : rounded
        return String(
            format: "%.\(digits)f",
            locale: language.locale,
            cleaned
        )
    }
}

/// Untergruppen der Werte in den Einstellungen.
enum MetricGroup: String, CaseIterable, Identifiable, Sendable {
    case engine
    case temperatures
    case exhaust
    case mixtureElectrics
    case performance

    var id: String { rawValue }

    var title: String {
        switch self {
        case .engine: return tr(.groupEngine)
        case .temperatures: return tr(.groupTemperatures)
        case .exhaust: return tr(.groupExhaust)
        case .mixtureElectrics: return tr(.groupMixture)
        case .performance: return tr(.groupPerformance)
        }
    }
}

extension TelemetryMetric {
    var group: MetricGroup {
        switch self {
        case .boost, .oilPressure, .rpm, .speed, .engineLoad, .railPressure, .gear,
             .massAirFlow, .throttlePosition:
            return .engine
        case .oilTemp, .coolantTemp, .intakeTemp, .transmissionTemp, .ambientTemp, .catalystTemp:
            return .temperatures
        case .dpfSootMass, .dpfLoadPercent, .dpfDiffPressure, .dpfTemp, .dpfRegenDistance,
             .dpfRegenTime, .dpfRegenActive, .exhaustGasTemp1, .exhaustGasTemp2:
            return .exhaust
        case .voltage, .moduleVoltage, .shortFuelTrim, .longFuelTrim, .commandedLambda, .timingAdvance,
             .lambdaActual1, .lambdaActual2, .knockRetard, .misfireCount:
            return .mixtureElectrics
        case .runTime, .fuelLevel, .fuelRate, .demandTorque, .actualTorque:
            return .performance
        }
    }
}

// MARK: - Layout-Optionen

enum DashboardLayoutPreset: String, CaseIterable, Codable, Hashable, Identifiable, Sendable {
    case classic
    case singleFocus
    case digitalGrid
    case compactList

    var id: String { rawValue }

    var title: String {
        switch self {
        case .classic: return tr(.layoutClassic)
        case .singleFocus: return tr(.layoutSingle)
        case .digitalGrid: return tr(.layoutGrid)
        case .compactList: return tr(.layoutList)
        }
    }
}

/// Wie lange der Höchst- bzw. Tiefstwert gehalten wird.
enum PeakHoldDuration: String, CaseIterable, Codable, Hashable, Identifiable, Sendable {
    case untilReset
    case seconds3
    case seconds5
    case seconds10

    var id: String { rawValue }

    var title: String {
        switch self {
        case .untilReset: return tr(.holdUntilReset)
        case .seconds3: return tr(.holdSeconds(3))
        case .seconds5: return tr(.holdSeconds(5))
        case .seconds10: return tr(.holdSeconds(10))
        }
    }

    var seconds: TimeInterval? {
        switch self {
        case .untilReset: return nil
        case .seconds3: return 3
        case .seconds5: return 5
        case .seconds10: return 10
        }
    }
}

/// Größe, an die die LED-Leiste gekoppelt ist.
enum ShiftLightSource: String, CaseIterable, Codable, Hashable, Identifiable, Sendable {
    // Die Rohwerte entsprechen den in Phase 3 gespeicherten Werten.
    case engineRPM
    case boostPressure

    var id: String { rawValue }

    var title: String {
        switch self {
        case .engineRPM: return TelemetryMetric.rpm.title
        case .boostPressure: return TelemetryMetric.boost.title
        }
    }
}

// MARK: - Werte-Layout

/// Auswahl und Anordnung der Werte. Wird für Fahrzeuge mit eigenem Layout gespeichert.
struct MetricLayout: Codable, Hashable, Sendable {
    var metricOrder: [TelemetryMetric]
    var hiddenMetrics: Set<TelemetryMetric>
    var primaryMetric: TelemetryMetric
    var secondaryMetric: TelemetryMetric
    var chartMetrics: Set<TelemetryMetric>
    var carPlayMetrics: [TelemetryMetric]
    /// Ausdrücklich eingeblendet, obwohl das Auto den Wert nicht meldet.
    var pinnedMetrics: Set<TelemetryMetric> = []

    /// Layout, das genau `visible` in dieser Reihenfolge zeigt.
    init(visible: [TelemetryMetric], carPlay: [TelemetryMetric]) {
        let shown = visible.isEmpty ? [TelemetryMetric.boost] : visible
        metricOrder = shown + TelemetryMetric.allCases.filter { !shown.contains($0) }
        hiddenMetrics = Set(TelemetryMetric.allCases.filter { !shown.contains($0) })
        primaryMetric = shown.first ?? .boost
        secondaryMetric = shown.dropFirst().first ?? .rpm
        chartMetrics = Set(shown.prefix(2))
        carPlayMetrics = DashboardConfig.normalizedCarPlayMetrics(carPlay)
    }

    private enum CodingKeys: String, CodingKey {
        case metricOrder, hiddenMetrics, primaryMetric, secondaryMetric, chartMetrics, carPlayMetrics
        case pinnedMetrics
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        func read(_ key: CodingKeys) -> [TelemetryMetric] {
            ((try? container.decode([String].self, forKey: key)) ?? [])
                .compactMap(TelemetryMetric.init(rawValue:))
        }
        var order: [TelemetryMetric] = []
        for metric in read(.metricOrder) + TelemetryMetric.allCases where !order.contains(metric) {
            order.append(metric)
        }
        metricOrder = order
        // Werte, die das gespeicherte Layout noch nicht kannte, bleiben ausgeblendet.
        let hidden = Set(read(.hiddenMetrics))
            .union(TelemetryMetric.addedLater.subtracting(read(.metricOrder)))
        hiddenMetrics = hidden.count < order.count ? hidden : []
        primaryMetric = (try? container.decode(TelemetryMetric.self, forKey: .primaryMetric)) ?? .boost
        secondaryMetric = (try? container.decode(TelemetryMetric.self, forKey: .secondaryMetric)) ?? .rpm
        chartMetrics = Set(read(.chartMetrics))
        carPlayMetrics = DashboardConfig.normalizedCarPlayMetrics(read(.carPlayMetrics))
        pinnedMetrics = Set(read(.pinnedMetrics))
    }
}

// MARK: - Dashboard-Konfiguration

/// Design und Layout. Wird als JSON in den normalen UserDefaults gespeichert.
struct DashboardConfig: Codable, Hashable, Sendable {
    static let carPlayMetricLimits: ClosedRange<Int> = 2...4
    static let savedColorLimit = 5
    static let nightDimRange: ClosedRange<Double> = 0.2...1
    static let shiftPointRange: ClosedRange<Double> = 3_000...8_000

    /// Menüsprache, unabhängig von Einheiten und CSV-Format.
    var appLanguage: AppLanguage = .system

    // Design
    var accentTheme: AccentTheme = .gtRed
    var customAccentHex: String = HexColor.defaultCustomHex
    /// Selbst gespeicherte Farben, höchstens `savedColorLimit`.
    private(set) var savedCustomColors: [String] = []
    var fontStyle: DisplayFontStyle = .modernRounded
    var fontWeight: FontWeightPreset = .heavy
    var textScale: TextScalePreset = .normal
    var cardStyle: CardSurfaceStyle = .oledFlat
    var gaugeStyle: GaugeVisualStyle = .analogNeedle

    // Layout
    var layout: DashboardLayoutPreset = .classic
    private(set) var metricOrder: [TelemetryMetric] = TelemetryMetric.allCases
    /// Gespeichert werden die ausgeblendeten Werte, damit neue Sensoren sofort sichtbar sind.
    private(set) var hiddenMetrics: Set<TelemetryMetric> = TelemetryMetric.addedLater
    private(set) var primaryMetric: TelemetryMetric = .boost
    private(set) var secondaryMetric: TelemetryMetric = .oilPressure
    private(set) var chartMetrics: Set<TelemetryMetric> = [.boost, .oilTemp]
    /// Ausdrücklich eingeblendet, obwohl das Auto den Wert nicht meldet.
    private(set) var pinnedMetrics: Set<TelemetryMetric> = []

    // Extras
    var showShiftLight = true
    var shiftLightSource: ShiftLightSource = .engineRPM
    var shiftPointRPM: Double = 6_200
    var showWarmUpBadge = true
    var showPeaks = true
    var peakHold: PeakHoldDuration = .untilReset
    /// Helligkeit des Dashboards, 1 = volle Helligkeit.
    var nightDimLevel = 1.0

    // CarPlay-Kachel
    var carPlayLayout: TileLayout = .grid4
    private(set) var carPlayMetrics: [TelemetryMetric] = [.boost, .oilPressure, .oilTemp, .coolantTemp]

    init() {}

    var typography: Typography {
        Typography(style: fontStyle, weight: fontWeight, scale: textScale)
    }

    /// Die Teile der Konfiguration, die ein Fahrzeug-Profil überschreiben darf.
    var metricLayout: MetricLayout {
        get {
            var result = MetricLayout(visible: visibleMetrics, carPlay: carPlayMetrics)
            result.metricOrder = metricOrder
            result.hiddenMetrics = hiddenMetrics
            result.primaryMetric = primaryMetric
            result.secondaryMetric = secondaryMetric
            result.chartMetrics = chartMetrics
            result.pinnedMetrics = pinnedMetrics
            return result
        }
        set {
            metricOrder = newValue.metricOrder
            hiddenMetrics = newValue.hiddenMetrics
            primaryMetric = newValue.primaryMetric
            secondaryMetric = newValue.secondaryMetric
            chartMetrics = newValue.chartMetrics
            carPlayMetrics = newValue.carPlayMetrics
            pinnedMetrics = newValue.pinnedMetrics
        }
    }

    // MARK: Eigene Farben

    /// Die gespeicherte Form des aktiven eigenen Farbwerts ist bereits vorhanden.
    var isCustomHexSaved: Bool {
        savedCustomColors.contains(customAccentHex)
    }

    var canSaveCustomColor: Bool {
        savedCustomColors.count < Self.savedColorLimit && !isCustomHexSaved
    }

    mutating func selectCustomColor(_ hex: String) {
        guard let color = HexColor(hex) else { return }
        customAccentHex = color.hex
        accentTheme = .custom
    }

    mutating func saveCustomColor() {
        saveColor(customAccentHex)
    }

    /// Belegt den nächsten freien Farbplatz.
    mutating func saveColor(_ hex: String) {
        guard savedCustomColors.count < Self.savedColorLimit, let color = HexColor(hex),
              !savedCustomColors.contains(color.hex) else { return }
        savedCustomColors.append(color.hex)
    }

    /// Ersetzt einen Farbplatz durch die gerade aktive Farbe.
    mutating func overwriteSavedColor(at index: Int) {
        overwriteSavedColor(at: index, with: accentTheme.hex(custom: customAccentHex))
    }

    mutating func overwriteSavedColor(at index: Int, with hex: String) {
        guard savedCustomColors.indices.contains(index),
              let color = HexColor(hex),
              !savedCustomColors.contains(color.hex) else { return }
        savedCustomColors[index] = color.hex
    }

    mutating func deleteSavedColor(at index: Int) {
        guard savedCustomColors.indices.contains(index) else { return }
        savedCustomColors.remove(at: index)
    }

    /// Übernimmt die Farbplätze, zum Beispiel über ein Zurücksetzen hinweg.
    mutating func restoreSavedColors(_ colors: [String]) {
        var result: [String] = []
        for hex in colors.compactMap({ HexColor($0)?.hex }) where !result.contains(hex) {
            result.append(hex)
        }
        savedCustomColors = Array(result.prefix(Self.savedColorLimit))
    }

    // MARK: Sichtbarkeit und Reihenfolge

    /// Aktive Werte in der gewählten Reihenfolge, immer mindestens einer.
    var visibleMetrics: [TelemetryMetric] {
        metricOrder.filter { !hiddenMetrics.contains($0) }
    }

    func isVisible(_ metric: TelemetryMetric) -> Bool {
        !hiddenMetrics.contains(metric)
    }

    /// Blendet einen Wert ein oder aus. Der letzte aktive Wert bleibt immer sichtbar.
    mutating func setVisible(_ visible: Bool, for metric: TelemetryMetric) {
        if visible {
            hiddenMetrics.remove(metric)
        } else if visibleMetrics.count > 1 {
            hiddenMetrics.insert(metric)
            pinnedMetrics.remove(metric)
        }
    }

    /// Merkt, dass ein nicht gemeldeter Wert trotzdem angezeigt werden soll.
    mutating func pin(_ metric: TelemetryMetric) {
        pinnedMetrics.insert(metric)
    }

    // MARK: Ansicht für das verbundene Auto

    /// Blendet nur für die Anzeige Werte aus, die das Auto nicht liefert. Gespeichert
    /// wird diese Ansicht nie, das Layout des Nutzers bleibt also vollständig erhalten.
    /// `unavailable` sind alle Werte ohne Standard-Meldung und ohne Sonder-PID.
    func omittingUnavailable(_ unavailable: Set<TelemetryMetric>) -> DashboardConfig {
        let dead = unavailable.subtracting(pinnedMetrics)
        var result = self
        // Bliebe gar nichts übrig, ist eine leere Karte besser als ein leeres Cockpit.
        if visibleMetrics.contains(where: { !dead.contains($0) }) {
            result.hiddenMetrics.formUnion(dead)
        }
        // Die Kachel braucht mindestens zwei Werte, sonst bleibt sie unverändert.
        var tile = carPlayMetrics.filter { !dead.contains($0) }
        for metric in result.visibleMetrics
        where tile.count < Self.carPlayMetricLimits.lowerBound && !tile.contains(metric)
            && !dead.contains(metric) && !TelemetryMetric.notInLiveActivity.contains(metric) {
            tile.append(metric)
        }
        if tile.count >= Self.carPlayMetricLimits.lowerBound {
            result.carPlayMetrics = tile
        }
        return result
    }

    /// Übernimmt die Instrumenten-Wahl aus einer gefilterten Ansicht.
    mutating func adoptSlots(from view: DashboardConfig) {
        primaryMetric = view.primaryMetric
        secondaryMetric = view.secondaryMetric
    }

    /// Übernimmt die Diagramm-Auswahl aus einer gefilterten Ansicht.
    mutating func adoptChartMetrics(from view: DashboardConfig) {
        chartMetrics = view.chartMetrics
    }

    /// Verschiebt einen Wert um `offset` Plätze (-1 = nach oben, 1 = nach unten).
    mutating func move(_ metric: TelemetryMetric, by offset: Int) {
        guard let index = metricOrder.firstIndex(of: metric) else { return }
        let target = index + offset
        guard metricOrder.indices.contains(target) else { return }
        metricOrder.swapAt(index, target)
    }

    /// Tauscht zwei Werte in der Reihenfolge, für gefilterte Listen.
    mutating func swapOrder(_ first: TelemetryMetric, _ second: TelemetryMetric) {
        guard let a = metricOrder.firstIndex(of: first),
              let b = metricOrder.firstIndex(of: second) else { return }
        metricOrder.swapAt(a, b)
    }

    /// Verschiebt einen aktiven Wert vor den vorigen (-1) oder hinter den nächsten (1) aktiven.
    mutating func moveVisible(_ metric: TelemetryMetric, by offset: Int) {
        let visible = visibleMetrics
        guard let position = visible.firstIndex(of: metric),
              visible.indices.contains(position + offset),
              let first = metricOrder.firstIndex(of: metric),
              let second = metricOrder.firstIndex(of: visible[position + offset]) else { return }
        metricOrder.swapAt(first, second)
    }

    // MARK: Instrumenten-Slots

    /// Wert im großen Instrument 1. Ist der Wunschwert ausgeblendet, rückt der erste aktive nach.
    var slot1: TelemetryMetric {
        let visible = visibleMetrics
        return visible.contains(primaryMetric) ? primaryMetric : (visible.first ?? primaryMetric)
    }

    /// Wert im großen Instrument 2, `nil` wenn nur ein Wert aktiv ist.
    var slot2: TelemetryMetric? {
        let first = slot1
        let visible = visibleMetrics
        if secondaryMetric != first, visible.contains(secondaryMetric) {
            return secondaryMetric
        }
        return visible.first { $0 != first }
    }

    mutating func setSlot1(_ metric: TelemetryMetric) {
        if metric == slot2 {
            secondaryMetric = slot1
        }
        primaryMetric = metric
    }

    mutating func setSlot2(_ metric: TelemetryMetric) {
        if metric == slot1, let previous = slot2 {
            primaryMetric = previous
        }
        secondaryMetric = metric
    }

    // MARK: Verlauf

    /// Werte, die im Verlauf gezeichnet werden: ausgewählt und sichtbar, mindestens einer.
    var visibleChartMetrics: [TelemetryMetric] {
        let visible = visibleMetrics
        let selected = visible.filter { chartMetrics.contains($0) }
        return selected.isEmpty ? Array(visible.prefix(1)) : selected
    }

    mutating func toggleChartMetric(_ metric: TelemetryMetric) {
        var selected = Set(visibleChartMetrics)
        if selected.contains(metric) {
            guard selected.count > 1 else { return }
            selected.remove(metric)
        } else {
            selected.insert(metric)
        }
        chartMetrics = selected
    }

    // MARK: CarPlay

    /// Fügt einen Wert zur Kachel hinzu oder entfernt ihn, immer 2 bis 4 Werte.
    mutating func toggleCarPlayMetric(_ metric: TelemetryMetric) {
        if let index = carPlayMetrics.firstIndex(of: metric) {
            guard carPlayMetrics.count > Self.carPlayMetricLimits.lowerBound else { return }
            carPlayMetrics.remove(at: index)
        } else if carPlayMetrics.count < Self.carPlayMetricLimits.upperBound {
            carPlayMetrics.append(metric)
        }
    }

    /// Belegt einen Platz der Kachel neu. Ist der Wert schon gewählt, tauschen beide.
    mutating func setCarPlayMetric(_ metric: TelemetryMetric, at index: Int) {
        guard carPlayMetrics.indices.contains(index), !TelemetryMetric.notInLiveActivity.contains(metric) else { return }
        if let other = carPlayMetrics.firstIndex(of: metric) {
            carPlayMetrics.swapAt(index, other)
        } else {
            carPlayMetrics[index] = metric
        }
    }

    /// Bereinigt eine Auswahl: keine Doppelten, 2 bis 4 Einträge.
    static func normalizedCarPlayMetrics(_ metrics: [TelemetryMetric]) -> [TelemetryMetric] {
        var result: [TelemetryMetric] = []
        for metric in metrics where !result.contains(metric) && !TelemetryMetric.notInLiveActivity.contains(metric) {
            result.append(metric)
        }
        for metric in TelemetryMetric.allCases
        where result.count < carPlayMetricLimits.lowerBound && !result.contains(metric) {
            result.append(metric)
        }
        return Array(result.prefix(carPlayMetricLimits.upperBound))
    }

    // MARK: Laden

    private enum CodingKeys: String, CodingKey {
        case accentTheme, fontStyle, fontWeight, textScale, cardStyle, gaugeStyle
        case layout, metricOrder, hiddenMetrics, primaryMetric, secondaryMetric, chartMetrics
        case showShiftLight, shiftLightSource, shiftPointRPM, showWarmUpBadge, showPeaks
        case carPlayLayout, carPlayMetrics, pinnedMetrics
        case customAccentHex, savedCustomColors, peakHold, nightDimLevel, appLanguage
    }

    /// Fehlende oder unbekannte Einträge fallen einzeln auf den Standard zurück,
    /// damit ein Update der App nie die ganze Konfiguration verwirft.
    init(from decoder: any Decoder) throws {
        self.init()
        let container = try decoder.container(keyedBy: CodingKeys.self)

        func read<T: Decodable>(_ key: CodingKeys, or fallback: T) -> T {
            (try? container.decode(T.self, forKey: key)) ?? fallback
        }
        func readMetrics(_ key: CodingKeys) -> [TelemetryMetric]? {
            (try? container.decode([String].self, forKey: key))?
                .compactMap(TelemetryMetric.init(rawValue:))
        }

        let storedHex = (try? container.decodeIfPresent(String.self, forKey: .customAccentHex))
            .flatMap { HexColor($0)?.hex }
        let accent = AccentTheme.migrated(
            rawValue: read(.accentTheme, or: accentTheme.rawValue),
            customHex: storedHex
        )
        accentTheme = accent.theme
        customAccentHex = accent.customHex ?? HexColor.defaultCustomHex
        restoreSavedColors((try? container.decodeIfPresent([String].self, forKey: .savedCustomColors)) ?? [])
        peakHold = (try? container.decodeIfPresent(PeakHoldDuration.self, forKey: .peakHold)) ?? .untilReset
        let dim = (try? container.decodeIfPresent(Double.self, forKey: .nightDimLevel)) ?? 1
        nightDimLevel = dim.isFinite
            ? min(max(dim, Self.nightDimRange.lowerBound), Self.nightDimRange.upperBound)
            : 1
        fontStyle = read(.fontStyle, or: fontStyle)
        fontWeight = read(.fontWeight, or: fontWeight)
        textScale = read(.textScale, or: textScale)
        cardStyle = read(.cardStyle, or: cardStyle)
        appLanguage = (try? container.decodeIfPresent(AppLanguage.self, forKey: .appLanguage)) ?? .system
        gaugeStyle = read(.gaugeStyle, or: gaugeStyle)
        layout = read(.layout, or: layout)
        primaryMetric = read(.primaryMetric, or: primaryMetric)
        secondaryMetric = read(.secondaryMetric, or: secondaryMetric)
        showShiftLight = read(.showShiftLight, or: showShiftLight)
        shiftLightSource = read(.shiftLightSource, or: shiftLightSource)
        shiftPointRPM = read(.shiftPointRPM, or: shiftPointRPM)
        showWarmUpBadge = read(.showWarmUpBadge, or: showWarmUpBadge)
        showPeaks = read(.showPeaks, or: showPeaks)
        carPlayLayout = read(.carPlayLayout, or: carPlayLayout)

        if let stored = readMetrics(.metricOrder) {
            var order: [TelemetryMetric] = []
            for metric in stored + TelemetryMetric.allCases where !order.contains(metric) {
                order.append(metric)
            }
            metricOrder = order
        }
        if let stored = readMetrics(.hiddenMetrics) {
            // Werte, die die gespeicherte Konfiguration noch nicht kannte, bleiben ausgeblendet.
            let known = Set(readMetrics(.metricOrder) ?? [])
            let hidden = Set(stored).union(TelemetryMetric.addedLater.subtracting(known))
            if hidden.count < TelemetryMetric.allCases.count {
                hiddenMetrics = hidden
            }
        }
        if let stored = readMetrics(.chartMetrics) {
            chartMetrics = Set(stored)
        }
        if let stored = readMetrics(.carPlayMetrics) {
            carPlayMetrics = Self.normalizedCarPlayMetrics(stored)
        }
        pinnedMetrics = Set(readMetrics(.pinnedMetrics) ?? [])
    }
}
