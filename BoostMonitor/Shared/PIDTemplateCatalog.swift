import Foundation

// MARK: - Marke

/// Markengruppe, nach der der Extra-Scanner seine Vorlagen auswählt.
enum VehicleBrandGroup: String, CaseIterable, Identifiable, Sendable {
    case vag
    case porsche
    case mercedes
    case bmw
    case unknown

    var id: String { rawValue }

    var title: String {
        switch self {
        case .vag: return "VW / Audi / Škoda / Seat"
        case .porsche: return "Porsche"
        case .mercedes: return "Mercedes-Benz"
        case .bmw: return "BMW / MINI"
        case .unknown: return tr(.extrasBrandUnknown)
        }
    }
}

/// Erkennt die Marke aus den ersten drei Zeichen (WMI) der Fahrgestellnummer.
enum VINBrandDetector {
    struct Brand: Equatable, Sendable {
        let name: String
        let group: VehicleBrandGroup
    }

    private static let table: [(codes: Set<String>, brand: Brand)] = [
        (["WAU", "WUA", "TRU", "WA1"], Brand(name: "Audi", group: .vag)),
        (["WVW", "WVG", "WV1", "WV2", "3VW", "1VW"], Brand(name: "Volkswagen", group: .vag)),
        (["TMB"], Brand(name: "Škoda", group: .vag)),
        (["VSS"], Brand(name: "Seat / Cupra", group: .vag)),
        (["WP0", "WP1"], Brand(name: "Porsche", group: .porsche)),
        (["WDB", "WDD", "WDC", "WDF", "W1K", "W1N", "WMX"], Brand(name: "Mercedes-Benz", group: .mercedes)),
        (["WBA", "WBS", "WBY", "4US", "WMW", "WBX"], Brand(name: "BMW / MINI", group: .bmw))
    ]

    /// `nil` ohne FIN oder bei unbekanntem Herstellercode.
    static func brand(of vin: String?) -> Brand? {
        guard let vin, vin.count >= 3 else { return nil }
        let code = String(vin.prefix(3)).uppercased()
        return table.first { $0.codes.contains(code) }?.brand
    }
}

// MARK: - Vorlagen

/// Eine lesende Abfrage, die der Scanner ausprobiert. Bestätigte Codes werden
/// einfach in `PIDTemplateCatalog.templates` ergänzt.
struct ExtraPIDTemplate: Identifiable, Sendable {
    let id: String
    let brandGroups: Set<VehicleBrandGroup>
    let targetMetric: TelemetryMetric
    let titleKey: L10n
    let command: String
    var canHeader: String? = nil
    var responseHeader: String? = nil
    let formula: String
    /// Einheit des Formel-Ergebnisses.
    let unit: String
    var isAbsolutePressure = false
    /// Gültiger Bereich des Formel-Ergebnisses.
    let plausibleRange: ClosedRange<Double>
    var noteKey: L10n? = nil
    var expectedByteCount = 1
    /// Modelljahre, für die der Code belegt ist. `nil` = keine Einschränkung bekannt.
    var modelYearRange: ClosedRange<Int>? = nil
    /// Aus einer Community-Sammlung, noch an keinem eigenen Fahrzeug bestätigt.
    var isCommunityUnverified: Bool = false
    /// Herkunft für „Info & Lizenzen“, zum Beispiel "OBDb (CC BY-SA 4.0)".
    var sourceAttribution: String? = nil

    /// PID, deren Bit in der Bitmaske `0160` stehen muss. `nil` = immer ausprobieren.
    var requiredSupportedPID: UInt8? {
        guard FlaggedPIDLayout.layout(for: command) != nil else { return nil }
        return UInt8(command.suffix(2), radix: 16)
    }

    /// Herstellerspezifische Abfragen sollte der Fahrer kurz gegenprüfen.
    var isManufacturerSpecific: Bool { command.hasPrefix("22") }

    /// Überdruck-Bereich für Vorlagen, die einen Absolutdruck liefern.
    private static let plausibleRelativeBoost: ClosedRange<Double> = -0.9...3.5

    /// Die Sonder-PID, die im Fahrzeug-Profil gespeichert wird.
    func makeDefinition() -> CustomPIDDefinition {
        var definition = CustomPIDDefinition()
        definition.name = tr(titleKey)
        definition.targetMetric = targetMetric
        definition.command = command
        definition.canHeader = canHeader
        definition.responseHeader = responseHeader
        definition.formula = formula
        definition.isAbsolutePressure = isAbsolutePressure
        definition.expectedByteCount = expectedByteCount
        // Ladedruck so schnell wie erlaubt, Temperaturen sind träge.
        definition.pollingIntervalSeconds = targetMetric == .boost ? 0.2 : CustomPIDDefinition.defaultInterval
        definition.unitConversionNote = unit
        return definition
    }

    /// Anzeigewert in der Basiseinheit (Ladedruck als Überdruck), `nil` wenn die
    /// Antwort nicht plausibel ist.
    func value(from payloads: [[UInt8]], ambientBar: Double) -> Double? {
        let definition = makeDefinition()
        for payload in payloads {
            guard let raw = definition.decode(payload), raw.isFinite, plausibleRange.contains(raw) else {
                continue
            }
            guard targetMetric == .boost, isAbsolutePressure else { return raw }
            let relative = raw - ambientBar
            if Self.plausibleRelativeBoost.contains(relative) { return relative }
        }
        return nil
    }
}

enum PIDTemplateCatalog {
    private static let allBrands = Set(VehicleBrandGroup.allCases)

    /// Ohne den Rohwert 0 (-40 °C), er steht für "kein Sensor".
    private static let exhaustTemperatures: ClosedRange<Double> = -39...1_300

    static let templates: [ExtraPIDTemplate] = [
        // Standard erweitert, für alle Marken.
        ExtraPIDTemplate(
            id: "std-oil-temp", brandGroups: allBrands, targetMetric: .oilTemp,
            titleKey: .extraOilTemp, command: "015C",
            formula: "A-40", unit: "°C", plausibleRange: -20...160
        ),
        // 0170: kPa = (256·D + E) · 0,03125, hier in bar absolut.
        ExtraPIDTemplate(
            id: "std-boost", brandGroups: allBrands, targetMetric: .boost,
            titleKey: .extraBoostExtended, command: "0170",
            formula: "(256*D+E)*0.03125/100", unit: "bar", isAbsolutePressure: true,
            plausibleRange: 0.5...4.5, expectedByteCount: 5
        ),
        // Abgas und Partikelfilter nach SAE J1979. 018B fehlt bewusst, die Belegung ist
        // je Hersteller uneinheitlich.
        ExtraPIDTemplate(
            id: "std-egt1-s1", brandGroups: allBrands, targetMetric: .exhaustGasTemp1,
            titleKey: .extraEGT(bank: 1, sensor: 1), command: "0178",
            formula: "(256*B+C)/10-40", unit: "°C", plausibleRange: exhaustTemperatures, expectedByteCount: 9
        ),
        ExtraPIDTemplate(
            id: "std-egt1-s2", brandGroups: allBrands, targetMetric: .exhaustGasTemp1,
            titleKey: .extraEGT(bank: 1, sensor: 2), command: "0178",
            formula: "(256*D+E)/10-40", unit: "°C", plausibleRange: exhaustTemperatures, expectedByteCount: 9
        ),
        ExtraPIDTemplate(
            id: "std-egt2-s1", brandGroups: allBrands, targetMetric: .exhaustGasTemp2,
            titleKey: .extraEGT(bank: 2, sensor: 1), command: "0179",
            formula: "(256*B+C)/10-40", unit: "°C", plausibleRange: exhaustTemperatures, expectedByteCount: 9
        ),
        ExtraPIDTemplate(
            id: "std-egt2-s2", brandGroups: allBrands, targetMetric: .exhaustGasTemp2,
            titleKey: .extraEGT(bank: 2, sensor: 2), command: "0179",
            formula: "(256*D+E)/10-40", unit: "°C", plausibleRange: exhaustTemperatures, expectedByteCount: 9
        ),
        // 017A: 0,01 kPa je Bit mit Vorzeichen, das sind 0,1 hPa.
        ExtraPIDTemplate(
            id: "std-dpf-pressure", brandGroups: allBrands, targetMetric: .dpfDiffPressure,
            titleKey: .extraDPFPressure, command: "017A",
            formula: "(256*B+C)/10", unit: "hPa", plausibleRange: -100...1_500, expectedByteCount: 7
        ),
        ExtraPIDTemplate(
            id: "std-dpf-temp-in", brandGroups: allBrands, targetMetric: .dpfTemp,
            titleKey: .extraDPFTempInlet, command: "017C",
            formula: "(256*B+C)/10-40", unit: "°C", plausibleRange: exhaustTemperatures, expectedByteCount: 9
        ),
        ExtraPIDTemplate(
            id: "std-dpf-temp-out", brandGroups: allBrands, targetMetric: .dpfTemp,
            titleKey: .extraDPFTempOutlet, command: "017C",
            formula: "(256*D+E)/10-40", unit: "°C", plausibleRange: exhaustTemperatures, expectedByteCount: 9
        ),
        // VAG-Kandidaten, gelten nur bei plausibler Antwort als Treffer.
        ExtraPIDTemplate(
            id: "vag-oil-11be", brandGroups: [.vag], targetMetric: .oilTemp,
            titleKey: .extraOilTempVAG1, command: "2211BE", canHeader: "7E0", responseHeader: "7E8",
            formula: "(((A*256)+B)-2731)/10", unit: "°C", plausibleRange: -20...160,
            expectedByteCount: 2
        ),
        ExtraPIDTemplate(
            id: "vag-oil-11bd", brandGroups: [.vag], targetMetric: .oilTemp,
            titleKey: .extraOilTempVAG2, command: "2211BD", canHeader: "7E0", responseHeader: "7E8",
            formula: "(((A*256)+B)-2731)/10", unit: "°C", plausibleRange: -20...160,
            noteKey: .extraNoteDashOil, expectedByteCount: 2
        ),
        ExtraPIDTemplate(
            id: "vag-dsg-temp", brandGroups: [.vag], targetMetric: .transmissionTemp,
            titleKey: .extraDSGTemp, command: "222104", canHeader: "7E1", responseHeader: "7E9",
            formula: "A", unit: "°C", plausibleRange: -20...160,
            noteKey: .extraNoteDSG
        )
    ]

    static func templates(for brand: VehicleBrandGroup) -> [ExtraPIDTemplate] {
        templates.filter { $0.brandGroups.contains(brand) }
    }

    /// Gleiche Header stehen hintereinander, damit der Adapter selten umschalten muss.
    /// Vorlagen ohne Header kommen zuerst, innerhalb einer Gruppe bleibt die Reihenfolge.
    static func groupedByHeader(_ templates: [ExtraPIDTemplate]) -> [ExtraPIDTemplate] {
        templates.enumerated().sorted { first, second in
            let a = (first.element.canHeader ?? "", first.element.responseHeader ?? "", first.offset)
            let b = (second.element.canHeader ?? "", second.element.responseHeader ?? "", second.offset)
            return a < b
        }.map(\.element)
    }

    /// Alle genannten Quellen für „Info & Lizenzen“.
    static var sourceAttributions: [String] {
        Set(templates.compactMap(\.sourceAttribution)).sorted()
    }

    /// Ob es für diese Marke eigene Herstellercodes gibt.
    static func hasManufacturerCodes(for brand: VehicleBrandGroup) -> Bool {
        templates(for: brand).contains { $0.isManufacturerSpecific }
    }
}
