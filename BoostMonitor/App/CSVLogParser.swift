import Foundation

// MARK: - Diagrammpunkte

struct SeriesPoint: Identifiable, Equatable, Sendable {
    /// Zeit in Sekunden.
    let x: Double
    let y: Double

    var id: Double { x }
}

enum SeriesMath {
    /// Fasst Punkte je Zeitfenster zu Minimum und Maximum zusammen, Spitzen bleiben
    /// so erhalten. `offset` hält die Fenster bei laufenden Daten an ihrem Platz.
    static func minMax(_ points: [SeriesPoint], bucketWidth: Double, offset: Double = 0) -> [SeriesPoint] {
        guard bucketWidth > 0 else { return points }
        var result: [SeriesPoint] = []
        var bucket: Double?
        var lowest: SeriesPoint?
        var highest: SeriesPoint?

        func close() {
            guard let low = lowest, let high = highest else { return }
            if low.x == high.x {
                result.append(low)
            } else {
                result.append(low.x < high.x ? low : high)
                result.append(low.x < high.x ? high : low)
            }
        }

        for point in points {
            let index = ((point.x + offset) / bucketWidth).rounded(.down)
            if index != bucket {
                close()
                bucket = index
                lowest = point
                highest = point
                continue
            }
            if let low = lowest, point.y < low.y { lowest = point }
            if let high = highest, point.y > high.y { highest = point }
        }
        close()
        return result
    }

    /// Höchstens `maxCount` Punkte über die ganze Länge.
    static func downsampled(_ points: [SeriesPoint], maxCount: Int) -> [SeriesPoint] {
        guard points.count > maxCount, maxCount >= 4,
              let first = points.first, let last = points.last, last.x > first.x else { return points }
        let width = (last.x - first.x) / Double(maxCount / 2 - 1)
        var result = minMax(points, bucketWidth: width, offset: -first.x)
        // Anfang und Ende bleiben erhalten, sonst wirkt die Kurve kürzer als sie ist.
        if result.first?.x != first.x { result.insert(first, at: 0) }
        if result.last?.x != last.x { result.append(last) }
        return result
    }

    /// Der Punkt mit der nächstgelegenen Zeit. `points` sind nach Zeit sortiert.
    static func nearest(to x: Double, in points: [SeriesPoint]) -> SeriesPoint? {
        guard !points.isEmpty else { return nil }
        var low = 0
        var high = points.count - 1
        while low < high {
            let middle = (low + high) / 2
            if points[middle].x < x {
                low = middle + 1
            } else {
                high = middle
            }
        }
        if low > 0, x - points[low - 1].x <= points[low].x - x {
            return points[low - 1]
        }
        return points[low]
    }
}

// MARK: - CSV lesen

struct CSVLogColumn: Identifiable, Sendable {
    let header: String
    /// Eine Stelle je Zeile, `nil` = leere oder unlesbare Zelle.
    var values: [Double?]

    var id: String { header }
}

struct CSVLogTable: Sendable {
    /// Sekunden je Zeile.
    let times: [Double]
    /// Nur Spalten mit mindestens einem Zahlenwert.
    let columns: [CSVLogColumn]
    let skippedRows: Int

    var rowCount: Int { times.count }

    /// Erste und letzte Zeit der Datei, auch wenn eine Spalte früher endet.
    var timeRange: ClosedRange<Double> {
        let first = times.min() ?? 0
        let last = times.max() ?? 0
        return first...max(last, first + 1)
    }

    var duration: Double {
        guard let first = times.min(), let last = times.max() else { return 0 }
        return last - first
    }

    /// Vorhandene Werte einer Spalte, nach Zeit sortiert. Leere Zellen fehlen.
    func points(of column: CSVLogColumn) -> [SeriesPoint] {
        var result: [SeriesPoint] = []
        var lastX = -Double.infinity
        for (time, value) in zip(times, column.values) {
            guard let value, time > lastX else { continue }
            result.append(SeriesPoint(x: time, y: value))
            lastX = time
        }
        return result
    }
}

enum CSVLogError: Error, Sendable {
    case unreadable
    case empty
    case noValues

    var message: String {
        switch self {
        case .unreadable: return tr(.csvUnreadable)
        case .empty: return tr(.csvEmpty)
        case .noValues: return tr(.csvNoValues)
        }
    }
}

/// Liest beide Formate: `;` mit Dezimalkomma und `,` mit Dezimalpunkt. Nur lesend.
enum CSVLogParser {
    private static let textColumns: Set<String> = ["timestamp_iso8601", "elapsed_s", "profile", "source"]

    static func load(_ url: URL) -> Result<CSVLogTable, CSVLogError> {
        guard let data = try? Data(contentsOf: url) else { return .failure(.unreadable) }
        return parse(String(decoding: data, as: UTF8.self))
    }

    static func parse(_ text: String) -> Result<CSVLogTable, CSVLogError> {
        var scalars = text.unicodeScalars[...]
        if scalars.first == "\u{FEFF}" {
            scalars = scalars.dropFirst()
        }
        let lines = String(scalars).split(whereSeparator: \.isNewline)
        guard let headerLine = lines.first, lines.count > 1 else { return .failure(.empty) }

        let separator: Character = headerLine.contains(";") ? ";" : ","
        let headers = CSVLogFormat.fields(of: String(headerLine), separator: separator)
            .map { $0.trimmingCharacters(in: .whitespaces) }

        func number(_ field: String) -> Double? {
            var cleaned = field.trimmingCharacters(in: .whitespaces)
            if separator == ";" {
                cleaned = cleaned.replacingOccurrences(of: ",", with: ".")
            }
            guard let value = Double(cleaned), value.isFinite else { return nil }
            return value
        }

        let timeIndex = headers.firstIndex(of: "elapsed_s")
        let valueIndices = headers.indices.filter { !textColumns.contains(headers[$0]) }
        var columns = valueIndices.map { CSVLogColumn(header: headers[$0], values: []) }
        var times: [Double] = []
        var skipped = 0

        for line in lines.dropFirst() {
            let fields = CSVLogFormat.fields(of: String(line), separator: separator)
            guard fields.count == headers.count else {
                skipped += 1
                continue
            }
            if let timeIndex {
                guard let time = number(fields[timeIndex]) else {
                    skipped += 1
                    continue
                }
                times.append(time)
            } else {
                times.append(Double(times.count))
            }
            for (position, index) in valueIndices.enumerated() {
                // Der Leerlauf steht als "N" in der Gang-Spalte.
                let isNeutral = headers[index] == "gear" && fields[index] == "N"
                columns[position].values.append(isNeutral ? 0 : number(fields[index]))
            }
        }

        guard !times.isEmpty else { return .failure(.empty) }
        columns = columns.filter { column in column.values.contains { $0 != nil } }
        guard !columns.isEmpty else { return .failure(.noValues) }
        return .success(CSVLogTable(times: times, columns: columns, skippedRows: skipped))
    }
}
