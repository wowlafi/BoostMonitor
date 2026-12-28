import SwiftUI

// MARK: - Anzeigedaten

/// Farbiger Warnbereich auf einer Skala, in der angezeigten Einheit.
struct GaugeZone: Equatable, Sendable {
    let from: Double
    let to: Double
    let color: Color
}

/// Alles, was Instrumente, Kacheln und Zeilen zum Darstellen eines Werts brauchen.
struct MetricReading {
    let metric: TelemetryMetric
    let unit: String
    let valueText: String
    let minimumText: String
    let maximumText: String
    /// Aktueller Wert in der angezeigten Einheit. `nil` ohne Live-Daten oder wenn
    /// das Fahrzeug den Wert nicht liefert.
    let value: Double?
    /// Bisheriges Maximum in der angezeigten Einheit.
    let peak: Double?
    let scale: MetricScale
    let zones: [GaugeZone]
    let isWarned: Bool
    let warningColor: Color
    /// Dauer der linearen Bewegung zum neuen Wert in Sekunden.
    var glide = 0.1

    var valueColor: Color {
        if value == nil { return Theme.Colors.textInactive }
        return isWarned ? warningColor : Theme.Colors.textPrimary
    }

    /// Farbe des Warnbereichs, in dem der Wert gerade liegt, sonst `fallback`.
    func indicatorColor(fallback: Color) -> Color {
        guard let value else { return fallback }
        return zones.first { value >= $0.from && value <= $0.to }?.color ?? fallback
    }

    /// Fester Beispielwert für die Vorschau in den Einstellungen.
    static func sample(settings: DisplaySettings, metric: TelemetryMetric) -> MetricReading {
        let range = metric.valueRange
        let span = range.upperBound - range.lowerBound
        let value = range.lowerBound + span * 0.68
        let peak = range.lowerBound + span * 0.82

        return MetricReading(
            metric: metric,
            unit: settings.unitSymbol(for: metric),
            valueText: settings.formattedValue(value, for: metric),
            minimumText: settings.formattedValue(range.lowerBound + span * 0.2, for: metric),
            maximumText: settings.formattedValue(peak, for: metric),
            value: settings.converted(value, for: metric),
            peak: settings.converted(peak, for: metric),
            scale: settings.scale(for: metric),
            zones: [],
            isWarned: false,
            warningColor: Theme.Colors.statusCaution
        )
    }
}

extension TelemetryManager {
    /// Messwerte nur, solange wirklich Daten ankommen.
    var liveData: CarTelemetryData? {
        isRunning && connection.isConnected ? current : nil
    }

    var warningColor: Color {
        warning.level == .critical ? Theme.Colors.statusCritical : Theme.Colors.statusCaution
    }

    func reading(for metric: TelemetryMetric) -> MetricReading {
        let settings = displaySettings
        let live = liveData
        let value = live?[metric]
        let peak = peaks[metric]
        let scale = profile.scale(for: metric, settings: settings)

        return MetricReading(
            metric: metric,
            unit: settings.unitSymbol(for: metric),
            // "––" = gerade keine Daten, "n/a" = vom Fahrzeug nicht unterstützt.
            valueText: value.map { settings.formattedValue($0, for: metric) } ?? (live == nil ? "––" : (metric == .gear ? "—" : "n/a")),
            minimumText: peak.map { settings.formattedValue($0.minimum, for: metric) } ?? "––",
            maximumText: peak.map { settings.formattedValue($0.maximum, for: metric) } ?? "––",
            value: value.map { settings.converted($0, for: metric) },
            peak: peak.map { settings.converted($0.maximum, for: metric) },
            scale: scale,
            zones: zones(for: metric, scale: scale),
            isWarned: warning.level != .normal && warning.message.hasPrefix(metric.title),
            warningColor: warningColor,
            glide: glideDuration
        )
    }

    /// Warnbögen nach den Schwellen des aktiven Profils. Ohne Schwelle kein Bogen.
    private func zones(for metric: TelemetryMetric, scale: MetricScale) -> [GaugeZone] {
        let settings = displaySettings
        let limits = profile.limits
        func shown(_ value: Double) -> Double {
            settings.converted(value, for: metric)
        }
        func above(_ caution: Double?, _ critical: Double?) -> [GaugeZone] {
            var zones: [GaugeZone] = []
            if let caution {
                zones.append(GaugeZone(
                    from: shown(caution),
                    to: critical.map { shown($0) } ?? scale.maximum,
                    color: Theme.Colors.statusCaution
                ))
            }
            if let critical {
                zones.append(GaugeZone(from: shown(critical), to: scale.maximum, color: Theme.Colors.statusCritical))
            }
            return zones
        }

        switch metric {
        case .boost:
            return above(limits.boostWarningBar, limits.boostWarningBar.map { $0 + WarningLimits.boostCriticalOffset })
        case .oilPressure:
            guard limits.oilPressureWarningEnabled, let low = limits.oilPressureWarningLowBar else { return [] }
            return [
                GaugeZone(from: scale.minimum, to: shown(low), color: Theme.Colors.statusCritical),
                GaugeZone(
                    from: shown(low),
                    to: shown(low + WarningLimits.oilPressureMargin),
                    color: Theme.Colors.statusCaution
                )
            ]
        case .oilTemp:
            return above(limits.oilTempCautionC, limits.oilTempCriticalC)
        case .coolantTemp:
            return above(limits.coolantTempCautionC, limits.coolantTempCriticalC)
        case .transmissionTemp:
            return above(limits.transmissionTempCautionC, limits.transmissionTempCriticalC)
        case .intakeTemp:
            return above(limits.intakeTempCautionC, limits.intakeTempCriticalC)
        case .rpm:
            return above(limits.rpmWarningRpm, limits.rpmWarningRpm.map { $0 + WarningLimits.rpmCriticalOffset })
        case .voltage:
            var zones: [GaugeZone] = []
            let isIdling = (liveData?.engineRPM).map { $0 < WarningLimits.idleEndRPM } ?? false
            if let low = isIdling ? limits.voltageLowIdleV : limits.voltageLowRunningV {
                let critical = low - WarningLimits.voltageLowCriticalOffset
                zones.append(GaugeZone(from: scale.minimum, to: critical, color: Theme.Colors.statusCritical))
                zones.append(GaugeZone(from: critical, to: low, color: Theme.Colors.statusCaution))
            }
            if let high = limits.voltageHighV {
                let critical = high + WarningLimits.voltageHighCriticalOffset
                zones.append(GaugeZone(from: high, to: critical, color: Theme.Colors.statusCaution))
                zones.append(GaugeZone(from: critical, to: scale.maximum, color: Theme.Colors.statusCritical))
            }
            return zones
        case .speed, .engineLoad, .railPressure, .gear, .massAirFlow, .throttlePosition,
             .timingAdvance, .ambientTemp, .shortFuelTrim, .longFuelTrim, .runTime, .fuelLevel,
             .catalystTemp, .moduleVoltage, .commandedLambda, .fuelRate, .demandTorque,
             .actualTorque, .dpfSootMass, .dpfLoadPercent, .dpfDiffPressure, .dpfTemp, .dpfRegenDistance,
             .dpfRegenTime, .dpfRegenActive, .exhaustGasTemp1, .exhaustGasTemp2,
             .lambdaActual1, .lambdaActual2, .knockRetard, .misfireCount:
            return []
        }
    }
}

// MARK: - Instrument im gewählten Stil

struct InstrumentView: View {
    let reading: MetricReading
    let style: GaugeVisualStyle
    let cardStyle: CardSurfaceStyle
    let accent: Color
    let showPeak: Bool

    var body: some View {
        switch style {
        case .analogNeedle:
            AnalogGauge(reading: reading, accent: accent, showPeak: showPeak)
        case .digitalArc:
            DigitalArcGauge(reading: reading, accent: accent, showPeak: showPeak)
        case .minimalBar:
            BarInstrument(reading: reading, cardStyle: cardStyle, accent: accent, showPeak: showPeak)
        }
    }
}

// MARK: - Skalen-Geometrie

/// Der Bogen beginnt unten links und überstreicht 270 Grad.
private enum GaugeGeometry {
    static let startDegrees = 135.0
    static let sweepDegrees = 270.0

    static func angle(_ fraction: Double) -> Angle {
        .degrees(startDegrees + sweepDegrees * fraction)
    }

    static func point(center: CGPoint, radius: CGFloat, angle: Angle) -> CGPoint {
        CGPoint(
            x: center.x + radius * CGFloat(cos(angle.radians)),
            y: center.y + radius * CGFloat(sin(angle.radians))
        )
    }

    static func arc(center: CGPoint, radius: CGFloat, from start: Double, to end: Double) -> Path {
        var path = Path()
        path.addArc(
            center: center,
            radius: radius,
            startAngle: angle(start),
            endAngle: angle(end),
            clockwise: false
        )
        return path
    }
}

// MARK: - Zeiger-Instrument

private struct AnalogGauge: View {
    @Environment(\.typography) private var typography

    let reading: MetricReading
    let accent: Color
    let showPeak: Bool

    var body: some View {
        GeometryReader { proxy in
            let size = min(proxy.size.width, proxy.size.height)
            let scale = reading.scale

            ZStack {
                GaugeDial(
                    scale: scale,
                    labelDivisor: labelDivisor(scale),
                    zones: reading.zones,
                    accent: accent,
                    typography: typography
                )
                .equatable()

                if showPeak, let peak = reading.peak {
                    PeakMarker(fraction: scale.fraction(peak))
                        .fill(Theme.Colors.statusCaution)
                        .animation(.linear(duration: reading.glide), value: peak)
                }

                // Leuchtsaum als breite, blasse Kontur statt eines teuren Schattens.
                ZStack {
                    GaugeNeedle(fraction: scale.fraction(reading.value ?? scale.minimum))
                        .stroke(accent.opacity(0.3), style: StrokeStyle(lineWidth: 5, lineJoin: .round))
                    GaugeNeedle(fraction: scale.fraction(reading.value ?? scale.minimum))
                        .fill(accent)
                }
                .animation(.linear(duration: reading.glide), value: reading.value)

                Circle()
                    .fill(Theme.Colors.card)
                    .overlay(Circle().strokeBorder(accent, lineWidth: 2))
                    .frame(width: size * 0.12, height: size * 0.12)

                Text(reading.metric.title.uppercased())
                    .font(typography.font(size * 0.065))
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .frame(width: size * 0.56)
                    .offset(y: -size * 0.16)

                Text(reading.valueText)
                    .font(typography.font(size * 0.17, .value))
                    .monospacedDigit()
                    .foregroundStyle(reading.valueColor)
                    .frame(width: size * 0.62)
                    .offset(y: size * 0.22)

                VStack(spacing: 0) {
                    Text(labelDivisor(scale) == 1_000 ? "\(reading.unit) ×1000" : reading.unit)
                        .foregroundStyle(accent)
                    if showPeak {
                        Text("Max \(reading.maximumText)")
                            .monospacedDigit()
                            .foregroundStyle(Theme.Colors.statusCaution)
                    }
                }
                .font(typography.font(size * 0.058))
                .frame(width: size * 0.5)
                .offset(y: size * 0.37)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .frame(width: size, height: size)
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(reading.metric.title) \(reading.valueText) \(reading.unit)")
    }

    /// Teiler für die Zahlen am Zifferblatt: Sekunden als Minuten, große Werte in Tausend.
    private func labelDivisor(_ scale: MetricScale) -> Double {
        if reading.metric == .runTime { return 60 }
        return scale.maximum >= 1_000 ? 1_000 : 1
    }
}

/// Unbewegliches Zifferblatt: Ring, Warnbögen, Teilstriche und Zahlen.
private struct GaugeDial: View, Equatable {
    let scale: MetricScale
    let labelDivisor: Double
    let zones: [GaugeZone]
    let accent: Color
    let typography: Typography

    nonisolated static func == (lhs: GaugeDial, rhs: GaugeDial) -> Bool {
        lhs.scale == rhs.scale && lhs.labelDivisor == rhs.labelDivisor && lhs.zones == rhs.zones
            && lhs.accent == rhs.accent && lhs.typography == rhs.typography
    }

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

            let arcWidth = radius * 0.07
            context.stroke(
                GaugeGeometry.arc(center: center, radius: radius * 0.91, from: 0, to: 1),
                with: .color(Theme.rgb(0x2A2A2F)),
                lineWidth: arcWidth
            )
            for zone in zones {
                let start = scale.fraction(zone.from)
                let end = scale.fraction(zone.to)
                if end > start {
                    context.stroke(
                        GaugeGeometry.arc(center: center, radius: radius * 0.91, from: start, to: end),
                        with: .color(zone.color),
                        lineWidth: arcWidth
                    )
                }
            }

            // Die Striche richten sich nach den Werten, damit auch Skalenenden
            // zwischen zwei Hauptstrichen (z. B. 6.500 U/min) stimmen.
            let divisions = max(scale.minorDivisions, 1)
            let step = scale.majorStep / Double(divisions)
            let span = scale.maximum - scale.minimum
            let tickCount = step > 0 && span > 0 ? min(Int((span / step + 0.001).rounded(.down)), 200) : 0
            for index in 0...tickCount {
                let isMajor = index % divisions == 0
                let value = scale.minimum + Double(index) * step
                let angle = GaugeGeometry.angle(scale.fraction(value))
                var tick = Path()
                tick.move(to: GaugeGeometry.point(center: center, radius: radius * (isMajor ? 0.74 : 0.80), angle: angle))
                tick.addLine(to: GaugeGeometry.point(center: center, radius: radius * 0.85, angle: angle))
                context.stroke(
                    tick,
                    with: .color(isMajor ? Theme.Colors.textPrimary : Theme.Colors.textInactive),
                    lineWidth: isMajor ? 2 : 1
                )

                if isMajor {
                    let number = value / labelDivisor
                    let label = number.formatted(
                        .number.precision(.fractionLength(0...2)).locale(Locale(identifier: "de_DE"))
                    )
                    context.draw(
                        Text(label)
                            .font(typography.font(radius * 0.105))
                            .foregroundStyle(Theme.Colors.textSecondary),
                        at: GaugeGeometry.point(center: center, radius: radius * 0.61, angle: angle)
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
        let angle = GaugeGeometry.angle(fraction)
        let side = Angle.degrees(90)

        var path = Path()
        path.move(to: GaugeGeometry.point(center: center, radius: radius * 0.83, angle: angle))
        path.addLine(to: GaugeGeometry.point(center: center, radius: radius * 0.04, angle: angle + side))
        path.addLine(to: GaugeGeometry.point(center: center, radius: radius * 0.14, angle: angle + .degrees(180)))
        path.addLine(to: GaugeGeometry.point(center: center, radius: radius * 0.04, angle: angle - side))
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
        let angle = GaugeGeometry.angle(fraction)
        let spread = Angle.degrees(4)

        var path = Path()
        path.move(to: GaugeGeometry.point(center: center, radius: radius * 0.80, angle: angle))
        path.addLine(to: GaugeGeometry.point(center: center, radius: radius * 0.99, angle: angle + spread))
        path.addLine(to: GaugeGeometry.point(center: center, radius: radius * 0.99, angle: angle - spread))
        path.closeSubpath()
        return path
    }
}

// MARK: - Digitaler Lichtbogen

private struct ArcShape: Shape {
    var fraction: Double

    var animatableData: Double {
        get { fraction }
        set { fraction = newValue }
    }

    func path(in rect: CGRect) -> Path {
        GaugeGeometry.arc(
            center: CGPoint(x: rect.midX, y: rect.midY),
            radius: min(rect.width, rect.height) / 2 * 0.90,
            from: 0,
            to: fraction
        )
    }
}

private struct DigitalArcGauge: View {
    @Environment(\.typography) private var typography

    let reading: MetricReading
    let accent: Color
    let showPeak: Bool

    var body: some View {
        GeometryReader { proxy in
            let size = min(proxy.size.width, proxy.size.height)
            let scale = reading.scale
            let color = reading.indicatorColor(fallback: accent)
            let line = StrokeStyle(lineWidth: size * 0.085, lineCap: .round)

            ZStack {
                ArcShape(fraction: 1)
                    .stroke(Theme.rgb(0x222227), style: line)

                if let value = reading.value {
                    ZStack {
                        ArcShape(fraction: scale.fraction(value))
                            .stroke(color.opacity(0.22), style: StrokeStyle(lineWidth: size * 0.13, lineCap: .round))
                        ArcShape(fraction: scale.fraction(value))
                            .stroke(color, style: line)
                    }
                    .animation(.linear(duration: reading.glide), value: value)
                }

                if showPeak, let peak = reading.peak {
                    PeakMarker(fraction: scale.fraction(peak))
                        .fill(Theme.Colors.statusCaution)
                        .animation(.linear(duration: reading.glide), value: peak)
                }

                VStack(spacing: size * 0.01) {
                    Image(systemName: reading.metric.symbolName)
                        .font(typography.font(size * 0.08))
                        .foregroundStyle(accent)
                    Text(reading.valueText)
                        .font(typography.font(size * 0.21, .value))
                        .monospacedDigit()
                        .foregroundStyle(reading.valueColor)
                    Text(reading.unit)
                        .font(typography.font(size * 0.07))
                        .foregroundStyle(Theme.Colors.textSecondary)
                }
                .frame(width: size * 0.64)

                VStack(spacing: 0) {
                    Text(reading.metric.title.uppercased())
                        .foregroundStyle(Theme.Colors.textSecondary)
                    if showPeak {
                        Text("Max \(reading.maximumText)")
                            .monospacedDigit()
                            .foregroundStyle(Theme.Colors.statusCaution)
                    }
                }
                .font(typography.font(size * 0.06))
                .frame(width: size * 0.52)
                .offset(y: size * 0.37)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .frame(width: size, height: size)
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(reading.metric.title) \(reading.valueText) \(reading.unit)")
    }
}

// MARK: - Zahl mit Balken

private struct BarInstrument: View {
    let reading: MetricReading
    let cardStyle: CardSurfaceStyle
    let accent: Color
    let showPeak: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(reading.metric.title.uppercased(), systemImage: reading.metric.symbolName)
                .dashFont(12)
                .foregroundStyle(accent)

            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(reading.valueText)
                    .dashFont(44, .value)
                    .monospacedDigit()
                    .foregroundStyle(reading.valueColor)
                Text(reading.unit)
                    .dashFont(14)
                    .foregroundStyle(Theme.Colors.textSecondary)
            }

            LevelBar(
                fraction: reading.value.map { reading.scale.fraction($0) } ?? 0,
                peakFraction: showPeak ? reading.peak.map { reading.scale.fraction($0) } : nil,
                color: reading.indicatorColor(fallback: accent),
                glide: reading.glide
            )
            .frame(height: 12)

            if showPeak {
                Text("Max \(reading.maximumText)")
                    .dashFont(12)
                    .monospacedDigit()
                    .foregroundStyle(Theme.Colors.statusCaution)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface(cardStyle, warningColor: reading.isWarned ? reading.warningColor : nil)
    }
}

private struct LevelBar: View {
    let fraction: Double
    let peakFraction: Double?
    let color: Color
    let glide: Double

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Theme.rgb(0x2A2A2F))
                Capsule()
                    .fill(color)
                    .frame(width: proxy.size.width * fraction)
                    .animation(.linear(duration: glide), value: fraction)
                if let peakFraction {
                    Rectangle()
                        .fill(Theme.Colors.statusCaution)
                        .frame(width: 3)
                        .offset(x: max(proxy.size.width * peakFraction - 3, 0))
                }
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Digital-Karte

struct MetricTile: View {
    let reading: MetricReading
    let cardStyle: CardSurfaceStyle
    let accent: Color
    let showPeak: Bool
    var valueSize: CGFloat = 34

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(reading.metric.title.uppercased())
                .dashFont(11)
                .foregroundStyle(accent)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(reading.valueText)
                    .dashFont(valueSize, .value)
                    .monospacedDigit()
                    .foregroundStyle(reading.valueColor)
                Text(reading.unit)
                    .dashFont(14)
                    .foregroundStyle(Theme.Colors.textSecondary)
            }
            if showPeak {
                HStack {
                    Text("Min \(reading.minimumText)")
                    Spacer(minLength: 4)
                    Text("Max \(reading.maximumText)")
                }
                .dashFont(12)
                .monospacedDigit()
                .foregroundStyle(Theme.Colors.textSecondary)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface(cardStyle, warningColor: reading.isWarned ? reading.warningColor : nil)
    }
}

/// Kleine Kachel unter dem großen Instrument.
struct SmallMetricTile: View {
    let reading: MetricReading
    let cardStyle: CardSurfaceStyle
    let accent: Color

    var body: some View {
        VStack(spacing: 2) {
            Text("\(reading.metric.shortLabel) \(reading.unit)")
                .dashFont(10)
                .foregroundStyle(accent)
            Text(reading.valueText)
                .dashFont(24, .value)
                .monospacedDigit()
                .foregroundStyle(reading.valueColor)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        .padding(.horizontal, 6)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity)
        .cardSurface(cardStyle, cornerRadius: 12, warningColor: reading.isWarned ? reading.warningColor : nil)
    }
}

/// Zeile der kompakten Liste.
struct MetricRow: View {
    let reading: MetricReading
    let cardStyle: CardSurfaceStyle
    let accent: Color
    let showPeak: Bool

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: reading.metric.symbolName)
                .dashFont(16)
                .foregroundStyle(accent)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 1) {
                Text(reading.metric.title)
                    .dashFont(14)
                    .foregroundStyle(Theme.Colors.textPrimary)
                if showPeak {
                    Text("Max \(reading.maximumText)")
                        .dashFont(11)
                        .monospacedDigit()
                        .foregroundStyle(Theme.Colors.textSecondary)
                }
            }
            Spacer(minLength: 6)
            Text(reading.valueText)
                .dashFont(28, .value)
                .monospacedDigit()
                .foregroundStyle(reading.valueColor)
            Text(reading.unit)
                .dashFont(12)
                .foregroundStyle(Theme.Colors.textSecondary)
                .frame(width: 34, alignment: .leading)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .cardSurface(cardStyle, cornerRadius: 12, warningColor: reading.isWarned ? reading.warningColor : nil)
    }
}
