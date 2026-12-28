import Charts
import SwiftUI

struct ChartsView: View {
    @Environment(TelemetryManager.self) private var manager
    @AppStorage("chartWindowSeconds") private var windowSeconds = 60

    private var window: Double { Double(windowSeconds) }

    var body: some View {
        let config = manager.cockpitConfig
        let samples = manager.history.samples

        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 14) {
                    Picker(tr(.timeWindow), selection: $windowSeconds) {
                        Text("30 s").tag(30)
                        Text("60 s").tag(60)
                        Text("5 min").tag(300)
                    }
                    .pickerStyle(.segmented)
                    metricSelector
                    ForEach(config.visibleChartMetrics) { metric in
                        chart(for: metric, samples: samples)
                    }
                }
                .padding(12)
            }
            .background(Theme.Colors.background)
            .navigationTitle(tr(.tabHistory))
            .navigationBarTitleDisplayMode(.inline)
        }
        .onAppear { manager.setChartsScreen(visible: true) }
        .onDisappear { manager.setChartsScreen(visible: false) }
    }

    /// Antippbare Marken, welche der aktiven Werte gezeichnet werden.
    private var metricSelector: some View {
        let selected = manager.cockpitConfig.visibleChartMetrics
        let accent = manager.config.accentColor
        let onAccent = manager.config.onAccentColor

        return ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(manager.cockpitConfig.visibleMetrics) { metric in
                    let isOn = selected.contains(metric)
                    Button {
                        manager.toggleChartMetric(metric)
                    } label: {
                        Label(metric.title, systemImage: metric.symbolName)
                            .dashFont(13)
                            .foregroundStyle(isOn ? onAccent : Theme.Colors.textPrimary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(isOn ? accent : Theme.Colors.card, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isOn ? .isSelected : [])
                }
            }
        }
        .scrollIndicators(.hidden)
    }

    private func chart(for metric: TelemetryMetric, samples: [TelemetryHistorySample]) -> some View {
        let settings = manager.displaySettings
        let scale = manager.profile.scale(for: metric, settings: settings)
        // Zeitachse relativ zum neuesten Messpunkt, zum Beispiel -60 s bis 0 s.
        let newest = samples.last?.timestamp ?? Date()
        let points: [SeriesPoint] = samples.compactMap { sample in
            let seconds = sample.timestamp.timeIntervalSince(newest)
            guard seconds >= -window, let value = sample.data[metric] else { return nil }
            return SeriesPoint(x: seconds, y: settings.converted(value, for: metric))
        }
        let currentText = samples.last.map { sample in
            sample.data[metric].map { settings.formattedValue($0, for: metric) } ?? "n/a"
        }

        return HistoryChart(
            title: metric.title,
            unit: settings.unitSymbol(for: metric),
            points: points,
            newest: newest,
            window: window,
            currentText: currentText ?? "––",
            emptyText: samples.isEmpty
                ? tr(.chartNoData)
                : tr(.chartUnsupported(metric.title)),
            warningValue: warningValue(for: metric).map { settings.converted($0, for: metric) },
            baseRange: scale.minimum...scale.maximum,
            color: color(for: metric),
            cardStyle: manager.config.cardStyle
        )
    }

    /// Warnschwelle des aktiven Profils in der Basiseinheit, `nil` = keine Linie.
    private func warningValue(for metric: TelemetryMetric) -> Double? {
        let limits = manager.profile.limits
        switch metric {
        case .boost: return limits.boostWarningBar
        case .oilPressure: return limits.oilPressureWarningEnabled ? limits.oilPressureWarningLowBar : nil
        case .oilTemp: return limits.oilTempCautionC
        case .coolantTemp: return limits.coolantTempCautionC
        case .transmissionTemp: return limits.transmissionTempCautionC
        case .rpm: return limits.rpmWarningRpm
        case .intakeTemp: return limits.intakeTempCautionC
        case .voltage: return limits.voltageLowRunningV
        case .speed, .engineLoad, .railPressure, .gear, .massAirFlow, .throttlePosition,
             .timingAdvance, .ambientTemp, .shortFuelTrim, .longFuelTrim, .runTime, .fuelLevel,
             .catalystTemp, .moduleVoltage, .commandedLambda, .fuelRate, .demandTorque,
             .actualTorque, .dpfSootMass, .dpfLoadPercent, .dpfDiffPressure, .dpfTemp, .dpfRegenDistance,
             .dpfRegenTime, .dpfRegenActive, .exhaustGasTemp1, .exhaustGasTemp2,
             .lambdaActual1, .lambdaActual2, .knockRetard, .misfireCount:
            return nil
        }
    }

    private func color(for metric: TelemetryMetric) -> Color {
        switch metric.spec.kind {
        case .pressure: return manager.config.accentColor
        case .temperature: return Theme.Colors.statusCaution
        case .plain: return Theme.Colors.statusNormal
        }
    }
}

private struct HistoryChart: View {
    @Environment(\.typography) private var typography

    let title: String
    let unit: String
    let points: [SeriesPoint]
    /// Zeitpunkt, zu dem `x = 0` gehört.
    let newest: Date
    /// Sichtbare Sekunden.
    let window: Double
    let currentText: String
    /// Hinweis, solange es keine Messpunkte gibt.
    let emptyText: String
    let warningValue: Double?
    let baseRange: ClosedRange<Double>
    let color: Color
    let cardStyle: CardSurfaceStyle

    /// Fadenkreuz als fester Zeitpunkt, damit es mit den Daten mitwandert.
    @State private var selectedDate: Date?

    private static let clockFormat = Date.FormatStyle()
        .hour(.twoDigits(amPM: .omitted))
        .minute(.twoDigits)
        .second(.twoDigits)

    private var selected: SeriesPoint? {
        guard let selectedDate else { return nil }
        let x = selectedDate.timeIntervalSince(newest)
        guard x >= -window else { return nil }
        return SeriesMath.nearest(to: x, in: points)
    }

    /// Höchstens rund 300 Punkte je Diagramm, Spitzen bleiben erhalten.
    private var shownPoints: [SeriesPoint] {
        guard points.count > 300 else { return points }
        return SeriesMath.minMax(
            points,
            bucketWidth: window / 150,
            offset: newest.timeIntervalSinceReferenceDate
        )
    }

    private var axisValues: [Double] {
        stride(from: -window, through: 0, by: window / 4).map { $0 }
    }

    private func axisText(_ seconds: Double) -> String {
        if window >= 300, seconds != 0 {
            return "\(TelemetryMetric.format(seconds / 60, digits: 2)) min"
        }
        return "\(Int(seconds.rounded())) s"
    }

    private func calloutTime(_ point: SeriesPoint) -> String {
        let date = newest.addingTimeInterval(point.x)
        return "\(TelemetryMetric.format(point.x, digits: 1)) s · \(date.formatted(Self.clockFormat))"
    }

    /// Die Achse wächst mit, falls Werte außerhalb des Grundbereichs liegen.
    private var range: ClosedRange<Double> {
        let values = points.map(\.y)
        let lower = min(baseRange.lowerBound, values.min() ?? baseRange.lowerBound)
        let upper = max(
            baseRange.upperBound,
            values.max() ?? baseRange.upperBound,
            warningValue ?? baseRange.upperBound
        )
        return lower...upper
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(title.uppercased())
                    .dashFont(13)
                    .foregroundStyle(color)
                Spacer()
                Text(currentText)
                    .dashFont(30, .value)
                    .monospacedDigit()
                    .foregroundStyle(Theme.Colors.textPrimary)
                Text(unit)
                    .dashFont(14)
                    .foregroundStyle(Theme.Colors.textSecondary)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)

            chart
                .frame(height: 220)
                .overlay {
                    if points.isEmpty {
                        Text(emptyText)
                            .dashFont(13)
                            .multilineTextAlignment(.center)
                            .foregroundStyle(Theme.Colors.textSecondary)
                            .padding(.horizontal, 30)
                    }
                }
        }
        .padding(12)
        .cardSurface(cardStyle)
    }

    private var chart: some View {
        let yRange = range
        let marker = selected

        return Chart {
            series(lowerBound: yRange.lowerBound)
            warningLine
            if let marker {
                crosshair(marker)
            }
        }
        .chartOverlay { proxy in
            ChartTouchLayer(
                proxy: proxy,
                onScrub: { selectedDate = newest.addingTimeInterval($0) },
                onTap: { x in
                    // Ein zweiter Tipp auf die Linie blendet sie wieder aus.
                    if let marker, abs(marker.x - x) < window * 0.03 {
                        selectedDate = nil
                    } else {
                        selectedDate = newest.addingTimeInterval(x)
                    }
                }
            )
        }
        .chartXScale(domain: -window...0)
        .chartYScale(domain: yRange)
        .chartXAxis {
            AxisMarks(values: axisValues) { value in
                AxisGridLine()
                AxisValueLabel(anchor: value.index == 4 ? .topTrailing : .top) {
                    if let seconds = value.as(Double.self) {
                        Text(axisText(seconds))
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
                            .number.precision(.fractionLength(0...1)).locale(LanguageCenter.shared.language.locale)
                        ))
                        .font(typography.font(10))
                    }
                }
            }
        }
    }

    @ChartContentBuilder
    private func series(lowerBound: Double) -> some ChartContent {
        ForEach(shownPoints) { point in
            AreaMark(
                x: .value(tr(.time), point.x),
                yStart: .value(tr(.baseline), lowerBound),
                yEnd: .value(title, point.y)
            )
            .foregroundStyle(LinearGradient(
                colors: [color.opacity(0.55), color.opacity(0.05)],
                startPoint: .top,
                endPoint: .bottom
            ))

            LineMark(
                x: .value(tr(.time), point.x),
                y: .value(title, point.y)
            )
            .foregroundStyle(color)
            .lineStyle(StrokeStyle(lineWidth: 2.5))
        }
    }

    @ChartContentBuilder
    private var warningLine: some ChartContent {
        if let warningValue {
            RuleMark(y: .value(tr(.threshold), warningValue))
                .foregroundStyle(Theme.Colors.statusCritical)
                .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
                .annotation(position: .bottom, alignment: .leading) {
                    Text(tr(.threshold))
                        .font(typography.font(10))
                        .foregroundStyle(Theme.Colors.statusCritical)
                }
        }
    }

    @ChartContentBuilder
    private func crosshair(_ point: SeriesPoint) -> some ChartContent {
        RuleMark(x: .value(tr(.selection), point.x))
            .foregroundStyle(Theme.Colors.textSecondary)
            .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
            .annotation(
                position: .top,
                overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))
            ) {
                ChartCallout(
                    time: calloutTime(point),
                    value: "\(TelemetryMetric.format(point.y, digits: 2)) \(unit)",
                    color: color
                )
            }
        PointMark(x: .value(tr(.time), point.x), y: .value(title, point.y))
            .foregroundStyle(Theme.Colors.textPrimary)
    }
}
