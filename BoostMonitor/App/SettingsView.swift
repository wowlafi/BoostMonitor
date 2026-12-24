import SwiftUI

struct SettingsView: View {
    @Environment(TelemetryManager.self) private var manager
    @AppStorage(SettingsKey.keepDisplayAwake) private var keepDisplayAwake = false
    @State private var isConfirmingReset = false

    var body: some View {
        NavigationStack {
            Form {
                profileSection
                designSection
                layoutSection
                metricSection
                extrasSection
                carPlaySection
                thresholdSection
                alertSection
                toolSection
                systemSection
                if manager.dataSourceMode == .obd2 {
                    adapterSection
                    sensorSection
                }
                resetSection
            }
            .dashFont(16)
            .scrollContentBackground(.hidden)
            .background(Theme.Colors.background)
            .navigationTitle("Einstellungen")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private var accent: Color { manager.config.accentTheme.color }

    // MARK: Fahrzeug-Profile

    private var profileSection: some View {
        Section {
            NavigationLink {
                VehicleProfilesView()
            } label: {
                LabeledContent {
                    Text(manager.profile.name)
                        .lineLimit(1)
                } label: {
                    Label("Fahrzeug-Profile", systemImage: "car.2")
                }
            }
        } header: {
            Text("Fahrzeug-Profile")
        } footer: {
            Text("Skalen, Warnschwellen, Umgebungsdruck und Sonder-PIDs gelten je Fahrzeug.")
        }
        .listRowBackground(Theme.Colors.card)
    }

    // MARK: Design und Schrift

    private var designSection: some View {
        @Bindable var manager = manager

        return Section("Design & Schrift") {
            DesignPreview(config: manager.config, settings: manager.displaySettings)

            ForEach(DisplayFontStyle.allCases) { style in
                fontRow(style)
            }
            Picker("Schriftstärke", selection: $manager.config.fontWeight) {
                ForEach(FontWeightPreset.allCases) { weight in
                    Text(weight.title).tag(weight)
                }
            }
            Picker("Schriftgröße", selection: $manager.config.textScale) {
                ForEach(TextScalePreset.allCases) { scale in
                    Text(scale.title).tag(scale)
                }
            }
            accentPicker
            Picker("Karten-Stil", selection: $manager.config.cardStyle) {
                ForEach(CardSurfaceStyle.allCases) { style in
                    Text(style.title).tag(style)
                }
            }
            Picker("Instrumenten-Stil", selection: $manager.config.gaugeStyle) {
                ForEach(GaugeVisualStyle.allCases) { style in
                    Text(style.title).tag(style)
                }
            }
        }
        .listRowBackground(Theme.Colors.card)
    }

    /// Jede Schriftart wird in ihrer eigenen Schrift angezeigt.
    private func fontRow(_ style: DisplayFontStyle) -> some View {
        var typography = manager.config.typography
        typography.style = style

        return Button {
            manager.config.fontStyle = style
        } label: {
            HStack {
                Text(style.title)
                Spacer()
                Text("1,25")
                    .monospacedDigit()
                if manager.config.fontStyle == style {
                    Image(systemName: "checkmark")
                        .foregroundStyle(accent)
                }
            }
            .font(typography.font(17, .value))
            .foregroundStyle(Theme.Colors.textPrimary)
        }
    }

    private var accentPicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            LabeledContent("Akzentfarbe") {
                Text(manager.config.accentTheme.title)
            }
            HStack {
                ForEach(AccentTheme.allCases) { theme in
                    Button {
                        manager.config.accentTheme = theme
                    } label: {
                        Circle()
                            .fill(theme.color)
                            .frame(width: 32, height: 32)
                            .padding(3)
                            .overlay {
                                if manager.config.accentTheme == theme {
                                    Circle().strokeBorder(Theme.Colors.textPrimary, lineWidth: 2)
                                }
                            }
                            .frame(maxWidth: .infinity)
                    }
                    // Ohne eigenen Stil würde die ganze Zeile alle Knöpfe auslösen.
                    .buttonStyle(.borderless)
                    .accessibilityLabel(theme.title)
                }
            }
        }
    }

    // MARK: Layout und Werte

    private var layoutSection: some View {
        @Bindable var manager = manager

        return Section {
            Picker("Dashboard", selection: $manager.config.layout) {
                ForEach(DashboardLayoutPreset.allCases) { layout in
                    Text(layout.title).tag(layout)
                }
            }
            if manager.config.layout == .classic || manager.config.layout == .singleFocus {
                Picker(
                    "Instrument 1",
                    selection: Binding(
                        get: { manager.config.slot1 },
                        set: { manager.config.setSlot1($0) }
                    )
                ) {
                    ForEach(manager.config.visibleMetrics) { metric in
                        Text(metric.title).tag(metric)
                    }
                }
            }
            if manager.config.layout == .classic, let second = manager.config.slot2 {
                Picker(
                    "Instrument 2",
                    selection: Binding(
                        get: { second },
                        set: { manager.config.setSlot2($0) }
                    )
                ) {
                    ForEach(manager.config.visibleMetrics) { metric in
                        Text(metric.title).tag(metric)
                    }
                }
            }
        } header: {
            Text("Layout")
        } footer: {
            if manager.profile.usesOwnLayout {
                Text("„\(manager.profile.name)“ hat ein eigenes Layout. Werte, Reihenfolge, Instrumente und CarPlay-Auswahl gelten nur für dieses Fahrzeug.")
            }
        }
        .listRowBackground(Theme.Colors.card)
    }

    private var metricSection: some View {
        Section {
            ForEach(manager.config.metricOrder) { metric in
                metricRow(metric)
            }
        } header: {
            Text("Sichtbare Werte & Reihenfolge")
        } footer: {
            Text("Mindestens ein Wert bleibt aktiv. Vom Auto werden nur sichtbare Werte abgefragt, ausgeblendete können deshalb nicht warnen.")
        }
        .listRowBackground(Theme.Colors.card)
    }

    private func metricRow(_ metric: TelemetryMetric) -> some View {
        let isLastVisible = manager.config.visibleMetrics == [metric]

        return HStack(spacing: 12) {
            Toggle(
                isOn: Binding(
                    get: { manager.config.isVisible(metric) },
                    set: { manager.config.setVisible($0, for: metric) }
                )
            ) {
                Label(metric.title, systemImage: metric.symbolName)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            .tint(accent)
            .disabled(isLastVisible)

            Button {
                manager.config.move(metric, by: -1)
            } label: {
                Image(systemName: "chevron.up")
                    .frame(width: 30, height: 34)
            }
            .buttonStyle(.borderless)
            .disabled(manager.config.metricOrder.first == metric)
            .accessibilityLabel("\(metric.title) nach oben")

            Button {
                manager.config.move(metric, by: 1)
            } label: {
                Image(systemName: "chevron.down")
                    .frame(width: 30, height: 34)
            }
            .buttonStyle(.borderless)
            .disabled(manager.config.metricOrder.last == metric)
            .accessibilityLabel("\(metric.title) nach unten")
        }
    }

    // MARK: Instrumente und Extras

    private var extrasSection: some View {
        @Bindable var manager = manager

        return Section("Instrumente & Extras") {
            Toggle("Shift-Light-Leiste", isOn: $manager.config.showShiftLight)
                .tint(accent)
            if manager.config.showShiftLight {
                Picker("Gekoppelt an", selection: $manager.config.shiftLightSource) {
                    ForEach(ShiftLightSource.allCases) { source in
                        Text(source.title).tag(source)
                    }
                }
                if manager.config.shiftLightSource == .engineRPM {
                    VStack(alignment: .leading, spacing: 4) {
                        LabeledContent("Schaltpunkt") {
                            Text("\(Int(manager.profile.scales.shiftLightRedlineRpm)) rpm")
                                .monospacedDigit()
                        }
                        Slider(value: shiftPoint, in: shiftPointRange, step: 100) {
                            Text("Schaltpunkt")
                        }
                    }
                }
            }
            Toggle("Warmfahr-Anzeige", isOn: $manager.config.showWarmUpBadge)
                .tint(accent)
            Toggle("Peak-Werte anzeigen", isOn: $manager.config.showPeaks)
                .tint(accent)
        }
        .listRowBackground(Theme.Colors.card)
    }

    // MARK: CarPlay

    private var carPlaySection: some View {
        @Bindable var manager = manager

        return Section {
            Button(manager.isLiveActivityActive ? "Live Activity stoppen" : "Live Activity starten") {
                manager.toggleLiveActivity()
            }
            if let errorMessage = manager.errorMessage {
                Text(errorMessage)
                    .foregroundStyle(Theme.Colors.statusCritical)
                Button("Meldung ausblenden") {
                    manager.clearError()
                }
            }
            Picker("Anordnung", selection: $manager.config.carPlayLayout) {
                ForEach(TileLayout.allCases) { layout in
                    Text(layout.title).tag(layout)
                }
            }
            ForEach(manager.config.metricOrder) { metric in
                carPlayRow(metric)
            }
        } header: {
            Text("CarPlay-Kachel")
        } footer: {
            Text("Wähle 2 bis 4 Werte. Die Nummer ist die Position in der Kachel. Zum Umsortieren abwählen und neu antippen.")
        }
        .listRowBackground(Theme.Colors.card)
    }

    private func carPlayRow(_ metric: TelemetryMetric) -> some View {
        let selection = manager.config.carPlayMetrics
        let position = selection.firstIndex(of: metric)
        let limits = DashboardConfig.carPlayMetricLimits
        let isLocked = position == nil
            ? selection.count >= limits.upperBound
            : selection.count <= limits.lowerBound

        return Button {
            manager.config.toggleCarPlayMetric(metric)
        } label: {
            HStack {
                Label(metric.title, systemImage: metric.symbolName)
                    .foregroundStyle(Theme.Colors.textPrimary)
                Spacer()
                if let position {
                    Image(systemName: "\(position + 1).circle.fill")
                        .foregroundStyle(accent)
                } else {
                    Image(systemName: "circle")
                        .foregroundStyle(Theme.Colors.textInactive)
                }
            }
        }
        .disabled(isLocked)
        .opacity(isLocked && position == nil ? 0.4 : 1)
    }

    // MARK: Werte des aktiven Profils

    private func update(_ change: (inout VehicleProfile) -> Void) {
        var profile = manager.profile
        change(&profile)
        manager.profileStore.update(profile)
    }

    /// Schaltpunkt des aktiven Profils. Der Beginn der Leiste wandert anteilig mit.
    private var shiftPoint: Binding<Double> {
        Binding(
            get: { manager.profile.scales.shiftLightRedlineRpm },
            set: { newValue in
                update { profile in
                    let old = max(profile.scales.shiftLightRedlineRpm, 1)
                    let ratio = min(max(profile.scales.shiftLightStartRpm / old, 0.2), 0.95)
                    profile.scales.shiftLightRedlineRpm = newValue
                    profile.scales.shiftLightStartRpm = newValue * ratio
                }
            }
        )
    }

    private var shiftPointRange: ClosedRange<Double> {
        let value = manager.profile.scales.shiftLightRedlineRpm
        let base = DashboardConfig.shiftPointRange
        return min(base.lowerBound, value)...max(base.upperBound, value)
    }

    private var ambientFallback: Binding<AmbientPressureFallback> {
        Binding(
            get: {
                let bar = manager.profile.ambientPressureFallbackBar
                return AmbientPressureFallback.allCases.min { abs($0.bar - bar) < abs($1.bar - bar) } ?? .seaLevel
            },
            set: { newValue in
                update { $0.ambientPressureFallbackBar = newValue.bar }
            }
        )
    }

    private var thresholdSection: some View {
        Section {
            limitSlider(
                "Öltemperatur-Warnung",
                caution: \.oilTempCautionC,
                critical: \.oilTempCriticalC,
                base: 100...145
            )
            limitSlider(
                "Wassertemperatur-Warnung",
                caution: \.coolantTempCautionC,
                critical: \.coolantTempCriticalC,
                base: 95...120
            )
            limitSlider(
                "Getriebetemperatur-Warnung",
                caution: \.transmissionTempCautionC,
                critical: \.transmissionTempCriticalC,
                base: 90...140
            )
            limitSlider("Warmfahr-Temperatur (Öl)", caution: \.warmUpOilTempC, critical: nil, base: 50...90)
            Button("Standardwerte wiederherstellen") {
                update { $0.limits = VehicleLimits() }
            }
        } header: {
            Text("Warnschwellen · \(manager.profile.name)")
        } footer: {
            Text("Weitere Schwellen und „Kritisch“-Werte stehen im Profil-Editor.")
        }
        .listRowBackground(Theme.Colors.card)
    }

    /// Schieberegler für eine Schwelle. Der Abstand zu „Kritisch“ bleibt erhalten.
    @ViewBuilder
    private func limitSlider(
        _ title: String,
        caution: WritableKeyPath<VehicleLimits, Double?>,
        critical: WritableKeyPath<VehicleLimits, Double?>?,
        base: ClosedRange<Double>
    ) -> some View {
        if let current = manager.profile.limits[keyPath: caution] {
            let value = Binding<Double>(
                get: { manager.profile.limits[keyPath: caution] ?? current },
                set: { newValue in
                    update { profile in
                        if let critical,
                           let oldCaution = profile.limits[keyPath: caution],
                           let oldCritical = profile.limits[keyPath: critical] {
                            profile.limits[keyPath: critical] = newValue + max(oldCritical - oldCaution, 0)
                        }
                        profile.limits[keyPath: caution] = newValue
                    }
                }
            )
            VStack(alignment: .leading, spacing: 4) {
                LabeledContent(title) {
                    Text(manager.displaySettings.formatted(current, for: .oilTemp))
                        .monospacedDigit()
                }
                Slider(value: value, in: min(base.lowerBound, current)...max(base.upperBound, current), step: 1) {
                    Text(title)
                }
            }
        } else {
            LabeledContent(title, value: "Aus")
        }
    }

    // MARK: Ton und Haptik

    private var alertSection: some View {
        @Bindable var alerts = manager.alerts

        return Section {
            Toggle("Warmfahr-Hinweis", isOn: $alerts.isWarmUpEnabled)
                .tint(accent)
            if alerts.isWarmUpEnabled {
                Toggle("Zusätzlich Ansage „Öl warm“", isOn: $alerts.isSpeechEnabled)
                    .tint(accent)
            }
            Toggle("Kritische Temperaturwarnung", isOn: $alerts.isCriticalEnabled)
                .tint(accent)
            Button("Test-Hinweis abspielen") {
                alerts.playWarmUpHint()
            }
            Button("Test-Warnton abspielen") {
                alerts.playCriticalWarning()
            }
            if let errorMessage = alerts.errorMessage {
                Text(errorMessage)
                    .foregroundStyle(Theme.Colors.statusCritical)
            }
        } header: {
            Text("Ton & Haptik")
        } footer: {
            Text("Schwellen kommen aus dem aktiven Fahrzeug-Profil. Die kritische Warnung wiederholt sich frühestens nach 60 Sekunden. Haptik und Ton sind nur sicher, solange die App im Vordergrund ist.")
        }
        .listRowBackground(Theme.Colors.card)
    }

    // MARK: Werkzeuge

    private var toolSection: some View {
        Section("Aufzeichnung & Diagnose") {
            NavigationLink {
                RecordingView()
            } label: {
                Label("CSV-Aufzeichnung & Logs", systemImage: "record.circle")
            }
            NavigationLink {
                DiagnosticsView()
            } label: {
                Label("Fehlercodes auslesen", systemImage: "stethoscope")
            }
        }
        .listRowBackground(Theme.Colors.card)
    }

    // MARK: System und Quelle

    private var systemSection: some View {
        @Bindable var manager = manager

        return Section {
            Picker("Datenquelle", selection: $manager.dataSourceMode) {
                ForEach(DataSourceMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)

            if manager.dataSourceMode == .simulation {
                Button(manager.isRunning ? "Simulation stoppen" : "Simulation starten") {
                    manager.toggleDataSource()
                }
            }

            Picker("Druck", selection: $manager.displaySettings.pressureUnit) {
                ForEach(PressureUnit.allCases) { unit in
                    Text(unit.symbol).tag(unit)
                }
            }
            Picker("Temperatur", selection: $manager.displaySettings.temperatureUnit) {
                ForEach(TemperatureUnit.allCases) { unit in
                    Text(unit.symbol).tag(unit)
                }
            }
            Toggle("Display wach halten", isOn: $keepDisplayAwake)
                .tint(accent)
        } header: {
            Text("System & Quelle")
        }
        .listRowBackground(Theme.Colors.card)
    }

    // MARK: OBD2-Adapter

    private var adapterSection: some View {
        let state = manager.adapterState

        return Section {
            adapterStatusRow(state)
            if let errorMessage = manager.errorMessage {
                Text(errorMessage)
                    .foregroundStyle(Theme.Colors.statusCritical)
            }

            Button(state.isScanning ? "Suche stoppen" : "Nach Adaptern suchen") {
                manager.toggleAdapterScan()
            }
            ForEach(sortedDevices(state)) { device in
                deviceRow(device, state: state)
            }
            if manager.isRunning {
                Button("Trennen", role: .destructive) {
                    manager.disconnectAdapter()
                }
            }

            Picker("Umgebungsdruck-Fallback", selection: ambientFallback) {
                ForEach(AmbientPressureFallback.allCases) { fallback in
                    Text(fallback.title).tag(fallback)
                }
            }
        } header: {
            Text("OBD2-Adapter")
        } footer: {
            Text("Tippe auf deinen Adapter, um ihn zu verbinden. Nötig ist ein Adapter mit Bluetooth LE, eine Kopplung in den iOS-Einstellungen ist nicht erforderlich. Der Umgebungsdruck-Fallback gilt nur, wenn das Auto keinen Umgebungsdruck meldet.")
        }
        .listRowBackground(Theme.Colors.card)
    }

    private func adapterStatusRow(_ state: OBD2AdapterState) -> some View {
        let isLive = state.phase == .live

        return HStack(spacing: 12) {
            if state.phase == .idle || isLive || state.bluetoothProblem != nil {
                Image(systemName: isLive ? "checkmark.circle.fill" : "wifi.slash")
                    .foregroundStyle(isLive ? Theme.Colors.statusNormal : Theme.Colors.textInactive)
            } else {
                ProgressView()
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(state.bluetoothProblem ?? state.phase.title)
                if let detail = statusDetail(state) {
                    Text(detail)
                        .dashFont(12)
                        .foregroundStyle(Theme.Colors.textSecondary)
                }
            }
        }
    }

    private func statusDetail(_ state: OBD2AdapterState) -> String? {
        guard state.bluetoothProblem == nil else { return nil }
        switch state.phase {
        case .connecting:
            return "Steckt der Adapter und ist er mit keinem anderen Gerät verbunden?"
        case .detectingVehicle:
            return "Das kann beim ersten Mal bis zu 20 Sekunden dauern."
        case .waitingForVehicle:
            let voltage = state.standbyVoltage.map {
                " Batterie: \(manager.displaySettings.formatted($0, for: .voltage))"
            }
            return "Adapter ist verbunden, das Auto antwortet noch nicht." + (voltage ?? "")
        case .idle, .preparingAdapter, .live:
            return nil
        }
    }

    /// Kompatible Adapter zuerst, danach nach Name.
    private func sortedDevices(_ state: OBD2AdapterState) -> [OBD2Device] {
        state.devices.sorted { first, second in
            if first.isCompatible != second.isCompatible { return first.isCompatible }
            if first.name != second.name { return first.name < second.name }
            return first.id.uuidString < second.id.uuidString
        }
    }

    private func deviceRow(_ device: OBD2Device, state: OBD2AdapterState) -> some View {
        let isActive = manager.isRunning && state.activeDeviceID == device.id
        let signal = device.signalStrength.map { "\($0) dBm" }
        let kind = device.isCompatible ? "OBD2-kompatibel" : "Anderes Bluetooth-Gerät"

        return Button {
            manager.connectAdapter(device.id)
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(device.name)
                        .foregroundStyle(Theme.Colors.textPrimary)
                    Text([kind, signal].compactMap { $0 }.joined(separator: " · "))
                        .dashFont(12)
                        .foregroundStyle(device.isCompatible ? Theme.Colors.statusNormal : Theme.Colors.textInactive)
                }
                Spacer()
                Text(deviceStatus(isActive: isActive, phase: state.phase))
                    .dashFont(13)
                    .foregroundStyle(isActive ? accent : Theme.Colors.textSecondary)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
        }
        .disabled(isActive)
    }

    private func deviceStatus(isActive: Bool, phase: OBD2Phase) -> String {
        guard isActive else { return "Verbinden" }
        return phase == .idle || phase == .connecting ? "Verbinde …" : "Verbunden"
    }

    private var sensorSection: some View {
        let state = manager.adapterState

        return Section {
            if state.sensors.isEmpty {
                Text("Wird nach dem Verbinden bei eingeschalteter Zündung angezeigt.")
                    .foregroundStyle(Theme.Colors.textSecondary)
            }
            ForEach(state.sensors) { sensor in
                HStack {
                    Text(sensor.title)
                    Spacer()
                    Text(sensor.request)
                        .dashFont(12)
                        .foregroundStyle(Theme.Colors.textSecondary)
                    Image(systemName: sensor.isSupported ? "checkmark.circle.fill" : "xmark.circle")
                        .foregroundStyle(sensor.isSupported ? Theme.Colors.statusNormal : Theme.Colors.textInactive)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(sensor.title) \(sensor.isSupported ? "unterstützt" : "nicht unterstützt")")
            }
            if state.hasReachedSensorLimit {
                Text("Der Drucksensor hat sein Limit von 255 kPa erreicht (rund 1,5 bar Ladedruck). Höhere Werte kann dieses Auto über den Standard nicht melden.")
                    .foregroundStyle(Theme.Colors.statusCaution)
            }
            if state.isLikelyNaturallyAspirated {
                Text("Auch bei Volllast entsteht kein Überdruck. Vermutlich ist das ein Saugmotor, angezeigt wird dann der Saugrohr-Unterdruck.")
                    .foregroundStyle(Theme.Colors.textSecondary)
            }
        } header: {
            Text("Unterstützte Sensoren dieses Fahrzeugs")
        } footer: {
            Text("Nicht unterstützte Werte erscheinen als „n/a“ und lösen keine Warnung aus.")
        }
        .listRowBackground(Theme.Colors.card)
    }

    private var resetSection: some View {
        Section {
            Button("Design & Layout zurücksetzen", role: .destructive) {
                isConfirmingReset = true
            }
            .confirmationDialog(
                "Design & Layout zurücksetzen?",
                isPresented: $isConfirmingReset,
                titleVisibility: .visible
            ) {
                Button("Zurücksetzen", role: .destructive) {
                    manager.resetDashboardConfig()
                }
                Button("Abbrechen", role: .cancel) {}
            }
        } footer: {
            Text("Einheiten, Fahrzeug-Profile und Warnschwellen bleiben erhalten.")
        }
        .listRowBackground(Theme.Colors.card)
    }
}

// MARK: - Live-Vorschau

/// Zeigt Schrift, Farbe, Karten- und Instrumentenstil mit einem Beispielwert.
private struct DesignPreview: View {
    let config: DashboardConfig
    let settings: DisplaySettings

    var body: some View {
        let reading = MetricReading.sample(settings: settings, metric: config.slot1)
        let accent = config.accentTheme.color

        HStack(spacing: 10) {
            InstrumentView(
                reading: reading,
                style: config.gaugeStyle,
                cardStyle: config.cardStyle,
                accent: accent,
                showPeak: config.showPeaks
            )
            .frame(maxWidth: .infinity)

            if config.gaugeStyle != .minimalBar {
                MetricTile(
                    reading: reading,
                    cardStyle: config.cardStyle,
                    accent: accent,
                    showPeak: config.showPeaks,
                    valueSize: 30
                )
                .frame(maxWidth: .infinity)
            }
        }
        .frame(height: 165)
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Vorschau")
    }
}
