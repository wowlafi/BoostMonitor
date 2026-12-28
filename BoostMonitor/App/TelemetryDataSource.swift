import Foundation

// MARK: - Schnittstelle

/// Ereignisse, die eine Datenquelle liefert.
enum TelemetryEvent: Sendable {
    case connected
    /// Die FIN wurde nach dem Verbindungsaufbau erkannt.
    case vehicleIdentified(String)
    case sample(CarTelemetryData)
    case disconnected(reason: L10n?)
}

/// Gemeinsame Schnittstelle für Simulator und Bluetooth-Anbindung.
///
/// Die CoreBluetooth-Quelle öffnet in `events()` die Verbindung und reicht ihre
/// Delegate-Callbacks über die `Continuation` des Streams weiter. Getrennt wird
/// in `onTermination`, das beim Abbruch des lesenden Tasks aufgerufen wird.
protocol TelemetryDataSource: Sendable {
    var isSimulated: Bool { get }

    /// Startet die Quelle. Sie läuft, bis der lesende Task abgebrochen wird.
    func events() -> AsyncStream<TelemetryEvent>
}

// MARK: - Simulator

struct MockTelemetryDataSource: TelemetryDataSource {
    /// Abstand zwischen zwei Messungen in Sekunden.
    let sampleInterval: Double

    init(sampleInterval: Double = 0.1) {
        self.sampleInterval = max(sampleInterval, 0.02)
    }

    var isSimulated: Bool { true }

    func events() -> AsyncStream<TelemetryEvent> {
        let interval = sampleInterval

        return AsyncStream(bufferingPolicy: .bufferingNewest(16)) { continuation in
            let task = Task.detached(priority: .userInitiated) {
                var simulation = EngineSimulation()
                continuation.yield(.connected)
                let clock = ContinuousClock()
                var deadline = clock.now

                while !Task.isCancelled {
                    continuation.yield(.sample(simulation.advance(by: interval)))
                    // Feste Termine statt fester Pausen: gleichmäßiger Takt ohne Drift.
                    deadline = max(deadline.advanced(by: .seconds(interval)), clock.now)
                    do {
                        try await clock.sleep(until: deadline, tolerance: .milliseconds(5))
                    } catch {
                        break
                    }
                }
                continuation.finish()
            }

            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }
}

// MARK: - Motormodell

/// Einfaches Motormodell. Die Warmfahrphase läuft im Zeitraffer: Das Öl ist nach
/// rund einer Minute warm genug für Volllast.
private struct EngineSimulation {
    /// Ein Fahrabschnitt mit Zieldrehzahl, Last (0...1) und Dauer in Sekunden.
    private struct Phase {
        let rpm: Double
        let load: Double
        let duration: Double
    }

    private enum Fault: CaseIterable {
        case coolantOverheating
        case lowOilPressure
        case lowVoltage
    }

    private static let warmUpCycle: [Phase] = [
        Phase(rpm: 950, load: 0.08, duration: 5),
        Phase(rpm: 2_200, load: 0.40, duration: 5),
        Phase(rpm: 1_700, load: 0.20, duration: 5),
        Phase(rpm: 2_700, load: 0.45, duration: 6),
        Phase(rpm: 1_900, load: 0.25, duration: 5)
    ]

    private static let warmCycle: [Phase] = [
        Phase(rpm: 850, load: 0.06, duration: 4),
        Phase(rpm: 3_200, load: 0.60, duration: 4),
        Phase(rpm: 2_300, load: 0.25, duration: 5),
        Phase(rpm: 6_400, load: 1.00, duration: 5),
        Phase(rpm: 3_800, load: 0.00, duration: 3),
        Phase(rpm: 2_600, load: 0.30, duration: 6),
        Phase(rpm: 5_600, load: 0.90, duration: 4),
        Phase(rpm: 2_000, load: 0.15, duration: 5)
    ]

    private static let ambientTemperature = 18.0
    private static let warmOilTemperature = 70.0
    private static let faultInterval = 60.0
    private static let faultDuration = 6.0

    // Fahrzyklus
    private var elapsed = 0.0
    private var isWarm = false
    private var phaseIndex = 0
    private var phaseElapsed = 0.0

    // Motorzustand
    private var rpm = 900.0
    private var load = 0.05
    private var boost = -0.6
    private var coolantTemperature = EngineSimulation.ambientTemperature
    private var oilTemperature = EngineSimulation.ambientTemperature
    private var intakeTemperature = EngineSimulation.ambientTemperature + 4

    // Test-Warnungen
    private var timeUntilFault = 25.0
    private var nextFaultIndex = 0
    private var activeFault: Fault?
    private var faultElapsed = 0.0

    mutating func advance(by dt: Double) -> CarTelemetryData {
        elapsed += dt
        advancePhase(by: dt)
        advanceEngine(by: dt)
        advanceFault(by: dt)
        return makeSample()
    }

    private mutating func advancePhase(by dt: Double) {
        if !isWarm, oilTemperature >= Self.warmOilTemperature {
            isWarm = true
            phaseIndex = 0
            phaseElapsed = 0
        }

        phaseElapsed += dt
        if phaseElapsed >= currentPhase.duration {
            phaseElapsed = 0
            phaseIndex = (phaseIndex + 1) % currentCycle.count
        }
    }

    private var currentCycle: [Phase] {
        isWarm ? Self.warmCycle : Self.warmUpCycle
    }

    private var currentPhase: Phase {
        currentCycle[phaseIndex]
    }

    private mutating func advanceEngine(by dt: Double) {
        let phase = currentPhase
        load = Self.approach(load, target: phase.load, timeConstant: 0.3, dt: dt)
        rpm = Self.approach(rpm, target: phase.rpm, timeConstant: 1.1, dt: dt)
        boost = Self.approach(boost, target: targetBoost, timeConstant: 0.35, dt: dt)

        coolantTemperature = Self.approach(
            coolantTemperature,
            target: 88 + load * 8,
            timeConstant: 30,
            dt: dt
        )
        oilTemperature = Self.approach(
            oilTemperature,
            target: 94 + load * 20,
            timeConstant: 50,
            dt: dt
        )
        intakeTemperature = Self.approach(
            intakeTemperature,
            target: Self.ambientTemperature + 6 + max(boost, 0) * 22,
            timeConstant: 12,
            dt: dt
        )
    }

    /// Unter 30 % Last herrscht Unterdruck, darüber baut der Lader mit der
    /// Drehzahl zunehmend Druck auf.
    private var targetBoost: Double {
        let threshold = 0.3
        guard load > threshold else {
            return -0.7 * (1 - load / threshold)
        }
        let spool = Self.smoothstep(rpm, from: 1_400, to: 4_000)
        return (load - threshold) / (1 - threshold) * spool * 1.45
    }

    /// Öldruck steigt mit der Drehzahl und ist bei kaltem, zähem Öl höher.
    private var oilPressure: Double {
        let coldness = 1 - Self.smoothstep(oilTemperature, from: 20, to: 85)
        return min(0.9 + rpm / 1_000 * 0.7 + coldness * 1.2, 6.5)
    }

    private mutating func advanceFault(by dt: Double) {
        if activeFault != nil {
            faultElapsed += dt
            if faultElapsed >= Self.faultDuration {
                activeFault = nil
                timeUntilFault = Self.faultInterval
            }
            return
        }

        // Test-Warnungen gibt es erst bei warmem Motor.
        guard isWarm else { return }

        timeUntilFault -= dt
        if timeUntilFault <= 0 {
            activeFault = Fault.allCases[nextFaultIndex]
            nextFaultIndex = (nextFaultIndex + 1) % Fault.allCases.count
            faultElapsed = 0
        }
    }

    private func makeSample() -> CarTelemetryData {
        // Test-Warnungen verfälschen gezielt einen Messwert.
        let coolantFault = activeFault == .coolantOverheating ? 30.0 : 0
        let oilPressureFault = activeFault == .lowOilPressure ? 0.3 : 1
        let voltageFault = activeFault == .lowVoltage ? 2.3 : 0

        let engineLoad = min(max(load * 100 + Self.noise(1), 0), 100)
        let speed = max((rpm - 850) / 32 + Self.noise(0.5), 0)
        let railPressure = 320 + load * 1_400 + Self.noise(8)
        // Das Getriebeöl wird etwas langsamer warm als das Motoröl.
        let transmissionTemperature = Self.ambientTemperature
            + (oilTemperature - Self.ambientTemperature) * 0.88 + Self.noise(0.2)

        var data = CarTelemetryData(
            timestamp: Date(),
            boostPressure: boost + Self.noise(0.015),
            oilPressure: (oilPressure + Self.noise(0.05)) * oilPressureFault,
            oilTemperature: oilTemperature + Self.noise(0.2),
            coolantTemperature: coolantTemperature + Self.noise(0.2) + coolantFault,
            engineRPM: rpm + Self.noise(20),
            intakeAirTemperature: intakeTemperature + Self.noise(0.2),
            batteryVoltage: 14.2 - load * 0.2 + Self.noise(0.03) - voltageFault,
            speed: speed,
            engineLoad: engineLoad,
            railPressure: railPressure,
            transmissionTemperature: transmissionTemperature,
            massAirFlow: max(rpm * (0.15 + load) / 40 + Self.noise(0.5), 0),
            throttlePosition: min(max(load * 90 + 10 + Self.noise(1), 0), 100),
            timingAdvance: 30 - load * 18 + Self.noise(0.5),
            ambientTemperature: Self.ambientTemperature + Self.noise(0.1),
            shortFuelTrim: Self.noise(3),
            longFuelTrim: 2.3 + Self.noise(0.2),
            runTime: elapsed.rounded(.down),
            fuelLevel: max(68 - elapsed / 120, 0),
            catalystTemperature: 320 + load * 480 + Self.noise(3),
            moduleVoltage: 14.15 - load * 0.2 + Self.noise(0.02) - voltageFault,
            commandedLambda: 1 - max(load - 0.6, 0) * 0.45,
            fuelRate: max(0.7 + rpm / 1_000 * load * 7 + Self.noise(0.1), 0),
            demandTorque: load * 100,
            actualTorque: min(max(load * 96 + Self.noise(1.5), -10), 120)
        )
        addExhaustValues(to: &data)
        // Benziner-Werte, unter Volllast leicht angefettet.
        let lambda = 1 - max(load - 0.6, 0) * 0.45
        data.lambdaActual1 = lambda + Self.noise(0.008)
        data.lambdaActual2 = lambda + Self.noise(0.008)
        data.knockRetard = load > 0.8 ? max(1.5 + Self.noise(1.5), 0) : 0
        data.misfireCount = (elapsed / 90).rounded(.down)
        return data
    }

    /// Partikelfilter im Zeitraffer: 100 s beladen, danach 20 s Regeneration.
    private func addExhaustValues(to data: inout CarTelemetryData) {
        let cycle = elapsed.truncatingRemainder(dividingBy: 120)
        let isRegenerating = cycle >= 100
        let fill = isRegenerating ? (120 - cycle) / 20 : cycle / 100
        let sinceRegeneration = isRegenerating ? 0 : cycle
        let exhaust = 180 + load * 520

        data.dpfSootMass = 4 + fill * 20
        data.dpfLoadPercent = 15 + fill * 70
        data.dpfDiffPressure = max(5 + load * 120 + fill * 30 + Self.noise(1), 0)
        data.dpfTemperature = (isRegenerating ? 610 : 160 + load * 260) + Self.noise(3)
        data.dpfRegenDistance = (sinceRegeneration * 4).rounded(.down)
        data.dpfRegenTime = (sinceRegeneration * 3).rounded(.down)
        data.dpfRegenActive = isRegenerating ? 1 : 0
        data.exhaustGasTemperature1 = exhaust + Self.noise(4)
        data.exhaustGasTemperature2 = exhaust - 12 + Self.noise(4)
    }

    private static func approach(
        _ value: Double,
        target: Double,
        timeConstant: Double,
        dt: Double
    ) -> Double {
        value + (target - value) * (1 - exp(-dt / timeConstant))
    }

    private static func smoothstep(_ value: Double, from lower: Double, to upper: Double) -> Double {
        let t = min(max((value - lower) / (upper - lower), 0), 1)
        return t * t * (3 - 2 * t)
    }

    private static func noise(_ amplitude: Double) -> Double {
        Double.random(in: -amplitude...amplitude)
    }
}
