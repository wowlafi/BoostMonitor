import SwiftUI

// MARK: - Dashboard

struct DashboardView: View {
    @Environment(TelemetryManager.self) private var manager
    @Environment(\.scenePhase) private var scenePhase
    @State private var isShowingRecording = false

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
        .overlay(alignment: .top) { notice }
        .animation(.easeInOut(duration: 0.25), value: manager.profileNotice)
        .sheet(isPresented: $isShowingRecording) {
            NavigationStack {
                RecordingView()
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Fertig") { isShowingRecording = false }
                        }
                    }
            }
            .presentationDetents([.medium, .large])
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { manager.logger.flush() }
        }
    }

    /// Öffnet die Übersicht der Aufzeichnungen, während der Aufnahme mit Laufzeit.
    private var logChip: some View {
        Button {
            isShowingRecording = true
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "list.bullet.rectangle")
                if manager.logger.isRecording, let start = manager.logger.startDate {
                    Text(start, style: .timer)
                        .monospacedDigit()
                        .frame(maxWidth: 70)
                        .foregroundStyle(Theme.Colors.statusCritical)
                } else {
                    Text("Logs")
                }
            }
            .dashFont(13)
            .foregroundStyle(Theme.Colors.textPrimary)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Theme.Colors.card, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Aufzeichnungen")
    }

    // MARK: Fahrzeug-Profil

    @ViewBuilder
    private var notice: some View {
        if let text = manager.profileNotice {
            Label(text, systemImage: "car.badge.gearshape")
                .dashFont(14, .value)
                .foregroundStyle(.black)
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(accent, in: Capsule())
                .padding(.top, 8)
                .transition(.move(edge: .top).combined(with: .opacity))
        }
    }

    /// Schneller Fahrzeugwechsel per Tap.
    private var profileChip: some View {
        Menu {
            ForEach(manager.profileStore.profiles) { profile in
                Button {
                    manager.activateProfile(profile.id)
                } label: {
                    if profile.id == manager.profileStore.activeID {
                        Label(profile.name, systemImage: "checkmark")
                    } else {
                        Text(profile.name)
                    }
                }
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "car.side")
                Text(manager.profile.name)
                    .lineLimit(1)
                Image(systemName: "chevron.up.chevron.down")
            }
            .dashFont(13)
            .foregroundStyle(Theme.Colors.textPrimary)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Theme.Colors.card, in: Capsule())
            .overlay(Capsule().strokeBorder(accent.opacity(0.6), lineWidth: 1))
        }
        .accessibilityLabel("Fahrzeug-Profil \(manager.profile.name)")
    }

    private var config: DashboardConfig { manager.config }
    private var settings: DisplaySettings { manager.displaySettings }
    private var accent: Color { manager.config.accentTheme.color }

    /// Alle sichtbaren Werte, die nicht in einem großen Instrument stehen.
    private func remainingMetrics(excluding used: [TelemetryMetric]) -> [TelemetryMetric] {
        config.visibleMetrics.filter { !used.contains($0) }
    }

    /// Werte der großen Instrumente im klassischen Layout.
    private var classicSlots: [TelemetryMetric] {
        [config.slot1] + (config.slot2.map { [$0] } ?? [])
    }

    // MARK: Hochformat

    private var portraitLayout: some View {
        ScrollView {
            VStack(spacing: 12) {
                shiftLight
                HStack(spacing: 8) {
                    profileChip
                    logChip
                }
                header
                messages
                warmUpBadge
                portraitContent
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

    @ViewBuilder
    private var portraitContent: some View {
        switch config.layout {
        case .classic:
            HStack(alignment: .top, spacing: 10) {
                ForEach(classicSlots) { metric in
                    instrument(metric)
                }
            }
            .frame(maxWidth: classicSlots.count == 1 ? 300 : .infinity)
            tileGrid(remainingMetrics(excluding: classicSlots), columns: 2, valueSize: 34)
        case .singleFocus:
            instrument(config.slot1)
            smallTileGrid(remainingMetrics(excluding: [config.slot1]), columns: 3)
        case .digitalGrid:
            tileGrid(config.visibleMetrics, columns: 2, valueSize: 40, fillsLastRow: false)
        case .compactList:
            VStack(spacing: 8) {
                ForEach(config.visibleMetrics) { metric in
                    row(metric)
                }
            }
        }
    }

    // MARK: Querformat

    private var landscapeLayout: some View {
        VStack(spacing: 6) {
            shiftLight
            HStack(spacing: 8) {
                profileChip
                logChip
            }
            messages
            landscapeContent
                .frame(maxHeight: .infinity)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
    }

    @ViewBuilder
    private var landscapeContent: some View {
        switch config.layout {
        case .classic:
            HStack(spacing: 16) {
                instrument(config.slot1)
                sideColumn(remainingMetrics(excluding: classicSlots))
                    .frame(width: 230)
                if let second = config.slot2 {
                    instrument(second)
                }
            }
        case .singleFocus:
            HStack(spacing: 16) {
                instrument(config.slot1)
                    .frame(maxWidth: .infinity)
                sideColumn(remainingMetrics(excluding: [config.slot1]))
                    .frame(width: 300)
            }
        case .digitalGrid:
            VStack(spacing: 6) {
                ScrollView {
                    VStack(spacing: 8) {
                        warmUpBadge
                        tileGrid(config.visibleMetrics, columns: 4, valueSize: 34, fillsLastRow: false)
                    }
                }
                controls(compact: true)
            }
        case .compactList:
            VStack(spacing: 6) {
                ScrollView {
                    VStack(spacing: 8) {
                        warmUpBadge
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible())], spacing: 8) {
                            ForEach(config.visibleMetrics) { metric in
                                row(metric)
                            }
                        }
                    }
                }
                controls(compact: true)
            }
        }
    }

    private func sideColumn(_ metrics: [TelemetryMetric]) -> some View {
        VStack(spacing: 6) {
            warmUpBadge
            ForEach(metrics) { metric in
                compactValue(metric)
            }
            Spacer(minLength: 0)
            controls(compact: true)
        }
    }

    // MARK: Bausteine

    private func instrument(_ metric: TelemetryMetric) -> some View {
        InstrumentView(
            reading: manager.reading(for: metric),
            style: config.gaugeStyle,
            cardStyle: config.cardStyle,
            accent: accent,
            showPeak: config.showPeaks
        )
    }

    private func row(_ metric: TelemetryMetric) -> some View {
        MetricRow(
            reading: manager.reading(for: metric),
            cardStyle: config.cardStyle,
            accent: accent,
            showPeak: config.showPeaks
        )
    }

    private func chunked(_ metrics: [TelemetryMetric], into size: Int) -> [[TelemetryMetric]] {
        stride(from: 0, to: metrics.count, by: size).map {
            Array(metrics[$0..<min($0 + size, metrics.count)])
        }
    }

    /// Kartenraster. Mit `fillsLastRow` füllt eine angebrochene letzte Zeile die
    /// ganze Breite, sonst bleiben alle Karten gleich groß.
    private func tileGrid(
        _ metrics: [TelemetryMetric],
        columns: Int,
        valueSize: CGFloat,
        fillsLastRow: Bool = true
    ) -> some View {
        VStack(spacing: 10) {
            ForEach(chunked(metrics, into: columns), id: \.self) { line in
                HStack(spacing: 10) {
                    ForEach(line) { metric in
                        MetricTile(
                            reading: manager.reading(for: metric),
                            cardStyle: config.cardStyle,
                            accent: accent,
                            showPeak: config.showPeaks,
                            valueSize: valueSize
                        )
                    }
                    if !fillsLastRow {
                        ForEach(line.count..<columns, id: \.self) { _ in
                            Color.clear
                                .frame(maxWidth: .infinity, maxHeight: 1)
                        }
                    }
                }
            }
        }
    }

    private func smallTileGrid(_ metrics: [TelemetryMetric], columns: Int) -> some View {
        VStack(spacing: 8) {
            ForEach(chunked(metrics, into: columns), id: \.self) { line in
                HStack(spacing: 8) {
                    ForEach(line) { metric in
                        SmallMetricTile(
                            reading: manager.reading(for: metric),
                            cardStyle: config.cardStyle,
                            accent: accent
                        )
                    }
                }
            }
        }
    }

    private func compactValue(_ metric: TelemetryMetric) -> some View {
        let reading = manager.reading(for: metric)

        return HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(metric.title)
                .dashFont(12)
                .foregroundStyle(Theme.Colors.textSecondary)
            Spacer(minLength: 4)
            Text(reading.valueText)
                .dashFont(20, .value)
                .monospacedDigit()
                .foregroundStyle(reading.valueColor)
            Text(reading.unit)
                .dashFont(11)
                .foregroundStyle(Theme.Colors.textSecondary)
                .frame(width: 30, alignment: .leading)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        .frame(maxHeight: .infinity)
    }

    @ViewBuilder
    private var warmUpBadge: some View {
        if config.showWarmUpBadge, let target = manager.profile.limits.warmUpOilTempC {
            WarmUpBadge(
                oilTemperature: manager.liveData?.oilTemperature,
                hasLiveData: manager.liveData != nil,
                target: target,
                settings: settings
            )
        }
    }

    // MARK: Kopfbereich

    @ViewBuilder
    private var shiftLight: some View {
        if config.showShiftLight {
            ShiftLightBar(fraction: shiftFraction)
        }
    }

    private var shiftFraction: Double {
        guard let live = manager.liveData else { return 0 }
        let scales = manager.profile.scales.sanitized()
        switch config.shiftLightSource {
        case .engineRPM:
            guard let rpm = live.engineRPM else { return 0 }
            let start = scales.shiftLightStartRpm
            return (rpm - start) / (scales.shiftLightRedlineRpm - start)
        case .boostPressure:
            return (live.boostPressure ?? 0) / scales.shiftLightBoostMaxBar
        }
    }

    private var header: some View {
        HStack {
            Label(
                manager.connectionTitle,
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
        .dashFont(13)
        .lineLimit(1)
        .minimumScaleFactor(0.6)
    }

    @ViewBuilder
    private var messages: some View {
        if manager.warning.level != .normal {
            Label(manager.warning.message, systemImage: "exclamationmark.triangle.fill")
                .dashFont(16, .value)
                .foregroundStyle(.black)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .background(manager.warningColor, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        if manager.dataSourceMode == .obd2, manager.liveData != nil,
           manager.adapterState.isBoostAtSensorLimit {
            Label("Drucksensor am Limit (255 kPa) – echter Ladedruck kann höher sein", systemImage: "gauge.with.needle")
                .dashFont(13)
                .foregroundStyle(Theme.Colors.statusCaution)
                .frame(maxWidth: .infinity, alignment: .leading)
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
                .dashFont(13)
                .foregroundStyle(Theme.Colors.statusCritical)
                .padding(8)
                .cardSurface(config.cardStyle, cornerRadius: 10)
            }
            .buttonStyle(.plain)
        }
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
            ControlButton(
                title: manager.logger.isRecording ? "Stopp Log" : "Aufnahme",
                systemImage: manager.logger.isRecording ? "stop.circle.fill" : "record.circle",
                isActive: manager.logger.isRecording,
                accent: Theme.Colors.statusCritical,
                compact: compact
            ) {
                manager.toggleRecording()
            }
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
                    .dashFont(compact ? 16 : 18)
                if !compact {
                    Text(title)
                        .dashFont(12)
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
    /// `nil` ohne Live-Daten oder wenn das Fahrzeug keine Öltemperatur liefert.
    let oilTemperature: Double?
    let hasLiveData: Bool
    let target: Double
    let settings: DisplaySettings

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: symbolName)
            Text(text)
                .monospacedDigit()
        }
        .dashFont(17, .value)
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
        guard let oilTemperature else {
            return hasLiveData ? "Öltemperatur n/a" : "Keine Daten"
        }
        let formatted = settings.formatted(oilTemperature, for: .oilTemp)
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
