import Charts
import SwiftUI

struct ChartsView: View {
    @Environment(TelemetryManager.self) private var manager

    var body: some View {
        let config = manager.config
        let samples = manager.history.samples

        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 14) {
                    metricSelector
                    ForEach(config.visibleChartMetrics) { metric in
                        chart(for: metric, samples: samples)
                    }
                }
                .padding(12)
            }
            .background(Theme.Colors.background)
            .navigationTitle("Verlauf")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    /// Antippbare Marken, welche der aktiven Werte gezeichnet werden.
    private var metricSelector: some View {
        let selected = manager.config.visibleChartMetrics
        let accent = manager.config.accentColor
        let onAccent = manager.config.onAccentColor

        return ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(manager.config.visibleMetrics) { metric in
                    let isOn = selected.contains(metric)
                    Button {
                        manager.config.toggleChartMetric(metric)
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
        // Zeitachse relativ zum neuesten Messpunkt: -60 s bis 0 s.
        let newest = samples.last?.timestamp ?? Date()
        let points = samples.compactMap { sample in
            sample.data[metric].map {
                ChartPoint(
                    seconds: sample.timestamp.timeIntervalSince(newest),
                    value: settings.converted($0, for: metric)
                )
            }
        }
        let currentText = samples.last.map { sample in
            sample.data[metric].map { settings.formattedValue($0, for: metric) } ?? "n/a"
        }

        return HistoryChart(
            title: metric.title,
            unit: settings.unitSymbol(for: metric),
            points: points,
            currentText: currentText ?? "––",
            emptyText: samples.isEmpty
                ? "Noch keine Daten – starte die Verbindung oder Simulation im Dashboard."
                : "Dieses Fahrzeug liefert keinen Wert für \(metric.title).",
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
             .actualTorque: return nil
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

private struct ChartPoint: Identifiable {
    let seconds: Double
    let value: Double

    var id: Double { seconds }
}

private struct HistoryChart: View {
    @Environment(\.typography) private var typography

    let title: String
    let unit: String
    let points: [ChartPoint]
    let currentText: String
    /// Hinweis, solange es keine Messpunkte gibt.
    let emptyText: String
    let warningValue: Double?
    let baseRange: ClosedRange<Double>
    let color: Color
    let cardStyle: CardSurfaceStyle

    /// Die Achse wächst mit, falls Werte außerhalb des Grundbereichs liegen.
    private var range: ClosedRange<Double> {
        let values = points.map(\.value)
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

        return Chart {
            ForEach(points) { point in
                AreaMark(
                    x: .value("Zeit", point.seconds),
                    yStart: .value("Basis", yRange.lowerBound),
                    yEnd: .value(title, point.value)
                )
                .foregroundStyle(LinearGradient(
                    colors: [color.opacity(0.55), color.opacity(0.05)],
                    startPoint: .top,
                    endPoint: .bottom
                ))

                LineMark(
                    x: .value("Zeit", point.seconds),
                    y: .value(title, point.value)
                )
                .foregroundStyle(color)
                .lineStyle(StrokeStyle(lineWidth: 2.5))
            }

            if let warningValue {
                RuleMark(y: .value("Warnschwelle", warningValue))
                    .foregroundStyle(Theme.Colors.statusCritical)
                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
                    .annotation(position: .bottom, alignment: .leading) {
                        Text("Warnschwelle")
                            .font(typography.font(10))
                            .foregroundStyle(Theme.Colors.statusCritical)
                    }
            }
        }
        .chartXScale(domain: -TelemetryHistory.duration...0)
        .chartYScale(domain: yRange)
        .chartXAxis {
            AxisMarks(values: [-60.0, -45.0, -30.0, -15.0, 0.0]) { value in
                AxisGridLine()
                AxisValueLabel(anchor: value.index == 4 ? .topTrailing : .top) {
                    if let seconds = value.as(Double.self) {
                        Text("\(Int(seconds)) s")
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
                            .number.precision(.fractionLength(0...1)).locale(Locale(identifier: "de_DE"))
                        ))
                        .font(typography.font(10))
                    }
                }
            }
        }
    }
}
