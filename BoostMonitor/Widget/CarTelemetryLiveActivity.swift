import ActivityKit
import SwiftUI
import WidgetKit

struct CarTelemetryLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: CarTelemetryAttributes.self) { context in
            CarTelemetryActivityView(
                vehicleName: context.attributes.vehicleName,
                state: context.state,
                isStale: context.isStale
            )
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    MetricText(metric: .boostPressure, value: context.state.boostPressure)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    MetricText(metric: .oilTemperature, value: context.state.oilTemperature)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    StatusText(state: context.state, isStale: context.isStale)
                }
            } compactLeading: {
                Text(TelemetryMetric.boostPressure.formattedValue(context.state.boostPressure))
                    .monospacedDigit()
                    .foregroundStyle(context.state.warningLevel.color)
            } compactTrailing: {
                Text(TelemetryMetric.oilTemperature.formattedValue(context.state.oilTemperature) + "°")
                    .monospacedDigit()
            } minimal: {
                Image(systemName: context.state.warningLevel.symbolName)
                    .foregroundStyle(context.state.warningLevel.color)
            }
        }
        // `.small` ist das Layout für das CarPlay-Dashboard (und die Apple Watch).
        .supplementalActivityFamilies([.small])
    }
}

// MARK: - Layouts

/// Wählt das Layout passend zur Darstellung: `.small` für CarPlay, sonst Sperrbildschirm.
private struct CarTelemetryActivityView: View {
    @Environment(\.activityFamily) private var activityFamily

    let vehicleName: String
    let state: CarTelemetryAttributes.ContentState
    let isStale: Bool

    var body: some View {
        if activityFamily == .small {
            smallLayout
        } else {
            lockScreenLayout
        }
    }

    private var smallLayout: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                MetricText(metric: .boostPressure, value: state.boostPressure)
                Spacer(minLength: 8)
                MetricText(metric: .oilTemperature, value: state.oilTemperature)
            }
            StatusText(state: state, isStale: isStale)
        }
        .padding(8)
    }

    private var lockScreenLayout: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(vehicleName)
                    .font(.headline)
                Spacer(minLength: 8)
                StatusText(state: state, isStale: isStale)
            }
            HStack {
                MetricText(metric: .boostPressure, value: state.boostPressure)
                Spacer(minLength: 8)
                MetricText(metric: .oilPressure, value: state.oilPressure)
                Spacer(minLength: 8)
                MetricText(metric: .engineRPM, value: Double(state.engineRPM))
            }
            HStack {
                MetricText(metric: .oilTemperature, value: state.oilTemperature)
                Spacer(minLength: 8)
                MetricText(metric: .coolantTemperature, value: state.coolantTemperature)
                Spacer(minLength: 8)
                MetricText(metric: .batteryVoltage, value: state.batteryVoltage)
            }
        }
        .padding()
    }
}

// MARK: - Bausteine

private struct MetricText: View {
    let metric: TelemetryMetric
    let value: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(metric.title)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(metric.formatted(value))
                .font(.headline)
                .monospacedDigit()
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
    }
}

private struct StatusText: View {
    let state: CarTelemetryAttributes.ContentState
    let isStale: Bool

    var body: some View {
        Label(text, systemImage: symbolName)
            .font(.caption)
            .foregroundStyle(color)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
    }

    /// Veraltete Daten dürfen nicht als aktueller Zustand erscheinen.
    private var hasLiveData: Bool {
        state.isConnected && !isStale
    }

    private var text: String {
        if isStale { return "Daten veraltet" }
        if !state.isConnected { return "Nicht verbunden" }
        if !state.warningMessage.isEmpty { return state.warningMessage }
        return state.isSimulated ? "Simulation" : "Verbunden"
    }

    private var symbolName: String {
        hasLiveData ? state.warningLevel.symbolName : "wifi.slash"
    }

    private var color: Color {
        hasLiveData ? state.warningLevel.color : .secondary
    }
}

private extension TelemetryWarningLevel {
    var color: Color {
        switch self {
        case .normal: return .green
        case .caution: return .orange
        case .critical: return .red
        }
    }

    var symbolName: String {
        switch self {
        case .normal: return "checkmark.circle.fill"
        case .caution: return "exclamationmark.triangle.fill"
        case .critical: return "exclamationmark.octagon.fill"
        }
    }
}
