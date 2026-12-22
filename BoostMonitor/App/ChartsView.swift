import Charts
import SwiftUI

struct ChartsView: View {
    @Environment(TelemetryManager.self) private var manager

    var body: some View {
        let settings = manager.displaySettings
        let samples = manager.history.samples
        let accent = settings.accentTheme.color

        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    HistoryChart(
                        title: "Ladedruck",
                        unit: settings.unitSymbol(for: .boostPressure),
                        points: points(samples) { settings.converted($0.boostPressure, for: .boostPressure) },
                        currentText: samples.last.map {
                            settings.formattedValue($0.boostPressure, for: .boostPressure)
                        } ?? "––",
                        warningValue: settings.converted(WarningLimits.boostCaution, for: .boostPressure),
                        baseRange: settings.converted(-1, for: .boostPressure)
                            ... settings.converted(2, for: .boostPressure),
                        color: accent
                    )
                    HistoryChart(
                        title: "Öltemperatur",
                        unit: settings.unitSymbol(for: .oilTemperature),
                        points: points(samples) { settings.converted($0.oilTemperature, for: .oilTemperature) },
                        currentText: samples.last.map {
                            settings.formattedValue($0.oilTemperature, for: .oilTemperature)
                        } ?? "––",
                        warningValue: settings.converted(manager.thresholds.oilTemperature, for: .oilTemperature),
                        baseRange: settings.converted(0, for: .oilTemperature)
                            ... settings.converted(150, for: .oilTemperature),
                        color: Theme.Colors.statusCaution
                    )
                }
                .padding(12)
            }
            .background(Theme.Colors.background)
            .navigationTitle("Verlauf")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    /// Zeitachse relativ zum neuesten Messpunkt: -60 s bis 0 s.
    private func points(
        _ samples: [TelemetryHistorySample],
        value: (TelemetryHistorySample) -> Double
    ) -> [ChartPoint] {
        guard let newest = samples.last?.timestamp else { return [] }
        return samples.map {
            ChartPoint(seconds: $0.timestamp.timeIntervalSince(newest), value: value($0))
        }
    }
}

private struct ChartPoint: Identifiable {
    let seconds: Double
    let value: Double

    var id: Double { seconds }
}

private struct HistoryChart: View {
    let title: String
    let unit: String
    let points: [ChartPoint]
    let currentText: String
    let warningValue: Double
    let baseRange: ClosedRange<Double>
    let color: Color

    /// Die Achse wächst mit, falls Werte außerhalb des Grundbereichs liegen.
    private var range: ClosedRange<Double> {
        let values = points.map(\.value)
        let lower = min(baseRange.lowerBound, values.min() ?? baseRange.lowerBound)
        let upper = max(baseRange.upperBound, values.max() ?? baseRange.upperBound, warningValue)
        return lower...upper
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(title.uppercased())
                    .font(.system(size: 13, weight: .heavy))
                    .foregroundStyle(color)
                Spacer()
                Text(currentText)
                    .font(.system(size: 30, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Theme.Colors.textPrimary)
                Text(unit)
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(Theme.Colors.textSecondary)
            }

            chart
                .frame(height: 220)
                .overlay {
                    if points.isEmpty {
                        Text("Noch keine Daten – starte die Simulation im Dashboard.")
                            .font(.system(size: 13, weight: .semibold))
                            .multilineTextAlignment(.center)
                            .foregroundStyle(Theme.Colors.textSecondary)
                            .padding(.horizontal, 30)
                    }
                }
        }
        .padding(12)
        .background(Theme.Colors.card, in: RoundedRectangle(cornerRadius: Theme.Border.tileCornerRadius, style: .continuous))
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

            RuleMark(y: .value("Warnschwelle", warningValue))
                .foregroundStyle(Theme.Colors.statusCritical)
                .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
                .annotation(position: .bottom, alignment: .leading) {
                    Text("Warnschwelle")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(Theme.Colors.statusCritical)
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
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading)
        }
    }
}
