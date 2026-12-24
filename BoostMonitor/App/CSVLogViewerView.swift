import Charts
import SwiftUI

/// Kurven einer gespeicherten Aufzeichnung. Die Datei wird nur gelesen.
struct CSVLogViewerView: View {
    @Environment(TelemetryManager.self) private var manager
    @Environment(\.dismiss) private var dismiss

    let file: CSVLogFile

    /// Alles, was für die gewählte Spalte einmal berechnet wird.
    private struct Series {
        var all: [SeriesPoint] = []
        var shown: [SeriesPoint] = []
        var minimum: Double?
        var maximum: Double?
        var average: Double?
    }

    @State private var table: CSVLogTable?
    @State private var errorText: String?
    @State private var selection = ""
    @State private var series = Series()
    @State private var marker: SeriesPoint?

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
            shown: SeriesMath.downsampled(points, maxCount: 500),
            minimum: values.min(),
            maximum: values.max(),
            average: values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
        )
    }

    @ViewBuilder
    private func content(_ table: CSVLogTable) -> some View {
        Picker(tr(.measurement), selection: $selection) {
            ForEach(table.columns) { column in
                Text(CSVLogFormat.title(forHeader: column.header)).tag(column.header)
            }
        }
        .pickerStyle(.menu)

        HStack(spacing: 6) {
            statistic("Min", number(series.minimum))
            statistic("Max", number(series.maximum))
            statistic("Ø", number(series.average))
            statistic(tr(.duration), TelemetryMetric.durationText(table.duration))
            statistic(tr(.rows), "\(table.rowCount)")
        }

        chart
            .frame(height: 280)
            .padding(12)
            .cardSurface(manager.config.cardStyle)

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

    private func number(_ value: Double?) -> String {
        guard let value else { return "––" }
        return value.formatted(.number.precision(.fractionLength(0...2)).locale(LanguageCenter.shared.language.locale))
    }

    private var chart: some View {
        Chart {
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
                    .annotation(
                        position: .top,
                        overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))
                    ) {
                        ChartCallout(
                            time: "\(TelemetryMetric.format(marker.x, digits: 1)) s",
                            value: number(marker.y),
                            color: accent
                        )
                    }
                PointMark(x: .value(tr(.time), marker.x), y: .value(tr(.valueAxis), marker.y))
                    .foregroundStyle(Theme.Colors.textPrimary)
            }
        }
        .chartOverlay { proxy in
            ChartTouchLayer(
                proxy: proxy,
                onScrub: { marker = SeriesMath.nearest(to: $0, in: series.all) },
                onTap: { x in
                    let point = SeriesMath.nearest(to: x, in: series.all)
                    marker = point == marker ? nil : point
                }
            )
        }
    }
}
