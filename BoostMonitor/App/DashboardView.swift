import SwiftUI

// MARK: - Schaltblitz-Quelle

/// Größe, an die die LED-Leiste gekoppelt ist.
enum ShiftLightSource: String, CaseIterable, Identifiable, Sendable {
    case engineRPM
    case boostPressure

    var id: String { rawValue }

    var title: String {
        switch self {
        case .engineRPM: return "Drehzahl"
        case .boostPressure: return "Ladedruck"
        }
    }
}

// MARK: - Dashboard

struct DashboardView: View {
    @Environment(TelemetryManager.self) private var manager
    @AppStorage(SettingsKey.shiftLightSource) private var shiftLightSource = ShiftLightSource.engineRPM
    @AppStorage(SettingsKey.shiftPointRPM) private var shiftPointRPM = 6_200.0

    /// Ladedruck in bar, ab dem die Leiste blinkt.
    private let boostShiftPoint = 1.35

    var body: some View {
        GeometryReader { proxy in
            Group {
                if proxy.size.width > proxy.size.height {
                    landscapeLayout
                } else {
                    portraitLayout
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .background(Theme.Colors.background.ignoresSafeArea())
    }

    /// Messwerte nur, solange wirklich Daten ankommen.
    private var live: CarTelemetryData? {
        manager.isRunning && manager.connection.isConnected ? manager.current : nil
    }

    private var settings: DisplaySettings { manager.displaySettings }
    private var accent: Color { manager.displaySettings.accentTheme.color }

    // MARK: Hochformat

    private var portraitLayout: some View {
        ScrollView {
            VStack(spacing: 12) {
                shiftLight
                header
                messages
                WarmUpBadge(
                    oilTemperature: live?.oilTemperature,
                    target: manager.thresholds.warmOilTemperature,
                    settings: settings
                )
                HStack(spacing: 10) {
                    boostGauge
                    oilPressureGauge
                }
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible())], spacing: 10) {
                    tile(.oilTemperature)
                    tile(.coolantTemperature)
                    tile(.intakeAirTemperature)
                    tile(.batteryVoltage)
                }
                tile(.engineRPM)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .safeAreaInset(edge: .bottom) {
            controls(compact: false)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Theme.Colors.background)
        }
    }

    // MARK: Querformat

    private var landscapeLayout: some View {
        VStack(spacing: 6) {
            shiftLight
            messages
            HStack(spacing: 16) {
                boostGauge
                VStack(spacing: 8) {
                    WarmUpBadge(
                        oilTemperature: live?.oilTemperature,
                        target: manager.thresholds.warmOilTemperature,
                        settings: settings
                    )
                    compactValue(.oilTemperature)
                    compactValue(.coolantTemperature)
                    compactValue(.intakeAirTemperature)
                    compactValue(.engineRPM)
                    compactValue(.batteryVoltage)
                    controls(compact: true)
                }
                .frame(width: 230)
                oilPressureGauge
            }
            .frame(maxHeight: .infinity)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
    }

    // MARK: Kopfbereich

    private var shiftLight: some View {
        let value: Double?
        let start: Double
        let limit: Double
        switch shiftLightSource {
        case .engineRPM:
            value = live?.engineRPM
            start = shiftPointRPM * 0.5
            limit = shiftPointRPM
        case .boostPressure:
            value = live?.boostPressure
            start = 0
            limit = boostShiftPoint
        }
        let fraction = value.map { ($0 - start) / (limit - start) } ?? 0
        return ShiftLightBar(fraction: fraction)
    }

    private var header: some View {
        HStack {
            Label(
                manager.connection.title,
                systemImage: manager.connection.isConnected ? "dot.radiowaves.left.and.right" : "wifi.slash"
            )
            .foregroundStyle(manager.connection.isConnected ? accent : Theme.Colors.textInactive)
            Spacer()
            Label(
                manager.isLiveActivityActive ? "Live Activity an" : "Live Activity aus",
                systemImage: manager.isLiveActivityActive ? "car.fill" : "car"
            )
            .foregroundStyle(manager.isLiveActivityActive ? accent : Theme.Colors.textInactive)
        }
        .font(.system(size: 13, weight: .semibold))
    }

    @ViewBuilder
    private var messages: some View {
        if manager.warning.level != .normal {
            Label(manager.warning.message, systemImage: "exclamationmark.triangle.fill")
                .font(.system(size: 16, weight: .heavy))
                .foregroundStyle(.black)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .background(warningColor, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        if let errorMessage = manager.errorMessage {
            Button {
                manager.clearError()
            } label: {
                HStack {
                    Text(errorMessage)
                        .multilineTextAlignment(.leading)
                    Spacer(minLength: 8)
                    Image(systemName: "xmark.circle.fill")
                }
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.Colors.statusCritical)
                .padding(8)
                .background(Theme.Colors.card, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            .buttonStyle(.plain)
        }
    }

    private var warningColor: Color {
        manager.warning.level == .critical ? Theme.Colors.statusCritical : Theme.Colors.statusCaution
    }

    // MARK: Rundinstrumente

    private var boostGauge: some View {
        let scale: GaugeScale
        switch settings.pressureUnit {
        case .bar: scale = GaugeScale(minimum: -1, maximum: 2, majorStep: 0.5, minorDivisions: 5)
        case .psi: scale = GaugeScale(minimum: -15, maximum: 30, majorStep: 5, minorDivisions: 5)
        }
        let caution = settings.converted(WarningLimits.boostCaution, for: .boostPressure)
        let critical = settings.converted(WarningLimits.boostCritical, for: .boostPressure)

        return gauge(
            .boostPressure,
            scale: scale,
            zones: [
                GaugeZone(from: caution, to: critical, color: Theme.Colors.statusCaution),
                GaugeZone(from: critical, to: scale.maximum, color: Theme.Colors.statusCritical)
            ]
        )
    }

    private var oilPressureGauge: some View {
        let scale: GaugeScale
        switch settings.pressureUnit {
        case .bar: scale = GaugeScale(minimum: 0, maximum: 7, majorStep: 1, minorDivisions: 5)
        case .psi: scale = GaugeScale(minimum: 0, maximum: 100, majorStep: 20, minorDivisions: 4)
        }
        // Der Warnbogen wandert mit der Drehzahl, genau wie die Warnregel.
        let rpm = max(live?.engineRPM ?? 850, 850)
        let minimum = WarningLimits.minimumOilPressure(rpm: rpm)
        let critical = settings.converted(minimum, for: .oilPressure)
        let caution = settings.converted(minimum + WarningLimits.oilPressureMargin, for: .oilPressure)

        return gauge(
            .oilPressure,
            scale: scale,
            zones: [
                GaugeZone(from: scale.minimum, to: critical, color: Theme.Colors.statusCritical),
                GaugeZone(from: critical, to: caution, color: Theme.Colors.statusCaution)
            ]
        )
    }

    private func gauge(_ metric: TelemetryMetric, scale: GaugeScale, zones: [GaugeZone]) -> some View {
        let value = live?[metric]
        let peak = manager.peaks[metric]?.maximum

        return RoundGauge(
            title: metric.title.uppercased(),
            unit: settings.unitSymbol(for: metric),
            valueText: value.map { settings.formattedValue($0, for: metric) } ?? "––",
            peakText: peak.map { settings.formattedValue($0, for: metric) } ?? "––",
            value: value.map { settings.converted($0, for: metric) },
            peak: peak.map { settings.converted($0, for: metric) },
            scale: scale,
            zones: zones,
            accent: accent,
            valueColor: isWarned(metric) ? warningColor : Theme.Colors.textPrimary
        )
    }

    // MARK: Datenkacheln

    private func isWarned(_ metric: TelemetryMetric) -> Bool {
        manager.warning.level != .normal && manager.warning.message.hasPrefix(metric.title)
    }

    private func valueColor(_ metric: TelemetryMetric) -> Color {
        guard live != nil else { return Theme.Colors.textInactive }
        return isWarned(metric) ? warningColor : Theme.Colors.textPrimary
    }

    private func valueText(_ metric: TelemetryMetric) -> String {
        live.map { settings.formattedValue($0[metric], for: metric) } ?? "––"
    }

    private func tile(_ metric: TelemetryMetric) -> some View {
        let peak = manager.peaks[metric]

        return VStack(alignment: .leading, spacing: 4) {
            Text(metric.title.uppercased())
                .font(.system(size: 11, weight: .heavy))
                .foregroundStyle(accent)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(valueText(metric))
                    .font(.system(size: 34, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(valueColor(metric))
                Text(settings.unitSymbol(for: metric))
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(Theme.Colors.textSecondary)
            }
            HStack {
                Text("Min \(peak.map { settings.formattedValue($0.minimum, for: metric) } ?? "––")")
                Spacer(minLength: 4)
                Text("Max \(peak.map { settings.formattedValue($0.maximum, for: metric) } ?? "––")")
            }
            .font(.system(size: 12, weight: .semibold))
            .monospacedDigit()
            .foregroundStyle(Theme.Colors.textSecondary)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.Colors.card, in: RoundedRectangle(cornerRadius: Theme.Border.tileCornerRadius, style: .continuous))
        .overlay {
            if isWarned(metric) {
                RoundedRectangle(cornerRadius: Theme.Border.tileCornerRadius, style: .continuous)
                    .strokeBorder(warningColor, lineWidth: Theme.Border.warningBorderWidth)
            }
        }
    }

    private func compactValue(_ metric: TelemetryMetric) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(metric.title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Theme.Colors.textSecondary)
            Spacer(minLength: 4)
            Text(valueText(metric))
                .font(.system(size: 20, weight: .heavy, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(valueColor(metric))
            Text(settings.unitSymbol(for: metric))
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(Theme.Colors.textSecondary)
                .frame(width: 28, alignment: .leading)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .frame(maxHeight: .infinity)
    }

    // MARK: Steuerung

    private func controls(compact: Bool) -> some View {
        HStack(spacing: 8) {
            ControlButton(
                title: manager.isRunning ? "Stopp" : (manager.dataSourceMode == .simulation ? "Simulation" : "Verbinden"),
                systemImage: manager.isRunning ? "stop.fill" : "play.fill",
                isActive: manager.isRunning,
                accent: accent,
                compact: compact
            ) {
                manager.toggleDataSource()
            }
            ControlButton(
                title: manager.isLiveActivityActive ? "Activity aus" : "Live Activity",
                systemImage: manager.isLiveActivityActive ? "car.fill" : "car",
                isActive: manager.isLiveActivityActive,
                accent: accent,
                compact: compact
            ) {
                manager.toggleLiveActivity()
            }
            ControlButton(
                title: "Peaks Reset",
                systemImage: "arrow.counterclockwise",
                isActive: false,
                accent: accent,
                compact: compact
            ) {
                manager.resetPeaks()
            }
            .disabled(manager.peaks.isEmpty)
            .opacity(manager.peaks.isEmpty ? 0.4 : 1)
        }
    }
}

// MARK: - Bedienknopf

private struct ControlButton: View {
    let title: String
    let systemImage: String
    let isActive: Bool
    let accent: Color
    let compact: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: systemImage)
                    .font(.system(size: compact ? 16 : 18, weight: .bold))
                if !compact {
                    Text(title)
                        .font(.system(size: 12, weight: .bold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
            }
            .foregroundStyle(isActive ? Color.black : Theme.Colors.textPrimary)
            .frame(maxWidth: .infinity, minHeight: compact ? 38 : 50)
            .background(
                isActive ? accent : Theme.Colors.card,
                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }
}

// MARK: - Warmfahr-Badge

private struct WarmUpBadge: View {
    let oilTemperature: Double?
    let target: Double
    let settings: DisplaySettings

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: symbolName)
            Text(text)
                .monospacedDigit()
        }
        .font(.system(size: 17, weight: .heavy, design: .rounded))
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .foregroundStyle(color)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 10)
        .padding(.vertical, 9)
        .background(color.opacity(0.18), in: Capsule())
        .overlay(Capsule().strokeBorder(color, lineWidth: 1.5))
        .animation(.easeInOut(duration: 0.3), value: color)
    }

    private var isWarm: Bool {
        (oilTemperature ?? 0) >= target
    }

    private var text: String {
        guard let oilTemperature else { return "Keine Daten" }
        let formatted = settings.formatted(oilTemperature, for: .oilTemperature)
        return isWarm ? "Frei – Öl \(formatted)" : "Warmfahren – Öl \(formatted)"
    }

    private var symbolName: String {
        guard oilTemperature != nil else { return "thermometer.medium.slash" }
        return isWarm ? "checkmark.circle.fill" : "thermometer.low"
    }

    /// Blau bei kaltem Öl, Gelb ab 20 °C unter dem Ziel, danach Grün.
    private var color: Color {
        guard let oilTemperature else { return Theme.Colors.textInactive }
        if isWarm { return Theme.Colors.statusNormal }
        return oilTemperature >= target - 20 ? Theme.Colors.statusCaution : AccentTheme.oemBlue.color
    }
}

// MARK: - LED-Leiste

/// 15 LEDs: Grün, Gelb, Rot. Ab dem Schaltpunkt (`fraction` >= 1) blinkt alles rot.
private struct ShiftLightBar: View {
    let fraction: Double

    private let count = 15

    var body: some View {
        if fraction >= 1 {
            TimelineView(.periodic(from: .now, by: 0.1)) { timeline in
                let isOn = Int(timeline.date.timeIntervalSinceReferenceDate * 10) % 2 == 0
                leds { _ in isOn ? Theme.Colors.statusCritical : nil }
            }
        } else {
            let lit = Int((max(fraction, 0) * Double(count)).rounded(.down))
            leds { index in index < lit ? color(for: index) : nil }
        }
    }

    private func color(for index: Int) -> Color {
        if index < 5 { return Theme.Colors.statusNormal }
        if index < 10 { return Theme.Colors.statusCaution }
        return Theme.Colors.statusCritical
    }

    private func leds(_ litColor: @escaping (Int) -> Color?) -> some View {
        HStack(spacing: 4) {
            ForEach(0..<count, id: \.self) { index in
                let color = litColor(index)
                Capsule()
                    .fill(color ?? Theme.Colors.card)
                    .frame(height: 12)
                    .shadow(color: color ?? .clear, radius: 5)
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Rundinstrument

/// Skala eines Instruments in der angezeigten Einheit.
private struct GaugeScale: Sendable {
    let minimum: Double
    let maximum: Double
    let majorStep: Double
    let minorDivisions: Int

    /// Der Zeigerbogen beginnt unten links und überstreicht 270 Grad.
    static let startDegrees = 135.0
    static let sweepDegrees = 270.0

    func fraction(_ value: Double) -> Double {
        min(max((value - minimum) / (maximum - minimum), 0), 1)
    }

    static func angle(_ fraction: Double) -> Angle {
        .degrees(startDegrees + sweepDegrees * fraction)
    }
}

private struct GaugeZone: Sendable {
    let from: Double
    let to: Double
    let color: Color
}

private func gaugePoint(center: CGPoint, radius: CGFloat, angle: Angle) -> CGPoint {
    CGPoint(
        x: center.x + radius * CGFloat(cos(angle.radians)),
        y: center.y + radius * CGFloat(sin(angle.radians))
    )
}

private struct RoundGauge: View {
    let title: String
    let unit: String
    let valueText: String
    let peakText: String
    let value: Double?
    let peak: Double?
    let scale: GaugeScale
    let zones: [GaugeZone]
    let accent: Color
    let valueColor: Color

    var body: some View {
        GeometryReader { proxy in
            let size = min(proxy.size.width, proxy.size.height)

            ZStack {
                GaugeDial(scale: scale, zones: zones, accent: accent)

                if let peak {
                    PeakMarker(fraction: scale.fraction(peak))
                        .fill(Theme.Colors.statusCaution)
                        .animation(.easeOut(duration: 0.2), value: peak)
                }

                GaugeNeedle(fraction: scale.fraction(value ?? scale.minimum))
                    .fill(accent)
                    .shadow(color: accent.opacity(0.8), radius: 4)
                    .animation(.easeOut(duration: 0.18), value: value)

                Circle()
                    .fill(Theme.Colors.card)
                    .overlay(Circle().strokeBorder(accent, lineWidth: 2))
                    .frame(width: size * 0.12, height: size * 0.12)

                Text(title)
                    .font(.system(size: size * 0.065, weight: .heavy))
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .offset(y: -size * 0.16)

                Text(valueText)
                    .font(.system(size: size * 0.17, weight: .black, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(valueColor)
                    .offset(y: size * 0.22)

                VStack(spacing: 0) {
                    Text(unit)
                        .foregroundStyle(accent)
                    Text("Max \(peakText)")
                        .monospacedDigit()
                        .foregroundStyle(Theme.Colors.statusCaution)
                }
                .font(.system(size: size * 0.06, weight: .bold))
                .offset(y: size * 0.37)
            }
            .lineLimit(1)
            .frame(width: size, height: size)
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title) \(valueText) \(unit), Maximum \(peakText)")
    }
}

/// Unbewegliches Zifferblatt: Ring, Warnbögen, Teilstriche und Zahlen.
private struct GaugeDial: View {
    let scale: GaugeScale
    let zones: [GaugeZone]
    let accent: Color

    var body: some View {
        Canvas { context, size in
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let radius = min(size.width, size.height) / 2

            let face = Path(ellipseIn: CGRect(
                x: center.x - radius + 1,
                y: center.y - radius + 1,
                width: radius * 2 - 2,
                height: radius * 2 - 2
            ))
            context.fill(face, with: .radialGradient(
                Gradient(colors: [Theme.Colors.background, Theme.rgb(0x111114)]),
                center: center,
                startRadius: 0,
                endRadius: radius
            ))
            context.stroke(face, with: .color(accent.opacity(0.45)), lineWidth: 1.5)

            func arc(from start: Double, to end: Double) -> Path {
                var path = Path()
                path.addArc(
                    center: center,
                    radius: radius * 0.91,
                    startAngle: GaugeScale.angle(start),
                    endAngle: GaugeScale.angle(end),
                    clockwise: false
                )
                return path
            }

            let arcWidth = radius * 0.07
            context.stroke(arc(from: 0, to: 1), with: .color(Theme.rgb(0x2A2A2F)), lineWidth: arcWidth)
            for zone in zones {
                let start = scale.fraction(zone.from)
                let end = scale.fraction(zone.to)
                if end > start {
                    context.stroke(arc(from: start, to: end), with: .color(zone.color), lineWidth: arcWidth)
                }
            }

            let majorCount = max(Int(((scale.maximum - scale.minimum) / scale.majorStep).rounded()), 1)
            let tickCount = majorCount * scale.minorDivisions
            for index in 0...tickCount {
                let isMajor = index % scale.minorDivisions == 0
                let angle = GaugeScale.angle(Double(index) / Double(tickCount))
                var tick = Path()
                tick.move(to: gaugePoint(center: center, radius: radius * (isMajor ? 0.74 : 0.80), angle: angle))
                tick.addLine(to: gaugePoint(center: center, radius: radius * 0.85, angle: angle))
                context.stroke(
                    tick,
                    with: .color(isMajor ? Theme.Colors.textPrimary : Theme.Colors.textInactive),
                    lineWidth: isMajor ? 2 : 1
                )

                if isMajor {
                    let number = scale.minimum + Double(index / scale.minorDivisions) * scale.majorStep
                    let label = number.formatted(
                        .number.precision(.fractionLength(0...1)).locale(Locale(identifier: "de_DE"))
                    )
                    context.draw(
                        Text(label)
                            .font(.system(size: radius * 0.11, weight: .bold, design: .rounded))
                            .foregroundStyle(Theme.Colors.textSecondary),
                        at: gaugePoint(center: center, radius: radius * 0.62, angle: angle)
                    )
                }
            }
        }
    }
}

/// Zeiger. Über `animatableData` gleitet er flüssig zum neuen Wert.
private struct GaugeNeedle: Shape {
    var fraction: Double

    var animatableData: Double {
        get { fraction }
        set { fraction = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let radius = min(rect.width, rect.height) / 2
        let angle = GaugeScale.angle(fraction)
        let side = Angle.degrees(90)

        var path = Path()
        path.move(to: gaugePoint(center: center, radius: radius * 0.83, angle: angle))
        path.addLine(to: gaugePoint(center: center, radius: radius * 0.04, angle: angle + side))
        path.addLine(to: gaugePoint(center: center, radius: radius * 0.14, angle: angle + .degrees(180)))
        path.addLine(to: gaugePoint(center: center, radius: radius * 0.04, angle: angle - side))
        path.closeSubpath()
        return path
    }
}

/// Schleppzeiger: Dreieck am Rand beim bisher höchsten Wert.
private struct PeakMarker: Shape {
    var fraction: Double

    var animatableData: Double {
        get { fraction }
        set { fraction = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let radius = min(rect.width, rect.height) / 2
        let angle = GaugeScale.angle(fraction)
        let spread = Angle.degrees(4)

        var path = Path()
        path.move(to: gaugePoint(center: center, radius: radius * 0.80, angle: angle))
        path.addLine(to: gaugePoint(center: center, radius: radius * 0.99, angle: angle + spread))
        path.addLine(to: gaugePoint(center: center, radius: radius * 0.99, angle: angle - spread))
        path.closeSubpath()
        return path
    }
}
