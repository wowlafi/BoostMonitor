import Foundation

// MARK: - Standard-PIDs

/// Die von BoostMonitor genutzten Sensoren nach SAE J1979 (Modus 01).
enum StandardPID: UInt8, CaseIterable, Sendable {
    case coolantTemperature = 0x05
    case manifoldPressure = 0x0B
    case engineRPM = 0x0C
    case intakeAirTemperature = 0x0F
    case ambientPressure = 0x33
    case controlModuleVoltage = 0x42
    case oilTemperature = 0x5C

    /// Befehl für den Adapter, zum Beispiel "010B".
    var request: String {
        String(format: "01%02X", Int(rawValue))
    }

    var byteCount: Int {
        switch self {
        case .engineRPM, .controlModuleVoltage: return 2
        case .coolantTemperature, .manifoldPressure, .intakeAirTemperature,
             .ambientPressure, .oilTemperature: return 1
        }
    }

    /// Rechnet die Datenbytes in kPa, °C, U/min oder Volt um. Liefert `nil`, wenn
    /// Bytes fehlen oder der Rohwert für "kein Sensor vorhanden" steht.
    func decode(_ bytes: [UInt8]) -> Double? {
        guard bytes.count >= byteCount, let first = bytes.first else { return nil }
        let a = Double(first)

        switch self {
        case .coolantTemperature, .intakeAirTemperature, .oilTemperature:
            // 0x00 (-40 °C) und 0xFF (215 °C) melden Steuergeräte ohne echten Sensor.
            guard first != 0x00, first != 0xFF else { return nil }
            return a - 40
        case .manifoldPressure:
            return first == 0 ? nil : a
        case .ambientPressure:
            return (50...115).contains(a) ? a : nil
        case .engineRPM:
            let raw = a * 256 + Double(bytes[1])
            return raw >= 65_535 ? nil : raw / 4
        case .controlModuleVoltage:
            let volts = (a * 256 + Double(bytes[1])) / 1_000
            return OBD2HexParser.plausibleVoltage.contains(volts) ? volts : nil
        }
    }
}

// MARK: - Antwort des Adapters

/// Bereinigte Antwort auf einen einzelnen Befehl.
enum OBD2Response: Equatable, Sendable {
    /// Datenbytes hinter Modus und PID, ein Eintrag je antwortendem Steuergerät.
    case data([[UInt8]])
    /// Das Auto kennt den Wert nicht oder antwortet nicht (`NO DATA`).
    case noData
    /// Der Adapter kennt den Befehl nicht (`?`).
    case unknownCommand
    /// Das Steuergerät hat die Anfrage abgelehnt (`7F`).
    case rejected
    /// Bus- oder Adapterfehler, zum Beispiel `UNABLE TO CONNECT`.
    case failure(String)
    /// Leer oder die Antwort auf einen anderen Befehl.
    case unrelated
}

// MARK: - Parser

/// Wertet die Textantworten von ELM327-Adaptern aus. Alle Funktionen sind
/// zustandslos und liefern bei unbrauchbaren Eingaben `nil` oder leere Ergebnisse.
enum OBD2HexParser {
    /// Deckt 12-V- und 24-V-Bordnetze ab.
    static let plausibleVoltage: ClosedRange<Double> = 6...32

    private static let failureTexts = [
        "UNABLE TO CONNECT", "BUS INIT: ERROR", "BUS INIT: ...ERROR", "CAN ERROR", "BUS ERROR",
        "BUS BUSY", "FB ERROR", "DATA ERROR", "RX ERROR", "BUFFER FULL", "STOPPED",
        "LV RESET", "LP ALERT", "ACT ALERT", "ERR"
    ]

    // MARK: Bereinigung

    /// Zerlegt eine Rohantwort in Zeilen ohne Prompt, Echo, Leerzeichen und
    /// Statusmeldungen wie `SEARCHING...`.
    static func cleanedLines(_ raw: String, command: String) -> [String] {
        let echo = compact(command)
        return raw
            .uppercased()
            .replacingOccurrences(of: "\0", with: "")
            .replacingOccurrences(of: ">", with: "\r")
            .replacingOccurrences(of: "SEARCHING", with: "\r")
            .components(separatedBy: .newlines)
            .map { line in
                var text = compact(line)
                // Alte Protokolle stellen "BUS INIT: ...OK" vor die Daten.
                if text.hasPrefix("BUSINIT") {
                    text = text.range(of: "OK").map { String(text[$0.upperBound...]) } ?? text
                }
                while text.hasPrefix(".") {
                    text.removeFirst()
                }
                return text
            }
            .filter { !$0.isEmpty && $0 != echo }
    }

    private static func compact(_ text: String) -> String {
        String(text.uppercased().filter { !$0.isWhitespace })
    }

    // MARK: Datenantworten

    /// Wertet die Antwort auf eine Datenabfrage wie "010C" oder "22F40B" aus.
    static func response(_ raw: String, to request: String) -> OBD2Response {
        let lines = cleanedLines(raw, command: request)
        guard !lines.isEmpty, let requestBytes = bytes(fromHex: compact(request)),
              let mode = requestBytes.first, mode < 0xC0 else {
            return .unrelated
        }

        let prefix = [mode + 0x40] + requestBytes.dropFirst()
        let payloads = messages(in: lines).compactMap { payload(in: $0, prefix: prefix) }
        // Verwertbare Daten gewinnen, auch wenn ein zweites Steuergerät `NO DATA` meldet.
        if !payloads.isEmpty { return .data(payloads) }

        let text = lines.joined()
        if text.contains("NODATA") { return .noData }
        if let failure = failureTexts.first(where: { text.contains(compact($0)) }) {
            return .failure(failure)
        }
        if lines.contains(where: { $0.hasPrefix("7F") }) { return .rejected }
        if lines.contains("?") { return .unknownCommand }
        return .unrelated
    }

    /// Erkennt verspätete Fahrzeugdaten, die nicht zu einem AT-Befehl gehören.
    static func containsVehicleData(_ raw: String) -> Bool {
        cleanedLines(raw, command: "").contains { line in
            guard let message = bytes(fromHex: line), message.count >= 3, let mode = message.first else {
                return false
            }
            return mode == 0x41 || mode == 0x62
        }
    }

    /// Setzt mehrzeilige CAN-Antworten ("014", "0:...", "1:...") zu einer
    /// Nachricht zusammen. Alle anderen Zeilen bleiben einzeln.
    private static func messages(in lines: [String]) -> [String] {
        var result: [String] = []
        var multiline = ""
        var announcedLength: Int?

        func finishMultiline() {
            guard !multiline.isEmpty else { return }
            if let length = announcedLength {
                multiline = String(multiline.prefix(length * 2))
            }
            result.append(multiline)
            multiline = ""
            announcedLength = nil
        }

        for line in lines {
            if let colon = line.firstIndex(of: ":"), line.distance(from: line.startIndex, to: colon) == 1 {
                if line.hasPrefix("0"), !multiline.isEmpty {
                    finishMultiline()
                }
                multiline += line[line.index(after: colon)...]
            } else if line.count == 3, let length = Int(line, radix: 16) {
                finishMultiline()
                announcedLength = length
            } else {
                result.append(line)
            }
        }
        finishMultiline()
        return result
    }

    /// Sucht die erwarteten Startbytes am Zeilenanfang oder hinter einem
    /// Protokollkopf, falls der Adapter `ATH0` nicht unterstützt.
    private static func payload(in message: String, prefix: [UInt8]) -> [UInt8]? {
        let expected = prefix.map { String(format: "%02X", Int($0)) }.joined()
        var headerLengths = [0]
        if message.hasPrefix("7") { headerLengths.append(5) }
        if message.hasPrefix("18DA") { headerLengths.append(10) }
        if message.hasPrefix("48") || message.hasPrefix("8") { headerLengths.append(6) }

        for length in headerLengths {
            let body = message.dropFirst(length)
            if body.hasPrefix(expected), let payload = bytes(fromHex: String(body.dropFirst(expected.count))) {
                return payload
            }
        }
        return nil
    }

    /// Wandelt "0BFF" in Bytes um. `nil`, sobald ein Zeichen kein Hex-Zeichen ist.
    static func bytes(fromHex text: String) -> [UInt8]? {
        let digits = text.map(\.hexDigitValue)
        guard digits.count.isMultiple(of: 2) else { return nil }

        var result: [UInt8] = []
        result.reserveCapacity(digits.count / 2)
        for index in stride(from: 0, to: digits.count, by: 2) {
            guard let high = digits[index], let low = digits[index + 1] else { return nil }
            result.append(UInt8(high * 16 + low))
        }
        return result
    }

    // MARK: Unterstützte PIDs

    /// Abfragen der Bitmasken für je 32 PIDs.
    static let supportMaskBases: [UInt8] = [0x00, 0x20, 0x40, 0x60]

    static func supportMaskRequest(base: UInt8) -> String {
        String(format: "01%02X", Int(base))
    }

    /// Wertet eine Bitmaske aus. Das höchste Bit steht für PID `base + 1`.
    /// Antworten mehrere Steuergeräte, werden ihre Masken vereinigt.
    static func supportedPIDs(in payloads: [[UInt8]], base: UInt8) -> Set<UInt8> {
        var result: Set<UInt8> = []
        for payload in payloads where payload.count >= 4 {
            for (byteIndex, byte) in payload.prefix(4).enumerated() {
                for bit in 0..<8 where byte & (0x80 >> UInt8(bit)) != 0 {
                    if let pid = UInt8(exactly: Int(base) + byteIndex * 8 + bit + 1) {
                        result.insert(pid)
                    }
                }
            }
        }
        return result
    }

    // MARK: Einzelwerte

    /// Erster verwertbarer Messwert aus den Antworten aller Steuergeräte.
    static func value(of pid: StandardPID, in payloads: [[UInt8]]) -> Double? {
        payloads.lazy.compactMap { pid.decode($0) }.first
    }

    /// Antwort auf `ATRV`, zum Beispiel "12.4V".
    static func adapterVoltage(_ raw: String) -> Double? {
        for line in cleanedLines(raw, command: "ATRV") {
            let number = line.hasSuffix("V") ? String(line.dropLast()) : line
            if number.contains("."), let volts = Double(number), plausibleVoltage.contains(volts) {
                return volts
            }
        }
        return nil
    }
}

// MARK: - Ladedruck

/// Relativer Ladedruck aus Saugrohr- und Umgebungsdruck.
struct BoostReading: Equatable, Sendable {
    /// Größter Wert, den PID 010B übertragen kann (absolut, in kPa).
    static let sensorLimit = 255.0

    /// Druck über Umgebung in bar, negativ bei Unterdruck.
    let pressure: Double
    /// `true`, wenn der wahre Druck höher sein kann als der angezeigte.
    let isAtSensorLimit: Bool

    init(manifoldKPa: Double, ambientBar: Double) {
        pressure = min(manifoldKPa, Self.sensorLimit) / 100 - ambientBar
        isAtSensorLimit = manifoldKPa >= Self.sensorLimit
    }
}

/// Erkennt Saugmotoren: Bei offener Drosselklappe und hoher Drehzahl liegt der
/// Saugrohrdruck dort nur auf Umgebungsniveau, ein Lader käme deutlich darüber.
struct AspirationDetector: Sendable {
    private static let requiredSamples = 15
    private var fullLoadSamples = 0
    private var hasSeenBoost = false

    var isLikelyNaturallyAspirated: Bool {
        !hasSeenBoost && fullLoadSamples >= Self.requiredSamples
    }

    mutating func add(boost: Double, rpm: Double) {
        if boost > 0.12 {
            hasSeenBoost = true
        } else if rpm >= 3_500, boost > -0.08 {
            fullLoadSamples += 1
        }
    }
}

// MARK: - Fahrzeug-Profile

/// Herstellerspezifische Abfrage, zum Beispiel Öldruck über Modus 22.
///
/// Messwert = Rohwert × `factor` + `offset`, in bar, °C, U/min oder Volt.
struct CustomPIDDefinition: Codable, Hashable, Identifiable, Sendable {
    var id = UUID()
    var name: String
    var metric: TelemetryMetric
    /// Vollständige Abfrage als Hex-Text: Modus und PID, zum Beispiel "22F40B".
    var request: String
    /// Position des ersten Datenbytes hinter Modus und PID.
    var firstByte = 0
    var byteCount = 1
    var isSigned = false
    var factor: Double
    var offset: Double = 0
    /// Werte außerhalb dieses Bereichs werden verworfen.
    var minimum: Double
    var maximum: Double
    /// Nur Ladedruck: Der Sensor misst absolut, der Umgebungsdruck wird abgezogen.
    var isAbsolutePressure = false

    func decode(_ bytes: [UInt8]) -> Double? {
        guard (1...4).contains(byteCount), firstByte >= 0,
              bytes.count >= byteCount, firstByte <= bytes.count - byteCount else {
            return nil
        }
        var raw = bytes[firstByte..<(firstByte + byteCount)].reduce(0.0) { $0 * 256 + Double($1) }
        let span = pow(256.0, Double(byteCount))
        if isSigned, raw >= span / 2 {
            raw -= span
        }
        let value = raw * factor + offset
        return value.isFinite && value >= minimum && value <= maximum ? value : nil
    }
}

/// Eigene Instrumentenskala eines Fahrzeugs, in der Basiseinheit.
struct ProfileScale: Codable, Hashable, Sendable {
    var minimum: Double
    var maximum: Double
    var majorStep: Double
    var minorDivisions: Int
}

/// Ein Fahrzeug mit Sonder-PIDs, Warnschwellen und Skalen.
///
/// Die Datenquelle fragt `customPIDs` bereits ab. `thresholds` und `scales` sind
/// für die Profilverwaltung vorgesehen, `nil` bzw. leer bedeutet App-Einstellung.
struct VehicleProfile: Codable, Hashable, Identifiable, Sendable {
    var id = UUID()
    var name: String
    var customPIDs: [CustomPIDDefinition] = []
    var thresholds: WarningThresholds?
    var scales: [TelemetryMetric: ProfileScale] = [:]

    /// Reines SAE-J1979-Profil. Öldruck ist dort nicht genormt und bleibt `nil`.
    static let standard = VehicleProfile(name: "Standard (SAE J1979)")
}
