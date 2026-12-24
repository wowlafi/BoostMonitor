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

    var id: String { rawValue }

    var title: String {
        switch self {
        case .connection: return "Verbindung & Adapter"
        case .vehicle: return "Fahrzeug-Profile & Gang"
        case .design: return "Design & Schrift"
        case .layout: return "Layout & Sichtbare Werte"
        case .carPlay: return "CarPlay-Kachel"
        case .alerts: return "Warnschwellen, Ton & Haptik"
        case .recording: return "Diagnose & Aufzeichnungen"
        case .system: return "System & Automation"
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
        case .recording: return "stethoscope"
        case .system: return "gearshape.2"
        }
    }
}

/// Suchbegriffe je Zeile. Die Suche findet einen Bereich über seine Zeilen.
private enum Keywords {
    static let scan = "suche scan stopp geräteliste adapter verbinden trennen bluetooth"
    static let ambient = "umgebungsdruck fallback höhe"
    static let sensors = "unterstützte sensoren pid"
    static let adapterDiagnostics = "adapter diagnose protokoll atdp hz antwortzeit tx rx zwischenablage"

    static let profiles = "fahrzeug profile verwaltung export import fin"
    static let gear = "gang kalibrierung skalen sonder pid editor bearbeiten"

    static let preview = "vorschau"
    static let color = "farbe akzent colorpicker hex speichern weiß silber rot blau preset"
    static let font = "schrift schriftart schriftstärke textgröße"
    static let style = "karten stil instrumenten stil zeiger bogen balken"
    static let peakHold = "peak hold timer schleppzeiger max reset"

    static let dashboard = "layout vorlage dashboard instrument slot"
    static let shiftLight = "shift light leiste schaltpunkt drehzahl"
    static let extras = "warmfahr anzeige peak werte anzeigen"
    static let units = "einheiten druck temperatur bar psi celsius fahrenheit"
    static let order = "reihenfolge sortieren werte"

    static let carPlay = "carplay kachel anordnung werte platz"

    static let thresholds = "warnschwellen öltemperatur wassertemperatur getriebe warmfahr standardwerte"
    static let sound = "ton haptik sprache ansage warnton hinweis test kritisch alarm quittieren"

    static let diagnostics = "diagnose fehlercodes fehlerspeicher readiness mil"
    static let recording = "aufzeichnung aufnahme logs csv"
    static let dialect = "csv trennzeichen dezimal excel format"

    static let awake = "display wach halten bildschirm"
    static let autoStart = "auto start live activity app start kurzbefehl automation"
    static let autoConnect = "adapter automatisch verbinden auto connect"
    static let reset = "design layout zurücksetzen"

    static let status = "quelle simulation adapter verbindung status fahrzeug profil live activity carplay"

    static func all(for section: SettingsSection) -> String {
        let rows: [String]
        switch section {
        case .connection: rows = [scan, ambient, sensors, adapterDiagnostics]
        case .vehicle: rows = [profiles, gear]
        case .design: rows = [preview, color, font, style, peakHold]
        case .layout: rows = [dashboard, shiftLight, extras, units, order]
        case .carPlay: rows = [carPlay]
        case .alerts: rows = [thresholds, sound]
        case .recording: rows = [diagnostics, recording, dialect]
        case .system: rows = [awake, autoStart, autoConnect, reset]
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
    @State private var query = ""
    @State private var isConfirmingReset = false

    private var accent: Color { manager.config.accentColor }

    private var searchText: String { query.trimmingCharacters(in: .whitespaces) }
    private var isSearching: Bool { !searchText.isEmpty }

    var body: some View {
        NavigationStack {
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
            .background(Theme.Colors.background)
            .navigationTitle("Einstellungen")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(
                text: $query,
                placement: .navigationBarDrawer(displayMode: .always),
                prompt: "Einstellung oder Sensor suchen"
            )
        }
        // Beim nächsten Öffnen ist wieder alles eingeklappt.
        .onDisappear {
            expanded = []
            openGroups = []
            isOrderOpen = false
            isSensorListOpen = false
            isAdapterDiagnosticsOpen = false
        }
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
        case .connection: return manager.adapterState.sensors.contains { matches($0.title) || matches($0.request) }
        case .layout: return TelemetryMetric.allCases.contains(where: matchesMetric)
        case .vehicle, .design, .carPlay, .alerts, .recording, .system: return false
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
                    expanded = Set(SettingsSection.allCases)
                } label: {
                    Label("Alle aufklappen", systemImage: "chevron.down.2")
                }
                Spacer()
                Button {
                    expanded = []
                } label: {
                    Label("Alle zuklappen", systemImage: "chevron.up.2")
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
                if isOpen {
                    expanded.insert(section)
                } else {
                    expanded.remove(section)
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
            return "\(config.visibleMetrics.count) / \(TelemetryMetric.allCases.count) aktiv"
        case .carPlay:
            return "\(config.carPlayMetrics.count) Werte · \(config.carPlayLayout.title)"
        case .alerts:
            let isOn = manager.alerts.isCriticalEnabled || manager.alerts.isWarmUpEnabled
            let oil = manager.profile.limits.oilTempCautionC.map {
                " · Öl \(manager.displaySettings.formatted($0, for: .oilTemp))"
            }
            return (isOn ? "Ton an" : "Ton aus") + (oil ?? "")
        case .recording:
            if manager.logger.isRecording { return "Aufnahme läuft" }
            return csvDialect == .german ? "CSV deutsch" : "CSV international"
        case .system:
            return autoStartActivity ? "Auto-Start an" : "Auto-Start aus"
        }
    }

    // MARK: Schnell-Status

    private var statusCard: some View {
        @Bindable var manager = manager

        return Section {
            Picker("Quelle", selection: $manager.dataSourceMode) {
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

            Picker("Fahrzeug", selection: Binding(
                get: { manager.profileStore.activeID },
                set: { manager.activateProfile($0) }
            )) {
                ForEach(manager.profileStore.profiles) { profile in
                    Text(profile.name).tag(profile.id)
                }
            }
            .pickerStyle(.menu)

            Toggle("Live Activity (CarPlay-Kachel)", isOn: Binding(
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
                Button("Meldung ausblenden") {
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
        if manager.isRunning { return "Stopp" }
        return manager.dataSourceMode == .simulation ? "Starten" : "Verbinden"
    }

    // MARK: 1. Verbindung und Adapter

    @ViewBuilder
    private var connectionContent: some View {
        let state = manager.adapterState

        if show(.connection, Keywords.scan) {
            if manager.dataSourceMode == .obd2 {
                adapterStatusRow(state)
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
                Text("Tippe auf deinen Adapter, um ihn zu verbinden. Nötig ist ein Adapter mit Bluetooth LE, eine Kopplung in den iOS-Einstellungen ist nicht erforderlich.")
                    .dashFont(12)
                    .foregroundStyle(Theme.Colors.textSecondary)
            } else {
                Text("Stelle oben die Quelle auf „Adapter“, um zu suchen und zu verbinden.")
                    .foregroundStyle(Theme.Colors.textSecondary)
            }
        }
        if show(.connection, Keywords.ambient) {
            Picker("Umgebungsdruck-Fallback", selection: ambientFallback) {
                ForEach(AmbientPressureFallback.allCases) { fallback in
                    Text(fallback.title).tag(fallback)
                }
            }
            .pickerStyle(.menu)
        }
        if show(.connection, Keywords.sensors) || matchesSensor(.connection) {
            DisclosureGroup(
                "Unterstützte Sensoren dieses Fahrzeugs",
                isExpanded: Binding(
                    get: { isSensorListOpen || (isSearching && matchesSensor(.connection)) },
                    set: { isSensorListOpen = $0 }
                )
            ) {
                sensorRows(state)
            }
        }
        if show(.connection, Keywords.adapterDiagnostics) {
            DisclosureGroup("Adapter-Diagnose", isExpanded: $isAdapterDiagnosticsOpen) {
                if manager.dataSourceMode == .obd2 {
                    AdapterDiagnosticsPanel()
                } else {
                    Text("Nur mit dem OBD2-Adapter als Quelle.")
                        .foregroundStyle(Theme.Colors.textSecondary)
                }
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

    @ViewBuilder
    private func sensorRows(_ state: OBD2AdapterState) -> some View {
        let found = state.sensors.filter { matches($0.title) || matches($0.request) }
        let sensors = isSearching && !found.isEmpty ? found : state.sensors

        if state.sensors.isEmpty {
            Text("Wird nach dem Verbinden bei eingeschalteter Zündung angezeigt.")
                .foregroundStyle(Theme.Colors.textSecondary)
        }
        ForEach(sensors) { sensor in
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
        Text("Nicht unterstützte Werte erscheinen als „n/a“ und lösen keine Warnung aus.")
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
                Label("Profile verwalten, Export & Import", systemImage: "car.2")
            }
        }
        if show(.vehicle, Keywords.gear) {
            NavigationLink {
                VehicleProfileEditorView(profile: manager.profile)
            } label: {
                Label("„\(manager.profile.name)“ bearbeiten & Gang anlernen", systemImage: "slider.horizontal.3")
            }
            Text("Skalen, Warnschwellen, Gänge und Sonder-PIDs gelten je Fahrzeug.")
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
            AccentColorEditor()
        }
        if show(.design, Keywords.font) {
            Picker("Schriftart", selection: $manager.config.fontStyle) {
                ForEach(DisplayFontStyle.allCases) { style in
                    Text(style.title).tag(style)
                }
            }
            .pickerStyle(.menu)
            Picker("Schriftstärke", selection: $manager.config.fontWeight) {
                ForEach(FontWeightPreset.allCases) { weight in
                    Text(weight.title).tag(weight)
                }
            }
            .pickerStyle(.menu)
            Picker("Textgröße", selection: $manager.config.textScale) {
                ForEach(TextScalePreset.allCases) { scale in
                    Text(scale.title).tag(scale)
                }
            }
            .pickerStyle(.menu)
        }
        if show(.design, Keywords.style) {
            Picker("Karten-Stil", selection: $manager.config.cardStyle) {
                ForEach(CardSurfaceStyle.allCases) { style in
                    Text(style.title).tag(style)
                }
            }
            .pickerStyle(.menu)
            Picker("Instrumenten-Stil", selection: $manager.config.gaugeStyle) {
                ForEach(GaugeVisualStyle.allCases) { style in
                    Text(style.title).tag(style)
                }
            }
            .pickerStyle(.menu)
        }
        if show(.design, Keywords.peakHold) {
            Picker("Peak-Hold-Timer", selection: $manager.config.peakHold) {
                ForEach(PeakHoldDuration.allCases) { duration in
                    Text(duration.title).tag(duration)
                }
            }
            .pickerStyle(.menu)
            Text("Doppeltipp auf ein Instrument setzt dessen Peak sofort zurück.")
                .dashFont(12)
                .foregroundStyle(Theme.Colors.textSecondary)
        }
    }

    // MARK: 4. Layout und sichtbare Werte

    @ViewBuilder
    private var layoutContent: some View {
        @Bindable var manager = manager

        if show(.layout, Keywords.dashboard) {
            Picker("Layout-Vorlage", selection: $manager.config.layout) {
                ForEach(DashboardLayoutPreset.allCases) { layout in
                    Text(layout.title).tag(layout)
                }
            }
            .pickerStyle(.menu)
            if manager.config.layout == .classic || manager.config.layout == .singleFocus {
                Picker("Slot 1", selection: Binding(
                    get: { manager.config.slot1 },
                    set: { manager.config.setSlot1($0) }
                )) {
                    ForEach(manager.config.visibleMetrics) { metric in
                        Text(metric.title).tag(metric)
                    }
                }
                .pickerStyle(.menu)
            }
            if manager.config.layout == .classic, let second = manager.config.slot2 {
                Picker("Slot 2", selection: Binding(
                    get: { second },
                    set: { manager.config.setSlot2($0) }
                )) {
                    ForEach(manager.config.visibleMetrics) { metric in
                        Text(metric.title).tag(metric)
                    }
                }
                .pickerStyle(.menu)
            }
            if manager.profile.usesOwnLayout {
                Text("„\(manager.profile.name)“ hat ein eigenes Layout. Werte, Reihenfolge, Instrumente und CarPlay-Auswahl gelten nur für dieses Fahrzeug.")
                    .dashFont(12)
                    .foregroundStyle(Theme.Colors.textSecondary)
            }
        }
        if show(.layout, Keywords.shiftLight) {
            Toggle("Shift-Light-Leiste", isOn: $manager.config.showShiftLight)
            if manager.config.showShiftLight {
                Picker("Shift-Light-Quelle", selection: $manager.config.shiftLightSource) {
                    ForEach(ShiftLightSource.allCases) { source in
                        Text(source.title).tag(source)
                    }
                }
                .pickerStyle(.menu)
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
        }
        if show(.layout, Keywords.extras) {
            Toggle("Warmfahr-Anzeige", isOn: $manager.config.showWarmUpBadge)
            Toggle("Peak-Werte anzeigen", isOn: $manager.config.showPeaks)
        }
        if show(.layout, Keywords.units) {
            Picker("Druck", selection: $manager.displaySettings.pressureUnit) {
                ForEach(PressureUnit.allCases) { unit in
                    Text(unit.symbol).tag(unit)
                }
            }
            .pickerStyle(.menu)
            Picker("Temperatur", selection: $manager.displaySettings.temperatureUnit) {
                ForEach(TemperatureUnit.allCases) { unit in
                    Text(unit.symbol).tag(unit)
                }
            }
            .pickerStyle(.menu)
        }
        ForEach(MetricGroup.allCases) { group in
            metricGroup(group)
        }
        if show(.layout, Keywords.order) {
            DisclosureGroup("Reihenfolge der aktiven Werte", isExpanded: $isOrderOpen) {
                ForEach(manager.config.visibleMetrics) { metric in
                    orderRow(metric)
                }
            }
        }
        if !isSearching {
            Text("Mindestens ein Wert bleibt aktiv. Vom Auto werden nur sichtbare Werte abgefragt, ausgeblendete können deshalb nicht warnen.")
                .dashFont(12)
                .foregroundStyle(Theme.Colors.textSecondary)
        }
    }

    @ViewBuilder
    private func metricGroup(_ group: MetricGroup) -> some View {
        let all = TelemetryMetric.allCases.filter { $0.group == group }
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
                    Text("\(all.filter { manager.config.isVisible($0) }.count) / \(all.count)")
                        .dashFont(12)
                        .monospacedDigit()
                        .foregroundStyle(Theme.Colors.textSecondary)
                }
            }
        }
    }

    private func metricRow(_ metric: TelemetryMetric) -> some View {
        Toggle(isOn: Binding(
            get: { manager.config.isVisible(metric) },
            set: { manager.config.setVisible($0, for: metric) }
        )) {
            Label(metric.title, systemImage: metric.symbolName)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .disabled(manager.config.visibleMetrics == [metric])
    }

    private func orderRow(_ metric: TelemetryMetric) -> some View {
        let visible = manager.config.visibleMetrics

        return HStack(spacing: 12) {
            Text(metric.title)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Spacer()
            Button {
                manager.config.moveVisible(metric, by: -1)
            } label: {
                Image(systemName: "chevron.up")
                    .frame(width: 30, height: 30)
            }
            .buttonStyle(.borderless)
            .disabled(visible.first == metric)
            .accessibilityLabel("\(metric.title) nach oben")

            Button {
                manager.config.moveVisible(metric, by: 1)
            } label: {
                Image(systemName: "chevron.down")
                    .frame(width: 30, height: 30)
            }
            .buttonStyle(.borderless)
            .disabled(visible.last == metric)
            .accessibilityLabel("\(metric.title) nach unten")
        }
    }

    // MARK: 5. CarPlay

    @ViewBuilder
    private var carPlayContent: some View {
        @Bindable var manager = manager
        let selection = manager.config.carPlayMetrics
        let limits = DashboardConfig.carPlayMetricLimits

        Picker("Anordnung", selection: $manager.config.carPlayLayout) {
            ForEach(TileLayout.allCases) { layout in
                Text(layout.title).tag(layout)
            }
        }
        .pickerStyle(.menu)
        ForEach(selection.indices, id: \.self) { index in
            Picker("Platz \(index + 1)", selection: Binding(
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
            Button("Wert hinzufügen") {
                if let next = TelemetryMetric.carPlayCapable.first(where: { !selection.contains($0) }) {
                    manager.config.toggleCarPlayMetric(next)
                }
            }
            .disabled(selection.count >= limits.upperBound)
            Spacer()
            Button("Letzten entfernen") {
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
            Text("Schwellen für „\(manager.profile.name)“")
                .dashFont(12)
                .foregroundStyle(Theme.Colors.textSecondary)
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
        }
        if show(.alerts, Keywords.sound) {
            Toggle("Warmfahr-Hinweis", isOn: $alerts.isWarmUpEnabled)
            Toggle("Kritische Temperaturwarnung", isOn: $alerts.isCriticalEnabled)
            if alerts.isWarmUpEnabled || alerts.isCriticalEnabled {
                Toggle("Zusätzlich Sprachansage", isOn: $alerts.isSpeechEnabled)
            }
            Button(alerts.playing == .testHint ? "Test-Hinweis stoppen" : "Test-Hinweis abspielen") {
                alerts.toggleTest(.testHint)
            }
            .disabled(!alerts.unacknowledgedCriticalMetrics.isEmpty)
            Button(alerts.playing == .testWarning ? "Test-Warnton stoppen" : "Test-Warnton abspielen") {
                alerts.toggleTest(.testWarning)
            }
            .disabled(!alerts.unacknowledgedCriticalMetrics.isEmpty)
            if let errorMessage = alerts.errorMessage {
                Text(errorMessage)
                    .foregroundStyle(Theme.Colors.statusCritical)
            }
            Text("Der kritische Alarm wiederholt sich etwa alle 11 Sekunden, bis du ihn im Dashboard quittierst. Die rote Warnung bleibt sichtbar. Mit dem Adapter ertönt er auch bei gesperrtem iPhone, mit der Simulation nur bei geöffneter App. Vibration gibt es nur bei geöffneter App. Weitere Schwellen und „Kritisch“-Werte stehen im Profil-Editor.")
                .dashFont(12)
                .foregroundStyle(Theme.Colors.textSecondary)
        }
    }

    // MARK: 7. Diagnose und Aufzeichnungen

    @ViewBuilder
    private var recordingContent: some View {
        if show(.recording, Keywords.diagnostics) {
            NavigationLink {
                DiagnosticsView()
            } label: {
                Label("Diagnose & Readiness", systemImage: "stethoscope")
            }
        }
        if show(.recording, Keywords.recording) {
            NavigationLink {
                RecordingView()
            } label: {
                Label("CSV-Aufzeichnung & Logs", systemImage: "record.circle")
            }
        }
        if show(.recording, Keywords.dialect) {
            Picker("CSV-Format", selection: $csvDialect) {
                ForEach(CSVDialect.allCases) { dialect in
                    Text(dialect.title).tag(dialect)
                }
            }
            .pickerStyle(.menu)
            Text("CSV-Dateien entstehen nur, wenn du die Aufnahme selbst startest.")
                .dashFont(12)
                .foregroundStyle(Theme.Colors.textSecondary)
        }
    }

    // MARK: 8. System und Automation

    @ViewBuilder
    private var systemContent: some View {
        if show(.system, Keywords.awake) {
            Toggle("Display wach halten", isOn: $keepDisplayAwake)
        }
        if show(.system, Keywords.autoStart) {
            Toggle("Live Activity beim App-Start starten", isOn: $autoStartActivity)
        }
        if show(.system, Keywords.autoConnect) {
            Toggle("Zuletzt verbundenen Adapter automatisch verbinden", isOn: $autoConnect)
        }
        if show(.system, Keywords.reset) {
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
            Text("Einheiten, gespeicherte Farben, Fahrzeug-Profile und Warnschwellen bleiben erhalten.")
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
            LabeledContent(title, value: "Aus")
        }
    }
}

// MARK: - Farbsystem

/// Drei feste Presets, bis zu fünf eigene Speicherplätze und ein freier Farbwähler.
private struct AccentColorEditor: View {
    @Environment(TelemetryManager.self) private var manager

    var body: some View {
        let config = manager.config
        let activeHex = config.accentTheme.hex(custom: config.customAccentHex)

        VStack(alignment: .leading, spacing: 10) {
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(AccentTheme.presets) { theme in
                        Button {
                            manager.config.accentTheme = theme
                        } label: {
                            dot(
                                theme.color(customHex: config.customAccentHex),
                                isSelected: config.accentTheme == theme
                            )
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(theme.title)
                    }

                    Divider()
                        .frame(height: 28)

                    ForEach(Array(config.savedCustomColors.enumerated()), id: \.element) { index, hex in
                        savedDot(index: index, hex: hex)
                    }
                    if config.savedCustomColors.count < DashboardConfig.savedColorLimit {
                        Button {
                            manager.config.saveCustomColor()
                        } label: {
                            Image(systemName: "plus.circle")
                                .font(.system(size: 30))
                                .frame(width: 38, height: 38)
                        }
                        .buttonStyle(.borderless)
                        .disabled(!(config.accentTheme == .custom && config.canSaveCustomColor))
                        .accessibilityLabel("Aktuelle Farbe speichern")
                    }
                }
            }
            .scrollIndicators(.hidden)

            if config.savedCustomColors.count >= DashboardConfig.savedColorLimit {
                Text("5/5 belegt — per langem Drücken ersetzen")
                    .dashFont(12)
                    .foregroundStyle(Theme.Colors.textSecondary)
            }

            ColorPicker("Aktuelle Farbe anpassen", selection: pickerColor, supportsOpacity: false)

            Text(activeHex)
                .font(.system(size: 13, design: .monospaced))
                .foregroundStyle(Theme.Colors.textSecondary)
        }
    }

    /// Jede Änderung schaltet auf die eigene Farbe, gespeicherte Plätze bleiben unberührt.
    private var pickerColor: Binding<Color> {
        Binding(
            get: {
                let hex = manager.config.accentTheme.hex(custom: manager.config.customAccentHex)
                return (HexColor(hex) ?? HexColor.fallback).color
            },
            set: { color in
                guard let picked = HexColor(color: color),
                      picked.hex != manager.config.accentTheme.hex(custom: manager.config.customAccentHex)
                else { return }
                manager.config.selectCustomColor(picked.hex)
            }
        )
    }

    /// Tippen wählt, langes Drücken öffnet das Menü.
    private func savedDot(index: Int, hex: String) -> some View {
        let config = manager.config
        let isSelected = config.accentTheme == .custom && config.customAccentHex == hex

        return Menu {
            Button("Mit aktueller Farbe überschreiben", systemImage: "square.and.arrow.down") {
                manager.config.overwriteSavedColor(at: index)
            }
            Button("Löschen", systemImage: "trash", role: .destructive) {
                manager.config.deleteSavedColor(at: index)
            }
        } label: {
            dot((HexColor(hex) ?? HexColor.fallback).color, isSelected: isSelected)
        } primaryAction: {
            manager.config.selectCustomColor(hex)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel("Gespeicherte Farbe \(hex)")
    }

    private func dot(_ color: Color, isSelected: Bool) -> some View {
        Circle()
            .fill(color)
            .frame(width: 30, height: 30)
            .padding(4)
            .overlay {
                if isSelected {
                    Circle().strokeBorder(Theme.Colors.textPrimary, lineWidth: 2)
                }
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
            .accessibilityLabel("Vorschau")

            if isTooDark {
                Text("Diese Farbe ist für Schwarz sehr dunkel und wird deshalb etwas heller angezeigt.")
                    .dashFont(12)
                    .foregroundStyle(Theme.Colors.statusCaution)
            }
        }
        .padding(.vertical, 4)
    }
}
