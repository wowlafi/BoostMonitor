import ActivityKit
import Foundation
import Observation

// MARK: - Gespeicherte Einstellungen

/// Schlüssel in den normalen UserDefaults der App (keine App Group).
enum SettingsKey {
    static let displaySettings = "displaySettings"
    static let dashboardConfig = "dashboardConfig"
    static let warningThresholds = "warningThresholds"
    static let dataSourceMode = "dataSourceMode"
    static let keepDisplayAwake = "keepDisplayAwake"
    static let ambientPressureFallback = "ambientPressureFallback"
    static let obd2AdapterID = "obd2AdapterID"
    static let obd2AdapterName = "obd2AdapterName"
    static let obd2AutoConnect = "obd2AutoConnect"
    /// Schlüssel aus Phase 3, werden nur noch einmalig übernommen.
    static let shiftLightSource = "shiftLightSource"
    static let shiftPointRPM = "shiftPointRPM"
}

/// Woher die Messwerte kommen.
enum DataSourceMode: String, CaseIterable, Identifiable, Sendable {
    case simulation
    case obd2

    var id: String { rawValue }

    var title: String {
        switch self {
        case .simulation: return "Simulation"
        case .obd2: return "OBD2-Adapter"
        }
    }
}

/// Umgebungsdruck für Fahrzeuge, die ihn nicht selbst melden (PID 0133).
/// Die Stufen entsprechen der Normatmosphäre in der jeweiligen Höhe.
enum AmbientPressureFallback: String, CaseIterable, Identifiable, Sendable {
    case seaLevel
    case meters300
    case meters500
    case meters800
    case meters1000
    case meters1500
    case meters2000

    var id: String { rawValue }

    var bar: Double {
        switch self {
        case .seaLevel: return 1.013
        case .meters300: return 0.978
        case .meters500: return 0.955
        case .meters800: return 0.921
        case .meters1000: return 0.899
        case .meters1500: return 0.846
        case .meters2000: return 0.795
        }
    }

    var title: String {
        let pressure = "\(TelemetryMetric.format(bar, digits: 3)) bar"
        switch self {
        case .seaLevel: return "\(pressure) (Meereshöhe)"
        case .meters300: return "\(pressure) (300 m)"
        case .meters500: return "\(pressure) (500 m)"
        case .meters800: return "\(pressure) (800 m)"
        case .meters1000: return "\(pressure) (1000 m)"
        case .meters1500: return "\(pressure) (1500 m)"
        case .meters2000: return "\(pressure) (2000 m)"
        }
    }
}

/// Vom Nutzer einstellbare Schwellen, immer in °C gespeichert.
struct WarningThresholds: Codable, Hashable, Sendable {
    var oilTemperature: Double = 125
    var coolantTemperature: Double = 108
    var warmOilTemperature: Double = Theme.warmOilTemperature

    static let oilRange: ClosedRange<Double> = 100...145
    static let coolantRange: ClosedRange<Double> = 95...120
    static let warmUpRange: ClosedRange<Double> = 50...90
}

/// Feste Grenzwerte, die Warnlogik und Instrumente gemeinsam nutzen.
enum WarningLimits {
    static let boostCaution = 1.7
    static let boostCritical = 1.9
    static let rpmCaution = 6_800.0
    static let rpmCritical = 7_200.0
    static let intakeCaution = 60.0
    static let intakeCritical = 75.0
    static let voltageLowCaution = 12.0
    static let voltageLowCritical = 11.5
    static let voltageHighCaution = 15.2
    static let voltageHighCritical = 15.6
    static let oilCriticalOffset = 10.0
    static let coolantCriticalOffset = 7.0
    static let oilPressureMargin = 0.3
    static let engineRunningRPM = 500.0

    /// Mindestöldruck in bar, steigt mit der Drehzahl.
    static func minimumOilPressure(rpm: Double) -> Double {
        0.4 + rpm / 1_000 * 0.4
    }
}

// MARK: - Verlauf

/// Ein Messpunkt für die Verlaufsdiagramme (Basiseinheiten bar und °C).
struct TelemetryHistorySample: Identifiable, Hashable, Sendable {
    let data: CarTelemetryData

    var timestamp: Date { data.timestamp }
    var id: Date { timestamp }
}

/// Ringpuffer für die letzten 60 Sekunden. Alte Messpunkte fallen vorne heraus.
struct TelemetryHistory: Sendable {
    static let duration: TimeInterval = 60
    private static let minimumSpacing: TimeInterval = 0.2
    private static let capacity = 320

    private(set) var samples: [TelemetryHistorySample] = []

    mutating func append(_ data: CarTelemetryData) {
        if let last = samples.last,
           data.timestamp.timeIntervalSince(last.timestamp) < Self.minimumSpacing {
            return
        }
        samples.append(TelemetryHistorySample(data: data))
        let oldest = data.timestamp.addingTimeInterval(-Self.duration)
        let expired = samples.prefix { $0.timestamp < oldest }.count
        let overflow = max(samples.count - Self.capacity, 0)
        samples.removeFirst(max(expired, overflow))
    }

    mutating func clear() {
        samples.removeAll(keepingCapacity: true)
    }
}

// MARK: - Glättung

/// Gleitender Mittelwert über die letzten `windowSize` Werte.
struct MovingAverage: Sendable {
    private let windowSize: Int
    private var samples: [Double] = []

    init(windowSize: Int) {
        self.windowSize = max(windowSize, 1)
    }

    mutating func add(_ value: Double) -> Double {
        samples.append(value)
        if samples.count > windowSize {
            samples.removeFirst(samples.count - windowSize)
        }
        return samples.reduce(0, +) / Double(samples.count)
    }
}

/// Glättet jede Messgröße: schnelle Größen kurz, träge Temperaturen länger.
struct TelemetrySmoother: Sendable {
    private var averages: [TelemetryMetric: MovingAverage] = [:]

    mutating func smooth(_ data: CarTelemetryData) -> CarTelemetryData {
        var result = data
        for metric in TelemetryMetric.allCases {
            // Ein fehlender Wert bleibt leer, danach beginnt die Glättung neu.
            guard let value = data[metric] else {
                averages[metric] = nil
                continue
            }
            var average = averages[metric]
                ?? MovingAverage(windowSize: metric.spec.smoothingWindow)
            result[metric] = average.add(value)
            averages[metric] = average
        }
        return result
    }
}

// MARK: - Warnregeln

/// Grenzwerte einer Größe. Eine Warnung wird erst zurückgenommen, wenn der Wert
/// die Grenze um `hysteresis` wieder unterschreitet (bzw. überschreitet).
struct WarningRule: Sendable {
    enum Direction: Sendable {
        case above
        case below
    }

    let message: String
    let direction: Direction
    let caution: Double
    let critical: Double
    let hysteresis: Double
    /// `nil`, wenn das Fahrzeug den Wert nicht liefert. Dann gibt es keine Warnung.
    let value: @Sendable (CarTelemetryData) -> Double?

    func level(for data: CarTelemetryData, previous: TelemetryWarningLevel) -> TelemetryWarningLevel {
        guard let measured = value(data) else { return .normal }
        if exceeds(critical, measured: measured, isActive: previous == .critical) {
            return .critical
        }
        if exceeds(caution, measured: measured, isActive: previous >= .caution) {
            return .caution
        }
        return .normal
    }

    private func exceeds(_ limit: Double, measured: Double, isActive: Bool) -> Bool {
        let margin = isActive ? hysteresis : 0
        switch direction {
        case .above: return measured >= limit - margin
        case .below: return measured <= limit + margin
        }
    }
}

struct WarningEvaluator: Sendable {
    /// Bei gleicher Warnstufe gewinnt die weiter oben stehende Regel.
    private static func makeRules(_ thresholds: WarningThresholds) -> [WarningRule] {
        [
            // Bewertet wird der Abstand zum Mindestdruck, der mit der Drehzahl steigt.
            WarningRule(
                message: "Öldruck zu niedrig",
                direction: .below,
                caution: WarningLimits.oilPressureMargin,
                critical: 0,
                hysteresis: 0.15,
                value: { data in
                    // Bei stehendem Motor ist fehlender Öldruck normal.
                    guard let pressure = data.oilPressure, let rpm = data.engineRPM,
                          rpm >= WarningLimits.engineRunningRPM else { return nil }
                    return pressure - WarningLimits.minimumOilPressure(rpm: rpm)
                }
            ),
            WarningRule(
                message: "Wassertemperatur zu hoch",
                direction: .above,
                caution: thresholds.coolantTemperature,
                critical: thresholds.coolantTemperature + WarningLimits.coolantCriticalOffset,
                hysteresis: 3,
                value: { $0.coolantTemperature }
            ),
            WarningRule(
                message: "Öltemperatur zu hoch",
                direction: .above,
                caution: thresholds.oilTemperature,
                critical: thresholds.oilTemperature + WarningLimits.oilCriticalOffset,
                hysteresis: 3,
                value: { $0.oilTemperature }
            ),
            WarningRule(
                message: "Ladedruck zu hoch",
                direction: .above,
                caution: WarningLimits.boostCaution,
                critical: WarningLimits.boostCritical,
                hysteresis: 0.1,
                value: { $0.boostPressure }
            ),
            WarningRule(
                message: "Drehzahl zu hoch",
                direction: .above,
                caution: WarningLimits.rpmCaution,
                critical: WarningLimits.rpmCritical,
                hysteresis: 200,
                value: { $0.engineRPM }
            ),
            WarningRule(
                message: "Ansaugluft zu heiß",
                direction: .above,
                caution: WarningLimits.intakeCaution,
                critical: WarningLimits.intakeCritical,
                hysteresis: 3,
                value: { $0.intakeAirTemperature }
            ),
            WarningRule(
                message: "Batteriespannung zu niedrig",
                direction: .below,
                caution: WarningLimits.voltageLowCaution,
                critical: WarningLimits.voltageLowCritical,
                hysteresis: 0.3,
                value: { data in
                    // Bei stehendem Motor und beim Anlassen ist weniger Spannung normal.
                    if let rpm = data.engineRPM, rpm < WarningLimits.engineRunningRPM { return nil }
                    return data.batteryVoltage
                }
            ),
            WarningRule(
                message: "Batteriespannung zu hoch",
                direction: .above,
                caution: WarningLimits.voltageHighCaution,
                critical: WarningLimits.voltageHighCritical,
                hysteresis: 0.2,
                value: { $0.batteryVoltage }
            )
        ]
    }

    private let rules: [WarningRule]
    private var levels: [TelemetryWarningLevel]

    init(thresholds: WarningThresholds = WarningThresholds()) {
        let rules = Self.makeRules(thresholds)
        self.rules = rules
        levels = Array(repeating: .normal, count: rules.count)
    }

    mutating func evaluate(_ data: CarTelemetryData) -> TelemetryWarning {
        var worst = TelemetryWarning.none
        for (index, rule) in rules.enumerated() {
            let level = rule.level(for: data, previous: levels[index])
            levels[index] = level
            if level > worst.level {
                worst = TelemetryWarning(level: level, message: rule.message)
            }
        }
        return worst
    }
}

// MARK: - Manager

@MainActor
@Observable
final class TelemetryManager {
    // Zustand für die Oberfläche
    private(set) var current: CarTelemetryData?
    private(set) var peaks = TelemetryPeaks()
    private(set) var connection = TelemetryConnection.disconnected
    private(set) var warning = TelemetryWarning.none
    private(set) var isRunning = false
    private(set) var isLiveActivityActive = false
    private(set) var errorMessage: String?
    /// Verlauf der letzten 60 Sekunden für die Diagramme.
    private(set) var history = TelemetryHistory()
    /// Bluetooth-Suche, Verbindung und erkannte Sensoren des OBD2-Adapters.
    private(set) var adapterState = OBD2BLEDataSource.initialState()

    /// Einheiten. Änderungen werden gespeichert und sofort an die
    /// Live Activity übertragen.
    var displaySettings: DisplaySettings = TelemetryManager.loadDisplaySettings() {
        didSet {
            guard displaySettings != oldValue else { return }
            saveDisplaySettings()
            updateLiveActivity(force: true)
        }
    }

    /// Design und Layout. Jede Änderung wird sofort gespeichert.
    var config: DashboardConfig = TelemetryManager.loadDashboardConfig() {
        didSet {
            guard config != oldValue else { return }
            saveDashboardConfig()
            // Nur Änderungen, die in der Live Activity sichtbar sind, lösen ein Update aus.
            if config.accentTheme != oldValue.accentTheme
                || config.fontStyle != oldValue.fontStyle
                || config.carPlayLayout != oldValue.carPlayLayout
                || config.carPlayMetrics != oldValue.carPlayMetrics {
                updateLiveActivity(force: true)
            }
        }
    }

    /// Warn- und Warmfahrschwellen. Änderungen wirken sofort.
    var thresholds: WarningThresholds = TelemetryManager.loadThresholds() {
        didSet {
            guard thresholds != oldValue else { return }
            saveThresholds()
            applyThresholds()
        }
    }

    /// Umgebungsdruck, falls das Fahrzeug keinen meldet. Wirkt sofort.
    var ambientFallback: AmbientPressureFallback = TelemetryManager.loadAmbientFallback() {
        didSet {
            guard ambientFallback != oldValue else { return }
            UserDefaults.standard.set(ambientFallback.rawValue, forKey: SettingsKey.ambientPressureFallback)
            obd2Source.setAmbientFallback(ambientFallback.bar)
        }
    }

    /// Simulation oder echter OBD2-Adapter.
    var dataSourceMode: DataSourceMode = TelemetryManager.loadDataSourceMode() {
        didSet {
            guard dataSourceMode != oldValue else { return }
            UserDefaults.standard.set(dataSourceMode.rawValue, forKey: SettingsKey.dataSourceMode)
            stop()
            obd2Source.stopScan()
            // Simulierte und echte Werte dürfen sich nicht vermischen.
            clearMeasurements()
            errorMessage = nil
            if dataSourceMode == .obd2, RememberedAdapter.load() != nil {
                connectAdapter()
            }
        }
    }

    @ObservationIgnored private let obd2Source: OBD2BLEDataSource
    @ObservationIgnored private var adapterStateTask: Task<Void, Never>?

    // Datenverarbeitung
    @ObservationIgnored private var smoother = TelemetrySmoother()
    @ObservationIgnored private var warningEvaluator = WarningEvaluator()
    @ObservationIgnored private var settingsSyncTask: Task<Void, Never>?
    @ObservationIgnored private var streamTask: Task<Void, Never>?

    // Live Activity
    @ObservationIgnored private var activity: Activity<CarTelemetryAttributes>?
    @ObservationIgnored private var activityStateTask: Task<Void, Never>?
    @ObservationIgnored private var activityUpdateTask: Task<Void, Never>?
    @ObservationIgnored private var lastActivityUpdate: ContinuousClock.Instant?

    private static let activityUpdateInterval: Duration = .milliseconds(1_500)
    /// Ohne neues Update gilt die Live Activity nach dieser Zeit als veraltet.
    private static let activityStaleInterval: TimeInterval = 15

    init() {
        obd2Source = OBD2BLEDataSource(ambientFallback: TelemetryManager.loadAmbientFallback().bar)
        warningEvaluator = WarningEvaluator(thresholds: thresholds)
        // Hält eine aus Phase 3 übernommene Konfiguration sofort fest.
        saveDashboardConfig()
        adoptExistingActivities()
        // Eine übernommene Live Activity erhält sofort die gespeicherten Einstellungen.
        updateLiveActivity(force: true)
        observeAdapter()
        if dataSourceMode == .obd2,
           UserDefaults.standard.bool(forKey: SettingsKey.obd2AutoConnect),
           RememberedAdapter.load() != nil {
            connectAdapter()
        }
    }

    // MARK: Einstellungen

    /// Nutzt die normalen UserDefaults der App, keine App Group.
    private nonisolated static func loadDisplaySettings() -> DisplaySettings {
        guard
            let data = UserDefaults.standard.data(forKey: SettingsKey.displaySettings),
            let settings = try? JSONDecoder().decode(DisplaySettings.self, from: data)
        else {
            return DisplaySettings()
        }
        return settings
    }

    private func saveDisplaySettings() {
        guard let data = try? JSONEncoder().encode(displaySettings) else { return }
        UserDefaults.standard.set(data, forKey: SettingsKey.displaySettings)
    }

    private nonisolated static func loadDashboardConfig() -> DashboardConfig {
        let defaults = UserDefaults.standard
        if let data = defaults.data(forKey: SettingsKey.dashboardConfig),
           let config = try? JSONDecoder().decode(DashboardConfig.self, from: data) {
            return config
        }
        return migratedDashboardConfig()
    }

    /// Übernimmt Akzentfarbe, Kachel-Layout und LED-Leiste aus Phase 3.
    private nonisolated static func migratedDashboardConfig() -> DashboardConfig {
        struct LegacySettings: Decodable {
            let accentTheme: AccentTheme?
            let tileLayout: TileLayout?
        }

        let defaults = UserDefaults.standard
        var config = DashboardConfig()
        if let data = defaults.data(forKey: SettingsKey.displaySettings),
           let legacy = try? JSONDecoder().decode(LegacySettings.self, from: data) {
            config.accentTheme = legacy.accentTheme ?? config.accentTheme
            config.carPlayLayout = legacy.tileLayout ?? config.carPlayLayout
        }
        if let source = defaults.string(forKey: SettingsKey.shiftLightSource)
            .flatMap(ShiftLightSource.init(rawValue:)) {
            config.shiftLightSource = source
        }
        let shiftPoint = defaults.double(forKey: SettingsKey.shiftPointRPM)
        if DashboardConfig.shiftPointRange.contains(shiftPoint) {
            config.shiftPointRPM = shiftPoint
        }
        return config
    }

    private func saveDashboardConfig() {
        guard let data = try? JSONEncoder().encode(config) else { return }
        UserDefaults.standard.set(data, forKey: SettingsKey.dashboardConfig)
    }

    /// Setzt Design und Layout zurück. Einheiten und Warnschwellen bleiben erhalten.
    func resetDashboardConfig() {
        config = DashboardConfig()
    }

    private nonisolated static func loadThresholds() -> WarningThresholds {
        guard
            let data = UserDefaults.standard.data(forKey: SettingsKey.warningThresholds),
            let thresholds = try? JSONDecoder().decode(WarningThresholds.self, from: data)
        else {
            return WarningThresholds()
        }
        return thresholds
    }

    private func saveThresholds() {
        guard let data = try? JSONEncoder().encode(thresholds) else { return }
        UserDefaults.standard.set(data, forKey: SettingsKey.warningThresholds)
    }

    private nonisolated static func loadDataSourceMode() -> DataSourceMode {
        UserDefaults.standard.string(forKey: SettingsKey.dataSourceMode)
            .flatMap(DataSourceMode.init(rawValue:)) ?? .simulation
    }

    private nonisolated static func loadAmbientFallback() -> AmbientPressureFallback {
        UserDefaults.standard.string(forKey: SettingsKey.ambientPressureFallback)
            .flatMap(AmbientPressureFallback.init(rawValue:)) ?? .seaLevel
    }

    /// Bewertet den aktuellen Messwert mit den neuen Schwellen.
    private func applyThresholds() {
        warningEvaluator = WarningEvaluator(thresholds: thresholds)
        if isRunning, connection.isConnected, let current {
            warning = warningEvaluator.evaluate(current)
        }
        // Gebündelt, damit ein Schieberegler nicht dutzende Updates auslöst.
        settingsSyncTask?.cancel()
        settingsSyncTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            self?.updateLiveActivity(force: true)
        }
    }

    // MARK: Datenquelle

    /// Start/Stopp-Knopf der Oberfläche, abhängig von der gewählten Quelle.
    func toggleDataSource() {
        switch (dataSourceMode, isRunning) {
        case (.simulation, true): stop()
        case (.simulation, false): startSimulation()
        case (.obd2, true): disconnectAdapter()
        case (.obd2, false): connectAdapter()
        }
    }

    // MARK: OBD2-Adapter

    /// Verbindungszustand für die Kopfzeile, beim Adapter mit dem aktuellen Schritt.
    var connectionTitle: String {
        guard dataSourceMode == .obd2, isRunning, !connection.isConnected else { return connection.title }
        return adapterState.bluetoothProblem == nil ? adapterState.phase.title : "Bluetooth nicht bereit"
    }

    func toggleAdapterScan() {
        if adapterState.isScanning {
            obd2Source.stopScan()
        } else {
            obd2Source.startScan()
        }
    }

    /// Verbindet mit dem gewählten oder, ohne Angabe, mit dem gemerkten Adapter.
    func connectAdapter(_ deviceID: UUID? = nil) {
        guard let id = deviceID ?? RememberedAdapter.load()?.id else {
            errorMessage = "Wähle zuerst in den Einstellungen unter „OBD2-Adapter“ deinen Adapter aus."
            return
        }
        UserDefaults.standard.set(true, forKey: SettingsKey.obd2AutoConnect)
        obd2Source.select(id)
        start(source: obd2Source)
    }

    /// Trennt auf Wunsch des Nutzers. Beim nächsten App-Start wird dann nicht
    /// automatisch verbunden.
    func disconnectAdapter() {
        UserDefaults.standard.set(false, forKey: SettingsKey.obd2AutoConnect)
        stop()
    }

    private func observeAdapter() {
        let states = obd2Source.states
        adapterStateTask = Task { [weak self] in
            for await state in states {
                self?.adapterState = state
            }
        }
    }

    private func clearMeasurements() {
        current = nil
        history.clear()
        peaks.reset()
        updateLiveActivity(force: true)
    }

    // MARK: Start und Stopp

    func toggleLiveActivity() {
        if isLiveActivityActive {
            endLiveActivity()
        } else {
            startLiveActivity()
        }
    }

    func startSimulation() {
        start(source: MockTelemetryDataSource())
    }

    func stopSimulation() {
        stop()
    }

    /// Startet eine beliebige Datenquelle, Simulator oder OBD2-Adapter.
    func start(source: any TelemetryDataSource) {
        streamTask?.cancel()
        smoother = TelemetrySmoother()
        warningEvaluator = WarningEvaluator(thresholds: thresholds)
        history.clear()
        warning = .none
        errorMessage = nil
        connection = TelemetryConnection(isConnected: false, isSimulated: source.isSimulated)
        isRunning = true

        let events = source.events()
        streamTask = Task { [weak self] in
            for await event in events {
                guard !Task.isCancelled, let self else { return }
                self.handle(event)
            }
            guard !Task.isCancelled else { return }
            self?.stop()
        }
    }

    func stop() {
        streamTask?.cancel()
        streamTask = nil
        isRunning = false
        connection = .disconnected
        warning = .none
        updateLiveActivity(force: true)
    }

    func resetPeaks() {
        peaks.reset()
        if isRunning, let current {
            peaks.include(current)
        }
        updateLiveActivity(force: true)
    }

    func clearError() {
        errorMessage = nil
    }

    private func handle(_ event: TelemetryEvent) {
        switch event {
        case .connected:
            // Nach einer Unterbrechung zählen die alten Mittelwerte nicht mehr.
            smoother = TelemetrySmoother()
            warningEvaluator = WarningEvaluator(thresholds: thresholds)
            connection.isConnected = true
        case .sample(let raw):
            process(raw)
        case .disconnected(let reason):
            connection.isConnected = false
            warning = .none
            if let reason {
                errorMessage = reason
            }
            updateLiveActivity(force: true)
        }
    }

    private func process(_ raw: CarTelemetryData) {
        guard raw.isValid else { return }

        let smoothed = smoother.smooth(raw)
        let newWarning = warningEvaluator.evaluate(smoothed)
        let levelChanged = newWarning.level != warning.level

        connection.isConnected = true
        current = smoothed
        peaks.include(smoothed)
        history.append(smoothed)
        if newWarning != warning {
            warning = newWarning
        }
        // Ein Wechsel der Warnstufe wartet nicht auf den nächsten Takt.
        updateLiveActivity(force: levelChanged)
    }

    // MARK: Live Activity

    func startLiveActivity() {
        guard activity == nil else { return }
        errorMessage = nil

        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            errorMessage = "Live-Aktivitäten sind deaktiviert. Aktiviere sie in den iOS-Einstellungen unter BoostMonitor."
            return
        }

        do {
            let newActivity = try Activity.request(
                attributes: CarTelemetryAttributes(vehicleName: "Mein Fahrzeug"),
                content: makeActivityContent(),
                pushType: nil
            )
            attach(newActivity)
            lastActivityUpdate = .now
        } catch {
            errorMessage = "Live Activity konnte nicht gestartet werden: \(error.localizedDescription)"
        }
    }

    func endLiveActivity() {
        guard let endingActivity = activity else { return }
        let finalContent = makeActivityContent()
        let pendingUpdate = activityUpdateTask
        detachActivity()

        Task {
            await pendingUpdate?.value
            await endingActivity.end(finalContent, dismissalPolicy: .immediate)
        }
    }

    /// Gedrosselt auf etwa ein Update alle 1,5 Sekunden, außer bei `force`.
    private func updateLiveActivity(force: Bool = false) {
        guard let activity else { return }

        let now = ContinuousClock.now
        if !force, let last = lastActivityUpdate, now - last < Self.activityUpdateInterval {
            return
        }
        lastActivityUpdate = now

        let content = makeActivityContent()
        let previousUpdate = activityUpdateTask
        // Verkettet, damit Updates in der richtigen Reihenfolge ankommen.
        activityUpdateTask = Task {
            await previousUpdate?.value
            await activity.update(content)
        }
    }

    private func makeActivityContent() -> ActivityContent<CarTelemetryAttributes.ContentState> {
        let data = current ?? CarTelemetryData(
            timestamp: .now,
            boostPressure: nil,
            oilPressure: nil,
            oilTemperature: nil,
            coolantTemperature: nil,
            engineRPM: nil,
            intakeAirTemperature: nil,
            batteryVoltage: nil
        )
        let state = CarTelemetryAttributes.ContentState(
            data: data,
            peakBoostPressure: peaks[.boost]?.maximum ?? data.boostPressure,
            connection: connection,
            warning: warning,
            settings: displaySettings,
            config: config,
            warmOilTemperature: thresholds.warmOilTemperature
        )
        return ActivityContent(
            state: state,
            staleDate: Date.now.addingTimeInterval(Self.activityStaleInterval)
        )
    }

    /// Übernimmt nach einem App-Neustart eine noch laufende Live Activity und
    /// beendet überzählige.
    private func adoptExistingActivities() {
        let running = Activity<CarTelemetryAttributes>.activities.filter {
            $0.activityState == .active || $0.activityState == .stale
        }
        guard let first = running.first else { return }
        attach(first)

        for surplus in running.dropFirst() {
            Task {
                await surplus.end(nil, dismissalPolicy: .immediate)
            }
        }
    }

    private func attach(_ newActivity: Activity<CarTelemetryAttributes>) {
        activity = newActivity
        isLiveActivityActive = true

        // Erkennt, wenn iOS oder der Nutzer die Live Activity beendet.
        activityStateTask = Task { [weak self] in
            for await state in newActivity.activityStateUpdates {
                guard !Task.isCancelled else { return }
                if state == .ended || state == .dismissed {
                    self?.detachActivity()
                    return
                }
            }
        }
    }

    private func detachActivity() {
        activityStateTask?.cancel()
        activityStateTask = nil
        activityUpdateTask = nil
        lastActivityUpdate = nil
        activity = nil
        isLiveActivityActive = false
    }
}
