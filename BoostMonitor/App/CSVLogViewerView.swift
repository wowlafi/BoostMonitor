import Charts
import SwiftUI

/// Kurven einer gespeicherten Aufzeichnung. Die Datei wird nur gelesen.
struct CSVLogViewerView: View {
    @Environment(TelemetryManager.self) private var manager
    @Environment(\.dismiss) private var dismiss
    @Environment(\.typography) private var typography

    let file: CSVLogFile

    /// Alles, was für die gewählte Spalte einmal berechnet wird.
    private struct Series {
        var all: [SeriesPoint] = []
        var shown: [SeriesPoint] = []
        var minimum: Double?
        var maximum: Double?
        var average: Double?
    }

    /// Ausschnitt beim Beginn einer Zwei-Finger-Geste.
    private struct PinchStart {
        let length: Double
        let center: Double
    }

    /// Stufen der Zoom-Zeile in Sekunden, `0` = ganze Datei.
    private static let zoomSteps: [Double] = [0, 120, 60, 30, 15]
    private static let smallestWindow = 5.0
    private static let axisLabelWidth: CGFloat = 42

    @State private var table: CSVLogTable?
    @State private var errorText: String?
    @State private var selection = ""
    @State private var series = Series()
    @State private var marker: SeriesPoint?
    /// Vom Diagramm gemeldete Zeit unter dem Finger.
    @State private var touchedX: Double?
    /// Sichtbare Sekunden, `nil` = ganze Datei.
    @State private var visibleSeconds: Double?
    @State private var scrollStart = 0.0
    @State private var pinchStart: PinchStart?
    @State private var calloutWidth: CGFloat = 90

    private var accent: Color { manager.config.accentColor }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    if let table {
                        content(table)
                    } else if let errorText {
                        Label(errorText, systemImage: "exclamationmark.triangle")
                            .dashFont(15)
                            .foregroundStyle(Theme.Colors.statusCaution)
                            .padding(.top, 40)
                    } else {
                        ProgressView(tr(.loading))
                            .padding(.top, 40)
                    }
                }
                .padding(12)
            }
            .background(Theme.Colors.background)
            .navigationTitle(file.date.formatted(
                .dateTime.day().month().hour().minute().locale(LanguageCenter.shared.language.locale)
            ))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(tr(.done)) { dismiss() }
                }
                ToolbarItem(placement: .cancellationAction) {
                    ShareLink(item: file.url)
                }
            }
        }
        .task { await load() }
        .onChange(of: selection) { _, _ in rebuild() }
        .onChange(of: touchedX) { _, x in
            // Beim Loslassen meldet das Diagramm `nil`, das Fadenkreuz bleibt stehen.
            if let x { marker = SeriesMath.nearest(to: x, in: series.all) }
        }
    }

    private func load() async {
        let url = file.url
        // Große Dateien werden abseits des Hauptthreads gelesen.
        let result = await Task.detached(priority: .userInitiated) {
            CSVLogParser.load(url)
        }.value
        switch result {
        case .success(let loaded):
            table = loaded
            scrollStart = loaded.timeRange.lowerBound
            // Nur Spalten mit mindestens einem Zahlenwert stehen zur Wahl.
            let preferred = loaded.columns.first { $0.header == "boost_bar" } ?? loaded.columns.first
            selection = preferred?.header ?? ""
            rebuild()
        case .failure(let error):
            errorText = error.message
        }
    }

    private func rebuild() {
        marker = nil
        guard let table, let column = table.columns.first(where: { $0.header == selection }) else {
            series = Series()
            return
        }
        let points = table.points(of: column)
        let values = points.map(\.y)
        series = Series(
            all: points,
            shown: SeriesMath.downsampled(points, maxCount: 3_000),
            minimum: values.min(),
            maximum: values.max(),
            average: values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
        )
    }

    // MARK: Zoom

    private func fullLength(_ table: CSVLogTable) -> Double {
        table.timeRange.upperBound - table.timeRange.lowerBound
    }

    private func visibleLength(_ table: CSVLogTable) -> Double {
        let full = fullLength(table)
        return min(max(visibleSeconds ?? full, min(Self.smallestWindow, full)), full)
    }

    /// Zoomt um `center`, ohne Angabe um das Fadenkreuz oder die Mitte.
    private func zoom(to seconds: Double?, around center: Double? = nil, table: CSVLogTable) {
        let old = visibleLength(table)
        let visibleMarker = marker.flatMap { $0.x >= scrollStart && $0.x <= scrollStart + old ? $0.x : nil }
        let middle = center ?? visibleMarker ?? (scrollStart + old / 2)
        if let seconds, seconds < fullLength(table) {
            visibleSeconds = seconds
        } else {
            visibleSeconds = nil
        }
        let new = visibleLength(table)
        scrollStart = ChartAxisMath.clampedStart(middle - new / 2, length: new, range: table.timeRange)
    }

    private func pinch(table: CSVLogTable) -> some Gesture {
        MagnifyGesture()
            .onChanged { value in
                if pinchStart == nil {
                    let length = visibleLength(table)
                    pinchStart = PinchStart(
                        length: length,
                        center: scrollStart + length * Double(value.startAnchor.x)
                    )
                }
                guard let start = pinchStart else { return }
                let factor = max(Double(value.magnification), 0.01)
                zoom(
                    to: max(start.length / factor, Self.smallestWindow),
                    around: start.center,
                    table: table
                )
            }
            .onEnded { _ in pinchStart = nil }
    }

    private func zoomRow(_ table: CSVLogTable) -> some View {
        HStack(spacing: 6) {
            ForEach(Self.zoomSteps, id: \.self) { step in
                let isOn = step == 0 ? visibleSeconds == nil : visibleSeconds == step
                Button {
                    zoom(to: step == 0 ? nil : step, table: table)
                } label: {
                    Text(zoomTitle(step))
                        .dashFont(13)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .foregroundStyle(isOn ? manager.config.onAccentColor : Theme.Colors.textPrimary)
                        .frame(maxWidth: .infinity, minHeight: 32)
                        .background(isOn ? accent : Theme.Colors.card, in: Capsule())
                }
                .buttonStyle(.plain)
                // Fenster, die länger als die Datei sind, ändern nichts.
                .disabled(step >= fullLength(table))
                .opacity(step >= fullLength(table) ? 0.35 : 1)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
            if visibleSeconds != nil {
                Button {
                    zoom(to: nil, table: table)
                } label: {
                    Image(systemName: "arrow.counterclockwise")
                        .frame(width: 34, height: 32)
                        .background(Theme.Colors.card, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tr(.zoomReset))
            }
        }
    }

    private func zoomTitle(_ step: Double) -> String {
        switch step {
        case 0: return tr(.zoomAll)
        case 120: return "2 min"
        default: return "\(Int(step)) s"
        }
    }

    // MARK: Inhalt

    @ViewBuilder
    private func content(_ table: CSVLogTable) -> some View {
        let metric = CSVLogFormat.metric(forHeader: selection)

        Picker(tr(.measurement), selection: $selection) {
            ForEach(table.columns) { column in
                Text(CSVLogFormat.title(forHeader: column.header)).tag(column.header)
            }
        }
        .pickerStyle(.menu)

        HStack(spacing: 6) {
            statistic("Min", number(series.minimum, metric))
            statistic("Max", number(series.maximum, metric))
            statistic("Ø", number(series.average, metric))
            statistic(tr(.duration), TelemetryMetric.durationText(table.duration))
            statistic(tr(.rows), "\(table.rowCount)")
        }

        zoomRow(table)

        VStack(spacing: 4) {
            callout(table, metric: metric)
            chart(table)
                .frame(height: 260)
        }
        .padding(12)
        .cardSurface(manager.config.cardStyle)

        Text(tr(.chartGestureHint))
            .dashFont(12)
            .foregroundStyle(Theme.Colors.textSecondary)

        // Erklärt, warum die Kurve vor dem Ende der Datei aufhört.
        if let last = series.all.last, table.timeRange.upperBound - last.x > 2 {
            Text(tr(.valueEndsAt(ChartAxisMath.clock(last.x), ChartAxisMath.clock(table.timeRange.upperBound))))
                .dashFont(12)
                .foregroundStyle(Theme.Colors.statusCaution)
        }

        if table.skippedRows > 0 {
            Text(tr(.skippedRows(table.skippedRows)))
                .dashFont(12)
                .foregroundStyle(Theme.Colors.textSecondary)
        }
    }

    private func statistic(_ title: String, _ value: String) -> some View {
        VStack(spacing: 2) {
            Text(title)
                .dashFont(10)
                .foregroundStyle(Theme.Colors.textSecondary)
            Text(value)
                .dashFont(15, .value)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.5)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(Theme.Colors.card, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func number(_ value: Double?, _ metric: TelemetryMetric?) -> String {
        guard let value else { return "––" }
        return ChartAxisMath.valueText(value, metric: metric, withUnit: false)
    }

    /// Eigene Zeile über dem Diagramm: Das Schild folgt dem Fadenkreuz, bleibt aber
    /// immer ganz innerhalb der Breite und wird nie gekürzt.
    private func callout(_ table: CSVLogTable, metric: TelemetryMetric?) -> some View {
        GeometryReader { geometry in
            let length = visibleLength(table)
            if let marker, marker.x >= scrollStart - 0.01, marker.x <= scrollStart + length + 0.01 {
                let plotWidth = max(geometry.size.width - Self.axisLabelWidth, 1)
                let x = Self.axisLabelWidth + plotWidth * CGFloat((marker.x - scrollStart) / length)
                ChartCallout(
                    time: ChartAxisMath.clock(marker.x),
                    value: ChartAxisMath.valueText(marker.y, metric: metric),
                    color: accent
                )
                .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { calloutWidth = $0 }
                .position(
                    x: CGFloat(ChartAxisMath.clampedCenter(
                        Double(x),
                        width: Double(calloutWidth),
                        container: Double(geometry.size.width)
                    )),
                    y: geometry.size.height / 2
                )
            }
        }
        .frame(height: 46)
    }

    private func chart(_ table: CSVLogTable) -> some View {
        let range = table.timeRange
        let length = visibleLength(table)
        let ticks = ChartAxisMath.ticks(in: range, step: ChartAxisMath.step(forVisible: length))

        return Chart {
            ForEach(series.shown) { point in
                LineMark(x: .value(tr(.time), point.x), y: .value(tr(.valueAxis), point.y))
                    .foregroundStyle(accent)
            }
            if series.shown.count == 1, let only = series.shown.first {
                PointMark(x: .value(tr(.time), only.x), y: .value(tr(.valueAxis), only.y))
                    .foregroundStyle(accent)
            }
            if let marker {
                RuleMark(x: .value(tr(.selection), marker.x))
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                PointMark(x: .value(tr(.time), marker.x), y: .value(tr(.valueAxis), marker.y))
                    .foregroundStyle(Theme.Colors.textPrimary)
            }
        }
        // Die Achse reicht über die ganze Datei, nicht nur bis zum letzten Wert.
        .chartXScale(domain: range)
        .chartScrollableAxes(.horizontal)
        .chartXVisibleDomain(length: length)
        .chartScrollPosition(x: $scrollStart)
        .chartXSelection(value: $touchedX)
        .chartXAxis {
            AxisMarks(values: ticks) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let seconds = value.as(Double.self) {
                        Text(ChartAxisMath.clock(seconds))
                            .font(typography.font(10))
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let number = value.as(Double.self) {
                        Text(number.formatted(
                            .number.precision(.fractionLength(0...1))
                                .grouping(.never)
                                .locale(LanguageCenter.shared.language.locale)
                        ))
                        .font(typography.font(10))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .frame(width: Self.axisLabelWidth - 8, alignment: .trailing)
                    }
                }
            }
        }
        .simultaneousGesture(pinch(table: table))
    }
}
