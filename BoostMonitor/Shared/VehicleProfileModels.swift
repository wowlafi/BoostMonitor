import Foundation

// MARK: - Sonder-PID

/// Herstellerspezifische Leseabfrage, zum Beispiel Getriebeöltemperatur über Modus 22.
///
/// Die Formel rechnet die Datenbytes `A`…`Z` in die Basiseinheit um (bar, °C,
/// U/min, km/h, % oder Volt).
struct CustomPIDDefinition: Codable, Hashable, Identifiable, Sendable {
    /// Nur lesende Dienste sind erlaubt. Schreib- und Stellbefehle werden nie gesendet.
    static let readModes: Set<String> = ["01", "09", "1A", "21", "22"]
    static let defaultInterval = 3.0

    var id = UUID()
    var name = tr(.customPID)
    var targetMetric: TelemetryMetric = .transmissionTemp
    var isEnabled = true
    /// Vollständige Abfrage als Hex-Text: Modus und PID.
    var command = ""
    /// Sende-Header für `ATSH`, zum Beispiel "7E1". `nil` = normale Abfrage.
    var canHeader: String?
    /// Empfangsfilter für `ATCRA`, zum Beispiel "7E9".
    var responseHeader: String?
    /// Erweiterte CAN-Adresse für `ATCEA` (BMW), zum Beispiel "12". `nil` = normale Adressierung.
    var extendedAddress: String?
    /// Stelle des High-Bytes (0 = A) eines Werts mit Vorzeichen, `nil` = ohne Vorzeichen.
    var signedByteIndex: Int?
    /// Mindestanzahl Datenbytes, `nil` = keine Vorgabe.
    var expectedByteCount: Int?
    var formula = "A"
    var pollingIntervalSeconds = CustomPIDDefinition.defaultInterval
    var unitConversionNote = ""
    /// Nur Ladedruck: Die Formel liefert den Absolutdruck, der Umgebungsdruck wird abgezogen.
    var isAbsolutePressure = false

    init() {}

    private static func hexText(_ text: String?) -> String {
        String((text ?? "").uppercased().filter { !$0.isWhitespace })
    }

    private static func isHex(_ text: String) -> Bool {
        !text.isEmpty && text.allSatisfy(\.isHexDigit)
    }

    /// Befehl ohne Leerzeichen in Großbuchstaben.
    var normalizedCommand: String { Self.hexText(command) }

    var normalizedCANHeader: String? {
        let text = Self.hexText(canHeader)
        return text.isEmpty ? nil : text
    }

    var normalizedResponseHeader: String? {
        let text = Self.hexText(responseHeader)
        return text.isEmpty ? nil : text
    }

    var normalizedExtendedAddress: String? {
        let text = Self.hexText(extendedAddress)
        return text.isEmpty ? nil : text
    }

    /// Erster Fehler der Definition, `nil` wenn sie gesendet werden darf.
    var validationError: String? {
        let request = normalizedCommand
        guard Self.isHex(request), request.count.isMultiple(of: 2), (4...12).contains(request.count) else {
            return tr(.pidCommandFormat)
        }
        guard Self.readModes.contains(String(request.prefix(2))) else {
            return tr(.pidReadOnly)
        }
        if let header = normalizedCANHeader, !(Self.isHex(header) && [3, 6].contains(header.count)) {
            return tr(.pidCANHeader)
        }
        if let header = normalizedResponseHeader {
            guard Self.isHex(header), [3, 8].contains(header.count) else {
                return tr(.pidResponseHeader)
            }
            guard normalizedCANHeader != nil else {
                return tr(.pidResponseNeedsCAN)
            }
        }
        if let address = normalizedExtendedAddress {
            guard Self.isHex(address), address.count == 2, normalizedCANHeader != nil else {
                return tr(.pidExtendedAddress)
            }
        }
        if let error = FormulaEvaluator.syntaxError(in: formula) {
            return error.message
        }
        return nil
    }

    /// Grober Plausibilitätsbereich je Zielgröße, damit Unsinn nicht angezeigt wird.
    var plausibleRange: ClosedRange<Double> {
        switch targetMetric {
        case .boost: return isAbsolutePressure ? 0...8 : -1.5...6
        case .oilPressure: return 0...20
        case .oilTemp, .coolantTemp, .intakeTemp, .transmissionTemp: return -60...250
        case .rpm: return 0...12_000
        case .voltage: return 0...40
        case .speed: return 0...450
        case .engineLoad: return 0...100.5
        case .railPressure: return 0...3_500
        case .gear: return 0...10
        case .massAirFlow: return 0...700
        case .throttlePosition: return 0...100.5
        case .timingAdvance: return -64...64
        case .ambientTemp: return -60...80
        case .shortFuelTrim, .longFuelTrim: return -100...100
        case .runTime: return 0...65_535
        case .fuelLevel: return 0...100.5
        case .catalystTemp: return -40...1_600
        case .moduleVoltage: return 0...40
        case .commandedLambda: return 0...2
        case .fuelRate: return 0...500
        case .demandTorque, .actualTorque: return -125...130
        case .dpfSootMass: return 0...500
        case .dpfLoadPercent: return 0...255
        case .dpfDiffPressure: return -200...2_000
        case .dpfTemp, .exhaustGasTemp1, .exhaustGasTemp2: return -40...1_600
        case .dpfRegenDistance: return 0...100_000
        case .dpfRegenTime: return 0...1_000_000
        case .dpfRegenActive: return 0...1
        case .lambdaActual1, .lambdaActual2: return 0.4...2
        case .knockRetard: return -48...48
        // Ab 65.000 liegen die 16-Bit-Ersatzwerte (0xFFFF = ungültig).
        case .misfireCount: return 0...64_999
        }
    }

    /// Rechnet die Datenbytes einer Antwort um. `nil` bei jeder Art von Fehler.
    func decode(_ bytes: [UInt8]) -> Double? {
        if let expectedByteCount, bytes.count < expectedByteCount { return nil }
        // 0170: Byte A sagt, welche Felder gültig sind. Bit 1 = gemessener Ladedruck (D, E).
        if normalizedCommand == "0170" {
            guard bytes.count >= 5, bytes[0] & 0x02 != 0 else { return nil }
        }
        if let layout = FlaggedPIDLayout.layout(for: normalizedCommand),
           !layout.accepts(bytes, formula: formula) { return nil }
        guard case .success(let value) = evaluate(bytes),
              plausibleRange.contains(value) else { return nil }
        return value
    }

    /// Reines Formel-Ergebnis ohne Plausibilitätsprüfung.
    func evaluate(_ bytes: [UInt8]) -> Result<Double, FormulaError> {
        let signed = signedByteIndex ?? FlaggedPIDLayout.layout(for: normalizedCommand)?.signedHighByte
        let values = bytes.enumerated().map { index, byte in
            index == signed ? Double(Int8(bitPattern: byte)) : Double(byte)
        }
        return FormulaEvaluator.evaluate(formula, values: values)
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, targetMetric, isEnabled, command, canHeader, responseHeader
        case expectedByteCount, formula, pollingIntervalSeconds, unitConversionNote, isAbsolutePressure
        case extendedAddress, signedByteIndex
    }

    init(from decoder: any Decoder) throws {
        self.init()
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? container.decode(UUID.self, forKey: .id)) ?? id
        name = (try? container.decode(String.self, forKey: .name)) ?? name
        // Ohne gültige Zielgröße darf der Wert nirgends landen. Der Gang wird immer berechnet.
        if let metric = (try? container.decode(String.self, forKey: .targetMetric))
            .flatMap(TelemetryMetric.init(rawValue:)), metric != .gear {
            targetMetric = metric
            isEnabled = (try? container.decode(Bool.self, forKey: .isEnabled)) ?? true
        } else {
            isEnabled = false
        }
        command = (try? container.decode(String.self, forKey: .command)) ?? command
        canHeader = try? container.decode(String.self, forKey: .canHeader)
        responseHeader = try? container.decode(String.self, forKey: .responseHeader)
        extendedAddress = try? container.decodeIfPresent(String.self, forKey: .extendedAddress)
        signedByteIndex = try? container.decodeIfPresent(Int.self, forKey: .signedByteIndex)
        expectedByteCount = try? container.decode(Int.self, forKey: .expectedByteCount)
        formula = (try? container.decode(String.self, forKey: .formula)) ?? formula
        let interval = (try? container.decode(Double.self, forKey: .pollingIntervalSeconds))
            ?? Self.defaultInterval
        pollingIntervalSeconds = interval.isFinite ? min(max(interval, 0.2), 60) : Self.defaultInterval
        unitConversionNote = (try? container.decode(String.self, forKey: .unitConversionNote)) ?? ""
        isAbsolutePressure = (try? container.decode(Bool.self, forKey: .isAbsolutePressure)) ?? false
    }
}

// MARK: - Standard-PIDs mit Gültigkeits-Byte

/// Mehrteilige Standard-Antworten nach SAE J1979: Byte A meldet je Sensor ein Bit,
/// dahinter folgen 16-Bit-Werte. Gilt nur bei exakt passender Länge.
struct FlaggedPIDLayout: Sendable {
    /// Datenbytes hinter Modus und PID.
    let byteCount: Int
    /// Gültigkeits-Bit in Byte A zu den Formel-Buchstaben, die davon abhängen.
    let flags: [Character: UInt8]
    /// Stelle des High-Bytes eines vorzeichenbehafteten Werts.
    var signedHighByte: Int?

    private static let pairFlags: [Character: UInt8] = ["B": 0x01, "C": 0x01, "D": 0x02, "E": 0x02]

    private static let layouts: [String: FlaggedPIDLayout] = [
        // Abgastemperatur Bank 1 und 2: B, C = Sensor 1 und D, E = Sensor 2.
        "0178": FlaggedPIDLayout(byteCount: 9, flags: pairFlags),
        "0179": FlaggedPIDLayout(byteCount: 9, flags: pairFlags),
        // DPF Bank 1: B, C = Differenzdruck (mit Vorzeichen) und D, E = Druck am Eingang.
        "017A": FlaggedPIDLayout(byteCount: 7, flags: pairFlags, signedHighByte: 1),
        // DPF Bank 1: B, C = Temperatur am Eingang und D, E = am Ausgang.
        "017C": FlaggedPIDLayout(byteCount: 9, flags: pairFlags)
    ]

    static func layout(for command: String) -> FlaggedPIDLayout? { layouts[command] }

    /// Vollständige Antwort, und jeder in der Formel benutzte Sensor ist vorhanden.
    func accepts(_ bytes: [UInt8], formula: String) -> Bool {
        guard bytes.count == byteCount, let support = bytes.first else { return false }
        return formula.uppercased().allSatisfy { letter in
            guard let flag = flags[letter] else { return true }
            return support & flag != 0
        }
    }
}

// MARK: - Kraftstoff

enum FuelType: String, CaseIterable, Codable, Hashable, Identifiable, Sendable {
    case gasoline
    case diesel
    case hybrid
    case other

    var id: String { rawValue }

    var title: String {
        switch self {
        case .gasoline: return tr(.fuelGasoline)
        case .diesel: return "Diesel"
        case .hybrid: return "Hybrid"
        case .other: return tr(.fuelOther)
        }
    }
}

/// Motorart für den Extra-Scanner. Überspringt nur unpassende Vorlagen, gelöscht wird nichts.
enum ScanEngineFilter: String, CaseIterable, Codable, Hashable, Identifiable, Sendable {
    case all
    case gasoline
    case diesel

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: return tr(.extrasEngineAll)
        case .gasoline: return tr(.extrasEngineGasoline)
        case .diesel: return tr(.extrasEngineDiesel)
        }
    }

    private static let gasolineOnly: Set<TelemetryMetric> = [.knockRetard, .misfireCount]
    private static let dieselOnly: Set<TelemetryMetric> = [
        .dpfSootMass, .dpfLoadPercent, .dpfDiffPressure, .dpfTemp,
        .dpfRegenDistance, .dpfRegenTime, .dpfRegenActive
    ]

    func allows(_ metric: TelemetryMetric) -> Bool {
        switch self {
        case .all: return true
        case .gasoline: return !Self.dieselOnly.contains(metric)
        case .diesel: return !Self.gasolineOnly.contains(metric)
        }
    }
}

// MARK: - Skalen

/// Instrumentenskalen und Shift-Light eines Fahrzeugs, immer in Basiseinheiten.
struct VehicleScales: Codable, Hashable, Sendable {
    var boostMinBar = -1.0
    var boostMaxBar = 2.0
    var oilPressureMaxBar = 7.0
    var rpmMax = 8_000.0
    var shiftLightStartRpm = 3_100.0
    var shiftLightRedlineRpm = 6_200.0
    var shiftLightBoostMaxBar = 1.35
    var railPressureMaxBar = 2_200.0
    var oilTempMinC = 40.0
    var oilTempMaxC = 160.0
    var coolantTempMinC = 40.0
    var coolantTempMaxC = 130.0
    var transmissionTempMinC = 40.0
    var transmissionTempMaxC = 160.0
    var intakeTempMinC = 0.0
    var intakeTempMaxC = 80.0
    var voltageMin = 10.0
    var voltageMax = 16.0
    var speedMax = 300.0

    init() {}

    private enum CodingKeys: String, CodingKey {
        case boostMinBar, boostMaxBar, oilPressureMaxBar, rpmMax
        case shiftLightStartRpm, shiftLightRedlineRpm, shiftLightBoostMaxBar, railPressureMaxBar
        case oilTempMinC, oilTempMaxC, coolantTempMinC, coolantTempMaxC
        case transmissionTempMinC, transmissionTempMaxC, intakeTempMinC, intakeTempMaxC
        case voltageMin, voltageMax, speedMax
    }

    init(from decoder: any Decoder) throws {
        self.init()
        let container = try decoder.container(keyedBy: CodingKeys.self)
        func read(_ key: CodingKeys, _ fallback: Double) -> Double {
            (try? container.decode(Double.self, forKey: key)) ?? fallback
        }
        boostMinBar = read(.boostMinBar, boostMinBar)
        boostMaxBar = read(.boostMaxBar, boostMaxBar)
        oilPressureMaxBar = read(.oilPressureMaxBar, oilPressureMaxBar)
        rpmMax = read(.rpmMax, rpmMax)
        shiftLightStartRpm = read(.shiftLightStartRpm, shiftLightStartRpm)
        shiftLightRedlineRpm = read(.shiftLightRedlineRpm, shiftLightRedlineRpm)
        shiftLightBoostMaxBar = read(.shiftLightBoostMaxBar, shiftLightBoostMaxBar)
        railPressureMaxBar = read(.railPressureMaxBar, railPressureMaxBar)
        oilTempMinC = read(.oilTempMinC, oilTempMinC)
        oilTempMaxC = read(.oilTempMaxC, oilTempMaxC)
        coolantTempMinC = read(.coolantTempMinC, coolantTempMinC)
        coolantTempMaxC = read(.coolantTempMaxC, coolantTempMaxC)
        transmissionTempMinC = read(.transmissionTempMinC, transmissionTempMinC)
        transmissionTempMaxC = read(.transmissionTempMaxC, transmissionTempMaxC)
        intakeTempMinC = read(.intakeTempMinC, intakeTempMinC)
        intakeTempMaxC = read(.intakeTempMaxC, intakeTempMaxC)
        voltageMin = read(.voltageMin, voltageMin)
        voltageMax = read(.voltageMax, voltageMax)
        speedMax = read(.speedMax, speedMax)
    }

    /// Sorgt dafür, dass jede Skala eine sinnvolle Breite hat.
    func sanitized() -> VehicleScales {
        var result = self
        func clamp(_ value: Double, _ range: ClosedRange<Double>) -> Double {
            value.isFinite ? min(max(value, range.lowerBound), range.upperBound) : range.lowerBound
        }
        func pair(_ lower: inout Double, _ upper: inout Double, _ range: ClosedRange<Double>, width: Double) {
            lower = clamp(lower, range.lowerBound...(range.upperBound - width))
            upper = clamp(upper, (lower + width)...range.upperBound)
        }
        pair(&result.boostMinBar, &result.boostMaxBar, -2...8, width: 0.5)
        result.oilPressureMaxBar = clamp(oilPressureMaxBar, 1...20)
        result.rpmMax = clamp(rpmMax, 2_000...14_000)
        pair(&result.shiftLightStartRpm, &result.shiftLightRedlineRpm, 500...14_000, width: 100)
        result.shiftLightBoostMaxBar = clamp(shiftLightBoostMaxBar, 0.1...8)
        result.railPressureMaxBar = clamp(railPressureMaxBar, 10...3_500)
        pair(&result.oilTempMinC, &result.oilTempMaxC, -40...250, width: 10)
        pair(&result.coolantTempMinC, &result.coolantTempMaxC, -40...250, width: 10)
        pair(&result.transmissionTempMinC, &result.transmissionTempMaxC, -40...250, width: 10)
        pair(&result.intakeTempMinC, &result.intakeTempMaxC, -40...250, width: 10)
        pair(&result.voltageMin, &result.voltageMax, 0...40, width: 1)
        result.speedMax = clamp(speedMax, 50...450)
        return result
    }
}

// MARK: - Warnschwellen

/// Warnschwellen eines Fahrzeugs. `nil` bedeutet: Dafür wird nie gewarnt.
struct VehicleLimits: Codable, Hashable, Sendable {
    var warmUpOilTempC: Double? = 70
    var oilTempCautionC: Double? = 125
    var oilTempCriticalC: Double? = 135
    var coolantTempCautionC: Double? = 108
    var coolantTempCriticalC: Double? = 115
    var transmissionTempCautionC: Double? = 110
    var transmissionTempCriticalC: Double? = 125
    var intakeTempCautionC: Double? = 60
    var intakeTempCriticalC: Double? = 75
    var boostWarningBar: Double? = 1.7
    var rpmWarningRpm: Double? = 6_800
    var oilPressureWarningEnabled = true
    var oilPressureWarningLowBar: Double? = 1.0
    var voltageLowRunningV: Double? = 12.0
    var voltageLowIdleV: Double? = 11.8
    var voltageHighV: Double? = 15.2

    init() {}

    private enum CodingKeys: String, CodingKey {
        case warmUpOilTempC, oilTempCautionC, oilTempCriticalC, coolantTempCautionC, coolantTempCriticalC
        case transmissionTempCautionC, transmissionTempCriticalC, intakeTempCautionC, intakeTempCriticalC
        case boostWarningBar, rpmWarningRpm, oilPressureWarningEnabled, oilPressureWarningLowBar
        case voltageLowRunningV, voltageLowIdleV, voltageHighV
    }

    /// Ein fehlender Eintrag erhält den Standard, ein ausdrückliches `null` bleibt "aus".
    init(from decoder: any Decoder) throws {
        self.init()
        let container = try decoder.container(keyedBy: CodingKeys.self)
        func read(_ key: CodingKeys, _ fallback: Double?) -> Double? {
            guard container.contains(key) else { return fallback }
            return try? container.decode(Double.self, forKey: key)
        }
        warmUpOilTempC = read(.warmUpOilTempC, warmUpOilTempC)
        oilTempCautionC = read(.oilTempCautionC, oilTempCautionC)
        oilTempCriticalC = read(.oilTempCriticalC, oilTempCriticalC)
        coolantTempCautionC = read(.coolantTempCautionC, coolantTempCautionC)
        coolantTempCriticalC = read(.coolantTempCriticalC, coolantTempCriticalC)
        transmissionTempCautionC = read(.transmissionTempCautionC, transmissionTempCautionC)
        transmissionTempCriticalC = read(.transmissionTempCriticalC, transmissionTempCriticalC)
        intakeTempCautionC = read(.intakeTempCautionC, intakeTempCautionC)
        intakeTempCriticalC = read(.intakeTempCriticalC, intakeTempCriticalC)
        boostWarningBar = read(.boostWarningBar, boostWarningBar)
        rpmWarningRpm = read(.rpmWarningRpm, rpmWarningRpm)
        oilPressureWarningEnabled = (try? container.decode(Bool.self, forKey: .oilPressureWarningEnabled)) ?? true
        oilPressureWarningLowBar = read(.oilPressureWarningLowBar, oilPressureWarningLowBar)
        voltageLowRunningV = read(.voltageLowRunningV, voltageLowRunningV)
        voltageLowIdleV = read(.voltageLowIdleV, voltageLowIdleV)
        voltageHighV = read(.voltageHighV, voltageHighV)
    }

    /// Schreibt auch `nil` als `null`, damit "aus" beim Laden erhalten bleibt.
    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(warmUpOilTempC, forKey: .warmUpOilTempC)
        try container.encode(oilTempCautionC, forKey: .oilTempCautionC)
        try container.encode(oilTempCriticalC, forKey: .oilTempCriticalC)
        try container.encode(coolantTempCautionC, forKey: .coolantTempCautionC)
        try container.encode(coolantTempCriticalC, forKey: .coolantTempCriticalC)
        try container.encode(transmissionTempCautionC, forKey: .transmissionTempCautionC)
        try container.encode(transmissionTempCriticalC, forKey: .transmissionTempCriticalC)
        try container.encode(intakeTempCautionC, forKey: .intakeTempCautionC)
        try container.encode(intakeTempCriticalC, forKey: .intakeTempCriticalC)
        try container.encode(boostWarningBar, forKey: .boostWarningBar)
        try container.encode(rpmWarningRpm, forKey: .rpmWarningRpm)
        try container.encode(oilPressureWarningEnabled, forKey: .oilPressureWarningEnabled)
        try container.encode(oilPressureWarningLowBar, forKey: .oilPressureWarningLowBar)
        try container.encode(voltageLowRunningV, forKey: .voltageLowRunningV)
        try container.encode(voltageLowIdleV, forKey: .voltageLowIdleV)
        try container.encode(voltageHighV, forKey: .voltageHighV)
    }
}

// MARK: - Fahrzeug-Profil

/// Ein Fahrzeug mit Skalen, Warnschwellen, Sonder-PIDs und optional eigenem Layout.
struct VehicleProfile: Codable, Identifiable, Sendable, Equatable {
    /// Höchstlänge des Kurznamens.
    static let shortNameLength = 12
    /// Feste Kennung des Gast-Modus. Er wird nie gespeichert.
    static let guestID = UUID(uuid: (0, 0, 0, 0, 0, 0, 0x40, 0, 0x80, 0, 0, 0, 0, 0, 0, 1))

    var id = UUID()
    var name = "Standard"
    /// Optionaler Kurzname für Cockpit und CarPlay-Kachel.
    var customShortName: String?
    var notes = ""
    var fuelType: FuelType = .gasoline
    /// Im Extra-Scanner gewählte Motorart, `nil` = noch nicht gewählt, dann gilt der Vorschlag.
    var scanEngineFilter: ScanEngineFilter?
    var linkedVIN: String?
    var linkedAdapterIdentifier: String?
    var resetPeaksOnSwitch = true

    var scales = VehicleScales()
    var limits = VehicleLimits()

    var ambientPressureFallbackBar = 1.013
    var preferCustomBoostPID = false
    var customPIDs: [CustomPIDDefinition] = []

    var usesOwnLayout = false
    /// Gilt nur, wenn `usesOwnLayout` an ist.
    var layout: MetricLayout?

    var useCustomAccent = false
    /// Gelten nur, wenn `useCustomAccent` an ist. Die globale Farbe bleibt unberührt.
    var accentThemeOverride: AccentTheme?
    var customAccentHexOverride: String?

    /// Eigene Akzentfarbe dieses Autos, `nil` = globale Farbe verwenden.
    var accentOverride: (theme: AccentTheme, customHex: String)? {
        guard useCustomAccent, let theme = accentThemeOverride else { return nil }
        return (theme, customAccentHexOverride ?? HexColor.defaultCustomHex)
    }

    /// Sendbare, eingeschaltete Sonder-PIDs.
    var activeCustomPIDs: [CustomPIDDefinition] {
        customPIDs.filter { $0.isEnabled && $0.validationError == nil }
    }

    static let defaultGearTolerancePercent = 12.0
    static let gearNumbers: ClosedRange<Int> = 1...8

    /// U/min pro km/h je Gang. Leer = noch nicht kalibriert, dann wird kein Gang geraten.
    var gearRatios: [Int: Double] = [:]
    /// Erlaubte Abweichung vom gespeicherten Verhältnis in Prozent.
    var gearTolerancePercent = VehicleProfile.defaultGearTolerancePercent

    init(name: String = "Standard") {
        self.name = name
    }

    /// Kurzname für Cockpit und Live Activity: der eigene, sonst der ganze Name,
    /// wenn er passt, sonst das erste Wort.
    var shortName: String {
        let own = (customShortName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !own.isEmpty { return String(own.prefix(Self.shortNameLength)) }
        if name.count <= Self.shortNameLength { return name }
        let first = name.split(whereSeparator: \.isWhitespace).first.map(String.init) ?? name
        return String(first.prefix(Self.shortNameLength))
    }

    /// FIN in Vergleichsform, `nil` wenn keine oder keine gültige hinterlegt ist.
    static func normalizedVIN(_ text: String?) -> String? {
        let cleaned = (text ?? "").uppercased().filter { !$0.isWhitespace }
        guard cleaned.count == 17, cleaned.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) else {
            return nil
        }
        return String(cleaned)
    }

    func sanitized() -> VehicleProfile {
        var result = self
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        result.name = trimmed.isEmpty ? tr(.vehicle) : String(trimmed.prefix(60))
        result.linkedVIN = Self.normalizedVIN(linkedVIN)
        let short = (customShortName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        result.customShortName = short.isEmpty ? nil : String(short.prefix(Self.shortNameLength))
        result.scales = scales.sanitized()
        result.ambientPressureFallbackBar = ambientPressureFallbackBar.isFinite
            ? min(max(ambientPressureFallbackBar, 0.5), 1.15)
            : 1.013
        result.gearRatios = gearRatios.filter { gear, ratio in
            Self.gearNumbers.contains(gear) && ratio.isFinite && (5...500).contains(ratio)
        }
        result.gearTolerancePercent = gearTolerancePercent.isFinite
            ? min(max(gearTolerancePercent, 3), 30)
            : Self.defaultGearTolerancePercent
        return result
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, notes, fuelType, linkedVIN, linkedAdapterIdentifier, resetPeaksOnSwitch
        case scales, limits, ambientPressureFallbackBar, preferCustomBoostPID, customPIDs
        case usesOwnLayout, layout, gearRatios, gearTolerancePercent
        case useCustomAccent, accentThemeOverride, customAccentHexOverride
        case customShortName = "shortName"
        case scanEngineFilter
    }

    /// Fehlende Einträge erhalten den Standard. Nur der Name ist Pflicht, damit
    /// beliebige JSON-Dateien nicht als Profil durchgehen.
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(name: try container.decode(String.self, forKey: .name))
        id = (try? container.decode(UUID.self, forKey: .id)) ?? id
        customShortName = try? container.decodeIfPresent(String.self, forKey: .customShortName)
        notes = (try? container.decode(String.self, forKey: .notes)) ?? ""
        fuelType = (try? container.decode(FuelType.self, forKey: .fuelType)) ?? .other
        scanEngineFilter = try? container.decodeIfPresent(ScanEngineFilter.self, forKey: .scanEngineFilter)
        linkedVIN = try? container.decode(String.self, forKey: .linkedVIN)
        linkedAdapterIdentifier = try? container.decode(String.self, forKey: .linkedAdapterIdentifier)
        resetPeaksOnSwitch = (try? container.decode(Bool.self, forKey: .resetPeaksOnSwitch)) ?? true
        scales = (try? container.decode(VehicleScales.self, forKey: .scales)) ?? VehicleScales()
        limits = (try? container.decode(VehicleLimits.self, forKey: .limits)) ?? VehicleLimits()
        ambientPressureFallbackBar = (try? container.decode(Double.self, forKey: .ambientPressureFallbackBar))
            ?? 1.013
        preferCustomBoostPID = (try? container.decode(Bool.self, forKey: .preferCustomBoostPID)) ?? false
        customPIDs = (try? container.decode([CustomPIDDefinition].self, forKey: .customPIDs)) ?? []
        usesOwnLayout = (try? container.decode(Bool.self, forKey: .usesOwnLayout)) ?? false
        layout = try? container.decode(MetricLayout.self, forKey: .layout)
        useCustomAccent = (try? container.decodeIfPresent(Bool.self, forKey: .useCustomAccent)) ?? false
        let storedHex = (try? container.decodeIfPresent(String.self, forKey: .customAccentHexOverride))
            .flatMap { HexColor($0)?.hex }
        customAccentHexOverride = storedHex
        // Frühere Presets werden wie bei der globalen Farbe zur eigenen Farbe.
        if let raw = try? container.decodeIfPresent(String.self, forKey: .accentThemeOverride) {
            let accent = AccentTheme.migrated(rawValue: raw, customHex: storedHex)
            accentThemeOverride = accent.theme
            customAccentHexOverride = accent.customHex
        }
        gearRatios = (try? container.decodeIfPresent([Int: Double].self, forKey: .gearRatios)) ?? [:]
        gearTolerancePercent = (try? container.decodeIfPresent(Double.self, forKey: .gearTolerancePercent))
            ?? Self.defaultGearTolerancePercent
    }
}

// MARK: - Vorlagen

enum VehicleTemplate: String, CaseIterable, Identifiable, Sendable {
    case everyday
    case sportyPetrol
    case dieselSUV
    case track

    var id: String { rawValue }

    var title: String {
        switch self {
        case .everyday: return tr(.templateEveryday)
        case .sportyPetrol: return tr(.templateSporty)
        case .dieselSUV: return tr(.templateDiesel)
        case .track: return tr(.templateTrack)
        }
    }

    private static var disclaimer: String { tr(.templateDisclaimer) }

    func makeProfile() -> VehicleProfile {
        var profile = VehicleProfile(name: title)
        profile.notes = Self.disclaimer
        switch self {
        case .everyday:
            profile.name = tr(.nameEveryday)
            profile.apply(boostMax: 1.5, boostShift: 1.2, boostWarn: 1.4)
            profile.apply(rpmMax: 6_500, start: 4_000, redline: 6_000, warn: 6_300)
        case .sportyPetrol:
            profile.name = tr(.nameSporty)
            profile.apply(boostMax: 2.0, boostShift: 1.6, boostWarn: 1.8)
            profile.apply(rpmMax: 7_200, start: 4_200, redline: 6_700, warn: 6_900)
            profile.useLayout(
                visible: [.boost, .rpm, .oilTemp, .coolantTemp, .intakeTemp, .voltage],
                carPlay: [.boost, .rpm, .coolantTemp, .intakeTemp]
            )
        case .dieselSUV:
            profile.name = "Diesel SUV 3.0"
            profile.fuelType = .diesel
            profile.apply(boostMax: 2.2, boostShift: 1.8, boostWarn: 2.0)
            profile.apply(rpmMax: 5_000, start: 2_800, redline: 4_400, warn: 4_600)
            profile.scales.railPressureMaxBar = 2_000
            profile.useLayout(
                visible: [.boost, .rpm, .railPressure, .coolantTemp, .intakeTemp, .engineLoad, .voltage],
                carPlay: [.boost, .rpm, .railPressure, .coolantTemp]
            )
        case .track:
            profile.name = "Tracktool"
            profile.apply(boostMax: 3.0, boostShift: 2.4, boostWarn: 2.7)
            profile.apply(rpmMax: 8_200, start: 5_000, redline: 7_800, warn: 8_000)
            profile.preferCustomBoostPID = true
            profile.notes = Self.disclaimer + " " + tr(.templateTrackNote)
        }
        return profile
    }
}

private extension VehicleProfile {
    mutating func apply(boostMax: Double, boostShift: Double, boostWarn: Double) {
        scales.boostMaxBar = boostMax
        scales.shiftLightBoostMaxBar = boostShift
        limits.boostWarningBar = boostWarn
    }

    mutating func apply(rpmMax: Double, start: Double, redline: Double, warn: Double) {
        scales.rpmMax = rpmMax
        scales.shiftLightStartRpm = start
        scales.shiftLightRedlineRpm = redline
        limits.rpmWarningRpm = warn
    }

    mutating func useLayout(visible: [TelemetryMetric], carPlay: [TelemetryMetric]) {
        usesOwnLayout = true
        layout = MetricLayout(visible: visible, carPlay: carPlay)
    }
}

// MARK: - Instrumentenskalen

extension VehicleProfile {
    /// Grenzen der Skala in der Basiseinheit.
    func range(for metric: TelemetryMetric) -> ClosedRange<Double> {
        let s = scales.sanitized()
        switch metric {
        case .boost: return s.boostMinBar...s.boostMaxBar
        case .oilPressure: return 0...s.oilPressureMaxBar
        case .oilTemp: return s.oilTempMinC...s.oilTempMaxC
        case .coolantTemp: return s.coolantTempMinC...s.coolantTempMaxC
        case .rpm: return 0...s.rpmMax
        case .intakeTemp: return s.intakeTempMinC...s.intakeTempMaxC
        case .voltage: return s.voltageMin...s.voltageMax
        case .speed: return 0...s.speedMax
        case .engineLoad: return 0...100
        case .railPressure: return 0...s.railPressureMaxBar
        case .transmissionTemp: return s.transmissionTempMinC...s.transmissionTempMaxC
        case .gear, .massAirFlow, .throttlePosition, .timingAdvance, .ambientTemp,
             .shortFuelTrim, .longFuelTrim, .runTime, .fuelLevel, .catalystTemp,
             .moduleVoltage, .commandedLambda, .fuelRate, .demandTorque, .actualTorque,
             .dpfSootMass, .dpfLoadPercent, .dpfDiffPressure, .dpfTemp, .dpfRegenDistance,
             .dpfRegenTime, .dpfRegenActive, .exhaustGasTemp1, .exhaustGasTemp2,
             .lambdaActual1, .lambdaActual2, .knockRetard, .misfireCount:
            return metric.valueRange
        }
    }

    /// Skala in der angezeigten Einheit. Unveränderte Bereiche behalten die
    /// gewohnte Teilung.
    func scale(for metric: TelemetryMetric, settings: DisplaySettings) -> MetricScale {
        let range = range(for: metric)
        let spec = metric.spec
        if range.lowerBound == spec.scale.minimum, range.upperBound == spec.scale.maximum {
            return settings.scale(for: metric)
        }
        var lower = settings.converted(range.lowerBound, for: metric)
        var upper = settings.converted(range.upperBound, for: metric)
        let isConverted = lower != range.lowerBound || upper != range.upperBound
        let step = Self.niceStep((upper - lower) / 8)
        if isConverted {
            // Umgerechnete Grenzen auf glatte Zahlen aufweiten.
            lower = (lower / step).rounded(.down) * step
            upper = (upper / step).rounded(.up) * step
        }
        return MetricScale(lower, upper, step: step, minor: 5)
    }

    /// Kleinste "runde" Schrittweite, die mindestens so groß wie `raw` ist.
    private static func niceStep(_ raw: Double) -> Double {
        guard raw.isFinite, raw > 0 else { return 1 }
        let magnitude = pow(10.0, floor(log10(raw)))
        let factors: [Double] = [1, 2, 2.5, 5, 10]
        let factor = factors.first { $0 * magnitude >= raw - magnitude * 1e-9 } ?? 10
        return factor * magnitude
    }
}
