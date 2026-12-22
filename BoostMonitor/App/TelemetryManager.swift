import ActivityKit
import Foundation
import Observation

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
            var average = averages[metric]
                ?? MovingAverage(windowSize: Self.windowSize(for: metric))
            result[metric] = average.add(data[metric])
            averages[metric] = average
        }
        return result
    }

    private static func windowSize(for metric: TelemetryMetric) -> Int {
        switch metric {
        case .boostPressure, .oilPressure, .engineRPM: return 4
        case .batteryVoltage: return 8
        case .oilTemperature, .coolantTemperature, .intakeAirTemperature: return 12
        }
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
    let value: @Sendable (CarTelemetryData) -> Double

    func level(for data: CarTelemetryData, previous: TelemetryWarningLevel) -> TelemetryWarningLevel {
        let measured = value(data)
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
    private static let rules: [WarningRule] = [
        // Bewertet wird der Abstand zum Mindestdruck, der mit der Drehzahl steigt.
        WarningRule(
            message: "Öldruck zu niedrig",
            direction: .below,
            caution: 0.3,
            critical: 0,
            hysteresis: 0.15,
            value: { data in
                // Bei stehendem Motor ist fehlender Öldruck normal.
                guard data.engineRPM >= 500 else { return 10 }
                return data.oilPressure - (0.4 + data.engineRPM / 1_000 * 0.4)
            }
        ),
        WarningRule(
            message: "Wassertemperatur zu hoch",
            direction: .above,
            caution: 108,
            critical: 115,
            hysteresis: 3,
            value: { $0.coolantTemperature }
        ),
        WarningRule(
            message: "Öltemperatur zu hoch",
            direction: .above,
            caution: 125,
            critical: 135,
            hysteresis: 3,
            value: { $0.oilTemperature }
        ),
        WarningRule(
            message: "Ladedruck zu hoch",
            direction: .above,
            caution: 1.7,
            critical: 1.9,
            hysteresis: 0.1,
            value: { $0.boostPressure }
        ),
        WarningRule(
            message: "Drehzahl zu hoch",
            direction: .above,
            caution: 6_800,
            critical: 7_200,
            hysteresis: 200,
            value: { $0.engineRPM }
        ),
        WarningRule(
            message: "Ansaugluft zu heiß",
            direction: .above,
            caution: 60,
            critical: 75,
            hysteresis: 3,
            value: { $0.intakeAirTemperature }
        ),
        WarningRule(
            message: "Batteriespannung zu niedrig",
            direction: .below,
            caution: 12.0,
            critical: 11.5,
            hysteresis: 0.3,
            value: { $0.batteryVoltage }
        ),
        WarningRule(
            message: "Batteriespannung zu hoch",
            direction: .above,
            caution: 15.2,
            critical: 15.6,
            hysteresis: 0.2,
            value: { $0.batteryVoltage }
        )
    ]

    private var levels = Array(
        repeating: TelemetryWarningLevel.normal,
        count: WarningEvaluator.rules.count
    )

    mutating func evaluate(_ data: CarTelemetryData) -> TelemetryWarning {
        var worst = TelemetryWarning.none
        for (index, rule) in Self.rules.enumerated() {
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

    /// Darstellungsoptionen. Änderungen werden gespeichert und sofort an die
    /// Live Activity übertragen.
    var displaySettings: DisplaySettings = TelemetryManager.loadDisplaySettings() {
        didSet {
            guard displaySettings != oldValue else { return }
            saveDisplaySettings()
            updateLiveActivity(force: true)
        }
    }

    // Datenverarbeitung
    @ObservationIgnored private var smoother = TelemetrySmoother()
    @ObservationIgnored private var warningEvaluator = WarningEvaluator()
    @ObservationIgnored private var streamTask: Task<Void, Never>?

    // Live Activity
    @ObservationIgnored private var activity: Activity<CarTelemetryAttributes>?
    @ObservationIgnored private var activityStateTask: Task<Void, Never>?
    @ObservationIgnored private var activityUpdateTask: Task<Void, Never>?
    @ObservationIgnored private var lastActivityUpdate: ContinuousClock.Instant?

    private nonisolated static let displaySettingsKey = "displaySettings"
    private static let activityUpdateInterval: Duration = .milliseconds(1_500)
    /// Ohne neues Update gilt die Live Activity nach dieser Zeit als veraltet.
    private static let activityStaleInterval: TimeInterval = 15

    init() {
        adoptExistingActivities()
    }

    // MARK: Einstellungen

    /// Nutzt die normalen UserDefaults der App, keine App Group.
    private nonisolated static func loadDisplaySettings() -> DisplaySettings {
        guard
            let data = UserDefaults.standard.data(forKey: displaySettingsKey),
            let settings = try? JSONDecoder().decode(DisplaySettings.self, from: data)
        else {
            return DisplaySettings()
        }
        return settings
    }

    private func saveDisplaySettings() {
        guard let data = try? JSONEncoder().encode(displaySettings) else { return }
        UserDefaults.standard.set(data, forKey: Self.displaySettingsKey)
    }

    // MARK: Datenquelle

    func startSimulation() {
        start(source: MockTelemetryDataSource())
    }

    func stopSimulation() {
        stop()
    }

    /// Startet eine beliebige Datenquelle, später auch eine CoreBluetooth-Quelle.
    func start(source: any TelemetryDataSource) {
        streamTask?.cancel()
        smoother = TelemetrySmoother()
        warningEvaluator = WarningEvaluator()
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
            connection.isConnected = true
        case .sample(let raw):
            process(raw)
        case .disconnected(let reason):
            connection.isConnected = false
            warning = .none
            if let reason {
                errorMessage = "Verbindung getrennt: \(reason)"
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
            boostPressure: 0,
            oilPressure: 0,
            oilTemperature: 0,
            coolantTemperature: 0,
            engineRPM: 0,
            intakeAirTemperature: 0,
            batteryVoltage: 0
        )
        let state = CarTelemetryAttributes.ContentState(
            data: data,
            peakBoostPressure: peaks[.boostPressure]?.maximum ?? data.boostPressure,
            connection: connection,
            warning: warning,
            settings: displaySettings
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
