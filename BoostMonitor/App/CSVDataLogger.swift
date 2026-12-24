import Foundation
import Observation

// MARK: - CSV-Format

/// Aufbau der Log-Dateien: Semikolon als Trenner und Dezimalkomma, damit ein
/// deutsches Excel die Datei per Doppelklick richtig öffnet.
enum CSVLogFormat {
    static let separator = ";"

    private static let columns: [(header: String, metric: TelemetryMetric, digits: Int)] = [
        ("rpm", .rpm, 0),
        ("boost_bar", .boost, 3),
        ("speed_kmh", .speed, 0),
        ("oil_temp_C", .oilTemp, 1),
        ("coolant_temp_C", .coolantTemp, 1),
        ("intake_temp_C", .intakeTemp, 1),
        ("transmission_temp_C", .transmissionTemp, 1),
        ("oil_pressure_bar", .oilPressure, 2),
        ("voltage_V", .voltage, 2),
        ("engine_load_pct", .engineLoad, 1),
        ("rail_pressure_bar", .railPressure, 1),
        ("maf_g_s", .massAirFlow, 2),
        ("throttle_pct", .throttlePosition, 1),
        ("timing_deg", .timingAdvance, 1),
        ("ambient_temp_C", .ambientTemp, 1)
    ]

    static var header: String {
        (["timestamp_iso8601", "elapsed_s", "profile", "source", "gear"] + columns.map(\.header))
            .joined(separator: separator)
    }

    static func row(
        data: CarTelemetryData,
        elapsed: TimeInterval,
        profile: String,
        isSimulated: Bool,
        timestamp: String
    ) -> String {
        var fields = [
            timestamp,
            number(elapsed, digits: 2),
            escaped(profile),
            isSimulated ? "simulation" : "obd2",
            data.gear.map(TelemetryMetric.gearText) ?? ""
        ]
        // Fehlende Werte bleiben leer, niemals 0.
        fields += columns.map { column in
            data[column.metric].map { number($0, digits: column.digits) } ?? ""
        }
        return fields.joined(separator: separator)
    }

    static func number(_ value: Double, digits: Int) -> String {
        guard value.isFinite else { return "" }
        return String(format: "%.\(digits)f", value).replacingOccurrences(of: ".", with: ",")
    }

    static func escaped(_ text: String) -> String {
        let cleaned = text
            .replacingOccurrences(of: "\r", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
        guard cleaned.contains(separator) || cleaned.contains("\"") else { return cleaned }
        return "\"" + cleaned.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    /// Zerlegt eine Zeile wieder in Felder, mit Anführungszeichen.
    static func fields(of line: String) -> [String] {
        var result: [String] = []
        var field = ""
        var isQuoted = false
        for character in line {
            if character == "\"" {
                isQuoted.toggle()
            } else if character == ";", !isQuoted {
                result.append(field)
                field = ""
            } else {
                field.append(character)
            }
        }
        result.append(field)
        return result
    }
}

// MARK: - Log-Eintrag

/// Eine gespeicherte Aufzeichnung für die Liste.
struct CSVLogFile: Identifiable, Hashable, Sendable {
    let url: URL
    let date: Date
    let profile: String
    let duration: TimeInterval
    let size: Int

    var id: URL { url }
}

// MARK: - Datenlogger

/// Schreibt Live-Messwerte in CSV-Dateien unter `Documents/Logs`.
@MainActor
@Observable
final class CSVDataLogger {
    private static let flushInterval: TimeInterval = 1

    private(set) var isRecording = false
    private(set) var startDate: Date?
    private(set) var rowCount = 0
    private(set) var files: [CSVLogFile] = []
    private(set) var errorMessage: String?

    @ObservationIgnored private var handle: FileHandle?
    @ObservationIgnored private var fileURL: URL?
    @ObservationIgnored private var buffer = ""
    @ObservationIgnored private var lastFlush = Date.distantPast
    @ObservationIgnored private let timestampFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        formatter.timeZone = .current
        return formatter
    }()

    var activeURL: URL? { isRecording ? fileURL : nil }

    private static var directory: URL {
        URL.documentsDirectory.appending(path: "Logs", directoryHint: .isDirectory)
    }

    // MARK: Aufzeichnen

    func start() {
        guard !isRecording else { return }
        errorMessage = nil
        let now = Date()
        let nameFormatter = DateFormatter()
        nameFormatter.locale = Locale(identifier: "en_US_POSIX")
        nameFormatter.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        let url = Self.directory.appending(path: "PurrSpec_\(nameFormatter.string(from: now)).csv")
        do {
            try FileManager.default.createDirectory(at: Self.directory, withIntermediateDirectories: true)
            // UTF-8-BOM, damit Excel Umlaute erkennt.
            try Data(("\u{FEFF}" + CSVLogFormat.header + "\r\n").utf8).write(to: url, options: .withoutOverwriting)
            let newHandle = try FileHandle(forWritingTo: url)
            try newHandle.seekToEnd()
            handle = newHandle
        } catch {
            errorMessage = "Aufzeichnung konnte nicht gestartet werden: \(error.localizedDescription)"
            return
        }
        fileURL = url
        buffer = ""
        rowCount = 0
        startDate = now
        lastFlush = now
        isRecording = true
    }

    func append(_ data: CarTelemetryData, profile: String, isSimulated: Bool) {
        guard isRecording, let startDate else { return }
        buffer += CSVLogFormat.row(
            data: data,
            elapsed: max(data.timestamp.timeIntervalSince(startDate), 0),
            profile: profile,
            isSimulated: isSimulated,
            timestamp: timestampFormatter.string(from: data.timestamp)
        ) + "\r\n"
        rowCount += 1
        if Date().timeIntervalSince(lastFlush) >= Self.flushInterval {
            flush()
        }
    }

    func flush() {
        lastFlush = Date()
        guard let handle, !buffer.isEmpty else { return }
        do {
            try handle.write(contentsOf: Data(buffer.utf8))
            buffer = ""
        } catch {
            buffer = ""
            errorMessage = "Schreiben fehlgeschlagen: \(error.localizedDescription)"
            stop()
        }
    }

    func stop() {
        guard isRecording else { return }
        isRecording = false
        flush()
        try? handle?.close()
        handle = nil
        // Ohne einen einzigen Messwert bleibt keine leere Datei zurück.
        if rowCount == 0, let fileURL {
            try? FileManager.default.removeItem(at: fileURL)
        }
        fileURL = nil
        startDate = nil
        reload()
    }

    // MARK: Liste

    func reload() {
        let keys: [URLResourceKey] = [.fileSizeKey, .creationDateKey]
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: Self.directory,
            includingPropertiesForKeys: keys
        )) ?? []
        files = urls
            .filter { $0.pathExtension.lowercased() == "csv" }
            .map(Self.describe)
            .sorted { $0.date > $1.date }
    }

    func delete(_ file: CSVLogFile) {
        guard file.url.lastPathComponent != activeURL?.lastPathComponent else { return }
        do {
            try FileManager.default.removeItem(at: file.url)
        } catch {
            errorMessage = "Löschen fehlgeschlagen: \(error.localizedDescription)"
        }
        reload()
    }

    /// Liest nur Anfang und Ende der Datei, auch lange Fahrten bleiben so schnell.
    private static func describe(_ url: URL) -> CSVLogFile {
        let values = try? url.resourceValues(forKeys: [.fileSizeKey, .creationDateKey])
        var profile = "–"
        var duration: TimeInterval = 0
        if let handle = try? FileHandle(forReadingFrom: url) {
            defer { try? handle.close() }
            let head = (try? handle.read(upToCount: 4_096)) ?? Data()
            let headLines = String(decoding: head, as: UTF8.self)
                .split(whereSeparator: \.isNewline)
            if headLines.count > 1 {
                let fields = CSVLogFormat.fields(of: String(headLines[1]))
                if fields.count > 2 { profile = fields[2] }
            }
            let end = (try? handle.seekToEnd()) ?? 0
            try? handle.seek(toOffset: end > 2_048 ? end - 2_048 : 0)
            let tail = (try? handle.readToEnd()) ?? Data()
            let tailLines = String(decoding: tail, as: UTF8.self)
                .split(whereSeparator: \.isNewline)
            if let last = tailLines.last {
                let fields = CSVLogFormat.fields(of: String(last))
                if fields.count > 1 {
                    duration = Double(fields[1].replacingOccurrences(of: ",", with: ".")) ?? 0
                }
            }
        }
        return CSVLogFile(
            url: url,
            date: values?.creationDate ?? .distantPast,
            profile: profile,
            duration: duration,
            size: values?.fileSize ?? 0
        )
    }
}
