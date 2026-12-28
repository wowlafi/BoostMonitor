import Foundation

// MARK: - Marke

/// Marke, nach der der Extra-Scanner seine Vorlagen auswählt.
enum VehicleBrandGroup: String, CaseIterable, Identifiable, Sendable {
    case audi
    case volkswagen
    case skoda
    case seat
    case porsche
    case mercedes
    case bmw
    case mini
    case unknown

    var id: String { rawValue }

    var title: String {
        switch self {
        case .audi: return "Audi"
        case .volkswagen: return "Volkswagen"
        case .skoda: return "Škoda"
        case .seat: return "Seat"
        case .porsche: return "Porsche"
        case .mercedes: return "Mercedes-Benz"
        case .bmw: return "BMW"
        case .mini: return "MINI"
        case .unknown: return tr(.extrasBrandUnknown)
        }
    }

    /// Dateinamen der eigenen OBDb-Vorlagen, ohne `.json`.
    var templateSlugs: [String] {
        switch self {
        case .audi: return ["audi"]
        case .volkswagen: return ["volkswagen"]
        case .skoda: return ["skoda"]
        // Cupra trägt dieselbe Herstellerkennung und hat nur nach eigenem Abgleich eine Datei.
        case .seat: return ["seat", "cupra"]
        case .porsche: return ["porsche"]
        case .mercedes: return ["mercedes-benz"]
        case .bmw: return ["bmw"]
        case .mini: return ["mini"]
        case .unknown: return []
        }
    }

    /// Schwestermarke mit denselben Steuergeräten, deren markenweite Codes als Ersatz dienen.
    /// Die VAG-Marken teilen sich stattdessen die eingebauten VAG-Vorlagen.
    var siblingSlugs: [String] {
        switch self {
        case .bmw: return ["mini"]
        case .mini: return ["bmw"]
        case .audi, .volkswagen, .skoda, .seat, .porsche, .mercedes, .unknown: return []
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
        (["WAU", "WUA", "TRU", "WA1"], Brand(name: "Audi", group: .audi)),
        (["WVW", "WVG", "WV1", "WV2", "3VW", "1VW"], Brand(name: "Volkswagen", group: .volkswagen)),
        (["TMB"], Brand(name: "Škoda", group: .skoda)),
        (["VSS"], Brand(name: "Seat", group: .seat)),
        (["WP0", "WP1"], Brand(name: "Porsche", group: .porsche)),
        (["WDB", "WDD", "WDC", "WDF", "W1K", "W1N", "WMX"], Brand(name: "Mercedes-Benz", group: .mercedes)),
        (["WBA", "WBS", "WBY", "4US", "WBX"], Brand(name: "BMW", group: .bmw)),
        (["WMW"], Brand(name: "MINI", group: .mini)),
        // Ohne eigenen Menüpunkt: Der Name wählt nur die passende OBDb-Datei.
        (["WF0"], Brand(name: "Ford", group: .unknown)),
        (["W0L", "W0V", "VXK"], Brand(name: "Opel", group: .unknown)),
        (["YV1", "YV4"], Brand(name: "Volvo", group: .unknown)),
        (["KMH", "TMA"], Brand(name: "Hyundai", group: .unknown)),
        (["KNA", "KNE", "U5Y"], Brand(name: "Kia", group: .unknown))
    ]

    /// Dateinamen der OBDb-Vorlagen (ohne `.json`) zur gewählten Marke.
    static func templateSlugs(group: VehicleBrandGroup, detected: Brand?) -> [String] {
        guard group == .unknown else { return group.templateSlugs }
        guard let detected, detected.group == .unknown else { return [] }
        return [detected.name.lowercased()]
    }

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
    /// Modelle, für die der Code belegt ist, zum Beispiel ["Q7"]. `nil` = Marken-Fallback.
    var models: [String]? = nil
    /// Erweiterte CAN-Adresse für `ATCEA` (BMW).
    var extendedAddress: String? = nil
    /// Stelle des High-Bytes eines Werts mit Vorzeichen.
    var signedByteIndex: Int? = nil

    /// PID, deren Bit in der Bitmaske `0160` stehen muss. `nil` = immer ausprobieren.
    var requiredSupportedPID: UInt8? {
        guard FlaggedPIDLayout.layout(for: command) != nil else { return nil }
        return UInt8(command.suffix(2), radix: 16)
    }

    /// Herstellerspezifische Abfragen sollte der Fahrer kurz gegenprüfen.
    var isManufacturerSpecific: Bool { command.hasPrefix("22") }

    /// Nur solche Treffer hakt der Scanner selbst an. Community-Codes und alles, was in der
    /// Trefferliste einen Prüfhinweis trägt, wählt der Fahrer bewusst aus.
    var isTrusted: Bool { !isCommunityUnverified && !isManufacturerSpecific && noteKey == nil }

    /// Abfrage und Steuergerät für die Trefferliste, zum Beispiel "2210F9 · 7E0".
    var addressText: String {
        var parts = [command]
        if let canHeader { parts.append(canHeader) }
        if let extendedAddress { parts.append("ATCEA " + extendedAddress) }
        return parts.joined(separator: " · ")
    }

    /// Überdruck-Bereich für Vorlagen, die einen Absolutdruck liefern.
    private static let plausibleRelativeBoost: ClosedRange<Double> = -0.9...3.5

    /// Gleiche Abfrage mit gleicher Umrechnung für denselben Messwert.
    func isSameReading(as other: ExtraPIDTemplate) -> Bool {
        targetMetric == other.targetMetric
            && command == other.command
            && canHeader == other.canHeader
            && extendedAddress == other.extendedAddress
            && formula == other.formula
            && signedByteIndex == other.signedByteIndex
    }

    /// Die Sonder-PID, die im Fahrzeug-Profil gespeichert wird.
    func makeDefinition() -> CustomPIDDefinition {
        var definition = CustomPIDDefinition()
        definition.name = tr(titleKey)
        definition.targetMetric = targetMetric
        definition.command = command
        definition.canHeader = canHeader
        definition.responseHeader = responseHeader
        definition.extendedAddress = extendedAddress
        definition.signedByteIndex = signedByteIndex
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
    private static let vagBrands: Set<VehicleBrandGroup> = [.audi, .volkswagen, .skoda, .seat]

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
            id: "vag-oil-11be", brandGroups: vagBrands, targetMetric: .oilTemp,
            titleKey: .extraOilTempVAG1, command: "2211BE", canHeader: "7E0", responseHeader: "7E8",
            formula: "(((A*256)+B)-2731)/10", unit: "°C", plausibleRange: -20...160,
            expectedByteCount: 2
        ),
        ExtraPIDTemplate(
            id: "vag-oil-11bd", brandGroups: vagBrands, targetMetric: .oilTemp,
            titleKey: .extraOilTempVAG2, command: "2211BD", canHeader: "7E0", responseHeader: "7E8",
            formula: "(((A*256)+B)-2731)/10", unit: "°C", plausibleRange: -20...160,
            noteKey: .extraNoteDashOil, expectedByteCount: 2
        ),
        ExtraPIDTemplate(
            id: "vag-dsg-temp", brandGroups: vagBrands, targetMetric: .transmissionTemp,
            titleKey: .extraDSGTemp, command: "222104", canHeader: "7E1", responseHeader: "7E9",
            formula: "A", unit: "°C", plausibleRange: -20...160,
            noteKey: .extraNoteDSG
        )
    ]

    static func templates(for brand: VehicleBrandGroup) -> [ExtraPIDTemplate] {
        templates.filter { $0.brandGroups.contains(brand) }
    }

    // MARK: Vorlagen aus dem Bundle (OBDb)

    /// Alle JSON-Dateien aus `Resources/OBDb`, je Dateiname. Fehlerhafte Dateien und
    /// Einträge werden übersprungen. Wird erst beim ersten Zugriff gelesen.
    static let bundled: [String: [ExtraPIDTemplate]] = loadBundled()

    private static func loadBundled() -> [String: [ExtraPIDTemplate]] {
        let urls = Bundle.main.urls(forResourcesWithExtension: "json", subdirectory: "OBDb") ?? []
        var result: [String: [ExtraPIDTemplate]] = [:]
        for url in urls {
            guard let data = try? Data(contentsOf: url),
                  let file = try? JSONDecoder().decode(OBDbFile.self, from: data) else { continue }
            let slug = url.deletingPathExtension().lastPathComponent.lowercased()
            let templates = file.templates.compactMap { $0.value?.template(slug: slug) }
            if !templates.isEmpty {
                result[slug] = templates
            }
        }
        return result
    }

    /// Modelle, für die es in diesen Dateien eigene Vorlagen gibt.
    static func models(slugs: [String]) -> [String] {
        Set(slugs.flatMap { bundled[$0] ?? [] }.flatMap { $0.models ?? [] }).sorted()
    }

    /// Eingebaute Vorlagen und OBDb-Vorlagen der Marke. Ist ein Modell gewählt, stehen dessen
    /// Vorlagen vor dem Marken-Fallback, andere Modelle bleiben außen vor.
    static func candidates(for brand: VehicleBrandGroup, slugs: [String], model: String?) -> [ExtraPIDTemplate] {
        let loaded = slugs.flatMap { bundled[$0] ?? [] }
        let matching = loaded.filter { template in
            guard let model, let models = template.models else { return false }
            return models.contains(model)
        }
        let fallback = loaded.filter { $0.models == nil }
        let own = matching + templates(for: brand) + fallback
        // Markenweite Codes der Schwestermarke, die in der eigenen Datei fehlen.
        let siblings = brand.siblingSlugs.flatMap { bundled[$0] ?? [] }.filter { sibling in
            sibling.models == nil && !own.contains { $0.isSameReading(as: sibling) }
        }
        return own + siblings
    }

    /// Modellpassende Vorlagen zuerst. Darin stehen gleiche Header und erweiterte Adressen
    /// hintereinander, damit der Adapter selten umschalten muss. Vorlagen ohne Header kommen
    /// zuerst, innerhalb einer Gruppe bleibt die Reihenfolge.
    static func groupedByHeader(_ templates: [ExtraPIDTemplate], model: String? = nil) -> [ExtraPIDTemplate] {
        func key(_ offset: Int, _ template: ExtraPIDTemplate) -> (Int, String, String, String, Int) {
            let isMatch = model.map { template.models?.contains($0) == true } ?? false
            return (
                isMatch ? 0 : 1,
                template.canHeader ?? "",
                template.responseHeader ?? "",
                template.extendedAddress ?? "",
                offset
            )
        }
        return templates.enumerated()
            .sorted { key($0.offset, $0.element) < key($1.offset, $1.element) }
            .map(\.element)
    }

    /// Alle genannten Quellen für „Info & Lizenzen“.
    static var sourceAttributions: [String] {
        let all = templates + bundled.values.flatMap { $0 }
        return Set(all.compactMap(\.sourceAttribution)).sorted()
    }

    /// Ob es für diese Marke eigene Herstellercodes gibt.
    static func hasManufacturerCodes(for brand: VehicleBrandGroup, slugs: [String] = []) -> Bool {
        templates(for: brand).contains { $0.isManufacturerSpecific }
            || slugs.contains { bundled[$0]?.isEmpty == false }
    }
}

// MARK: - Dateiformat der OBDb-Vorlagen

/// Ein Eintrag, der sich nicht lesen lässt, verwirft nicht die ganze Datei.
private struct Lossy<Value: Decodable>: Decodable {
    let value: Value?

    init(from decoder: any Decoder) throws {
        value = try? Value(from: decoder)
    }
}

private struct OBDbFile: Decodable {
    let templates: [Lossy<OBDbEntry>]
}

/// Eine Vorlage, wie `scripts/sync_obdb.py` sie schreibt.
private struct OBDbEntry: Decodable {
    let id: String
    let metric: String
    let name: String
    let command: String
    let formula: String
    let unit: String
    let min: Double
    let max: Double
    var bytes: Int?
    var canHeader: String?
    var responseHeader: String?
    var extendedAddress: String?
    var signedByte: Int?
    var absolutePressure: Bool?
    var models: [String]?
    var yearFrom: Int?
    var yearTo: Int?

    /// `nil` bei unbekanntem Messwert oder einer Abfrage, die nicht gesendet werden darf.
    func template(slug: String) -> ExtraPIDTemplate? {
        guard let target = TelemetryMetric(rawValue: metric), target != .gear,
              min.isFinite, max.isFinite, min < max else { return nil }
        let title = L10n(
            "\(L10n.metricTitle(target).de) (\(name))",
            "\(L10n.metricTitle(target).en) (\(name))"
        )
        var years: ClosedRange<Int>?
        if let yearFrom, let yearTo, yearFrom <= yearTo {
            years = yearFrom...yearTo
        }
        let template = ExtraPIDTemplate(
            id: "\(slug)-\(id)",
            brandGroups: [],
            targetMetric: target,
            titleKey: title,
            command: command,
            canHeader: canHeader,
            responseHeader: responseHeader,
            formula: formula,
            unit: unit,
            isAbsolutePressure: absolutePressure ?? false,
            plausibleRange: min...max,
            expectedByteCount: bytes ?? 1,
            modelYearRange: years,
            isCommunityUnverified: true,
            sourceAttribution: "OBDb (CC BY-SA 4.0)",
            models: models?.isEmpty == false ? models : nil,
            extendedAddress: extendedAddress,
            signedByteIndex: signedByte
        )
        return template.makeDefinition().validationError == nil ? template : nil
    }
}
