import Foundation

// MARK: - Modus

/// Die beiden Messungen des Beschleunigungs-Timers.
enum AccelerationMode: String, CaseIterable, Identifiable, Sendable {
    case zeroToHundred
    case hundredToTwoHundred

    static let storageKey = "accelerationMode"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .zeroToHundred: return "0–100 km/h"
        case .hundredToTwoHundred: return "100–200 km/h"
        }
    }

    var startSpeed: Double {
        switch self {
        case .zeroToHundred: return 0
        case .hundredToTwoHundred: return 100
        }
    }

    var targetSpeed: Double {
        switch self {
        case .zeroToHundred: return 100
        case .hundredToTwoHundred: return 200
        }
    }
}

enum AccelerationPhase: Sendable {
    case ready
    case armed
    case running
    case finished
}

/// Ein abgeschlossener Versuch, nur im Arbeitsspeicher.
struct AccelerationRun: Identifiable, Sendable {
    let id = UUID()
    let mode: AccelerationMode
    let seconds: TimeInterval
    let date: Date
}

// MARK: - Zustandsautomat

/// Misst ausschließlich anhand der `010D`-Messpunkte. Es wird nichts gespeichert.
struct AccelerationTimer: Sendable {
    static let runLimit = 10
    /// Kommt so lange kein Messpunkt, ist die laufende Messung ungültig.
    private static let maximumGap: TimeInterval = 3

    private(set) var mode: AccelerationMode
    private(set) var phase = AccelerationPhase.ready
    /// Startzeit auf der monotonen Uhr.
    private(set) var startUptime: TimeInterval?
    private(set) var result: TimeInterval?
    private(set) var runs: [AccelerationRun] = []
    private var previous: SpeedSample?

    init(mode: AccelerationMode = .zeroToHundred) {
        self.mode = mode
    }

    var isActive: Bool { phase == .armed || phase == .running }

    /// Scharf und in der richtigen Ausgangslage: Beim nächsten Anfahren läuft die Zeit.
    var isWaitingForLaunch: Bool {
        guard phase == .armed, let previous else { return false }
        switch mode {
        case .zeroToHundred: return previous.kmh == 0
        case .hundredToTwoHundred: return previous.kmh < mode.startSpeed
        }
    }

    mutating func setMode(_ newMode: AccelerationMode) {
        guard newMode != mode else { return }
        mode = newMode
        reset()
    }

    mutating func arm() {
        reset()
        phase = .armed
    }

    mutating func reset() {
        phase = .ready
        startUptime = nil
        result = nil
        previous = nil
    }

    mutating func clearRuns() {
        runs = []
    }

    /// Verbindung weg oder Signallücke: eine laufende Messung verfällt.
    mutating func interrupt() {
        if phase == .running {
            phase = .armed
            startUptime = nil
        }
        previous = nil
    }

    mutating func feed(_ sample: SpeedSample, date: Date = Date()) {
        guard isActive else { return }
        if let previous {
            // Derselbe Messpunkt wird bis zur nächsten Abfrage wiederholt geliefert.
            guard sample.uptime > previous.uptime else { return }
            if sample.uptime - previous.uptime > Self.maximumGap {
                interrupt()
            }
        }
        defer { previous = sample }

        switch phase {
        case .armed:
            guard let previous else { return }
            switch mode {
            case .zeroToHundred:
                guard previous.kmh == 0, sample.kmh > 0 else { return }
                startUptime = sample.uptime
                phase = .running
            case .hundredToTwoHundred:
                guard previous.kmh < mode.startSpeed, sample.kmh >= mode.startSpeed else { return }
                startUptime = Self.crossing(of: mode.startSpeed, from: previous, to: sample)
                phase = .running
            }
        case .running:
            guard let previous, let startUptime else { return }
            if sample.kmh >= mode.targetSpeed {
                let seconds = Self.crossing(of: mode.targetSpeed, from: previous, to: sample) - startUptime
                result = seconds
                phase = .finished
                runs.insert(AccelerationRun(mode: mode, seconds: seconds, date: date), at: 0)
                if runs.count > Self.runLimit {
                    runs.removeLast(runs.count - Self.runLimit)
                }
            } else if isAbort(sample) {
                phase = .armed
                self.startUptime = nil
            }
        case .ready, .finished:
            return
        }
    }

    /// Wieder im Stand bzw. unter 100 km/h: Der Versuch zählt nicht, der Timer bleibt scharf.
    private func isAbort(_ sample: SpeedSample) -> Bool {
        switch mode {
        case .zeroToHundred: return sample.kmh == 0
        case .hundredToTwoHundred: return sample.kmh < mode.startSpeed
        }
    }

    /// Linear zwischen den Messpunkten vor und nach dem Schwellwert.
    static func crossing(of threshold: Double, from before: SpeedSample, to after: SpeedSample) -> TimeInterval {
        guard after.kmh > before.kmh else { return after.uptime }
        let fraction = min(max((threshold - before.kmh) / (after.kmh - before.kmh), 0), 1)
        return before.uptime + fraction * (after.uptime - before.uptime)
    }
}

// MARK: - Testfahrt für die Simulation

/// Der Fahrzyklus der Simulation erreicht weder sicher den Stillstand noch 200 km/h.
/// Solange der Timer scharf ist, ersetzt diese Testfahrt darum das simulierte Tempo.
struct SimulatedSpeedRun: Sendable {
    let mode: AccelerationMode
    let start: TimeInterval

    func kmh(at uptime: TimeInterval) -> Double {
        let elapsed = uptime - start
        let waiting: TimeInterval = 3
        let base: Double = mode == .zeroToHundred ? 0 : 80
        guard elapsed > waiting else { return base }
        return (base + (240 - base) * (1 - exp(-(elapsed - waiting) / 12))).rounded()
    }
}
