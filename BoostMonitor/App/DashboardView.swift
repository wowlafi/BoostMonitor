import SwiftUI

// MARK: - Dashboard

struct DashboardView: View {
    @Environment(TelemetryManager.self) private var manager
    @Environment(\.scenePhase) private var scenePhase
    @State private var isShowingRecording = false
    @State private var isShowingDimmer = false
    @State private var isShowingAdapterSheet = false
    @State private var isShowingProfiles = false
    @State private var isShowingExtraScan = false
    @State private var isLimitHintDismissed = false
    @State private var isLockRequested = false
    @State private var isLandscape = false

    /// Die Tastensperre gibt es nur im Querformat.
    private var isLocked: Bool { isLockRequested && isLandscape }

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
            .onChange(of: proxy.size.width > proxy.size.height, initial: true) { _, landscape in
                isLandscape = landscape
            }
        }
        .background(Theme.Colors.background.ignoresSafeArea())
        // Nacht-Dimmer: nur ein Schleier, Antippen geht hindurch.
        .overlay {
            Color.black
                .opacity(1 - config.nightDimLevel)
                .ignoresSafeArea()
                .allowsHitTesting(false)
        }
        .overlay(alignment: .top) { notice }
        .overlay(alignment: .top) { dimmerPanel }
        .animation(.easeInOut(duration: 0.25), value: manager.profileNotice)
        .animation(.easeInOut(duration: 0.3), value: bannerCriticalMetrics)
        .animation(.easeInOut(duration: 0.3), value: manager.warning.level)
        .sheet(isPresented: $isShowingRecording) {
            NavigationStack {
                RecordingView()
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button(tr(.done)) { isShowingRecording = false }
                        }
                    }
            }
            .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $isShowingAdapterSheet) {
            AdapterConnectSheet()
        }
        .sheet(isPresented: $isShowingProfiles) {
            ProfileSwitcherSheet()
        }
        .sheet(isPresented: $isShowingExtraScan) {
            ExtraSensorScanView()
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
                }
            }
            .dashFont(13)
            .foregroundStyle(Theme.Colors.textPrimary)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Theme.Colors.card, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(tr(.recordings))
    }

    // MARK: Nacht-Dimmer und Tastensperre

    private var dimLevel: Binding<Double> {
        Binding(
            get: { manager.config.nightDimLevel },
            set: { manager.config.nightDimLevel = $0 }
        )
    }

    /// Tippen öffnet den Regler, Doppeltipp stellt sofort 100 % ein.
    private var dimChip: some View {
        Image(systemName: config.nightDimLevel < 1 ? "moon.fill" : "moon")
            .dashFont(13)
            .foregroundStyle(config.nightDimLevel < 1 ? accent : Theme.Colors.textPrimary)
            .frame(width: 40, height: 30)
            .background(Theme.Colors.card, in: Capsule())
            .contentShape(Capsule())
            .onTapGesture(count: 2) {
                manager.config.nightDimLevel = 1
                isShowingDimmer = false
            }
            .onTapGesture { withAnimation(.easeInOut(duration: 0.2)) { isShowingDimmer.toggle() } }
            .accessibilityLabel(tr(.nightDimmer))
            .accessibilityAddTraits(.isButton)
    }

    @ViewBuilder
    private var dimmerPanel: some View {
        if isShowingDimmer {
            HStack(spacing: 10) {
                Image(systemName: "sun.min")
                Slider(value: dimLevel, in: DashboardConfig.nightDimRange, step: 0.05) {
                    Text(tr(.brightness))
                }
                Text("\(Int((config.nightDimLevel * 100).rounded())) %")
                    .monospacedDigit()
                    .frame(width: 48, alignment: .trailing)
                Button("100 %") {
                    manager.config.nightDimLevel = 1
                }
                .buttonStyle(.bordered)
                Button {
                    isShowingDimmer = false
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .frame(width: 30, height: 34)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tr(.closeSlider))
            }
            .dashFont(13)
            .padding(10)
            .background(Theme.Colors.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .padding(.horizontal, 12)
            .padding(.top, 52)
        }
    }

    private var lockChip: some View {
        Image(systemName: isLocked ? "lock.fill" : "lock.open")
            .dashFont(13)
            .foregroundStyle(isLocked ? config.onAccentColor : Theme.Colors.textPrimary)
            .frame(width: 44, height: 30)
            .background(isLocked ? accent : Theme.Colors.card, in: Capsule())
            .contentShape(Capsule())
            // Entsperren nur bewusst: Doppeltipp oder gedrückt halten.
            .onTapGesture(count: 2) { unlock() }
            .onTapGesture {
                if !isLocked { isLockRequested = true }
            }
            .onLongPressGesture(minimumDuration: 0.6) { unlock() }
            .accessibilityLabel(isLocked ? tr(.unlockKeys) : tr(.lockKeys))
            .accessibilityAddTraits(.isButton)
    }

    private func unlock() {
        guard isLockRequested else { return }
        isLockRequested = false
        Haptics.play(.success)
    }

    // MARK: Fahrzeug-Profil

    @ViewBuilder
    private var notice: some View {
        if let text = manager.profileNotice {
            Label(text, systemImage: "car.badge.gearshape")
                .dashFont(14, .value)
                .foregroundStyle(config.onAccentColor)
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(accent, in: Capsule())
                .padding(.top, 8)
                .transition(.move(edge: .top).combined(with: .opacity))
        }
    }

    /// Verbindungspunkt und Profil-Kurzname. Tippen öffnet den Fahrzeugwechsel.
    private var statusPill: some View {
        Button {
            isShowingProfiles = true
        } label: {
            HStack(spacing: 6) {
                Circle()
                    .fill(statusDotColor)
                    .frame(width: 9, height: 9)
                // Nur die Simulation wird benannt, so bleibt Platz für den Namen.
                if manager.dataSourceMode == .simulation {
                    Text("SIM")
                        .foregroundStyle(Theme.Colors.textSecondary)
                }
                Text(manager.profile.shortName)
                Image(systemName: "chevron.up.chevron.down")
                    .foregroundStyle(Theme.Colors.textSecondary)
            }
            .dashFont(13)
            .lineLimit(1)
            .minimumScaleFactor(0.85)
            .foregroundStyle(Theme.Colors.textPrimary)
            .padding(.horizontal, 12)
            .frame(height: 30)
            .background(Theme.Colors.card, in: Capsule())
            .overlay(Capsule().strokeBorder(accent.opacity(0.6), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .layoutPriority(1)
        .accessibilityLabel("\(manager.connectionTitle), \(tr(.vehicleProfile)) \(manager.profile.name)")
    }

    private var statusDotColor: Color {
        if manager.connection.isConnected { return Theme.Colors.statusNormal }
        return manager.isRunning ? Theme.Colors.statusCaution : Theme.Colors.textInactive
    }

    /// Live Activity ein und aus. Läuft sie, ist das Symbol immer grün,
    /// unabhängig von der Akzentfarbe.
    private var carPlayChip: some View {
        Button {
            manager.toggleLiveActivity()
        } label: {
            Image(systemName: manager.isLiveActivityActive ? "car.fill" : "car")
                .dashFont(15)
                .foregroundStyle(manager.isLiveActivityActive ? Color.green : Theme.Colors.textInactive)
                .frame(width: 40, height: 30)
                .background(Theme.Colors.card, in: Capsule())
                .overlay(
                    Capsule().strokeBorder(manager.isLiveActivityActive ? Color.green : .clear, lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(manager.isLiveActivityActive ? tr(.stopActivity) : tr(.startActivity))
    }

    // MARK: Nicht verbunden

    /// Die Karte erscheint, solange weder ein Adapter verbunden ist noch die Simulation
    /// läuft. Bei einem kurzen Aussetzer während der Fahrt bleiben die Instrumente stehen.
    private var showsDisconnectedCard: Bool {
        guard manager.isRunning else { return true }
        guard manager.dataSourceMode == .obd2, manager.current == nil else { return false }
        let phase = manager.adapterState.phase
        return phase == .idle || phase == .connecting
    }

    private var disconnectedCard: some View {
        VStack(spacing: 14) {
            Image(systemName: "car.side")
                .dashFont(40)
                .foregroundStyle(accent)
            Text(manager.isRunning ? manager.connectionTitle : tr(.notConnected))
                .dashFont(20, .value)
                .foregroundStyle(Theme.Colors.textPrimary)
                .multilineTextAlignment(.center)
            Text(tr(.disconnectedHint))
                .dashFont(13)
                .foregroundStyle(Theme.Colors.textSecondary)
                .multilineTextAlignment(.center)
            Button {
                isShowingAdapterSheet = true
            } label: {
                Label(tr(.connectAdapter), systemImage: "antenna.radiowaves.left.and.right")
                    .dashFont(16, .value)
                    .foregroundStyle(config.onAccentColor)
                    .frame(maxWidth: .infinity, minHeight: 46)
                    .background(accent, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)
            Button {
                manager.dataSourceMode = .simulation
                manager.startSimulation()
            } label: {
                Label(tr(.startSimulation), systemImage: "play.fill")
                    .dashFont(16, .value)
                    .foregroundStyle(Theme.Colors.textPrimary)
                    .frame(maxWidth: .infinity, minHeight: 46)
                    .background(Theme.Colors.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)
            if manager.isRunning {
                Button(tr(.cancelConnect)) {
                    manager.disconnectAdapter()
                }
                .dashFont(13)
            }
        }
        .padding(20)
        .frame(maxWidth: 420)
        .cardSurface(config.cardStyle)
        .disabled(isLocked)
        .opacity(isLocked ? 0.45 : 1)
    }

    /// Ohne Werte, die das verbundene Auto nicht liefert.
    private var config: DashboardConfig { manager.cockpitConfig }
    private var settings: DisplaySettings { manager.displaySettings }
    private var accent: Color { config.accentColor }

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
                topBar
                messages
                if showsDisconnectedCard {
                    disconnectedCard
                        .padding(.top, 24)
                } else {
                    connectionLine
                    warmUpBadge
                    portraitContent
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .safeAreaInset(edge: .bottom) {
            if !showsDisconnectedCard {
                controls(compact: false)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Theme.Colors.background)
            }
        }
    }

    private var topBar: some View {
        HStack(spacing: 8) {
            statusPill
                .disabled(isLocked)
            carPlayChip
                .disabled(isLocked)
                .opacity(isLocked ? 0.45 : 1)
            Spacer(minLength: 0)
            logChip
                .disabled(isLocked)
            dimChip
            if isLandscape {
                lockChip
            }
        }
    }

    /// Zwischenschritte wie "Warte auf Zündung", nur solange noch keine Werte fließen.
    @ViewBuilder
    private var connectionLine: some View {
        if manager.isRunning, !manager.connection.isConnected {
            Label(manager.connectionTitle, systemImage: "wifi.slash")
                .dashFont(13)
                .foregroundStyle(Theme.Colors.textSecondary)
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
            topBar
            messages
            if showsDisconnectedCard {
                ScrollView {
                    disconnectedCard
                        .frame(maxWidth: .infinity)
                }
                .frame(maxHeight: .infinity)
            } else {
                connectionLine
                landscapeContent
                    .frame(maxHeight: .infinity)
            }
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
        .modifier(peakReset(metric))
    }

    private func peakReset(_ metric: TelemetryMetric) -> PeakResetModifier {
        PeakResetModifier(isEnabled: !isLocked) { manager.resetPeak(metric) }
    }

    private func row(_ metric: TelemetryMetric) -> some View {
        MetricRow(
            reading: manager.reading(for: metric),
            cardStyle: config.cardStyle,
            accent: accent,
            showPeak: config.showPeaks
        )
        .modifier(peakReset(metric))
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
                        .modifier(peakReset(metric))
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
                        .modifier(peakReset(metric))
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
        .modifier(peakReset(metric))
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

    /// Ausgeschaltet oder ohne Verbindung belegt die Leiste keinen Platz.
    @ViewBuilder
    private var shiftLight: some View {
        if config.showShiftLight, !showsDisconnectedCard {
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

    @ViewBuilder
    private var messages: some View {
        if let vin = manager.unknownVIN {
            UnknownVehicleCard(vin: vin)
                .disabled(isLocked)
                .opacity(isLocked ? 0.45 : 1)
        }
        if !bannerCriticalMetrics.isEmpty {
            criticalBanner
        } else if manager.warning.level != .normal {
            Label(manager.warning.message, systemImage: "exclamationmark.triangle.fill")
                .dashFont(16, .value)
                .foregroundStyle(.black)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .background(manager.warningColor, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .transition(.move(edge: .top).combined(with: .opacity))
        }
        if showsLimitHint {
            limitHint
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

    /// Bleibt nach dem ersten Anschlag stehen, damit man ihn auch nach dem Gasgeben
    /// antippen kann. Mit eigener Ladedruck-PID ist er überflüssig.
    private var showsLimitHint: Bool {
        manager.dataSourceMode == .obd2 && manager.liveData != nil && !isLimitHintDismissed
            && manager.adapterState.hasReachedSensorLimit
            && !manager.profile.activeCustomPIDs.contains { $0.targetMetric == .boost }
    }

    private var limitHint: some View {
        let limit = BoostReading.sensorLimit / 100 - 1.013

        return HStack(spacing: 8) {
            Text(tr(.standardLimitReached(settings.formatted(limit, for: .boost))))
                .dashFont(13)
                .foregroundStyle(Theme.Colors.textSecondary)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 4)
            Button(tr(.searchExtras)) {
                isShowingExtraScan = true
            }
            .dashFont(13, .value)
            .buttonStyle(.bordered)
            .tint(accent)
            Button {
                isLimitHintDismissed = true
            } label: {
                Image(systemName: "xmark")
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .frame(width: 26, height: 30)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(tr(.hideMessage))
        }
        .disabled(isLocked)
        .opacity(isLocked ? 0.45 : 1)
    }

    /// Alle kritischen Größen: aus den Warnregeln und vom Ton-Alarm.
    private var bannerCriticalMetrics: [TelemetryMetric] {
        let audible = manager.alerts.activeCriticalMetrics
        return TelemetryMetric.allCases.filter { manager.criticalMetrics.contains($0) || audible.contains($0) }
    }

    /// Hebt sich auch vom roten Design klar ab: dunkles Alarm-Rot, weißer Rahmen,
    /// gelbes Warndreieck und ein sanft pulsierendes Leuchten.
    private var criticalBanner: some View {
        let open = manager.alerts.unacknowledgedCriticalMetrics.count
        let names = bannerCriticalMetrics.map(\.title).joined(separator: " · ")
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        let layout = isLandscape
            ? AnyLayout(HStackLayout(spacing: 12))
            : AnyLayout(VStackLayout(spacing: 10))

        return layout {
            HStack(spacing: 12) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .dashFont(isLandscape ? 26 : 36, .value)
                    .foregroundStyle(Theme.Colors.statusCaution)
                VStack(alignment: .leading, spacing: 1) {
                    Text(tr(.levelCritical).uppercased())
                        .dashFont(20, .value)
                    Text(names)
                        .dashFont(15, .value)
                        .lineLimit(3)
                        .minimumScaleFactor(0.7)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .accessibilityElement(children: .combine)

            if open > 0 {
                muteButton(open: open)
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 12)
        .padding(.vertical, isLandscape ? 6 : 10)
        .frame(maxWidth: .infinity)
        .background {
            shape
                .fill(Theme.Colors.alarmBackground)
                .modifier(AlarmPulse())
        }
        .overlay(shape.strokeBorder(Color.white, lineWidth: 3))
        .transition(.move(edge: .top).combined(with: .opacity))
    }

    /// Groß und kontrastreich: Fläche und Schrift richten sich nach der Alarmfarbe.
    private func muteButton(open: Int) -> some View {
        let prefersBlack = Theme.Colors.alarmHex.prefersBlackText
        let fill: Color = prefersBlack ? .black : .white
        let text: Color = prefersBlack ? .white : .black

        return Button {
            manager.alerts.acknowledge()
        } label: {
            Label(open > 1 ? tr(.muteAlarms(open)) : tr(.muteAlarm), systemImage: "speaker.slash.fill")
                .dashFont(17, .value)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.horizontal, 16)
                .frame(maxWidth: isLandscape ? nil : .infinity, minHeight: isLandscape ? 44 : 52)
                .foregroundStyle(text)
                .background(fill, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    // MARK: Steuerung

    private func controls(compact: Bool) -> some View {
        HStack(spacing: 8) {
            ControlButton(
                title: manager.isRunning ? tr(.stop) : (manager.dataSourceMode == .simulation ? "Simulation" : tr(.connect)),
                systemImage: manager.isRunning ? "stop.fill" : "play.fill",
                isActive: manager.isRunning,
                accent: accent,
                onAccent: config.onAccentColor,
                compact: compact
            ) {
                manager.toggleDataSource()
            }
            ControlButton(
                title: tr(.peaksReset),
                systemImage: "arrow.counterclockwise",
                isActive: false,
                accent: accent,
                onAccent: config.onAccentColor,
                compact: compact
            ) {
                manager.resetPeaks()
            }
            .disabled(manager.peaks.isEmpty)
            .opacity(manager.peaks.isEmpty ? 0.4 : 1)
            ControlButton(
                title: manager.logger.isRecording ? tr(.stopLog) : tr(.record),
                systemImage: manager.logger.isRecording ? "stop.circle.fill" : "record.circle",
                isActive: manager.logger.isRecording,
                accent: Theme.Colors.statusCritical,
                onAccent: .black,
                compact: compact
            ) {
                manager.toggleRecording()
            }
        }
        .disabled(isLocked)
        .opacity(isLocked ? 0.45 : 1)
    }
}

// MARK: - Adapter-Auswahl

/// Schnelle Adapter-Liste direkt aus dem Cockpit. Schließt sich, sobald Werte fließen.
private struct AdapterConnectSheet: View {
    @Environment(TelemetryManager.self) private var manager
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let state = manager.adapterState

        NavigationStack {
            Form {
                Section {
                    Text(state.bluetoothProblem?.text ?? state.phase.title)
                    if let errorMessage = manager.errorMessage {
                        Text(errorMessage)
                            .foregroundStyle(Theme.Colors.statusCritical)
                    }
                    Button(state.isScanning ? tr(.stopScan) : tr(.scan)) {
                        manager.toggleAdapterScan()
                    }
                }
                .listRowBackground(Theme.Colors.card)

                Section(tr(.foundDevices)) {
                    if state.devices.isEmpty {
                        Text(state.isScanning ? tr(.scanning) : tr(.noDevices))
                            .foregroundStyle(Theme.Colors.textSecondary)
                    }
                    ForEach(sorted(state.devices)) { device in
                        let isActive = manager.isRunning && state.activeDeviceID == device.id
                        Button {
                            manager.connectAdapter(device.id)
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(device.name)
                                        .foregroundStyle(Theme.Colors.textPrimary)
                                    Text(device.isCompatible ? tr(.obdCompatible) : tr(.otherDevice))
                                        .dashFont(12)
                                        .foregroundStyle(Theme.Colors.textSecondary)
                                }
                                Spacer()
                                Text(isActive ? tr(.connecting) : tr(.connect))
                                    .dashFont(13)
                                    .foregroundStyle(manager.config.accentColor)
                            }
                        }
                        .disabled(isActive)
                    }
                }
                .listRowBackground(Theme.Colors.card)
            }
            .dashFont(16)
            .scrollContentBackground(.hidden)
            .background(Theme.Colors.background)
            .navigationTitle(tr(.connectAdapter))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(tr(.done)) { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .onAppear {
            manager.dataSourceMode = .obd2
            if RememberedAdapter.load() != nil {
                if !manager.isRunning { manager.connectAdapter() }
            } else if !manager.adapterState.isScanning {
                manager.toggleAdapterScan()
            }
        }
        .onDisappear {
            if manager.adapterState.isScanning { manager.toggleAdapterScan() }
        }
        .onChange(of: manager.adapterState.phase) { _, phase in
            if phase == .live { dismiss() }
        }
    }

    private func sorted(_ devices: [OBD2Device]) -> [OBD2Device] {
        devices.sorted { first, second in
            if first.isCompatible != second.isCompatible { return first.isCompatible }
            return first.name < second.name
        }
    }
}

// MARK: - Bedienknopf

private struct ControlButton: View {
    let title: String
    let systemImage: String
    let isActive: Bool
    let accent: Color
    let onAccent: Color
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
            .foregroundStyle(isActive ? onAccent : Theme.Colors.textPrimary)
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
            return hasLiveData ? "\(TelemetryMetric.oilTemp.title) n/a" : tr(.noData)
        }
        let formatted = settings.formatted(oilTemperature, for: .oilTemp)
        return isWarm ? tr(.readyOil(formatted)) : tr(.warmingOil(formatted))
    }

    private var symbolName: String {
        guard oilTemperature != nil else { return "thermometer.medium.slash" }
        return isWarm ? "checkmark.circle.fill" : "thermometer.low"
    }

    /// Blau bei kaltem Öl, Gelb ab 20 °C unter dem Ziel, danach Grün.
    private var color: Color {
        guard let oilTemperature else { return Theme.Colors.textInactive }
        if isWarm { return Theme.Colors.statusNormal }
        return oilTemperature >= target - 20 ? Theme.Colors.statusCaution : AccentTheme.oemBlue.color(customHex: HexColor.defaultCustomHex)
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
                    // Leuchtsaum ohne Weichzeichner, die Leiste ändert sich laufend.
                    .overlay(Capsule().stroke((color ?? .clear).opacity(0.35), lineWidth: 3))
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Peak-Reset per Doppeltipp

private struct PeakResetModifier: ViewModifier {
    let isEnabled: Bool
    let action: () -> Void

    func body(content: Content) -> some View {
        content
            .contentShape(Rectangle())
            .onTapGesture(count: 2) {
                if isEnabled { action() }
            }
    }
}

// MARK: - Alarm-Leuchten

/// Sanftes Pulsieren hinter dem kritischen Warnbanner. Mit „Bewegung reduzieren“
/// leuchtet es ruhig.
private struct AlarmPulse: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        if reduceMotion {
            content.shadow(color: Theme.Colors.statusCritical.opacity(0.7), radius: 9)
        } else {
            content.phaseAnimator([false, true]) { view, isBright in
                view.shadow(
                    color: Theme.Colors.statusCritical.opacity(isBright ? 1 : 0.25),
                    radius: isBright ? 16 : 4
                )
            } animation: { _ in
                .easeInOut(duration: 0.8)
            }
        }
    }
}
