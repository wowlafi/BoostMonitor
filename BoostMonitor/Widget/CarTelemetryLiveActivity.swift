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

            let metrics = context.state.carPlayMetrics
            let first = metrics.first ?? .boost
            let second = metrics.dropFirst().first ?? .oilTemp
            let others = Array(metrics.dropFirst(2))

            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    MetricColumn(display: display, metric: first, valueSize: Theme.FontSize.heroValue)
                        .padding(.leading, Theme.Spacing.small)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    MetricColumn(
                        display: display,
                        metric: second,
                        valueSize: Theme.FontSize.heroValue,
                        alignment: .trailing
                    )
                    .padding(.trailing, Theme.Spacing.small)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: Theme.Spacing.small) {
                        if !others.isEmpty {
                            HStack(spacing: Theme.Spacing.medium) {
                                ForEach(others) { metric in
                                    InlineMetric(display: display, metric: metric)
                                        .frame(maxWidth: .infinity)
                                }
                            }
                        }
                        StatusLine(display: display, size: Theme.FontSize.label + 1)
                    }
                    .padding(.horizontal, Theme.Spacing.small)
                }
            } compactLeading: {
                HStack(spacing: Theme.Spacing.extraSmall) {
                    Image(systemName: first.symbolName)
                        .foregroundStyle(display.state.accentColor)
                    Text(display.valueText(first))
                        .monospacedDigit()
                        .foregroundStyle(display.valueColor(first))
                }
                .font(display.font(Theme.FontSize.island, .value))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            } compactTrailing: {
                // Bei einer Warnung zeigt die rechte Seite zusätzlich das Warnsymbol.
                HStack(spacing: Theme.Spacing.extraSmall) {
                    if display.status.needsAttention {
                        Image(systemName: display.status.symbolName)
                            .foregroundStyle(display.status.color)
                    }
                    Text(display.compactText(second))
                        .monospacedDigit()
                        .foregroundStyle(display.valueColor(second))
                }
                .font(display.font(Theme.FontSize.island, .value))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            } minimal: {
                if display.status.needsAttention || !display.hasLiveData {
                    Image(systemName: display.status.symbolName)
                        .foregroundStyle(display.status.color)
                } else {
                    Text(display.valueText(first))
                        .font(display.font(Theme.FontSize.label, .value))
                        .monospacedDigit()
                        .foregroundStyle(display.status.color)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
            }
            .keylineTint(display.status.needsAttention ? display.status.color : context.state.accentColor)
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
        case .critical: return "exclamationmark.triangle.fill"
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

    /// Die Sprache reist im Zustand mit, damit keine App Group nötig ist.
    var language: AppLanguage { state.language }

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
        guard let oilTemperature = state.oilTemperature else { return false }
        return oilTemperature < state.warmOilTemperature
    }

    var statusText: String {
        switch status {
        case .stale: return L10n.staleData.text(language)
        case .disconnected: return L10n.notConnected.text(language)
        case .critical, .caution: return state.warningMessage
        case .warmUp: return L10n.warmingUp.text(language) + (state.isSimulated ? " · SIM" : "")
        case .normal: return state.isSimulated ? "Normal · SIM" : "Normal"
        }
    }

    /// Die in der App gewählte Schriftart, in fester Stärke und Größe,
    /// weil der Platz in Kachel und Dynamic Island knapp ist.
    func font(_ size: CGFloat, _ role: TextRole = .label) -> Font {
        Typography(style: state.fontStyle, weight: .heavy, scale: .normal).font(size, role)
    }

    /// Ohne aktuelle Daten erscheinen Striche statt alter Zahlen, bei Werten, die
    /// das Fahrzeug nicht liefert, "n/a".
    func valueText(_ metric: TelemetryMetric) -> String {
        guard hasLiveData else { return "––" }
        guard let value = state.value(for: metric) else { return metric == .gear ? "—" : "n/a" }
        return state.displaySettings.formattedValue(value, for: metric, language: language)
    }

    /// Kurzform für die Dynamic Island, Temperaturen mit Gradzeichen.
    func compactText(_ metric: TelemetryMetric) -> String {
        let isTemperature = metric.spec.kind == .temperature && state.value(for: metric) != nil
        return valueText(metric) + (isTemperature ? "°" : "")
    }

    func unitText(_ metric: TelemetryMetric) -> String {
        state.displaySettings.unitSymbol(for: metric)
    }

    /// `true`, wenn die aktuelle Warnmeldung genau diese Messgröße betrifft.
    func isWarned(_ metric: TelemetryMetric) -> Bool {
        status.needsAttention && state.warningMessage.hasPrefix(metric.title(in: language))
    }

    /// Die Zelle eines kritischen Werts ist rot gefüllt, darauf ist alles weiß.
    func isOnAlarmFill(_ metric: TelemetryMetric) -> Bool {
        status == .critical && isWarned(metric)
    }

    func cellFill(_ metric: TelemetryMetric) -> Color {
        guard isWarned(metric) else { return Theme.Colors.card }
        return status.color.opacity(status == .critical ? 0.6 : 0.28)
    }

    func valueColor(_ metric: TelemetryMetric) -> Color {
        guard hasLiveData, state.value(for: metric) != nil else { return Theme.Colors.textInactive }
        if isWarned(metric) { return status.color }
        if metric == .oilTemp && isWarmingUp { return Theme.Colors.statusCaution }
        return Theme.Colors.textPrimary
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

    private var metrics: [TelemetryMetric] { display.state.carPlayMetrics }

    var body: some View {
        GeometryReader { proxy in
            let isTall = proxy.size.height >= 90

            VStack(spacing: Theme.Spacing.extraSmall) {
                StatusLine(display: display, size: Theme.FontSize.tileHeader)

                switch display.state.tileLayout {
                case .grid4:
                    grid(isTall: isTall)
                case .boostOilFocus:
                    focus(isTall: isTall, width: proxy.size.width)
                }
            }
            .padding(Theme.Spacing.tilePadding)
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .background(display.status == .critical ? Theme.Colors.alarmBackground : Color.clear)
        .overlay {
            if display.status.needsAttention {
                WarningFrame(
                    shape: RoundedRectangle(cornerRadius: Theme.Border.tileCornerRadius, style: .continuous),
                    status: display.status
                )
                .padding(1)
            }
        }
    }

    /// 2 oder 3 Werte stehen als hohe Spalten nebeneinander, 4 Werte im 2×2-Raster.
    @ViewBuilder
    private func grid(isTall: Bool) -> some View {
        if metrics.count <= 3 {
            let large = isTall ? Theme.FontSize.tileHeroRegular : Theme.FontSize.tileHeroCompact
            let medium = isTall ? Theme.FontSize.tileValueRegular : Theme.FontSize.tileValueCompact

            HStack(spacing: Theme.Spacing.small) {
                ForEach(metrics) { metric in
                    HeroCell(display: display, metric: metric, valueSize: metrics.count == 2 ? large : medium)
                }
            }
        } else {
            let valueSize = isTall ? Theme.FontSize.tileValueRegular : Theme.FontSize.tileValueCompact

            VStack(spacing: Theme.Spacing.extraSmall) {
                HStack(spacing: Theme.Spacing.small) {
                    ForEach(metrics.prefix(2)) { metric in
                        TileCell(display: display, metric: metric, valueSize: valueSize)
                    }
                }
                HStack(spacing: Theme.Spacing.small) {
                    ForEach(metrics.dropFirst(2)) { metric in
                        TileCell(display: display, metric: metric, valueSize: valueSize)
                    }
                }
            }
        }
    }

    private func focus(isTall: Bool, width: CGFloat) -> some View {
        let others = Array(metrics.dropFirst())
        let regular = isTall ? Theme.FontSize.tileValueRegular : Theme.FontSize.tileValueCompact
        let sideSize = others.count > 2 ? regular * 0.7 : regular

        return HStack(spacing: Theme.Spacing.small) {
            HeroCell(
                display: display,
                metric: metrics.first ?? .boost,
                valueSize: isTall ? Theme.FontSize.tileHeroRegular : Theme.FontSize.tileHeroCompact
            )

            VStack(spacing: Theme.Spacing.extraSmall) {
                ForEach(others) { metric in
                    TileCell(display: display, metric: metric, valueSize: sideSize)
                }
            }
            .frame(width: width * 0.43)
        }
    }
}

private struct LockScreenView: View {
    let vehicleName: String
    let display: TelemetryDisplay

    /// Zuerst die Werte der CarPlay-Kachel, dann weitere bis insgesamt sechs.
    private var rows: [[TelemetryMetric]] {
        let chosen = display.state.carPlayMetrics
        // Weitere Werte nur, wenn sie wirklich geliefert werden.
        let others = TelemetryMetric.allCases.filter {
            !chosen.contains($0) && !TelemetryMetric.addedInPhase5.contains($0)
                && !TelemetryMetric.notInLiveActivity.contains($0)
                && display.state.value(for: $0) != nil
        }
        let shown = Array((chosen + others).prefix(6))
        return [Array(shown.prefix(3)), Array(shown.dropFirst(3))].filter { !$0.isEmpty }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.medium) {
            HStack(spacing: Theme.Spacing.medium) {
                Capsule()
                    .fill(display.state.accentColor)
                    .frame(width: 4, height: 16)
                Text(display.state.profileName ?? vehicleName)
                    .font(display.font(Theme.FontSize.title))
                    .foregroundStyle(Theme.Colors.textPrimary)
                    .lineLimit(1)
                Spacer(minLength: Theme.Spacing.medium)
                StatusLine(display: display, size: Theme.FontSize.title - 2)
            }
            ForEach(rows, id: \.self) { row in
                HStack(spacing: Theme.Spacing.medium) {
                    ForEach(row) { metric in
                        cell(metric)
                    }
                }
            }
        }
        .padding(Theme.Spacing.large)
        .overlay {
            if display.status.needsAttention {
                WarningFrame(shape: ContainerRelativeShape(), status: display.status)
            }
        }
    }

    private func cell(_ metric: TelemetryMetric) -> some View {
        MetricColumn(display: display, metric: metric, valueSize: Theme.FontSize.value)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Bausteine

/// Warnrahmen. Kritisch ist er doppelt (weiß außen, Signalrot innen) und damit auch
/// bei rotem Design eindeutig.
private struct WarningFrame<Outline: InsettableShape>: View {
    let shape: Outline
    let status: TileStatus

    var body: some View {
        if status == .critical {
            ZStack {
                shape.strokeBorder(Theme.Colors.statusCritical, lineWidth: 6)
                shape.strokeBorder(Color.white, lineWidth: 2.5)
            }
        } else {
            shape.strokeBorder(status.color, lineWidth: Theme.Border.warningBorderWidth)
        }
    }
}

/// Zustandszeile mit Symbol und Text in der Ampelfarbe.
private struct StatusLine: View {
    let display: TelemetryDisplay
    let size: CGFloat

    var body: some View {
        let isCritical = display.status == .critical

        HStack(spacing: Theme.Spacing.small) {
            Image(systemName: display.status.symbolName)
                .foregroundStyle(isCritical ? Theme.Colors.statusCaution : display.status.color)
            Text(display.statusText)
                .foregroundStyle(isCritical ? Color.white : display.status.color)
        }
        .font(display.font(size))
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .padding(.horizontal, isCritical ? Theme.Spacing.medium : 0)
        .background(isCritical ? Theme.Colors.alarmBackground : Color.clear, in: Capsule())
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
                Text(metric.shortLabel(in: display.language))
                    .foregroundStyle(display.isOnAlarmFill(metric) ? Color.white : display.state.accentColor)
                Text(display.unitText(metric))
                    .foregroundStyle(display.isOnAlarmFill(metric) ? Color.white : Theme.Colors.textSecondary)
            }
            .font(display.font(Theme.FontSize.tileLabel))
            .lineLimit(1)
            .minimumScaleFactor(0.6)

            Spacer(minLength: 0)

            Text(display.valueText(metric))
                .font(display.font(valueSize, .value))
                .monospacedDigit()
                .foregroundStyle(display.isOnAlarmFill(metric) ? Color.white : display.valueColor(metric))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .layoutPriority(1)
        }
        .padding(.horizontal, Theme.Spacing.small)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(display.cellFill(metric), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

/// Name über einer großen Zahl, für die CarPlay-Kachel.
private struct HeroCell: View {
    let display: TelemetryDisplay
    let metric: TelemetryMetric
    let valueSize: CGFloat

    var body: some View {
        VStack(spacing: 0) {
            Text("\(metric.shortLabel(in: display.language)) \(display.unitText(metric))")
                .font(display.font(Theme.FontSize.tileLabel + 1))
                .foregroundStyle(display.isOnAlarmFill(metric) ? Color.white : display.state.accentColor)
            Text(display.valueText(metric))
                .font(display.font(valueSize, .value))
                .monospacedDigit()
                .foregroundStyle(display.isOnAlarmFill(metric) ? Color.white : display.valueColor(metric))
        }
        .lineLimit(1)
        .minimumScaleFactor(0.4)
        .padding(.horizontal, Theme.Spacing.extraSmall)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(display.cellFill(metric), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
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
            Text("\(metric.title(in: display.language)) \(display.unitText(metric))")
                .font(display.font(Theme.FontSize.label))
                .foregroundStyle(Theme.Colors.textSecondary)
            Text(display.valueText(metric))
                .font(display.font(valueSize, .value))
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
            Text(metric.title(in: display.language))
                .font(display.font(Theme.FontSize.label))
                .foregroundStyle(Theme.Colors.textSecondary)
            Text("\(display.valueText(metric)) \(display.unitText(metric))")
                .font(display.font(Theme.FontSize.title, .value))
                .monospacedDigit()
                .foregroundStyle(display.valueColor(metric))
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
    }
}
