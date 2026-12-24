import Foundation

// MARK: - Standard-PIDs

/// Die von BoostMonitor genutzten Sensoren nach SAE J1979 (Modus 01).
enum StandardPID: UInt8, CaseIterable, Sendable {
    case coolantTemperature = 0x05
    case engineLoad = 0x04
    case manifoldPressure = 0x0B
    case engineRPM = 0x0C
    case vehicleSpeed = 0x0D
    case intakeAirTemperature = 0x0F
    case fuelRailPressure = 0x23
    case ambientPressure = 0x33
    case controlModuleVoltage = 0x42
    case oilTemperature = 0x5C
    case timingAdvance = 0x0E
    case massAirFlow = 0x10
    case throttlePosition = 0x11
    case ambientAirTemperature = 0x46
    case shortTermFuelTrim = 0x06
    case longTermFuelTrim = 0x07
    case runTimeSinceStart = 0x1F
    case fuelTankLevel = 0x2F
    case catalystTemperature = 0x3C
    case commandedEquivalenceRatio = 0x44
    case engineFuelRate = 0x5E
    case driverDemandTorque = 0x61
    case actualEngineTorque = 0x62

    /// Befehl für den Adapter, zum Beispiel "010B".
    var request: String {
        String(format: "01%02X", Int(rawValue))
    }

    var byteCount: Int {
        switch self {
        case .engineRPM, .controlModuleVoltage, .fuelRailPressure, .massAirFlow,
             .runTimeSinceStart, .catalystTemperature, .commandedEquivalenceRatio, .engineFuelRate:
            return 2
        case .coolantTemperature, .manifoldPressure, .intakeAirTemperature,
             .ambientPressure, .oilTemperature, .engineLoad, .vehicleSpeed,
             .timingAdvance, .throttlePosition, .ambientAirTemperature,
             .shortTermFuelTrim, .longTermFuelTrim, .fuelTankLevel,
             .driverDemandTorque, .actualEngineTorque:
            return 1
        }
    }

    /// Rechnet die Datenbytes in kPa, °C, U/min, km/h, %, bar (Raildruck) oder Volt um. Liefert `nil`, wenn
    /// Bytes fehlen oder der Rohwert für "kein Sensor vorhanden" steht.
    func decode(_ bytes: [UInt8]) -> Double? {
        guard bytes.count >= byteCount, let first = bytes.first else { return nil }
        let a = Double(first)

        switch self {
        case .coolantTemperature, .intakeAirTemperature, .oilTemperature, .ambientAirTemperature:
            // 0x00 (-40 °C) und 0xFF (215 °C) melden Steuergeräte ohne echten Sensor.
            guard first != 0x00, first != 0xFF else { return nil }
            return a - 40
        case .manifoldPressure:
            return first == 0 ? nil : a
        case .vehicleSpeed:
            return a
        case .engineLoad, .throttlePosition:
            return a * 100 / 255
        case .timingAdvance:
            return a / 2 - 64
        case .massAirFlow:
            let raw = a * 256 + Double(bytes[1])
            return raw >= 65_535 ? nil : raw / 100
        case .fuelRailPressure:
            // Rohwert × 10 kPa, das sind Rohwert × 0,1 bar.
            let raw = a * 256 + Double(bytes[1])
            return raw >= 65_535 ? nil : raw * 0.1
        case .ambientPressure:
            return (50...115).contains(a) ? a : nil
        case .engineRPM:
            let raw = a * 256 + Double(bytes[1])
            return raw >= 65_535 ? nil : raw / 4
        case .controlModuleVoltage:
            let volts = (a * 256 + Double(bytes[1])) / 1_000
            return OBD2HexParser.plausibleVoltage.contains(volts) ? volts : nil
        case .shortTermFuelTrim, .longTermFuelTrim:
            return (a - 128) * 100 / 128
        case .runTimeSinceStart:
            return a * 256 + Double(bytes[1])
        case .fuelTankLevel:
            return a * 100 / 255
        case .catalystTemperature:
            let raw = a * 256 + Double(bytes[1])
            return raw >= 65_535 ? nil : raw / 10 - 40
        case .commandedEquivalenceRatio:
            let raw = a * 256 + Double(bytes[1])
            return raw >= 65_535 ? nil : raw / 32_768
        case .engineFuelRate:
            let raw = a * 256 + Double(bytes[1])
            return raw >= 65_535 ? nil : raw / 20
        case .driverDemandTorque, .actualEngineTorque:
            return a - 125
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

    // MARK: Fahrgestellnummer

    /// Abfrage der FIN (Modus 09, PID 02).
    static let vinRequest = "0902"

    /// Liest die FIN aus der Antwort auf `0902`. Unterstützt ISO-TP-Mehrzeiler
    /// (CAN) und einzeln nummerierte Nachrichten (ältere Protokolle). Liefert
    /// `nil` bei `NO DATA` oder wenn keine genau 17 Zeichen lange FIN vorliegt.
    static func vehicleIdentificationNumber(_ raw: String) -> String? {
        guard case .data(let payloads) = response(raw, to: vinRequest) else { return nil }

        // CAN: eine lange Nachricht je Steuergerät, das erste Byte ist die Anzahl.
        for payload in payloads where payload.count >= 18 {
            if let vin = vinText(Array(payload.dropFirst())) { return vin }
        }

        // Ältere Protokolle: mehrere Nachrichten, das erste Byte ist die laufende Nummer.
        var parts: [UInt8: [UInt8]] = [:]
        for payload in payloads where payload.count > 1 && payload.count < 18 {
            guard let index = payload.first, parts[index] == nil else { continue }
            parts[index] = Array(payload.dropFirst())
        }
        return vinText(parts.keys.sorted().flatMap { parts[$0] ?? [] })
    }

    /// Entfernt Füllbytes und verlangt genau 17 Buchstaben oder Ziffern.
    private static func vinText(_ bytes: [UInt8]) -> String? {
        let characters = bytes.filter { byte in
            (0x30...0x39).contains(byte) || (0x41...0x5A).contains(byte) || (0x61...0x7A).contains(byte)
        }
        guard characters.count == 17 else { return nil }
        return String(decoding: characters, as: UTF8.self).uppercased()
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

// MARK: - Diagnose (nur lesend)

/// Inhalt von PID 0101.
struct MonitorStatus: Equatable, Sendable {
    /// Motorkontrollleuchte (MIL) an.
    let isMalfunctionLampOn: Bool
    /// Anzahl gespeicherter emissionsrelevanter Fehlercodes.
    let storedCodeCount: Int
    /// Prüfbereitschaft (Readiness). Leer, wenn das Fahrzeug keine meldet.
    var readiness: [ReadinessMonitor] = []
    /// Byte B Bit 3: Selbstzünder (Diesel).
    var isCompressionIgnition = false
}

/// Ein vom Fahrzeug unterstützter Readiness-Monitor.
struct ReadinessMonitor: Equatable, Identifiable, Sendable {
    let name: String
    /// `false` = Prüfung noch offen.
    let isReady: Bool

    var id: String { name }
}

extension OBD2HexParser {
    /// Mehrere Steuergeräte: Leuchte an, sobald eines sie meldet, Anzahlen werden addiert.
    static func monitorStatus(in payloads: [[UInt8]]) -> MonitorStatus? {
        let statusBytes = payloads.compactMap(\.first)
        guard !statusBytes.isEmpty else { return nil }
        return MonitorStatus(
            isMalfunctionLampOn: statusBytes.contains { $0 & 0x80 != 0 },
            storedCodeCount: statusBytes.reduce(0) { $0 + Int($1 & 0x7F) },
            readiness: readiness(in: payloads),
            isCompressionIgnition: payloads.first { $0.count >= 4 }.map { $0[1] & 0x08 != 0 } ?? false
        )
    }

    /// Readiness nach SAE J1979 aus den Bytes B, C und D. Ein Monitor gilt als bereit,
    /// wenn ihn jedes Steuergerät, das ihn unterstützt, als abgeschlossen meldet.
    static func readiness(in payloads: [[UInt8]]) -> [ReadinessMonitor] {
        // `nil` = Bit reserviert.
        let spark: [String?] = [
            "Katalysator", "Katalysator-Heizung", "Tankentlüftung (EVAP)", "Sekundärluft",
            "Klimakältemittel / Partikelfilter", "Lambdasonde", "Lambdasonden-Heizung", "AGR / Ventiltrieb"
        ]
        let diesel: [String?] = [
            "NMHC-Katalysator", "NOx-Nachbehandlung (SCR)", nil, "Ladedruckregelung",
            nil, "Abgassensoren", "Partikelfilter", "AGR / Ventiltrieb"
        ]
        let continuous = ["Zündaussetzer", "Kraftstoffsystem", "Komponenten"]

        var order: [String] = []
        var ready: [String: Bool] = [:]
        func record(_ name: String, _ isReady: Bool) {
            if let previous = ready[name] {
                ready[name] = previous && isReady
            } else {
                order.append(name)
                ready[name] = isReady
            }
        }

        for payload in payloads where payload.count >= 4 {
            let b = payload[1]
            let c = payload[2]
            let d = payload[3]
            for (bit, name) in continuous.enumerated() where b & (1 << UInt8(bit)) != 0 {
                record(name, b & (0x10 << UInt8(bit)) == 0)
            }
            let names = b & 0x08 != 0 ? diesel : spark
            for (bit, name) in names.enumerated() where c & (1 << UInt8(bit)) != 0 {
                if let name {
                    record(name, d & (1 << UInt8(bit)) == 0)
                }
            }
        }
        return order.map { ReadinessMonitor(name: $0, isReady: ready[$0] ?? false) }
    }

    /// Kilometerstand aus PID 0121 oder 0131: 256 × A + B.
    static func distanceKilometers(in payloads: [[UInt8]]) -> Int? {
        payloads.compactMap { payload -> Int? in
            guard payload.count >= 2 else { return nil }
            return Int(payload[0]) * 256 + Int(payload[1])
        }.max()
    }

    /// Fehlercodes aus den Antworten auf Modus 03 oder 07 (ohne das führende 43 bzw. 47).
    /// Auf CAN steht vor den Codes ihre Anzahl, ältere Protokolle senden direkt Codepaare.
    static func troubleCodes(in payloads: [[UInt8]], isCAN: Bool) -> [String] {
        var result: [String] = []
        for payload in payloads {
            var bytes = payload[...]
            var limit = Int.max
            if isCAN {
                guard let count = bytes.first else { continue }
                limit = Int(count)
                bytes = bytes.dropFirst()
            }
            let values = Array(bytes)
            var taken = 0
            var index = 0
            while index + 1 < values.count, taken < limit {
                let high = values[index]
                let low = values[index + 1]
                index += 2
                // 00 00 sind Füllbytes.
                if high == 0, low == 0 { continue }
                taken += 1
                let code = troubleCode(high, low)
                if !result.contains(code) {
                    result.append(code)
                }
            }
        }
        return result
    }

    /// Zwei Bytes nach SAE J2012, zum Beispiel 0x01 0x71 = "P0171".
    static func troubleCode(_ high: UInt8, _ low: UInt8) -> String {
        let letter: String
        switch high >> 6 {
        case 0: letter = "P"
        case 1: letter = "C"
        case 2: letter = "B"
        default: letter = "U"
        }
        return letter + String(format: "%X%X%02X", Int((high >> 4) & 0x03), Int(high & 0x0F), Int(low))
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
