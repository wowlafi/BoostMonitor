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
            let display = TelemetryDisplay(state: context.state, isStale: context.isStale)

            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    MetricColumn(display: display, metric: .boostPressure, valueSize: Theme.FontSize.heroValue)
                        .padding(.leading, Theme.Spacing.small)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    MetricColumn(
                        display: display,
                        metric: .oilTemperature,
                        valueSize: Theme.FontSize.heroValue,
                        alignment: .trailing
                    )
                    .padding(.trailing, Theme.Spacing.small)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: Theme.Spacing.small) {
                        HStack {
                            InlineMetric(display: display, metric: .oilPressure)
                            Spacer(minLength: Theme.Spacing.medium)
                            InlineMetric(display: display, metric: .coolantTemperature)
                        }
                        StatusLine(display: display, size: Theme.FontSize.label + 1)
                    }
                    .padding(.horizontal, Theme.Spacing.small)
                }
            } compactLeading: {
                HStack(spacing: Theme.Spacing.extraSmall) {
                    Image(systemName: "gauge.with.needle")
                        .foregroundStyle(display.state.accentTheme.color)
                    Text(display.valueText(.boostPressure))
                        .monospacedDigit()
                        .foregroundStyle(display.valueColor(.boostPressure))
                }
                .font(.system(size: Theme.FontSize.island, weight: .bold, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            } compactTrailing: {
                // Bei einer Warnung zeigt die rechte Seite zusätzlich das Warnsymbol.
                HStack(spacing: Theme.Spacing.extraSmall) {
                    if display.status.needsAttention {
                        Image(systemName: display.status.symbolName)
                            .foregroundStyle(display.status.color)
                    }
                    Text(display.valueText(.oilTemperature) + "°")
                        .monospacedDigit()
                        .foregroundStyle(display.valueColor(.oilTemperature))
                }
                .font(.system(size: Theme.FontSize.island, weight: .bold, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            } minimal: {
                if display.status.needsAttention || !display.hasLiveData {
                    Image(systemName: display.status.symbolName)
                        .foregroundStyle(display.status.color)
                } else {
                    Text(display.valueText(.boostPressure))
                        .font(.system(size: Theme.FontSize.label, weight: .heavy, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(display.status.color)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
            }
            .keylineTint(display.status.needsAttention ? display.status.color : context.state.accentTheme.color)
        }
        // `.small` ist das Layout für das CarPlay-Dashboard (und die Apple Watch).
        .supplementalActivityFamilies([.small])
    }
}

// MARK: - Anzeigezustand

/// Gesamtzustand der Anzeige, in absteigender Dringlichkeit ausgewertet.
private enum TileStatus {
    case stale
    case disconnected
    case critical
    case caution
    case warmUp
    case normal

    var color: Color {
        switch self {
        case .stale, .disconnected: return Theme.Colors.textSecondary
        case .critical: return Theme.Colors.statusCritical
        case .caution, .warmUp: return Theme.Colors.statusCaution
        case .normal: return Theme.Colors.statusNormal
        }
    }

    var symbolName: String {
        switch self {
        case .stale: return "clock.badge.exclamationmark"
        case .disconnected: return "wifi.slash"
        case .critical: return "exclamationmark.octagon.fill"
        case .caution: return "exclamationmark.triangle.fill"
        case .warmUp: return "thermometer.low"
        case .normal: return "checkmark.circle.fill"
        }
    }

    var needsAttention: Bool {
        self == .critical || self == .caution
    }
}

/// Bereitet den `ContentState` für alle Darstellungen auf.
private struct TelemetryDisplay {
    let state: CarTelemetryAttributes.ContentState
    let isStale: Bool

    /// Veraltete Daten dürfen nicht als aktueller Zustand erscheinen.
    var hasLiveData: Bool {
        state.isConnected && !isStale
    }

    var status: TileStatus {
        if isStale { return .stale }
        if !state.isConnected { return .disconnected }
        switch state.warningLevel {
        case .critical: return .critical
        case .caution: return .caution
        case .normal: return isWarmingUp ? .warmUp : .normal
        }
    }

    private var isWarmingUp: Bool {
        state.oilTemperature < state.warmOilTemperature
    }

    var statusText: String {
        switch status {
        case .stale: return "Daten veraltet"
        case .disconnected: return "Nicht verbunden"
        case .critical, .caution: return state.warningMessage
        case .warmUp: return state.isSimulated ? "Warmfahren · SIM" : "Warmfahren"
        case .normal: return state.isSimulated ? "Normal · SIM" : "Normal"
        }
    }

    func rawValue(_ metric: TelemetryMetric) -> Double {
        switch metric {
        case .boostPressure: return state.boostPressure
        case .oilPressure: return state.oilPressure
        case .oilTemperature: return state.oilTemperature
        case .coolantTemperature: return state.coolantTemperature
        case .engineRPM: return Double(state.engineRPM)
        case .intakeAirTemperature: return state.intakeAirTemperature
        case .batteryVoltage: return state.batteryVoltage
        }
    }

    /// Ohne aktuelle Daten erscheinen Striche statt alter Zahlen.
    func valueText(_ metric: TelemetryMetric) -> String {
        guard hasLiveData else { return "––" }
        return state.displaySettings.formattedValue(rawValue(metric), for: metric)
    }

    func unitText(_ metric: TelemetryMetric) -> String {
        state.displaySettings.unitSymbol(for: metric)
    }

    /// `true`, wenn die aktuelle Warnmeldung genau diese Messgröße betrifft.
    func isWarned(_ metric: TelemetryMetric) -> Bool {
        status.needsAttention && state.warningMessage.hasPrefix(metric.title)
    }

    func valueColor(_ metric: TelemetryMetric) -> Color {
        guard hasLiveData else { return Theme.Colors.textInactive }
        if isWarned(metric) { return status.color }
        if metric == .oilTemperature && isWarmingUp { return Theme.Colors.statusCaution }
        return Theme.Colors.textPrimary
    }

    func shortTitle(_ metric: TelemetryMetric) -> String {
        switch metric {
        case .boostPressure: return "LADE"
        case .oilPressure, .oilTemperature: return "ÖL"
        case .coolantTemperature: return "H₂O"
        case .engineRPM: return "DREHZ."
        case .intakeAirTemperature: return "LUFT"
        case .batteryVoltage: return "BATT."
        }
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
        let display = TelemetryDisplay(state: state, isStale: isStale)

        Group {
            if activityFamily == .small {
                CarPlayTileView(display: display)
            } else {
                LockScreenView(vehicleName: vehicleName, display: display)
            }
        }
        .background(Theme.Colors.background)
        .environment(\.colorScheme, .dark)
        .activityBackgroundTint(Theme.Colors.background)
        .activitySystemActionForegroundColor(Theme.Colors.textPrimary)
    }
}

/// Kachel für das CarPlay-Dashboard. Passt sich an 170×78 bis 240×100 Punkte an.
private struct CarPlayTileView: View {
    let display: TelemetryDisplay

    var body: some View {
        GeometryReader { proxy in
            let isTall = proxy.size.height >= 90

            VStack(spacing: Theme.Spacing.extraSmall) {
                StatusLine(display: display, size: Theme.FontSize.tileHeader)

                switch display.state.tileLayout {
                case .grid4:
                    grid(valueSize: isTall ? Theme.FontSize.tileValueRegular : Theme.FontSize.tileValueCompact)
                case .boostOilFocus:
                    focus(isTall: isTall, width: proxy.size.width)
                }
            }
            .padding(Theme.Spacing.tilePadding)
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .overlay {
            if display.status.needsAttention {
                RoundedRectangle(cornerRadius: Theme.Border.tileCornerRadius, style: .continuous)
                    .strokeBorder(display.status.color, lineWidth: Theme.Border.warningBorderWidth)
                    .padding(1)
            }
        }
    }

    private func grid(valueSize: CGFloat) -> some View {
        VStack(spacing: Theme.Spacing.extraSmall) {
            HStack(spacing: Theme.Spacing.small) {
                TileCell(display: display, metric: .boostPressure, valueSize: valueSize)
                TileCell(display: display, metric: .oilPressure, valueSize: valueSize)
            }
            HStack(spacing: Theme.Spacing.small) {
                TileCell(display: display, metric: .oilTemperature, valueSize: valueSize)
                TileCell(display: display, metric: .coolantTemperature, valueSize: valueSize)
            }
        }
    }

    private func focus(isTall: Bool, width: CGFloat) -> some View {
        let sideSize = isTall ? Theme.FontSize.tileValueRegular : Theme.FontSize.tileValueCompact

        return HStack(spacing: Theme.Spacing.small) {
            VStack(spacing: 0) {
                Text("LADE \(display.unitText(.boostPressure))")
                    .font(.system(size: Theme.FontSize.tileLabel + 1, weight: .heavy))
                    .foregroundStyle(display.state.accentTheme.color)
                Text(display.valueText(.boostPressure))
                    .font(.system(
                        size: isTall ? Theme.FontSize.tileHeroRegular : Theme.FontSize.tileHeroCompact,
                        weight: .heavy,
                        design: .rounded
                    ))
                    .monospacedDigit()
                    .foregroundStyle(display.valueColor(.boostPressure))
            }
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                Theme.Colors.card,
                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
            )

            VStack(spacing: Theme.Spacing.extraSmall) {
                TileCell(display: display, metric: .oilTemperature, valueSize: sideSize)
                TileCell(display: display, metric: .oilPressure, valueSize: sideSize)
            }
            .frame(width: width * 0.43)
        }
    }
}

private struct LockScreenView: View {
    let vehicleName: String
    let display: TelemetryDisplay

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.medium) {
            HStack(spacing: Theme.Spacing.medium) {
                Capsule()
                    .fill(display.state.accentTheme.color)
                    .frame(width: 4, height: 16)
                Text(vehicleName)
                    .font(.system(size: Theme.FontSize.title, weight: .semibold))
                    .foregroundStyle(Theme.Colors.textPrimary)
                    .lineLimit(1)
                Spacer(minLength: Theme.Spacing.medium)
                StatusLine(display: display, size: Theme.FontSize.title - 2)
            }
            HStack(spacing: Theme.Spacing.medium) {
                cell(.boostPressure)
                cell(.oilPressure)
                cell(.engineRPM)
            }
            HStack(spacing: Theme.Spacing.medium) {
                cell(.oilTemperature)
                cell(.coolantTemperature)
                cell(.batteryVoltage)
            }
        }
        .padding(Theme.Spacing.large)
        .overlay {
            if display.status.needsAttention {
                ContainerRelativeShape()
                    .strokeBorder(display.status.color, lineWidth: Theme.Border.warningBorderWidth)
            }
        }
    }

    private func cell(_ metric: TelemetryMetric) -> some View {
        MetricColumn(display: display, metric: metric, valueSize: Theme.FontSize.value)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Bausteine

/// Zustandszeile mit Symbol und Text in der Ampelfarbe.
private struct StatusLine: View {
    let display: TelemetryDisplay
    let size: CGFloat

    var body: some View {
        HStack(spacing: Theme.Spacing.small) {
            Image(systemName: display.status.symbolName)
            Text(display.statusText)
        }
        .font(.system(size: size, weight: .bold))
        .foregroundStyle(display.status.color)
        .lineLimit(1)
        .minimumScaleFactor(0.6)
    }
}

/// Wert einer CarPlay-Kachel: links Name und Einheit, rechts die große Zahl.
private struct TileCell: View {
    let display: TelemetryDisplay
    let metric: TelemetryMetric
    let valueSize: CGFloat

    var body: some View {
        HStack(spacing: Theme.Spacing.extraSmall) {
            VStack(alignment: .leading, spacing: 0) {
                Text(display.shortTitle(metric))
                    .foregroundStyle(display.state.accentTheme.color)
                Text(display.unitText(metric))
                    .foregroundStyle(Theme.Colors.textSecondary)
            }
            .font(.system(size: Theme.FontSize.tileLabel, weight: .heavy))
            .fixedSize()

            Spacer(minLength: 0)

            Text(display.valueText(metric))
                .font(.system(size: valueSize, weight: .heavy, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(display.valueColor(metric))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
        }
        .padding(.horizontal, Theme.Spacing.small)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(fillColor, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private var fillColor: Color {
        display.isWarned(metric) ? display.status.color.opacity(0.28) : Theme.Colors.card
    }
}

/// Beschriftung über dem Wert, für Sperrbildschirm und Dynamic Island.
private struct MetricColumn: View {
    let display: TelemetryDisplay
    let metric: TelemetryMetric
    let valueSize: CGFloat
    var alignment: HorizontalAlignment = .leading

    var body: some View {
        VStack(alignment: alignment, spacing: 0) {
            Text("\(metric.title) \(display.unitText(metric))")
                .font(.system(size: Theme.FontSize.label, weight: .semibold))
                .foregroundStyle(Theme.Colors.textSecondary)
            Text(display.valueText(metric))
                .font(.system(size: valueSize, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(display.valueColor(metric))
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
    }
}

/// Einzeiliger Wert für den unteren Bereich der ausgeklappten Dynamic Island.
private struct InlineMetric: View {
    let display: TelemetryDisplay
    let metric: TelemetryMetric

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.small) {
            Text(metric.title)
                .font(.system(size: Theme.FontSize.label, weight: .semibold))
                .foregroundStyle(Theme.Colors.textSecondary)
            Text("\(display.valueText(metric)) \(display.unitText(metric))")
                .font(.system(size: Theme.FontSize.title, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(display.valueColor(metric))
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
    }
}
