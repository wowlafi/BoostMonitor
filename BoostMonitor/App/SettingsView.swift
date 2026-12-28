import SwiftUI

// MARK: - Bereiche

/// Die einklappbaren Bereiche der Einstellungen.
private enum SettingsSection: String, CaseIterable, Identifiable {
    case connection
    case vehicle
    case design
    case layout
    case carPlay
    case alerts
    case recording
    case system
    case info

    var id: String { rawValue }

    var title: String {
        switch self {
        case .connection: return tr(.sectionConnection)
        case .vehicle: return tr(.sectionVehicle)
        case .design: return tr(.sectionDesign)
        case .layout: return tr(.sectionLayout)
        case .carPlay: return tr(.carPlayTile)
        case .alerts: return tr(.sectionAlerts)
        case .recording: return tr(.sectionRecording)
        case .system: return tr(.sectionSystem)
        case .info: return tr(.sectionInfo)
        }
    }

    var symbolName: String {
        switch self {
        case .connection: return "antenna.radiowaves.left.and.right"
        case .vehicle: return "car.2"
        case .design: return "paintpalette"
        case .layout: return "square.grid.2x2"
        case .carPlay: return "car"
        case .alerts: return "bell.badge"
        case .recording: return "record.circle"
        case .system: return "gearshape.2"
        case .info: return "info.circle"
        }
    }
}

/// Suchbegriffe je Zeile. Die Suche findet einen Bereich über seine Zeilen.
private enum Keywords {
    static let scan = "suche scan stopp geräteliste adapter verbinden trennen bluetooth search stop device list connect disconnect"
    static let ambient = "umgebungsdruck fallback höhe ambient pressure altitude expert experte"
    static let sensors = "unterstützte sensoren pid supported sensors"
    static let adapterDiagnostics = "adapter diagnose protokoll atdp hz antwortzeit tx rx zwischenablage diagnostics protocol response time clipboard expert experte tuner"

    static let profiles = "fahrzeug profile verwaltung export import fin garage vehicle profiles manage vin"
    static let gear = "gang kalibrierung skalen sonder pid editor bearbeiten gear calibration scales custom edit"

    static let preview = "vorschau preview"
    static let color = "farbe akzent colorpicker hex speichern weiß silber rot blau preset color accent save white silver red blue"
    static let font = "schrift schriftart schriftstärke textgröße font weight text size"
    static let style = "karten stil instrumenten stil zeiger bogen balken card style gauge needle arc bar"
    static let peakHold = "peak hold timer schleppzeiger max reset drag pointer"

    static let dashboard = "layout vorlage dashboard instrument slot template"
    static let shiftLight = "shift light leiste schaltpunkt drehzahl shift point rpm"
    static let extras = "warmfahr anzeige peak werte anzeigen warm-up show values"
    static let units = "einheiten druck temperatur bar psi celsius fahrenheit units pressure temperature"
    static let order = "reihenfolge sortieren werte order sort values"
    static let extraScan = "nach extras suchen scanner sensoren öltemperatur ladedruck search extras sensors boost oil"

    static let carPlay = "carplay kachel anordnung werte platz tile arrangement values slot"

    static let thresholds = "warnschwellen öltemperatur wassertemperatur getriebe warmfahr standardwerte warning thresholds oil coolant transmission defaults"
    static let sound = "ton haptik sprache ansage warnton hinweis test kritisch alarm quittieren sound haptic voice announcement warning critical mute"

    static let diagnostics = "diagnose fehlercodes fehlerspeicher readiness mil diagnostics fault codes"
    static let recording = "aufzeichnung aufnahme logs csv recording"
    static let dialect = "csv trennzeichen dezimal excel format separator decimal"

    static let awake = "display wach halten bildschirm keep screen awake"
    static let autoStart = "auto start live activity app start kurzbefehl automation shortcut"
    static let language = "sprache language deutsch english englisch german"
    static let autoConnect = "adapter automatisch verbinden auto connect automatically"
    static let reset = "design layout zurücksetzen reset"

    static let info = "info lizenzen version datenquellen obdb licenses data sources about"

    static let status = "quelle simulation adapter verbindung status fahrzeug profil live activity carplay source connection vehicle profile"

    static func all(for section: SettingsSection) -> String {
        let rows: [String]
        switch section {
        case .connection: rows = [scan, ambient, sensors, adapterDiagnostics]
        case .vehicle: rows = [profiles, gear]
        case .design: rows = [preview, color, font, style, peakHold]
        case .layout: rows = [dashboard, shiftLight, extras, units, order, extraScan]
        case .carPlay: rows = [carPlay]
        case .alerts: rows = [thresholds, sound]
        case .recording: rows = [diagnostics, recording, dialect]
        case .system: rows = [language, awake, autoStart, autoConnect, reset]
        case .info: rows = [info]
        }
        return rows.joined(separator: " ")
    }
}

// MARK: - Einstellungen

struct SettingsView: View {
    @Environment(TelemetryManager.self) private var manager
    @AppStorage(SettingsKey.keepDisplayAwake) private var keepDisplayAwake = false
    @AppStorage(SettingsKey.liveActivityAutoStart) private var autoStartActivity = false
    @AppStorage(SettingsKey.obd2AutoConnect) private var autoConnect = false
    @AppStorage(CSVDialect.storageKey) private var csvDialect = CSVDialect.german
    @State private var expanded: Set<SettingsSection> = []
    @State private var openGroups: Set<MetricGroup> = []
    @State private var isOrderOpen = false
    @State private var isSensorListOpen = false
    @State private var isAdapterDiagnosticsOpen = false
    @State private var isExpertOpen = false
    @AppStorage(Haptics.storageKey) private var isHapticsEnabled = true
    @State private var query = ""
    @State private var isMoreSensorsOpen = false
    @State private var newProfile: VehicleProfile?
    @State private var isConfirmingReset = false
    @State private var isShowingExtraScan = false

    private var accent: Color { manager.config.accentColor }

    private var searchText: String { query.trimmingCharacters(in: .whitespaces) }
    private var isSearching: Bool { !searchText.isEmpty }

    var body: some View {
        NavigationStack {
            // Die Suche steht fest über der Liste und kann nichts mehr überdecken.
            VStack(spacing: 0) {
            searchField
            Form {
                if !isSearching {
                    expandButtons
                }
                if !isSearching || matches(Keywords.status) {
                    statusCard
                }
                ForEach(SettingsSection.allCases) { section in
                    if isVisible(section) {
                        disclosure(section)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .listSectionSpacing(.compact)
            .dashFont(16)
            .scrollContentBackground(.hidden)
            .contentMargins(.top, 8, for: .scrollContent)
            .scrollDismissesKeyboard(.immediately)
            }
            .background(Theme.Colors.background)
            .navigationTitle(tr(.settings))
            .navigationBarTitleDisplayMode(.inline)
        }
        .sheet(item: $newProfile) { draft in
            NewVehicleSheet(profile: draft)
        }
        .sheet(isPresented: $isShowingExtraScan) {
            ExtraSensorScanView()
        }
        // Beim nächsten Öffnen ist wieder alles eingeklappt.
        .onDisappear {
            expanded = []
            openGroups = []
            isOrderOpen = false
            isSensorListOpen = false
            isAdapterDiagnosticsOpen = false
            isExpertOpen = false
            isMoreSensorsOpen = false
        }
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(Theme.Colors.textSecondary)
            TextField(tr(.searchPrompt), text: $query)
                .autocorrectionDisabled()
                .submitLabel(.search)
            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(Theme.Colors.textSecondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tr(.cancel))
            }
        }
        .dashFont(16)
        .padding(.horizontal, 12)
        .frame(height: 40)
        .background(Theme.Colors.card, in: Capsule())
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
    }

    // MARK: Suche

    private func matches(_ text: String) -> Bool {
        text.localizedCaseInsensitiveContains(searchText)
    }

    private func matchesMetric(_ metric: TelemetryMetric) -> Bool {
        matches(metric.title) || matches(metric.shortLabel)
    }

    private func matchesSensor(_ section: SettingsSection) -> Bool {
        switch section {
        case .connection: return manager.adapterState.sensors.contains { matches($0.title) || matches($0.requestText) }
        case .layout: return TelemetryMetric.allCases.contains(where: matchesMetric)
        case .vehicle, .design, .carPlay, .alerts, .recording, .system, .info: return false
        }
    }

    private func isVisible(_ section: SettingsSection) -> Bool {
        !isSearching || matches(section.title) || matches(Keywords.all(for: section)) || matchesSensor(section)
    }

    /// Ob eine Zeile beim aktuellen Suchbegriff erscheint.
    private func show(_ section: SettingsSection, _ keywords: String) -> Bool {
        !isSearching || matches(section.title) || matches(keywords)
    }

    // MARK: Aufbau

    private var expandButtons: some View {
        Section {
            HStack {
                Button {
                    withAnimation(.easeInOut(duration: 0.25)) { expanded = Set(SettingsSection.allCases) }
                } label: {
                    Label(tr(.expandAll), systemImage: "chevron.down.2")
                }
                Spacer()
                Button {
                    withAnimation(.easeInOut(duration: 0.25)) { expanded = [] }
                } label: {
                    Label(tr(.collapseAll), systemImage: "chevron.up.2")
                }
            }
            .buttonStyle(.borderless)
            .dashFont(13)
        }
        .listRowBackground(Theme.Colors.card)
    }

    private func isExpanded(_ section: SettingsSection) -> Binding<Bool> {
        Binding(
            get: { isSearching || expanded.contains(section) },
            set: { isOpen in
                guard !isSearching else { return }
                withAnimation(.easeInOut(duration: 0.25)) {
                    if isOpen {
                        expanded.insert(section)
                    } else {
                        expanded.remove(section)
                    }
                }
            }
        )
    }

    private func disclosure(_ section: SettingsSection) -> some View {
        Section {
            DisclosureGroup(isExpanded: isExpanded(section)) {
                content(of: section)
            } label: {
                HStack(spacing: 8) {
                    Label(section.title, systemImage: section.symbolName)
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                    Spacer(minLength: 4)
                    Text(summary(of: section))
                        .dashFont(12)
                        .foregroundStyle(Theme.Colors.textSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
            }
        }
        .listRowBackground(Theme.Colors.card)
    }

    @ViewBuilder
    private func content(of section: SettingsSection) -> some View {
        switch section {
        case .connection: connectionContent
        case .vehicle: vehicleContent
        case .design: designContent
        case .layout: layoutContent
        case .carPlay: carPlayContent
        case .alerts: alertContent
        case .recording: recordingContent
        case .system: systemContent
        case .info: infoContent
        }
    }

    private func summary(of section: SettingsSection) -> String {
        let config = manager.config
        switch section {
        case .connection:
            return manager.dataSourceMode == .simulation ? "Simulation" : manager.adapterState.phase.title
        case .vehicle:
            return manager.profile.name
        case .design:
            return "\(config.accentTheme.title) · \(config.fontStyle.title)"
        case .layout:
            return tr(.activeAvailable(
                manager.cockpitConfig.visibleMetrics.count,
                TelemetryMetric.allCases.filter { manager.isListedSensor($0) }.count
            ))
        case .carPlay:
            return "\(tr(.valueCount(config.carPlayMetrics.count))) · \(config.carPlayLayout.title)"
        case .alerts:
            let isOn = manager.alerts.isCriticalEnabled || manager.alerts.isWarmUpEnabled
            let oil = manager.profile.limits.oilTempCautionC.map {
                " · \(tr(.oil)) \(manager.displaySettings.formatted($0, for: .oilTemp))"
            }
            return (isOn ? tr(.soundOn) : tr(.soundOff)) + (oil ?? "")
        case .recording:
            if manager.logger.isRecording { return tr(.recordingActive) }
            return csvDialect == .german ? tr(.csvShortGerman) : "CSV international"
        case .system:
            return autoStartActivity ? tr(.autoStartOn) : tr(.autoStartOff)
        case .info:
            return "V\(Self.appVersion)"
        }
    }

    // MARK: Schnell-Status

    private var statusCard: some View {
        @Bindable var manager = manager

        return Section {
            Picker(tr(.source), selection: $manager.dataSourceMode) {
                Text("Simulation").tag(DataSourceMode.simulation)
                Text("Adapter").tag(DataSourceMode.obd2)
            }
            .pickerStyle(.segmented)

            HStack(spacing: 10) {
                Circle()
                    .fill(statusColor)
                    .frame(width: 12, height: 12)
                Text(manager.connectionTitle)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Spacer()
                Button(dataSourceButtonTitle) {
                    manager.toggleDataSource()
                }
                .buttonStyle(.borderless)
            }

            LabeledContent(tr(.vehicle)) {
                Menu {
                    Picker(tr(.vehicle), selection: Binding(
                        get: { manager.profileStore.activeID },
                        set: { manager.activateProfile($0) }
                    )) {
                        ForEach(manager.profileStore.profiles) { profile in
                            Text(profile.name).tag(profile.id)
                        }
                        Text(tr(.guestMode)).tag(VehicleProfile.guestID)
                    }
                    .pickerStyle(.inline)
                    Button(tr(.newVehicle), systemImage: "plus") {
                        newProfile = VehicleProfile(name: "")
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(manager.profile.name)
                            .lineLimit(1)
                        Image(systemName: "chevron.up.chevron.down")
                    }
                }
            }

            Toggle(tr(.liveActivityToggle), isOn: Binding(
                get: { manager.isLiveActivityActive },
                set: { isOn in
                    if isOn {
                        manager.startLiveActivity()
                    } else {
                        manager.endLiveActivity()
                    }
                }
            ))

            if let errorMessage = manager.errorMessage {
                Text(errorMessage)
                    .foregroundStyle(Theme.Colors.statusCritical)
                Button(tr(.hideMessage)) {
                    manager.clearError()
                }
            }
        }
        .listRowBackground(Theme.Colors.card)
    }

    private var statusColor: Color {
        if manager.connection.isConnected { return Theme.Colors.statusNormal }
        return manager.isRunning ? Theme.Colors.statusCaution : Theme.Colors.textInactive
    }

    private var dataSourceButtonTitle: String {
        if manager.isRunning { return tr(.stop) }
        return manager.dataSourceMode == .simulation ? tr(.start) : tr(.connect)
    }

    // MARK: 1. Verbindung und Adapter

    @ViewBuilder
    private var connectionContent: some View {
        let state = manager.adapterState

        if show(.connection, Keywords.scan) {
            if manager.dataSourceMode == .obd2 {
                adapterStatusRow(state)
                Button(state.isScanning ? tr(.stopScan) : tr(.scan)) {
                    manager.toggleAdapterScan()
                }
                ForEach(sortedDevices(state)) { device in
                    deviceRow(device, state: state)
                }
                if manager.isRunning {
                    Button(tr(.disconnect), role: .destructive) {
                        manager.disconnectAdapter()
                    }
                }
                Text(tr(.adapterHint))
                    .dashFont(12)
                    .foregroundStyle(Theme.Colors.textSecondary)
            } else {
                Text(tr(.switchToAdapter))
                    .foregroundStyle(Theme.Colors.textSecondary)
            }
        }
        if show(.connection, Keywords.sensors) || matchesSensor(.connection) {
            DisclosureGroup(
                tr(.supportedSensors),
                isExpanded: Binding(
                    get: { isSensorListOpen || (isSearching && matchesSensor(.connection)) },
                    set: { isSensorListOpen = $0 }
                )
            ) {
                sensorRows(state)
            }
        }
        if show(.connection, Keywords.ambient) || show(.connection, Keywords.adapterDiagnostics) {
            DisclosureGroup(isExpanded: Binding(
                get: { isSearching || isExpertOpen },
                set: { isOpen in
                    guard !isSearching else { return }
                    withAnimation(.easeInOut(duration: 0.25)) { isExpertOpen = isOpen }
                }
            )) {
                if show(.connection, Keywords.ambient) {
                    Picker(tr(.ambientFallback), selection: ambientFallback) {
                        ForEach(AmbientPressureFallback.allCases) { fallback in
                            Text(fallback.title).tag(fallback)
                        }
                    }
                    .pickerStyle(.menu)
                }
                if show(.connection, Keywords.adapterDiagnostics) {
                    DisclosureGroup(tr(.adapterDiagnostics), isExpanded: $isAdapterDiagnosticsOpen) {
                        if manager.dataSourceMode == .obd2 {
                            AdapterDiagnosticsPanel()
                        } else {
                            Text(tr(.onlyWithAdapter))
                                .foregroundStyle(Theme.Colors.textSecondary)
                        }
                    }
                }
            } label: {
                Label(tr(.expert), systemImage: "wrench.adjustable")
            }
        }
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
                Text(state.bluetoothProblem?.text ?? state.phase.title)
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
            return tr(.detailConnecting)
        case .detectingVehicle:
            return tr(.detailDetecting)
        case .waitingForVehicle:
            let voltage = state.standbyVoltage.map {
                " \(TelemetryMetric.voltage.title): \(manager.displaySettings.formatted($0, for: .voltage))"
            }
            return tr(.detailWaiting) + (voltage ?? "")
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
        let kind = device.isCompatible ? tr(.obdCompatible) : tr(.otherDevice)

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
        guard isActive else { return tr(.connect) }
        return phase == .idle || phase == .connecting ? tr(.connecting) : tr(.connected)
    }

    @ViewBuilder
    private func sensorRows(_ state: OBD2AdapterState) -> some View {
        let found = state.sensors.filter { matches($0.title) || matches($0.requestText) }
        let sensors = isSearching && !found.isEmpty ? found : state.sensors

        if state.sensors.isEmpty {
            Text(tr(.sensorsAfterConnect))
                .foregroundStyle(Theme.Colors.textSecondary)
        }
        ForEach(sensors) { sensor in
            HStack {
                Text(sensor.title)
                Spacer()
                Text(sensor.requestText)
                    .dashFont(12)
                    .foregroundStyle(Theme.Colors.textSecondary)
                Image(systemName: sensor.isSupported ? "checkmark.circle.fill" : "xmark.circle")
                    .foregroundStyle(sensor.isSupported ? Theme.Colors.statusNormal : Theme.Colors.textInactive)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(sensor.title) \(sensor.isSupported ? tr(.supported) : tr(.notSupported))")
        }
        if state.hasReachedSensorLimit {
            Text(tr(.sensorLimitReached))
                .foregroundStyle(Theme.Colors.statusCaution)
        }
        if state.isLikelyNaturallyAspirated {
            Text(tr(.naturallyAspirated))
                .foregroundStyle(Theme.Colors.textSecondary)
        }
        Text(tr(.unsupportedHint))
            .dashFont(12)
            .foregroundStyle(Theme.Colors.textSecondary)
    }

    // MARK: 2. Fahrzeug-Profile und Gang

    @ViewBuilder
    private var vehicleContent: some View {
        if show(.vehicle, Keywords.profiles) {
            NavigationLink {
                VehicleProfilesView()
            } label: {
                Label(tr(.openGarage), systemImage: "car.2")
            }
        }
        if show(.vehicle, Keywords.gear), manager.profileStore.isGuestActive {
            Text(tr(.guestEditHint))
                .dashFont(12)
                .foregroundStyle(Theme.Colors.textSecondary)
        } else if show(.vehicle, Keywords.gear) {
            NavigationLink {
                VehicleProfileEditorView(profile: manager.profile)
            } label: {
                Label(tr(.editProfile(manager.profile.name)), systemImage: "slider.horizontal.3")
            }
            Text(tr(.perVehicleHint))
                .dashFont(12)
                .foregroundStyle(Theme.Colors.textSecondary)
        }
    }

    // MARK: 3. Design und Schrift

    @ViewBuilder
    private var designContent: some View {
        @Bindable var manager = manager

        if show(.design, Keywords.preview) || show(.design, Keywords.color) {
            DesignPreview(config: manager.config, settings: manager.displaySettings)
        }
        if show(.design, Keywords.color) {
            if manager.profile.accentOverride != nil {
                Text(tr(.ownColorHint(manager.profile.name)))
                    .dashFont(12)
                    .foregroundStyle(Theme.Colors.statusCaution)
            }
            AccentColorEditor(
                theme: manager.config.accentTheme,
                customHex: manager.config.customAccentHex,
                selectPreset: { manager.config.accentTheme = $0 },
                selectCustom: { manager.config.selectCustomColor($0) }
            )
        }
        if show(.design, Keywords.font) {
            Picker(tr(.fontFamily), selection: $manager.config.fontStyle) {
                ForEach(DisplayFontStyle.allCases) { style in
                    Text(style.title).tag(style)
                }
            }
            .pickerStyle(.menu)
            Picker(tr(.fontWeightLabel), selection: $manager.config.fontWeight) {
                ForEach(FontWeightPreset.allCases) { weight in
                    Text(weight.title).tag(weight)
                }
            }
            .pickerStyle(.menu)
            Picker(tr(.textSize), selection: $manager.config.textScale) {
                ForEach(TextScalePreset.allCases) { scale in
                    Text(scale.title).tag(scale)
                }
            }
            .pickerStyle(.menu)
        }
        if show(.design, Keywords.style) {
            Picker(tr(.cardStyleLabel), selection: $manager.config.cardStyle) {
                ForEach(CardSurfaceStyle.allCases) { style in
                    Text(style.title).tag(style)
                }
            }
            .pickerStyle(.menu)
            Picker(tr(.gaugeStyleLabel), selection: $manager.config.gaugeStyle) {
                ForEach(GaugeVisualStyle.allCases) { style in
                    Text(style.title).tag(style)
                }
            }
            .pickerStyle(.menu)
        }
        if show(.design, Keywords.peakHold) {
            Picker(tr(.peakHold), selection: $manager.config.peakHold) {
                ForEach(PeakHoldDuration.allCases) { duration in
                    Text(duration.title).tag(duration)
                }
            }
            .pickerStyle(.menu)
            Text(tr(.peakHint))
                .dashFont(12)
                .foregroundStyle(Theme.Colors.textSecondary)
        }
    }

    // MARK: 4. Layout und sichtbare Werte

    @ViewBuilder
    private var layoutContent: some View {
        @Bindable var manager = manager

        if show(.layout, Keywords.dashboard) {
            Picker(tr(.layoutTemplate), selection: $manager.config.layout) {
                ForEach(DashboardLayoutPreset.allCases) { layout in
                    Text(layout.title).tag(layout)
                }
            }
            .pickerStyle(.menu)
            if manager.config.layout == .classic || manager.config.layout == .singleFocus {
                Picker(tr(.slot(1)), selection: Binding(
                    get: { manager.cockpitConfig.slot1 },
                    set: { manager.setSlot(1, to: $0) }
                )) {
                    ForEach(manager.cockpitConfig.visibleMetrics) { metric in
                        Text(metric.title).tag(metric)
                    }
                }
                .pickerStyle(.menu)
            }
            if manager.config.layout == .classic, let second = manager.cockpitConfig.slot2 {
                Picker(tr(.slot(2)), selection: Binding(
                    get: { second },
                    set: { manager.setSlot(2, to: $0) }
                )) {
                    ForEach(manager.cockpitConfig.visibleMetrics) { metric in
                        Text(metric.title).tag(metric)
                    }
                }
                .pickerStyle(.menu)
            }
            if manager.profile.usesOwnLayout {
                Text(tr(.ownLayoutHint(manager.profile.name)))
                    .dashFont(12)
                    .foregroundStyle(Theme.Colors.textSecondary)
            }
        }
        if show(.layout, Keywords.shiftLight) {
            Toggle(tr(.shiftLightBar), isOn: $manager.config.showShiftLight)
            if manager.config.showShiftLight {
                Picker(tr(.shiftLightSource), selection: $manager.config.shiftLightSource) {
                    ForEach(ShiftLightSource.allCases) { source in
                        Text(source.title).tag(source)
                    }
                }
                .pickerStyle(.menu)
                if manager.config.shiftLightSource == .engineRPM {
                    VStack(alignment: .leading, spacing: 4) {
                        LabeledContent(tr(.shiftPoint)) {
                            Text("\(Int(manager.profile.scales.shiftLightRedlineRpm)) rpm")
                                .monospacedDigit()
                        }
                        Slider(value: shiftPoint, in: shiftPointRange, step: 100) {
                            Text(tr(.shiftPoint))
                        }
                    }
                }
            }
        }
        if show(.layout, Keywords.extras) {
            Toggle(tr(.warmUpDisplay), isOn: $manager.config.showWarmUpBadge)
            Toggle(tr(.showPeaks), isOn: $manager.config.showPeaks)
        }
        if show(.layout, Keywords.units) {
            Picker(tr(.pressure), selection: $manager.displaySettings.pressureUnit) {
                ForEach(PressureUnit.allCases) { unit in
                    Text(unit.symbol).tag(unit)
                }
            }
            .pickerStyle(.menu)
            Picker(tr(.temperature), selection: $manager.displaySettings.temperatureUnit) {
                ForEach(TemperatureUnit.allCases) { unit in
                    Text(unit.symbol).tag(unit)
                }
            }
            .pickerStyle(.menu)
        }
        if show(.layout, Keywords.extraScan) {
            Button {
                isShowingExtraScan = true
            } label: {
                Label(tr(.searchExtras), systemImage: "sparkle.magnifyingglass")
            }
        }
        ForEach(MetricGroup.allCases) { group in
            metricGroup(group)
        }
        moreSensors
        if show(.layout, Keywords.order) {
            DisclosureGroup(tr(.orderOfValues), isExpanded: $isOrderOpen) {
                ForEach(manager.cockpitConfig.visibleMetrics) { metric in
                    orderRow(metric)
                }
            }
        }
        if !isSearching {
            Text(tr(.visibleHint))
                .dashFont(12)
                .foregroundStyle(Theme.Colors.textSecondary)
        }
    }

    @ViewBuilder
    private func metricGroup(_ group: MetricGroup) -> some View {
        let all = TelemetryMetric.allCases.filter { $0.group == group && manager.isListedSensor($0) }
        let found = all.filter(matchesMetric)
        let showsAll = !isSearching || matches(SettingsSection.layout.title) || matches(group.title)
        let metrics = showsAll ? all : found

        if !metrics.isEmpty {
            DisclosureGroup(isExpanded: Binding(
                get: { isSearching || openGroups.contains(group) },
                set: { isOpen in
                    guard !isSearching else { return }
                    if isOpen {
                        openGroups.insert(group)
                    } else {
                        openGroups.remove(group)
                    }
                }
            )) {
                ForEach(metrics) { metric in
                    metricRow(metric)
                }
            } label: {
                HStack {
                    Text(group.title)
                    Spacer()
                    Text("\(all.filter { manager.cockpitConfig.isVisible($0) }.count) / \(all.count)")
                        .dashFont(12)
                        .monospacedDigit()
                        .foregroundStyle(Theme.Colors.textSecondary)
                }
            }
        }
    }

    /// Nicht gemeldete Werte und solche, für die erst eine Sonder-PID nötig ist.
    @ViewBuilder
    private var moreSensors: some View {
        let others = TelemetryMetric.allCases.filter { !manager.isListedSensor($0) }
        let showsAll = !isSearching || matches(SettingsSection.layout.title)
        let metrics = showsAll ? others : others.filter(matchesMetric)

        if !metrics.isEmpty {
            DisclosureGroup(isExpanded: Binding(
                get: { isSearching || isMoreSensorsOpen },
                set: { isOpen in
                    guard !isSearching else { return }
                    isMoreSensorsOpen = isOpen
                }
            )) {
                ForEach(metrics) { metric in
                    Toggle(isOn: Binding(
                        get: { manager.cockpitConfig.isVisible(metric) },
                        set: { manager.setMetric(metric, visible: $0) }
                    )) {
                        VStack(alignment: .leading, spacing: 2) {
                            Label(metric.title, systemImage: metric.symbolName)
                                .lineLimit(1)
                                .minimumScaleFactor(0.6)
                            Text(manager.sensorState(metric) == .needsCustomPID ? tr(.sensorNeedsPID) : tr(.sensorNotReported))
                                .dashFont(12)
                                .foregroundStyle(Theme.Colors.textSecondary)
                        }
                    }
                }
            } label: {
                HStack(spacing: 8) {
                    Text(tr(.moreSensors))
                        .foregroundStyle(Theme.Colors.textSecondary)
                    Spacer(minLength: 4)
                    Button {
                        isShowingExtraScan = true
                    } label: {
                        Image(systemName: "sparkle.magnifyingglass")
                            .frame(width: 34, height: 30)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(tr(.searchExtras))
                }
            }
        }
    }

    private func metricRow(_ metric: TelemetryMetric) -> some View {
        Toggle(isOn: Binding(
            get: { manager.cockpitConfig.isVisible(metric) },
            set: { manager.setMetric(metric, visible: $0) }
        )) {
            Label(metric.title, systemImage: metric.symbolName)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .disabled(manager.cockpitConfig.visibleMetrics == [metric])
    }

    private func orderRow(_ metric: TelemetryMetric) -> some View {
        let visible = manager.cockpitConfig.visibleMetrics

        return HStack(spacing: 12) {
            Text(metric.title)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Spacer()
            Button {
                manager.moveInCockpit(metric, by: -1)
            } label: {
                Image(systemName: "chevron.up")
                    .frame(width: 30, height: 30)
            }
            .buttonStyle(.borderless)
            .disabled(visible.first == metric)
            .accessibilityLabel(tr(.moveUp(metric.title)))

            Button {
                manager.moveInCockpit(metric, by: 1)
            } label: {
                Image(systemName: "chevron.down")
                    .frame(width: 30, height: 30)
            }
            .buttonStyle(.borderless)
            .disabled(visible.last == metric)
            .accessibilityLabel(tr(.moveDown(metric.title)))
        }
    }

    // MARK: 5. CarPlay

    @ViewBuilder
    private var carPlayContent: some View {
        @Bindable var manager = manager
        let selection = manager.config.carPlayMetrics
        let limits = DashboardConfig.carPlayMetricLimits

        Picker(tr(.arrangement), selection: $manager.config.carPlayLayout) {
            ForEach(TileLayout.allCases) { layout in
                Text(layout.title).tag(layout)
            }
        }
        .pickerStyle(.menu)
        ForEach(selection.indices, id: \.self) { index in
            Picker(tr(.position(index + 1)), selection: Binding(
                get: { selection.indices.contains(index) ? selection[index] : .boost },
                set: { manager.config.setCarPlayMetric($0, at: index) }
            )) {
                ForEach(TelemetryMetric.carPlayCapable) { metric in
                    Text(metric.title).tag(metric)
                }
            }
            .pickerStyle(.menu)
        }
        HStack {
            Button(tr(.addValue)) {
                if let next = TelemetryMetric.carPlayCapable.first(where: { !selection.contains($0) }) {
                    manager.config.toggleCarPlayMetric(next)
                }
            }
            .disabled(selection.count >= limits.upperBound)
            Spacer()
            Button(tr(.removeLast)) {
                if let last = selection.last {
                    manager.config.toggleCarPlayMetric(last)
                }
            }
            .disabled(selection.count <= limits.lowerBound)
        }
        .buttonStyle(.borderless)
    }

    // MARK: 6. Warnschwellen, Ton und Haptik

    @ViewBuilder
    private var alertContent: some View {
        @Bindable var alerts = manager.alerts

        if show(.alerts, Keywords.thresholds) {
            Text(tr(.thresholdsFor(manager.profile.name)))
                .dashFont(12)
                .foregroundStyle(Theme.Colors.textSecondary)
            limitSlider(
                tr(.oilTempWarning),
                caution: \.oilTempCautionC,
                critical: \.oilTempCriticalC,
                base: 100...145
            )
            limitSlider(
                tr(.coolantWarning),
                caution: \.coolantTempCautionC,
                critical: \.coolantTempCriticalC,
                base: 95...120
            )
            limitSlider(
                tr(.transmissionWarning),
                caution: \.transmissionTempCautionC,
                critical: \.transmissionTempCriticalC,
                base: 90...140
            )
            limitSlider(tr(.warmUpTemperature), caution: \.warmUpOilTempC, critical: nil, base: 50...90)
            Button(tr(.restoreDefaults)) {
                update { $0.limits = VehicleLimits() }
            }
        }
        if show(.alerts, Keywords.sound) {
            Toggle(tr(.warmUpHint), isOn: $alerts.isWarmUpEnabled)
            Toggle(tr(.criticalWarning), isOn: $alerts.isCriticalEnabled)
            if alerts.isWarmUpEnabled || alerts.isCriticalEnabled {
                Toggle(tr(.voiceAnnouncement), isOn: $alerts.isSpeechEnabled)
            }
            Button(alerts.playing == .testHint ? tr(.stopTestHint) : tr(.playTestHint)) {
                alerts.toggleTest(.testHint)
            }
            .disabled(!alerts.unacknowledgedCriticalMetrics.isEmpty)
            Button(alerts.playing == .testWarning ? tr(.stopTestWarning) : tr(.playTestWarning)) {
                alerts.toggleTest(.testWarning)
            }
            .disabled(!alerts.unacknowledgedCriticalMetrics.isEmpty)
            if let errorMessage = alerts.errorMessage {
                Text(errorMessage)
                    .foregroundStyle(Theme.Colors.statusCritical)
            }
            Text(tr(.alarmExplanation))
                .dashFont(12)
                .foregroundStyle(Theme.Colors.textSecondary)
        }
        if show(.alerts, Keywords.sound) {
            Toggle(tr(.hapticFeedback), isOn: $isHapticsEnabled)
            Text(tr(.hapticHint))
                .dashFont(12)
                .foregroundStyle(Theme.Colors.textSecondary)
        }
    }

    // MARK: 7. Diagnose und Aufzeichnungen

    @ViewBuilder
    private var recordingContent: some View {
        if show(.recording, Keywords.diagnostics) || show(.recording, Keywords.recording) {
            Label(tr(.toolsHint), systemImage: "wrench.and.screwdriver")
                .dashFont(13)
                .foregroundStyle(Theme.Colors.textSecondary)
        }
        if show(.recording, Keywords.dialect) {
            Picker(tr(.csvFormat), selection: $csvDialect) {
                ForEach(CSVDialect.allCases) { dialect in
                    Text(dialect.title).tag(dialect)
                }
            }
            .pickerStyle(.menu)
            Text(tr(.csvOnlyOnDemand))
                .dashFont(12)
                .foregroundStyle(Theme.Colors.textSecondary)
        }
    }

    // MARK: 8. System und Automation

    @ViewBuilder
    private var systemContent: some View {
        @Bindable var manager = manager

        if show(.system, Keywords.language) {
            // Bewusst zweisprachig beschriftet, damit man immer zurückfindet.
            Picker("Sprache / Language", selection: $manager.config.appLanguage) {
                Text("System").tag(AppLanguage.system)
                Text("Deutsch").tag(AppLanguage.de)
                Text("English").tag(AppLanguage.en)
            }
            .pickerStyle(.menu)
        }
        if show(.system, Keywords.awake) {
            Toggle(tr(.keepAwake), isOn: $keepDisplayAwake)
        }
        if show(.system, Keywords.autoStart) {
            Toggle(tr(.autoStartActivity), isOn: $autoStartActivity)
        }
        if show(.system, Keywords.autoConnect) {
            Toggle(tr(.autoConnectAdapter), isOn: $autoConnect)
        }
        if show(.system, Keywords.reset) {
            Button(tr(.resetDesign), role: .destructive) {
                isConfirmingReset = true
            }
            .confirmationDialog(
                tr(.resetDesignQuestion),
                isPresented: $isConfirmingReset,
                titleVisibility: .visible
            ) {
                Button(tr(.reset), role: .destructive) {
                    manager.resetDashboardConfig()
                }
                Button(tr(.cancel), role: .cancel) {}
            }
            Text(tr(.resetKeeps))
                .dashFont(12)
                .foregroundStyle(Theme.Colors.textSecondary)
        }
    }

    // MARK: 9. Info und Lizenzen

    private static let appVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "–"
    private static let buildNumber = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "–"

    @ViewBuilder
    private var infoContent: some View {
        let sources = PIDTemplateCatalog.sourceAttributions

        LabeledContent(tr(.appVersion), value: "\(Self.appVersion) (\(Self.buildNumber))")
        VStack(alignment: .leading, spacing: 4) {
            Text(tr(.dataSources))
            Group {
                Text(tr(.standardSource))
                if sources.isEmpty {
                    Text(tr(.obdbPending))
                }
                ForEach(sources, id: \.self) { source in
                    Text(source)
                }
            }
            .dashFont(12)
            .foregroundStyle(Theme.Colors.textSecondary)
        }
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
            LabeledContent(title, value: tr(.off))
        }
    }
}

// MARK: - Live-Vorschau

/// Zeigt Schrift, Farbe, Karten- und Instrumentenstil mit einem Beispielwert.
private struct DesignPreview: View {
    let config: DashboardConfig
    let settings: DisplaySettings

    var body: some View {
        let reading = MetricReading.sample(settings: settings, metric: config.slot1)
        let accent = config.accentColor
        let isTooDark = HexColor(config.accentTheme.hex(custom: config.customAccentHex))?.isTooDarkForBlack == true

        VStack(alignment: .leading, spacing: 6) {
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
            .accessibilityElement(children: .combine)
            .accessibilityLabel(tr(.preview))

            if isTooDark {
                Text(tr(.tooDark))
                    .dashFont(12)
                    .foregroundStyle(Theme.Colors.statusCaution)
            }
        }
        .padding(.vertical, 4)
    }
}
