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
    static let liveActivityAutoStart = "liveActivityAutoStart"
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
        case .obd2: return tr(.obd2Adapter)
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
        case .seaLevel: return "\(pressure) (\(tr(.seaLevel)))"
        case .meters300: return "\(pressure) (300 m)"
        case .meters500: return "\(pressure) (500 m)"
        case .meters800: return "\(pressure) (800 m)"
        case .meters1000: return "\(pressure) (1000 m)"
        case .meters1500: return "\(pressure) (1500 m)"
        case .meters2000: return "\(pressure) (2000 m)"
        }
    }
}

/// Schwellen aus Phase 4, werden nur noch einmalig ins erste Profil übernommen.
private struct LegacyThresholds: Decodable {
    let oilTemperature: Double?
    let coolantTemperature: Double?
    let warmOilTemperature: Double?
}

/// Abstände, die zu den Profil-Schwellen gehören.
enum WarningLimits {
    static let boostCriticalOffset = 0.2
    static let rpmCriticalOffset = 400.0
    static let oilPressureMargin = 0.3
    static let voltageLowCriticalOffset = 0.5
    static let voltageHighCriticalOffset = 0.4
    static let engineRunningRPM = 500.0
    /// Ab dieser Drehzahl gilt die Spannungsschwelle für "Motor läuft" statt "Leerlauf".
    static let idleEndRPM = 1_100.0
}

// MARK: - Verlauf

/// Ein Messpunkt für die Verlaufsdiagramme (Basiseinheiten bar und °C).
struct TelemetryHistorySample: Identifiable, Hashable, Sendable {
    let data: CarTelemetryData

    var timestamp: Date { data.timestamp }
    var id: Date { timestamp }
}

/// Ringpuffer für die letzten 5 Minuten, höchstens rund 900 Messpunkte. Alte
/// Messpunkte fallen vorne heraus. Nur im Arbeitsspeicher.
struct TelemetryHistory: Sendable {
    static let duration: TimeInterval = 300
    /// Etwas unter 1/3 s, damit 10 Messungen je Sekunde etwa jede vierte ergeben.
    private static let minimumSpacing: TimeInterval = 0.33
    private static let capacity = 920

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

    let metric: TelemetryMetric
    let message: L10n
    let direction: Direction
    /// `nil` = diese Stufe ist im Profil ausgeschaltet.
    let caution: Double?
    let critical: Double?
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

    private func exceeds(_ limit: Double?, measured: Double, isActive: Bool) -> Bool {
        guard let limit else { return false }
        let margin = isActive ? hysteresis : 0
        switch direction {
        case .above: return measured >= limit - margin
        case .below: return measured <= limit + margin
        }
    }
}

struct WarningEvaluator: Sendable {
    /// Bei gleicher Warnstufe gewinnt die weiter oben stehende Regel.
    private static func makeRules(_ limits: VehicleLimits) -> [WarningRule] {
        let oilPressureLow = limits.oilPressureWarningEnabled ? limits.oilPressureWarningLowBar : nil
        let voltageLow = limits.voltageLowRunningV
        let voltageIdle = limits.voltageLowIdleV

        return [
            WarningRule(
                metric: .oilPressure,
                message: .warnOilPressure,
                direction: .below,
                caution: oilPressureLow.map { $0 + WarningLimits.oilPressureMargin },
                critical: oilPressureLow,
                hysteresis: 0.15,
                value: { data in
                    // Bei stehendem Motor ist fehlender Öldruck normal.
                    guard let rpm = data.engineRPM, rpm >= WarningLimits.engineRunningRPM else { return nil }
                    return data.oilPressure
                }
            ),
            WarningRule(
                metric: .coolantTemp,
                message: .warnCoolant,
                direction: .above,
                caution: limits.coolantTempCautionC,
                critical: limits.coolantTempCriticalC,
                hysteresis: 3,
                value: { $0.coolantTemperature }
            ),
            WarningRule(
                metric: .oilTemp,
                message: .warnOilTemp,
                direction: .above,
                caution: limits.oilTempCautionC,
                critical: limits.oilTempCriticalC,
                hysteresis: 3,
                value: { $0.oilTemperature }
            ),
            WarningRule(
                metric: .transmissionTemp,
                message: .warnTransmission,
                direction: .above,
                caution: limits.transmissionTempCautionC,
                critical: limits.transmissionTempCriticalC,
                hysteresis: 3,
                value: { $0.transmissionTemperature }
            ),
            WarningRule(
                metric: .boost,
                message: .warnBoost,
                direction: .above,
                caution: limits.boostWarningBar,
                critical: limits.boostWarningBar.map { $0 + WarningLimits.boostCriticalOffset },
                hysteresis: 0.1,
                value: { $0.boostPressure }
            ),
            WarningRule(
                metric: .rpm,
                message: .warnRPM,
                direction: .above,
                caution: limits.rpmWarningRpm,
                critical: limits.rpmWarningRpm.map { $0 + WarningLimits.rpmCriticalOffset },
                hysteresis: 200,
                value: { $0.engineRPM }
            ),
            WarningRule(
                metric: .intakeTemp,
                message: .warnIntake,
                direction: .above,
                caution: limits.intakeTempCautionC,
                critical: limits.intakeTempCriticalC,
                hysteresis: 3,
                value: { $0.intakeAirTemperature }
            ),
            WarningRule(
                metric: .voltage,
                message: .warnVoltageLow,
                direction: .below,
                caution: voltageLow,
                critical: voltageLow.map { $0 - WarningLimits.voltageLowCriticalOffset },
                hysteresis: 0.3,
                value: { data in
                    // Ohne Drehzahl gilt die Schwelle für den laufenden Motor.
                    if let rpm = data.engineRPM, rpm < WarningLimits.idleEndRPM { return nil }
                    return data.batteryVoltage
                }
            ),
            WarningRule(
                metric: .voltage,
                message: .warnVoltageLow,
                direction: .below,
                caution: voltageIdle,
                critical: voltageIdle.map { $0 - WarningLimits.voltageLowCriticalOffset },
                hysteresis: 0.3,
                value: { data in
                    // Nur im Leerlauf. Bei stehendem Motor ist weniger Spannung normal.
                    guard let rpm = data.engineRPM, rpm >= WarningLimits.engineRunningRPM,
                          rpm < WarningLimits.idleEndRPM else { return nil }
                    return data.batteryVoltage
                }
            ),
            WarningRule(
                metric: .voltage,
                message: .warnVoltageHigh,
                direction: .above,
                caution: limits.voltageHighV,
                critical: limits.voltageHighV.map { $0 + WarningLimits.voltageHighCriticalOffset },
                hysteresis: 0.2,
                value: { $0.batteryVoltage }
            )
        ]
    }

    private let rules: [WarningRule]
    private var levels: [TelemetryWarningLevel]
    /// Alle Größen, die beim letzten Durchlauf kritisch waren.
    private(set) var criticalMetrics: [TelemetryMetric] = []

    init(limits: VehicleLimits = VehicleLimits()) {
        let rules = Self.makeRules(limits)
        self.rules = rules
        levels = Array(repeating: .normal, count: rules.count)
    }

    mutating func evaluate(_ data: CarTelemetryData) -> TelemetryWarning {
        var worst = TelemetryWarning.none
        var critical: [TelemetryMetric] = []
        for (index, rule) in rules.enumerated() {
            let level = rule.level(for: data, previous: levels[index])
            levels[index] = level
            if level == .critical, !critical.contains(rule.metric) {
                critical.append(rule.metric)
            }
            if level > worst.level {
                worst = TelemetryWarning(level: level, message: rule.message.text)
            }
        }
        criticalMetrics = critical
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
    /// Alle gerade kritischen Größen, für das Warnbanner.
    private(set) var criticalMetrics: [TelemetryMetric] = []
    private(set) var isRunning = false
    private(set) var isLiveActivityActive = false
    private var errorNotice: L10n?
    var errorMessage: String? { errorNotice?.text }
    /// Verlauf der letzten 5 Minuten für die Diagramme.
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

    /// Fahrzeug-Profile. Alle Skalen, Schwellen und Sonder-PIDs stehen dort.
    let profileStore: VehicleProfileStore

    /// CSV-Aufzeichnung der Live-Werte.
    let logger = CSVDataLogger()

    /// Beschleunigungs-Timer, Zeiten nur im Arbeitsspeicher.
    private(set) var accelerationTimer = AccelerationTimer(
        mode: UserDefaults.standard.string(forKey: AccelerationMode.storageKey)
            .flatMap(AccelerationMode.init(rawValue:)) ?? .zeroToHundred
    )
    @ObservationIgnored private var isAccelerationScreenVisible = false
    @ObservationIgnored private var simulatedRun: SimulatedSpeedRun?
    /// Die Diagnose braucht die Drehzahl für die Sperre von Modus 04.
    @ObservationIgnored private var isDiagnosticsScreenVisible = false

    /// Ton- und Haptik-Hinweise.
    let alerts = AlertFeedbackManager()

    /// Kurze Meldung nach einem automatischen Profilwechsel.
    private var notice: L10n?
    var profileNotice: String? { notice?.text }

    var profile: VehicleProfile { profileStore.activeProfile }

    /// App-weites Design und Layout.
    private var globalConfig: DashboardConfig

    /// Die app-weiten Einstellungen ohne die Überschreibungen des aktiven Fahrzeugs.
    var sharedConfig: DashboardConfig { globalConfig }

    /// Design und Layout, wie sie gerade gelten. Bei Fahrzeugen mit eigenem Layout
    /// oder eigener Akzentfarbe ersetzen diese die globalen Werte und werden beim
    /// Fahrzeug gespeichert.
    var config: DashboardConfig {
        get {
            var result = globalConfig
            let active = profile
            if active.usesOwnLayout, let layout = active.layout {
                result.metricLayout = layout
            }
            if let accent = active.accentOverride {
                result.accentTheme = accent.theme
                result.customAccentHex = accent.customHex
            }
            return result
        }
        set {
            let oldValue = config
            guard newValue != oldValue else { return }
            var active = profile
            var updatedGlobal = newValue
            var profileChanged = false
            if active.usesOwnLayout {
                updatedGlobal.metricLayout = globalConfig.metricLayout
                if newValue.metricLayout != oldValue.metricLayout || active.layout == nil {
                    active.layout = newValue.metricLayout
                    profileChanged = true
                }
            }
            // Eine Farbwahl bei aktiver Fahrzeug-Farbe ändert nur dieses Fahrzeug.
            if active.accentOverride != nil {
                updatedGlobal.accentTheme = globalConfig.accentTheme
                updatedGlobal.customAccentHex = globalConfig.customAccentHex
                if newValue.accentTheme != oldValue.accentTheme
                    || newValue.customAccentHex != oldValue.customAccentHex {
                    active.accentThemeOverride = newValue.accentTheme
                    active.customAccentHexOverride = newValue.customAccentHex
                    profileChanged = true
                }
            }
            globalConfig = updatedGlobal
            saveDashboardConfig()
            if profileChanged {
                profileStore.update(active)
            }
            configurationDidChange(from: oldValue)
        }
    }

    private func configurationDidChange(from oldValue: DashboardConfig) {
        let current = config
        if current.appLanguage != oldValue.appLanguage {
            languageDidChange()
        }
        updatePolling()
        // Nur Änderungen, die in der Live Activity sichtbar sind, lösen ein Update aus.
        if current.customAccentHex != oldValue.customAccentHex {
            // Der Farbwähler liefert beim Ziehen viele Werte, darum gebündelt.
            scheduleActivityRefresh()
        }
        if current.accentTheme != oldValue.accentTheme
            || current.fontStyle != oldValue.fontStyle
            || current.carPlayLayout != oldValue.carPlayLayout
            || current.carPlayMetrics != oldValue.carPlayMetrics {
            updateLiveActivity(force: true)
        }
    }

    /// Übersetzt die laufende Warnung neu und aktualisiert die Kachel sofort.
    private func languageDidChange() {
        LanguageCenter.shared.language = globalConfig.appLanguage
        if warning.level != .normal, let current {
            warning = warningEvaluator.evaluate(current)
        }
        updateLiveActivity(force: true)
    }

    /// Simulation oder echter OBD2-Adapter.
    var dataSourceMode: DataSourceMode = TelemetryManager.loadDataSourceMode() {
        didSet {
            guard dataSourceMode != oldValue else { return }
            UserDefaults.standard.set(dataSourceMode.rawValue, forKey: SettingsKey.dataSourceMode)
            stop()
            // Eine Aufzeichnung endet beim Wechsel der Quelle.
            endRecording()
            obd2Source.stopScan()
            // Simulierte und echte Werte dürfen sich nicht vermischen.
            clearMeasurements()
            adapterState.clearDetection()
            adapterState.vin = nil
            errorNotice = nil
            if dataSourceMode == .obd2, RememberedAdapter.load() != nil {
                connectAdapter()
            }
        }
    }

    @ObservationIgnored private let obd2Source: OBD2BLEDataSource
    @ObservationIgnored private var adapterStateTask: Task<Void, Never>?

    // Datenverarbeitung
    @ObservationIgnored private var smoother = TelemetrySmoother()
    @ObservationIgnored private var gearEstimator = GearEstimator()
    /// Der Profil-Editor braucht Drehzahl und Tempo zum Kalibrieren der Gänge.
    @ObservationIgnored private var isCalibratingGears = false
    @ObservationIgnored private var warningEvaluator = WarningEvaluator()
    @ObservationIgnored private var settingsSyncTask: Task<Void, Never>?
    @ObservationIgnored private var streamTask: Task<Void, Never>?
    @ObservationIgnored private var noticeTask: Task<Void, Never>?

    // Live Activity
    @ObservationIgnored private var activity: Activity<CarTelemetryAttributes>?
    @ObservationIgnored private var activityStateTask: Task<Void, Never>?
    @ObservationIgnored private var activityUpdateTask: Task<Void, Never>?
    @ObservationIgnored private var lastActivityUpdate: ContinuousClock.Instant?

    private static let activityUpdateInterval: Duration = .milliseconds(1_500)
    /// Ohne neues Update gilt die Live Activity nach dieser Zeit als veraltet.
    private static let activityStaleInterval: TimeInterval = 15

    init() {
        let storedConfig = TelemetryManager.loadDashboardConfig()
        // Vor dem ersten Text, auch für die Vorlage des ersten Profils.
        LanguageCenter.shared.language = storedConfig.appLanguage
        globalConfig = storedConfig
        profileStore = VehicleProfileStore {
            TelemetryManager.migratedProfile(config: storedConfig)
        }
        obd2Source = OBD2BLEDataSource()
        warningEvaluator = WarningEvaluator(limits: profile.limits)
        // Hält eine aus Phase 3 übernommene Konfiguration sofort fest.
        saveDashboardConfig()
        profileStore.onActiveProfileChange = { [weak self] switched in
            self?.activeProfileDidChange(switched: switched)
        }
        alerts.onSettingsChange = { [weak self] in
            self?.updatePolling()
        }
        updatePolling()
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
            let accentTheme: String?
            let tileLayout: TileLayout?
        }

        let defaults = UserDefaults.standard
        var config = DashboardConfig()
        if let data = defaults.data(forKey: SettingsKey.displaySettings),
           let legacy = try? JSONDecoder().decode(LegacySettings.self, from: data) {
            if let stored = legacy.accentTheme {
                let accent = AccentTheme.migrated(rawValue: stored, customHex: nil)
                config.accentTheme = accent.theme
                config.customAccentHex = accent.customHex ?? config.customAccentHex
            }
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
        guard let data = try? JSONEncoder().encode(globalConfig) else { return }
        UserDefaults.standard.set(data, forKey: SettingsKey.dashboardConfig)
    }

    /// Setzt Design und Layout zurück. Einheiten und Warnschwellen bleiben erhalten.
    func resetDashboardConfig() {
        let oldValue = config
        // Selbst gespeicherte Farben bleiben beim Zurücksetzen erhalten.
        let savedColors = globalConfig.savedCustomColors
        let language = globalConfig.appLanguage
        globalConfig = DashboardConfig()
        globalConfig.appLanguage = language
        globalConfig.restoreSavedColors(savedColors)
        saveDashboardConfig()
        var active = profile
        if active.usesOwnLayout {
            active.layout = globalConfig.metricLayout
            profileStore.update(active)
        }
        configurationDidChange(from: oldValue)
    }

    // MARK: Fahrzeug-Profile

    /// Das erste "Standard"-Profil mit den bisherigen Einstellungen.
    private static func migratedProfile(config: DashboardConfig) -> VehicleProfile {
        var profile = VehicleProfile(name: "Standard")
        let defaults = UserDefaults.standard
        if let data = defaults.data(forKey: SettingsKey.warningThresholds),
           let legacy = try? JSONDecoder().decode(LegacyThresholds.self, from: data) {
            if let oil = legacy.oilTemperature {
                profile.limits.oilTempCautionC = oil
                profile.limits.oilTempCriticalC = oil + 10
            }
            if let coolant = legacy.coolantTemperature {
                profile.limits.coolantTempCautionC = coolant
                profile.limits.coolantTempCriticalC = coolant + 7
            }
            profile.limits.warmUpOilTempC = legacy.warmOilTemperature ?? Theme.warmOilTemperature
        }
        profile.ambientPressureFallbackBar = loadAmbientFallback().bar
        profile.scales.shiftLightRedlineRpm = config.shiftPointRPM
        profile.scales.shiftLightStartRpm = config.shiftPointRPM * 0.5
        return profile.sanitized()
    }

    func activateProfile(_ id: UUID) {
        guard id != profileStore.activeID else { return }
        profileStore.activate(id)
        Haptics.play(.selection)
    }

    /// Legt die gerade aktive Farbe in den nächsten freien Farbplatz.
    func saveColorSlot(_ hex: String) {
        var updated = config
        updated.saveColor(hex)
        config = updated
    }

    /// Übernimmt Änderungen am aktiven Profil. `switched` beim Wechsel des Fahrzeugs.
    private func activeProfileDidChange(switched: Bool) {
        let active = profile
        if switched, active.resetPeaksOnSwitch {
            peaks.reset()
            history.clear()
            smoother = TelemetrySmoother()
            current = nil
            alerts.stop()
            adapterState.clearDetection()
            obd2Source.resetDetection()
        }
        updatePolling()
        gearEstimator.reset()
        warningEvaluator = WarningEvaluator(limits: active.limits)
        warning = .none
        criticalMetrics = []
        if isRunning, connection.isConnected, let current {
            warning = warningEvaluator.evaluate(current)
            criticalMetrics = warningEvaluator.criticalMetrics
        }
        scheduleActivityRefresh()
    }

    /// Teilt der Datenquelle mit, welche Werte gerade gebraucht werden.
    private func updatePolling() {
        let active = profile
        let shown = config
        var needed = Set(shown.visibleMetrics)
        if isLiveActivityActive {
            needed.formUnion(shown.carPlayMetrics)
        }
        if shown.showShiftLight {
            needed.insert(shown.shiftLightSource == .engineRPM ? .rpm : .boost)
        }
        if shown.showWarmUpBadge, active.limits.warmUpOilTempC != nil {
            needed.insert(.oilTemp)
        }
        // Ton-Hinweise brauchen ihre Temperaturen, auch wenn diese ausgeblendet sind.
        if alerts.isWarmUpEnabled, active.limits.warmUpOilTempC != nil {
            needed.insert(.oilTemp)
        }
        if alerts.isCriticalEnabled {
            if active.limits.oilTempCriticalC != nil { needed.insert(.oilTemp) }
            if active.limits.coolantTempCriticalC != nil { needed.insert(.coolantTemp) }
        }
        // Während einer Aufzeichnung werden auch die Zusatz-Sensoren mitgeschrieben.
        if logger.isRecording {
            needed.formUnion(TelemetryMetric.bonusSensors)
            needed.formUnion(TelemetryMetric.addedInPhase6)
            if !active.gearRatios.isEmpty { needed.insert(.gear) }
        }
        if needed.contains(.gear) || isCalibratingGears {
            needed.formUnion([.rpm, .speed])
        }
        // Spannungs- und Öldruckwarnung hängen davon ab, ob der Motor läuft.
        if needed.contains(.voltage) || needed.contains(.oilPressure) {
            needed.insert(.rpm)
        }
        if isAccelerationScreenVisible {
            needed.insert(.speed)
        }
        if isDiagnosticsScreenVisible {
            needed.insert(.rpm)
        }
        obd2Source.setConfiguration(OBD2Configuration(
            customPIDs: active.customPIDs,
            preferCustomBoostPID: active.preferCustomBoostPID,
            ambientFallbackBar: active.ambientPressureFallbackBar,
            neededMetrics: needed,
            prioritizeSpeed: isAccelerationScreenVisible && accelerationTimer.isActive
        ))
    }

    // MARK: Aufzeichnung, Gang und Diagnose

    func toggleRecording() {
        if logger.isRecording {
            logger.stop()
            Haptics.play(.stop)
        } else {
            logger.start()
            if logger.isRecording { Haptics.play(.start) }
        }
        updatePolling()
    }

    /// Schließt eine laufende, manuell gestartete Aufzeichnung. Es wird nie
    /// automatisch eine neue begonnen.
    func endRecording() {
        guard logger.isRecording else { return }
        logger.stop()
        updatePolling()
    }

    // MARK: Adapter-Diagnose

    func adapterDiagnostics() async -> AdapterDiagnostics {
        await obd2Source.adapterDiagnostics()
    }

    func clearAdapterTrace() {
        obd2Source.clearTrace()
    }

    func requestAdapterProtocol() {
        obd2Source.requestProtocolName()
    }

    // MARK: Auto-Start

    /// Beim Öffnen der App: Live Activity starten, wenn gewünscht und noch keine läuft.
    func appDidEnterForeground() {
        guard UserDefaults.standard.bool(forKey: SettingsKey.liveActivityAutoStart), activity == nil else { return }
        startLiveActivity()
    }

    func setGearCalibration(active: Bool) {
        isCalibratingGears = active
        updatePolling()
    }

    /// Aktuelle U/min pro km/h, `nil` im Stand oder ohne Daten.
    var currentGearRatio: Double? {
        guard let live = liveData, let rpm = live.engineRPM, let speed = live.speed,
              rpm >= GearEstimator.minimumRPM, speed >= GearEstimator.minimumSpeed else { return nil }
        return rpm / speed
    }

    func readDiagnostics() async -> Result<DiagnosticOutcome, DiagnosticsError> {
        guard dataSourceMode == .obd2, isRunning else { return .failure(.notReady) }
        return await obd2Source.readDiagnostics()
    }

    /// Modus 04 nur mit echtem Adapter und stehendem Motor.
    var canClearTroubleCodes: Bool {
        dataSourceMode == .obd2 && isRunning && adapterState.phase == .live && liveData?.engineRPM == 0
    }

    func clearTroubleCodes() async -> Result<DiagnosticOutcome, DiagnosticsError> {
        guard canClearTroubleCodes else { return .failure(.notReady) }
        let result = await obd2Source.clearTroubleCodes()
        if case .success(let outcome) = result, case .cleared? = outcome.clearResult {
            Haptics.play(.success)
        }
        return result
    }

    func setDiagnosticsScreen(visible: Bool) {
        isDiagnosticsScreenVisible = visible
        updatePolling()
    }

    // MARK: Beschleunigungs-Timer

    /// Verlässt man die Ansicht oder die App, wird eine Messung verworfen.
    func setAccelerationScreen(visible: Bool) {
        isAccelerationScreenVisible = visible
        if !visible {
            accelerationTimer.reset()
            simulatedRun = nil
        }
        updatePolling()
    }

    func setAccelerationMode(_ mode: AccelerationMode) {
        UserDefaults.standard.set(mode.rawValue, forKey: AccelerationMode.storageKey)
        accelerationTimer.setMode(mode)
        simulatedRun = nil
        updatePolling()
    }

    func armAccelerationTimer() {
        accelerationTimer.arm()
        simulatedRun = connection.isSimulated
            ? SimulatedSpeedRun(mode: accelerationTimer.mode, start: ProcessInfo.processInfo.systemUptime)
            : nil
        updatePolling()
    }

    func resetAccelerationTimer() {
        accelerationTimer.reset()
        simulatedRun = nil
        updatePolling()
    }

    func clearAccelerationRuns() {
        accelerationTimer.clearRuns()
    }

    private func vehicleIdentified(_ vin: String) {
        guard let match = profileStore.profile(matchingVIN: vin), match.id != profileStore.activeID else {
            return
        }
        profileStore.activate(match.id)
        showNotice(.vehicleDetected(match.name))
    }

    private func showNotice(_ text: L10n) {
        notice = text
        noticeTask?.cancel()
        noticeTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            self?.notice = nil
        }
    }

    /// Gebündelt, damit ein Schieberegler nicht dutzende Updates auslöst.
    private func scheduleActivityRefresh() {
        settingsSyncTask?.cancel()
        settingsSyncTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            self?.updateLiveActivity(force: true)
        }
    }

    private nonisolated static func loadDataSourceMode() -> DataSourceMode {
        UserDefaults.standard.string(forKey: SettingsKey.dataSourceMode)
            .flatMap(DataSourceMode.init(rawValue:)) ?? .simulation
    }

    private nonisolated static func loadAmbientFallback() -> AmbientPressureFallback {
        UserDefaults.standard.string(forKey: SettingsKey.ambientPressureFallback)
            .flatMap(AmbientPressureFallback.init(rawValue:)) ?? .seaLevel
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
        return adapterState.bluetoothProblem == nil ? adapterState.phase.title : tr(.bluetoothNotReady)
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
            errorNotice = .chooseAdapterFirst
            return
        }
        // Nur beim ersten Mal einschalten, danach entscheidet der Schalter in den Einstellungen.
        if UserDefaults.standard.object(forKey: SettingsKey.obd2AutoConnect) == nil {
            UserDefaults.standard.set(true, forKey: SettingsKey.obd2AutoConnect)
        }
        obd2Source.select(id)
        start(source: obd2Source)
    }

    /// Trennt auf Wunsch des Nutzers.
    func disconnectAdapter() {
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
        gearEstimator.reset()
        alerts.stop()
        warningEvaluator = WarningEvaluator(limits: profile.limits)
        history.clear()
        // Nur ein Aussetzer innerhalb dieser Sitzung lässt die Instrumente stehen.
        current = nil
        warning = .none
        criticalMetrics = []
        errorNotice = nil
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
        accelerationTimer.reset()
        simulatedRun = nil
        warning = .none
        criticalMetrics = []
        endRecording()
        alerts.stop()
        updateLiveActivity(force: true)
    }

    func resetPeaks() {
        peaks.reset()
        if isRunning, let current {
            peaks.include(current)
        }
        updateLiveActivity(force: true)
    }

    /// Setzt nur den Peak eines Instruments zurück.
    func resetPeak(_ metric: TelemetryMetric) {
        peaks.reset(metric)
        if isRunning, let current {
            peaks.include(current, hold: config.peakHold.seconds)
        }
        updateLiveActivity(force: true)
    }

    func clearError() {
        errorNotice = nil
    }

    private func handle(_ event: TelemetryEvent) {
        switch event {
        case .connected:
            // Nach einer Unterbrechung zählen die alten Mittelwerte nicht mehr.
            smoother = TelemetrySmoother()
            warningEvaluator = WarningEvaluator(limits: profile.limits)
            connection.isConnected = true
        case .vehicleIdentified(let vin):
            vehicleIdentified(vin)
        case .sample(let raw):
            process(raw)
        case .disconnected(let reason):
            accelerationTimer.interrupt()
            connection.isConnected = false
            warning = .none
            criticalMetrics = []
            gearEstimator.reset()
            alerts.stop()
            endRecording()
            if let reason {
                errorNotice = reason
            }
            updateLiveActivity(force: true)
        }
    }

    private func process(_ raw: CarTelemetryData) {
        guard raw.isValid else { return }

        var raw = raw
        if connection.isSimulated, let run = simulatedRun, accelerationTimer.isActive {
            let uptime = ProcessInfo.processInfo.systemUptime
            let kmh = run.kmh(at: uptime)
            raw.speed = kmh
            raw.speedSample = SpeedSample(kmh: kmh, uptime: uptime)
        }
        // Ungeglättete Werte, sonst würde die Zeit verfälscht.
        if accelerationTimer.isActive, let sample = raw.speedSample {
            let previousPhase = accelerationTimer.phase
            accelerationTimer.feed(sample, date: raw.timestamp)
            if accelerationTimer.phase != previousPhase {
                if accelerationTimer.phase == .running { Haptics.play(.start) }
                if accelerationTimer.phase == .finished { Haptics.play(.success) }
            }
            if !accelerationTimer.isActive {
                updatePolling()
            }
        }
        let active = profile
        raw.gear = gearEstimator.update(
            rpm: raw.engineRPM,
            speed: raw.speed,
            ratios: active.gearRatios,
            tolerancePercent: active.gearTolerancePercent,
            at: raw.timestamp
        )
        // Protokolliert werden die ungeglätteten Werte.
        logger.append(raw, profile: active.name, isSimulated: connection.isSimulated)

        let smoothed = smoother.smooth(raw)
        let newWarning = warningEvaluator.evaluate(smoothed)
        let levelChanged = newWarning.level != warning.level

        connection.isConnected = true
        current = smoothed
        peaks.include(smoothed, hold: config.peakHold.seconds)
        history.append(smoothed)
        alerts.evaluate(smoothed, limits: active.limits)
        if newWarning != warning {
            warning = newWarning
        }
        if warningEvaluator.criticalMetrics != criticalMetrics {
            criticalMetrics = warningEvaluator.criticalMetrics
        }
        // Ein Wechsel der Warnstufe wartet nicht auf den nächsten Takt.
        updateLiveActivity(force: levelChanged)
    }

    // MARK: Live Activity

    func startLiveActivity() {
        guard activity == nil else { return }
        errorNotice = nil

        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            errorNotice = .liveActivitiesDisabled
            return
        }

        do {
            let newActivity = try Activity.request(
                attributes: CarTelemetryAttributes(vehicleName: tr(.myVehicle)),
                content: makeActivityContent(),
                pushType: nil
            )
            attach(newActivity)
            lastActivityUpdate = .now
        } catch {
            errorNotice = .liveActivityFailed(error.localizedDescription)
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
            // Ohne Schwelle gilt der Motor nie als kalt.
            warmOilTemperature: profile.limits.warmUpOilTempC ?? -100,
            profileName: profile.shortName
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
        updatePolling()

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
        updatePolling()
    }
}
