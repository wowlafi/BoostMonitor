import CoreBluetooth
import Foundation

// MARK: - Zustand für die Oberfläche

/// Ein bei der Suche gefundenes oder gemerktes Bluetooth-Gerät.
struct OBD2Device: Hashable, Identifiable, Sendable {
    let id: UUID
    var name: String
    /// Signalstärke in dBm, `nil` beim gemerkten, noch nicht gefundenen Adapter.
    var signalStrength: Int?
    var isCompatible: Bool
}

/// Ergebnis der Sensorerkennung für eine Zeile der Übersicht.
struct OBD2SensorStatus: Hashable, Identifiable, Sendable {
    /// Übersetzt wird erst beim Anzeigen, damit ein Sprachwechsel sofort wirkt.
    let name: L10n
    /// Abfrage, zum Beispiel "010B". Leer, wenn es nur per Sonder-PID ginge.
    let request: String
    let isSupported: Bool
    /// Zugehörige Messgröße, `nil` beim Umgebungsdruck.
    var metric: TelemetryMetric? = nil

    var title: String { name.text }
    var requestText: String { request.isEmpty ? tr(.customPIDOnly) : request }
    var id: String { name.de }
}

enum OBD2Phase: Hashable, Sendable {
    case idle
    case connecting
    case preparingAdapter
    case detectingVehicle
    case waitingForVehicle
    case live

    var title: String {
        switch self {
        case .idle: return tr(.notConnected)
        case .connecting: return tr(.phaseConnecting)
        case .preparingAdapter: return tr(.phasePreparing)
        case .detectingVehicle: return tr(.phaseDetecting)
        case .waitingForVehicle: return tr(.phaseWaiting)
        case .live: return tr(.connected)
        }
    }
}

struct OBD2AdapterState: Hashable, Sendable {
    var phase: OBD2Phase = .idle
    var isScanning = false
    /// Grund, warum Bluetooth gerade nicht nutzbar ist.
    var bluetoothProblem: L10n?
    var devices: [OBD2Device] = []
    /// Adapter, zu dem eine Verbindung besteht oder aufgebaut wird.
    var activeDeviceID: UUID?
    /// Zuletzt gemessene Batteriespannung, während auf die Zündung gewartet wird.
    var standbyVoltage: Double?
    /// Leer, solange noch kein Fahrzeug erkannt wurde.
    var sensors: [OBD2SensorStatus] = []
    /// Der Drucksensor ist gerade am Anschlag, der wahre Ladedruck kann höher sein.
    var isBoostAtSensorLimit = false
    /// Der Sensoranschlag wurde seit der Fahrzeugerkennung mindestens einmal erreicht.
    var hasReachedSensorLimit = false
    var isLikelyNaturallyAspirated = false
    /// Fahrgestellnummer des verbundenen Autos, `nil` wenn es keine meldet.
    var vin: String?
    /// Das Auto meldet in PID 0101 Selbstzündung. `false` heißt nicht sicher Benziner,
    /// ältere Diesel setzen das Bit nicht.
    var reportsDiesel = false

    /// Verwirft alle Erkenntnisse über das Fahrzeug und seine Sensoren.
    mutating func clearDetection() {
        sensors = []
        isBoostAtSensorLimit = false
        hasReachedSensorLimit = false
        isLikelyNaturallyAspirated = false
    }
}

/// Alles, was die Datenquelle aus dem aktiven Fahrzeug-Profil wissen muss.
struct OBD2Configuration: Hashable, Sendable {
    var customPIDs: [CustomPIDDefinition] = []
    var preferCustomBoostPID = false
    var ambientFallbackBar = 1.013
    /// Nur diese Werte werden abgefragt.
    var neededMetrics: Set<TelemetryMetric> = [.boost, .rpm]
    /// Solange der Beschleunigungs-Timer scharf ist, hat `010D` Vorrang.
    var prioritizeSpeed = false
    /// Zusätzliche Pause zwischen zwei Durchläufen, im Hintergrund größer als 0.
    var cyclePause: TimeInterval = 0

    /// Sendbare, eingeschaltete Sonder-PIDs.
    var activeCustomPIDs: [CustomPIDDefinition] {
        customPIDs.filter { $0.isEnabled && $0.validationError == nil }
    }
}

/// Der zuletzt erfolgreich verbundene Adapter in den normalen UserDefaults.
struct RememberedAdapter: Sendable {
    let id: UUID
    let name: String

    static func load() -> RememberedAdapter? {
        let defaults = UserDefaults.standard
        guard let id = defaults.string(forKey: SettingsKey.obd2AdapterID).flatMap(UUID.init(uuidString:)) else {
            return nil
        }
        return RememberedAdapter(id: id, name: defaults.string(forKey: SettingsKey.obd2AdapterName) ?? "OBD2-Adapter")
    }

    func save() {
        UserDefaults.standard.set(id.uuidString, forKey: SettingsKey.obd2AdapterID)
        UserDefaults.standard.set(name, forKey: SettingsKey.obd2AdapterName)
    }
}

// MARK: - Bekannte Adapter

private enum KnownAdapters {
    static let services: Set<String> = [
        "FFF0",
        "FFE0",
        "18F0",
        "E7810A71-73AE-499D-8C15-FAA9AEF0C3F2",
        "6E400001-B5A3-F393-E0A9-E50E24DCCA9E"
    ]

    /// Reine Sende-Characteristics dieser Dienste, sie werden zuerst probiert.
    static let preferredWrites: Set<String> = [
        "FFF2",
        "2AF1",
        "6E400002-B5A3-F393-E0A9-E50E24DCCA9E"
    ]

    /// Allgemeine Bluetooth-Dienste ohne serielle Schnittstelle.
    static let ignoredServices: Set<String> = ["1800", "1801", "180A", "180F"]

    private static let nameParts = [
        "OBD", "ELM", "VLINK", "V-LINK", "VGATE", "ICAR", "VEEPEAK", "VIECAR",
        "KONNWEI", "LELINK", "CARISTA", "CARLY", "UNICARSCAN", "KIWI"
    ]

    /// Kurzform für 16-Bit-Dienste, die ausgeschrieben gemeldet werden.
    static func normalized(_ uuid: CBUUID) -> String {
        let text = uuid.uuidString.uppercased()
        if text.count == 36, text.hasPrefix("0000"), text.hasSuffix("-0000-1000-8000-00805F9B34FB") {
            return String(text.dropFirst(4).prefix(4))
        }
        return text
    }

    static func matches(name: String?, services advertised: [CBUUID]) -> Bool {
        if advertised.contains(where: { services.contains(normalized($0)) }) { return true }
        guard let name = name?.uppercased() else { return false }
        return nameParts.contains { name.contains($0) }
    }
}

/// Serielle Verbindung: eine Characteristic zum Senden, eine zum Empfangen.
private struct SerialChannel {
    let write: CBCharacteristic
    let notify: CBCharacteristic
    let writeType: CBCharacteristicWriteType
}

// MARK: - Adapter-Diagnose

/// Eine Zeile der Roh-Kommunikation, nur im Arbeitsspeicher.
struct AdapterTraceLine: Identifiable, Sendable {
    let id: Int
    let date: Date
    let isSent: Bool
    let text: String
}

/// Momentaufnahme für die Adapter-Diagnose.
struct AdapterDiagnostics: Sendable {
    var lines: [AdapterTraceLine] = []
    /// Beantwortete Abfragen je Sekunde im Mittel der letzten Sekunden.
    var requestsPerSecond = 0.0
    var averageResponseMilliseconds: Double?
    var protocolName: String?
}

// MARK: - Datenquelle

/// Liest Messwerte über einen Bluetooth-LE-Adapter mit ELM327-Befehlssatz.
///
/// Der gesamte veränderliche Zustand wird ausschließlich auf `queue` benutzt.
/// CoreBluetooth ruft auch seine Delegate-Methoden auf dieser Queue auf, darum
/// ist `@unchecked Sendable` hier zulässig.
final class OBD2BLEDataSource: NSObject, TelemetryDataSource, @unchecked Sendable {
    private struct Session {
        let id: UUID
        let continuation: AsyncStream<TelemetryEvent>.Continuation
    }

    private enum Reply {
        case text(String)
        case timeout
    }

    private struct Command {
        let id = UUID()
        let text: String
        let timeout: TimeInterval
        /// Prüft, ob eine Antwort zu diesem Befehl gehört.
        let accepts: (String) -> Bool
        let completion: (Reply) -> Void
    }

    /// Eine Abfrage im Live-Betrieb.
    private enum PollItem {
        case standard(StandardPID)
        case custom(CustomPIDDefinition)
        case adapterVoltage

        var key: String {
            switch self {
            case .standard(let pid): return pid.request
            case .custom(let definition): return definition.id.uuidString
            case .adapterVoltage: return "ATRV"
            }
        }
    }

    /// Fehlversuche in Folge, nach denen eine Sonder-PID pausiert.
    private static let customFailureLimit = 3
    private static let customPause: TimeInterval = 60
    /// Abstand der trägen Standardwerte.
    private static let slowInterval: TimeInterval = 4
    /// Abstand der zusätzlichen Sensoren (MAF, Drosselklappe, Zündung, Außentemperatur).
    private static let bonusInterval: TimeInterval = 2
    /// Mindestabstand zwischen zwei Phase-6-Abfragen, damit auch bei vielen aktiven
    /// Zusatzwerten Drehzahl und Ladedruck schnell bleiben.
    private static let extraSpacing: TimeInterval = 0.4
    private static let extraPIDs: Set<StandardPID> = [
        .shortTermFuelTrim, .longTermFuelTrim, .runTimeSinceStart, .fuelTankLevel,
        .catalystTemperature, .commandedEquivalenceRatio, .engineFuelRate,
        .driverDemandTorque, .actualEngineTorque,
        .lambdaBank1Voltage, .lambdaBank1Current, .lambdaBank2Voltage, .lambdaBank2Current,
        .lambdaBank2FourBankVoltage, .lambdaBank2FourBankCurrent
    ]
    /// Während des Timers kommt so oft ein anderer Wert zwischen zwei Tempo-Abfragen.
    private static let priorityOtherSpacing: TimeInterval = 0.5
    private static let traceLimit = 120
    private static let traceDuration: TimeInterval = 30
    private static let statisticsWindow: TimeInterval = 5
    private static let restoreIdentifier = "BoostMonitor.OBD2Central"
    private static let scanDuration: TimeInterval = 30
    private static let setupTimeout: TimeInterval = 15
    /// Die Protokollsuche des Adapters kann bei älteren Autos lange dauern.
    private static let protocolSearchTimeout: TimeInterval = 20
    private static let liveTimeout: TimeInterval = 2
    /// So viele Fehlversuche in Folge, dann gilt ein Einzelwert als ausgefallen.
    private static let itemFailureLimit = 5
    private static let vehicleSilenceLimit = 6
    /// Antwortfrist im Schnellscan der Extra-Suche: 0x40 × 4 ms = 256 ms.
    private static let scanTimeoutCommand = "ATST40"
    /// Antwortfrist bei „Alle prüfen“ für langsame Steuergeräte: 0x70 × 4 ms = 448 ms.
    private static let thoroughScanTimeoutCommand = "ATST70"
    /// Werkseinstellung des ELM327: 0x32 × 4 ms = 200 ms.
    private static let defaultTimeoutCommand = "ATST32"
    private static let maximumBufferLength = 4_096

    let isSimulated = false
    /// Meldet jede Zustandsänderung, gedacht für genau einen Empfänger.
    let states: AsyncStream<OBD2AdapterState>

    private let queue = DispatchQueue(label: "BoostMonitor.OBD2", qos: .userInitiated)
    private let stateContinuation: AsyncStream<OBD2AdapterState>.Continuation

    // Bluetooth
    private var central: CBCentralManager?
    private var peripherals: [UUID: CBPeripheral] = [:]
    private var peripheral: CBPeripheral?
    private var targetID: UUID?
    private var session: Session?
    private var state: OBD2AdapterState
    private var wantsScan = false
    private var scanTimer: DispatchWorkItem?

    // Verbindung zum aktuellen Gerät
    /// Wird bei jedem Verbindungsabbruch erhöht und macht alte Zeitgeber ungültig.
    private var linkID = 0
    private var setupTimer: DispatchWorkItem?
    private var undiscoveredServices = 0
    private var channels: [SerialChannel] = []
    private var channelIndex = 0
    private var channel: SerialChannel?
    private var isAwaitingNotifications = false

    // Befehle
    private var pendingCommands: [Command] = []
    private var activeCommand: Command?
    private var commandTimer: DispatchWorkItem?
    private var receiveBuffer = ""

    // Fahrzeug
    private var configuration: OBD2Configuration
    private var supportedPIDs: Set<UInt8> = []
    private var hasAdapterVoltage = false
    private var isPlanOutdated = false
    private var fastItems: [PollItem] = []
    private var mediumItems: [PollItem] = []
    private var slowItems: [PollItem] = []
    private var mediumIndex = 0
    /// Zeitpunkt der letzten Abfrage je träger Größe.
    private var lastRead: [String: TimeInterval] = [:]
    private var pausedUntil: [String: TimeInterval] = [:]
    /// Protokollnummer laut `ATDPN`: 6 bis 9 sind CAN, 7 und 9 mit 29-Bit-Adressen.
    private var protocolNumber = 6
    private var values: [String: Double] = [:]
    private var failures: [String: Int] = [:]
    private var silence = 0
    private var aspiration = AspirationDetector()
    private var waitingSince = 0.0
    private var lastVehicleAttempt = 0.0
    private var standbyTimeouts = 0

    // Adapter-Diagnose, ausschließlich im Arbeitsspeicher
    private var trace: [(line: AdapterTraceLine, uptime: TimeInterval)] = []
    private var traceCounter = 0
    private var commandStarted = 0.0
    private var responseTimes: [(uptime: TimeInterval, duration: TimeInterval)] = []
    private var protocolName: String?
    private var isProtocolRequested = false
    private var lastExtraRead = 0.0

    // Tempo für den Beschleunigungs-Timer
    private var speedSample: SpeedSample?
    private var lastPriorityOther = 0.0

    // Extra-Suche: hält die Live-Schleife an, solange sie läuft.
    private var scanStart: CheckedContinuation<Bool, Never>?
    private var scanProbe: CheckedContinuation<[[UInt8]]?, Never>?
    private var isScanHolding = false
    private var isScanEnding = false
    /// Eine Anfrage läuft noch, dann wartet das Ende der Suche auf sie.
    private var isScanProbing = false
    private var isScanEndPending = false
    /// Gerade gesetzter Sende-Header und Empfangsfilter der Suche, `nil` = Standard.
    private var scanHeader: String?
    private var scanFilter: String?
    private var scanExtendedAddress: String?
    /// `true`, solange nach `ATCEA xx` kein Zurücksetzen folgte.
    private var isExtendedAddressActive = false
    /// `true`, solange die Antwortfrist `ATST` der Suche gelten kann.
    private var isScanTimeoutActive = false
    /// „Alle prüfen“: längere Antwortfrist und eine Wiederholung nach Aussetzern.
    private var isScanThorough = false

    // Freeze-Frame
    private var freezeFrameCompletion: ((Result<FreezeFrame, DiagnosticsError>) -> Void)?

    // Diagnose
    private var diagnosticsCompletion: ((Result<DiagnosticOutcome, DiagnosticsError>) -> Void)?
    private var isClearRequested = false
    /// `true`, solange nach `ATH1` kein bestätigtes `ATH0` folgte.
    private var headersMayBeActive = false

    init(configuration: OBD2Configuration = OBD2Configuration()) {
        self.configuration = configuration
        state = Self.initialState()
        (states, stateContinuation) = AsyncStream.makeStream(bufferingPolicy: .bufferingNewest(1))
        super.init()
    }

    /// Enthält den gemerkten Adapter, noch ohne Bluetooth zu benutzen.
    static func initialState() -> OBD2AdapterState {
        var state = OBD2AdapterState()
        if let adapter = RememberedAdapter.load() {
            state.devices = [OBD2Device(id: adapter.id, name: adapter.name, signalStrength: nil, isCompatible: true)]
        }
        return state
    }

    // MARK: Steuerung (von jedem Thread aus aufrufbar)

    /// Verbindet mit dem ausgewählten, sonst mit dem gemerkten Adapter. Die
    /// Verbindung endet, sobald der lesende Task abgebrochen wird.
    func events() -> AsyncStream<TelemetryEvent> {
        AsyncStream(bufferingPolicy: .bufferingNewest(64)) { continuation in
            let id = UUID()
            continuation.onTermination = { [weak self] _ in
                self?.queue.async { [weak self] in self?.endSession(id) }
            }
            queue.async {
                self.beginSession(Session(id: id, continuation: continuation))
            }
        }
    }

    /// Legt fest, mit welchem Gerät sich der nächste Aufruf von `events()` verbindet.
    func select(_ deviceID: UUID) {
        queue.async { self.targetID = deviceID }
    }

    func startScan() {
        queue.async {
            self.wantsScan = true
            self.scanIfPossible()
        }
    }

    func stopScan() {
        queue.async { self.endScan() }
    }

    /// Übernimmt Profil und sichtbare Werte, auch während einer laufenden Verbindung.
    func setConfiguration(_ newConfiguration: OBD2Configuration) {
        queue.async {
            guard self.configuration != newConfiguration else { return }
            if self.configuration.customPIDs != newConfiguration.customPIDs {
                self.pausedUntil = [:]
                for definition in self.configuration.customPIDs {
                    self.forget(definition.id.uuidString)
                }
            }
            self.configuration = newConfiguration
            self.isPlanOutdated = true
        }
    }

    /// Setzt Sensoranschlag und Sensorerkennung zurück, zum Beispiel beim Profilwechsel.
    func resetDetection() {
        queue.async {
            self.aspiration = AspirationDetector()
            self.pausedUntil = [:]
            self.updateState { $0.clearDetection() }
            if self.state.phase == .live {
                self.publishSensors()
            }
        }
    }

    // MARK: Adapter-Diagnose

    func adapterDiagnostics() async -> AdapterDiagnostics {
        await withCheckedContinuation { continuation in
            queue.async {
                let now = ProcessInfo.processInfo.systemUptime
                self.pruneTrace(now: now)
                self.responseTimes.removeAll { now - $0.uptime > Self.statisticsWindow }
                var result = AdapterDiagnostics()
                result.lines = self.trace.map(\.line)
                result.protocolName = self.protocolName
                if !self.responseTimes.isEmpty {
                    let total = self.responseTimes.reduce(0) { $0 + $1.duration }
                    result.averageResponseMilliseconds = total / Double(self.responseTimes.count) * 1_000
                    result.requestsPerSecond = Double(self.responseTimes.count) / Self.statisticsWindow
                }
                continuation.resume(returning: result)
            }
        }
    }

    func clearTrace() {
        queue.async { self.trace = [] }
    }

    /// `ATDP` wird zwischen zwei Durchläufen des Live-Betriebs abgefragt.
    func requestProtocolName() {
        queue.async { self.isProtocolRequested = true }
    }

    private func record(_ text: String, isSent: Bool) {
        let now = ProcessInfo.processInfo.systemUptime
        traceCounter += 1
        trace.append((AdapterTraceLine(id: traceCounter, date: Date(), isSent: isSent, text: text), now))
        pruneTrace(now: now)
    }

    private func pruneTrace(now: TimeInterval) {
        let expired = trace.prefix { now - $0.uptime > Self.traceDuration }.count
        trace.removeFirst(max(expired, trace.count - Self.traceLimit, 0))
    }

    /// Antworttext ohne Zeilenumbrüche für eine Protokollzeile.
    private static func traceText(_ raw: String) -> String {
        raw.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: " | ")
    }

    private func readProtocolName(completion: @escaping () -> Void) {
        sendAdapterCommand("ATDP") { reply in
            if case .text(let raw) = reply {
                let name = raw.split(whereSeparator: \.isNewline)
                    .map { $0.trimmingCharacters(in: .whitespaces) }
                    .first { !$0.isEmpty && $0.uppercased() != "ATDP" }
                self.protocolName = name
            }
            completion()
        }
    }

    // MARK: Extra-Suche

    /// Hält das Live-Polling an. Liefert `false` ohne Fahrzeug oder bei laufender Suche.
    /// Nach `true` muss immer `endExtraScan()` folgen. `thorough` gibt langsamen
    /// Steuergeräten mehr Zeit.
    func beginExtraScan(thorough: Bool) async -> Bool {
        await withCheckedContinuation { continuation in
            queue.async {
                guard self.state.phase == .live, self.scanStart == nil,
                      !self.isScanHolding || self.isScanEnding else {
                    continuation.resume(returning: false)
                    return
                }
                // Die Live-Schleife übergibt zwischen zwei Durchläufen.
                self.isScanThorough = thorough
                self.scanStart = continuation
            }
        }
    }

    /// Sendet genau eine lesende Anfrage. `nil` bei `NO DATA`, Fehler, `7F` oder Zeitüberschreitung.
    /// Header und Empfangsfilter bleiben für die nächste gleiche Anfrage stehen,
    /// `endExtraScan()` setzt sie zurück.
    func probeExtra(
        command: String,
        canHeader: String?,
        responseHeader: String?,
        extendedAddress: String?
    ) async -> [[UInt8]]? {
        await withCheckedContinuation { continuation in
            queue.async {
                guard self.isScanHolding, !self.isScanEnding, !self.isScanProbing,
                      CustomPIDDefinition.readModes.contains(String(command.prefix(2))) else {
                    continuation.resume(returning: nil)
                    return
                }
                self.scanProbe = continuation
                self.isScanProbing = true
                self.runProbe(
                    command: command,
                    canHeader: canHeader,
                    responseHeader: responseHeader,
                    extendedAddress: extendedAddress
                )
            }
        }
    }

    /// Setzt `ATST`, `ATCEA`, `ATSH` und `ATCRA` zurück und startet das Live-Polling wieder. Mehrfach aufrufbar.
    func endExtraScan() {
        queue.async {
            guard self.isScanHolding, !self.isScanEnding else { return }
            self.isScanEnding = true
            if self.isScanProbing {
                self.isScanEndPending = true
            } else {
                self.finishExtraScan()
            }
        }
    }

    /// Ob 11-Bit-Header wie 7E0 auf diesem Bus gültig sind.
    func supportsElevenBitHeaders() async -> Bool {
        await withCheckedContinuation { continuation in
            queue.async {
                continuation.resume(returning: self.protocolNumber == 6 || self.protocolNumber == 8)
            }
        }
    }

    /// Vom Auto in den Bitmasken `0100` bis `0160` gemeldete Standard-PIDs.
    func reportedStandardPIDs() async -> Set<UInt8> {
        await withCheckedContinuation { continuation in
            queue.async { continuation.resume(returning: self.supportedPIDs) }
        }
    }

    private func runProbe(command: String, canHeader: String?, responseHeader: String?, extendedAddress: String?) {
        func done(_ payloads: [[UInt8]]?) {
            let continuation = scanProbe
            scanProbe = nil
            isScanProbing = false
            continuation?.resume(returning: payloads)
            if isScanEndPending {
                isScanEndPending = false
                finishExtraScan()
            }
        }
        func request(then: @escaping ([[UInt8]]?) -> Void) {
            attempt(retries: isScanThorough ? 1 : 0, then: then)
        }
        func attempt(retries: Int, then: @escaping ([[UInt8]]?) -> Void) {
            // Nach einem Aussetzer kurz warten, damit nichts Verspätetes stört.
            func pauseAndRetry() {
                schedule(after: 0.3) {
                    if retries > 0, !self.isScanEndPending {
                        attempt(retries: retries - 1, then: then)
                    } else {
                        then(nil)
                    }
                }
            }
            send(
                command,
                timeout: isScanThorough ? 1.5 : 1,
                accepts: { OBD2HexParser.response($0, to: command) != .unrelated },
                completion: { reply in
                    guard case .text(let raw) = reply else {
                        pauseAndRetry()
                        return
                    }
                    if case .data(let payloads) = OBD2HexParser.response(raw, to: command) {
                        then(payloads)
                    } else if retries > 0, OBD2HexParser.isTemporaryFailure(raw, to: command) {
                        pauseAndRetry()
                    } else {
                        then(nil)
                    }
                }
            )
        }

        guard canHeader == nil || protocolNumber == 6 || protocolNumber == 8 else {
            done(nil)
            return
        }
        selectScanHeader(
            canHeader,
            filter: canHeader == nil ? nil : responseHeader,
            extendedAddress: canHeader == nil ? nil : extendedAddress
        ) { accepted in
            if accepted {
                request(then: done)
            } else {
                done(nil)
            }
        }
    }

    /// Schaltet Header, erweiterte Adresse und Empfangsfilter nur um, wenn sie sich wirklich
    /// ändern. Nach einem abgelehnten Befehl gilt wieder der Standard und `completion` erhält `false`.
    private func selectScanHeader(
        _ header: String?,
        filter: String?,
        extendedAddress: String?,
        completion: @escaping (Bool) -> Void
    ) {
        func clearSelection() {
            scanHeader = nil
            scanFilter = nil
            scanExtendedAddress = nil
        }
        func reject() {
            restoreStandardHeader {
                clearSelection()
                completion(false)
            }
        }
        func setFilter() {
            guard scanFilter != filter, let filter else {
                completion(true)
                return
            }
            sendExpectingOK("ATCRA" + filter) { accepted in
                guard accepted else {
                    reject()
                    return
                }
                self.scanFilter = filter
                completion(true)
            }
        }
        func setExtendedAddress() {
            guard scanExtendedAddress != extendedAddress, let extendedAddress else {
                setFilter()
                return
            }
            selectExtendedAddress(extendedAddress) { accepted in
                guard accepted else {
                    reject()
                    return
                }
                self.scanExtendedAddress = extendedAddress
                setFilter()
            }
        }
        func setHeader() {
            guard scanHeader != header, let header else {
                setExtendedAddress()
                return
            }
            sendExpectingOK("ATSH" + header) { accepted in
                guard accepted else {
                    reject()
                    return
                }
                self.scanHeader = header
                setExtendedAddress()
            }
        }

        // Ein alter Filter würde die Antworten anderer Steuergeräte verschlucken.
        guard (scanHeader != nil && header == nil)
                || (scanFilter != nil && filter == nil)
                || (scanExtendedAddress != nil && extendedAddress == nil) else {
            setHeader()
            return
        }
        restoreStandardHeader {
            clearSelection()
            setHeader()
        }
    }

    private func selectExtendedAddress(_ address: String, completion: @escaping (Bool) -> Void) {
        // Auch bei ausbleibender Bestätigung muss später zurückgesetzt werden.
        isExtendedAddressActive = true
        sendExpectingOK("ATCEA" + address, completion: completion)
    }

    private func finishExtraScan() {
        let resume = {
            self.scanHeader = nil
            self.scanFilter = nil
            self.scanExtendedAddress = nil
            self.isScanHolding = false
            self.isScanEnding = false
            self.runCycle()
        }
        restoreDefaultTimeout {
            if (6...9).contains(self.protocolNumber) {
                self.restoreStandardHeader(completion: resume)
            } else {
                resume()
            }
        }
    }

    private func restoreDefaultTimeout(completion: @escaping () -> Void) {
        guard isScanTimeoutActive else {
            completion()
            return
        }
        sendExpectingOK(Self.defaultTimeoutCommand) { accepted in
            self.isScanTimeoutActive = false
            if accepted {
                completion()
            } else {
                self.resetAdapterSettings(completion: completion)
            }
        }
    }

    /// Verbindung weg oder Zündung aus: wartende Aufrufe freigeben. Der Adapter wird
    /// bei der Neueinrichtung ohnehin zurückgesetzt.
    private func abortExtraScan() {
        let start = scanStart
        let probe = scanProbe
        scanStart = nil
        scanProbe = nil
        isScanHolding = false
        isScanEnding = false
        isScanProbing = false
        isScanEndPending = false
        scanHeader = nil
        scanFilter = nil
        scanExtendedAddress = nil
        isScanTimeoutActive = false
        start?.resume(returning: false)
        probe?.resume(returning: nil)
    }

    // MARK: Diagnose

    /// Liest Fehlerspeicher und Zähler genau einmal. Die Abfrage läuft zwischen zwei
    /// Durchläufen des Live-Betriebs, der danach weiterläuft.
    func readDiagnostics() async -> Result<DiagnosticOutcome, DiagnosticsError> {
        await enqueueDiagnostics(clearFirst: false)
    }

    /// Sendet Modus 04, nur nach einer frisch gemessenen Drehzahl von 0, und liest
    /// danach alles neu aus.
    func clearTroubleCodes() async -> Result<DiagnosticOutcome, DiagnosticsError> {
        await enqueueDiagnostics(clearFirst: true)
    }

    private func enqueueDiagnostics(clearFirst: Bool) async -> Result<DiagnosticOutcome, DiagnosticsError> {
        await withCheckedContinuation { continuation in
            queue.async {
                guard self.state.phase == .live else {
                    continuation.resume(returning: .failure(.notReady))
                    return
                }
                guard self.diagnosticsCompletion == nil else {
                    continuation.resume(returning: .failure(.busy))
                    return
                }
                self.isClearRequested = clearFirst
                self.diagnosticsCompletion = { continuation.resume(returning: $0) }
            }
        }
    }

    private func finishDiagnostics(_ result: Result<DiagnosticOutcome, DiagnosticsError>) {
        let completion = diagnosticsCompletion
        diagnosticsCompletion = nil
        isClearRequested = false
        completion?(result)
    }

    // MARK: Freeze-Frame

    /// Liest Frame 00 aus Modus 02 genau einmal, zwischen zwei Durchläufen des Live-Betriebs.
    func readFreezeFrame() async -> Result<FreezeFrame, DiagnosticsError> {
        await withCheckedContinuation { continuation in
            queue.async {
                guard self.state.phase == .live else {
                    continuation.resume(returning: .failure(.notReady))
                    return
                }
                guard self.freezeFrameCompletion == nil else {
                    continuation.resume(returning: .failure(.busy))
                    return
                }
                self.freezeFrameCompletion = { continuation.resume(returning: $0) }
            }
        }
    }

    private func finishFreezeFrame(_ result: Result<FreezeFrame, DiagnosticsError>) {
        let completion = freezeFrameCompletion
        freezeFrameCompletion = nil
        completion?(result)
    }

    /// Fragt zuerst den auslösenden Code ab. Meldet das Auto dort 0000, gibt es keine
    /// Aufnahme. Nach Zeitüberschreitung oder Busfehler wird nicht weiter gefragt.
    private func readFreezeFrameEntries(completion: @escaping (FreezeFrame) -> Void) {
        var frame = FreezeFrame()

        func readNext(_ pids: [StandardPID]) {
            guard let pid = pids.first else {
                completion(frame)
                return
            }
            sendRequest(OBD2HexParser.freezeFrameRequest(pid)) { response in
                guard let response, !Self.isFailure(response) else {
                    frame.didFail = true
                    completion(frame)
                    return
                }
                if case .data(let payloads) = response, let value = OBD2HexParser.value(of: pid, in: payloads) {
                    frame.entries.append(FreezeFrame.Entry(pid: pid, value: value))
                }
                readNext(Array(pids.dropFirst()))
            }
        }

        sendRequest(OBD2HexParser.freezeFrameCodeRequest) { response in
            guard let response, !Self.isFailure(response) else {
                frame.didFail = true
                completion(frame)
                return
            }
            if case .data(let payloads) = response {
                frame.code = OBD2HexParser.freezeFrameCode(in: payloads)
                if frame.code == nil {
                    completion(frame)
                    return
                }
            }
            // Manche Autos kennen nur diese Abfrage nicht, die Messwerte aber schon.
            readNext(OBD2HexParser.freezeFramePIDs)
        }
    }

    private static func isFailure(_ response: OBD2Response) -> Bool {
        if case .failure = response { return true }
        return false
    }

    private func runDiagnosticsJob(completion: @escaping (DiagnosticOutcome) -> Void) {
        guard isClearRequested else {
            performDiagnostics { completion(DiagnosticOutcome(report: $0, clearResult: nil)) }
            return
        }
        isClearRequested = false
        performClear { result in
            // Den Steuergeräten kurz Zeit geben, dann den neuen Stand lesen.
            self.schedule(after: 0.7) {
                self.performDiagnostics { completion(DiagnosticOutcome(report: $0, clearResult: result)) }
            }
        }
    }

    /// Einzige Stelle, an der Modus 04 gesendet wird.
    private func performClear(completion: @escaping (ClearCodesResult) -> Void) {
        sendRequest(StandardPID.engineRPM.request) { response in
            guard case .data(let payloads) = response,
                  !payloads.isEmpty,
                  payloads.allSatisfy({ StandardPID.engineRPM.decode($0) == 0 }) else {
                completion(.engineNotStopped)
                return
            }
            self.send(
                "04",
                timeout: 6,
                accepts: { OBD2HexParser.response($0, to: "04") != .unrelated },
                completion: { reply in
                    if case .text(let raw) = reply {
                        completion(OBD2HexParser.clearResult(raw))
                    } else {
                        completion(.noAnswer)
                    }
                }
            )
        }
    }

    /// `0101`, `03` und `07`, auf CAN möglichst mit Steuergeräte-Kopf, danach die Zähler.
    private func performDiagnostics(completion: @escaping (DiagnosticReport) -> Void) {
        let finish: (DiagnosticReport) -> Void = { report in
            self.readDistances(into: report, completion: completion)
        }
        guard (6...9).contains(protocolNumber) else {
            readWithoutHeaders(completion: finish)
            return
        }
        readWithHeaders { report in
            if let report {
                finish(report)
            } else {
                self.readWithoutHeaders(completion: finish)
            }
        }
    }

    /// Liefert `nil`, wenn der Adapter `ATH1` ablehnt oder keine Köpfe schickt. In jedem
    /// Fall wird vor der Rückgabe wieder `ATH0` gesendet. Bricht die Verbindung ab, setzt
    /// die Neueinrichtung (`ATZ`, `ATH0`) den Adapter zurück.
    private func readWithHeaders(completion: @escaping (DiagnosticReport?) -> Void) {
        func finish(_ report: DiagnosticReport?) {
            disableHeaders { completion(report) }
        }
        func query(_ request: String, then: @escaping (HeaderedReply) -> Void) {
            send(
                request,
                timeout: 5,
                accepts: { raw in
                    !OBD2HexParser.headeredReply(raw, command: request).messages.isEmpty
                        || OBD2HexParser.response(raw, to: request) != .unrelated
                        || !OBD2HexParser.headeredReply(raw, command: request).incompleteHeaders.isEmpty
                },
                completion: { reply in
                    if case .text(let raw) = reply {
                        then(OBD2HexParser.headeredReply(raw, command: request))
                    } else {
                        then(HeaderedReply())
                    }
                }
            )
        }

        headersMayBeActive = true
        sendExpectingOK("ATH1") { accepted in
            guard accepted else {
                finish(nil)
                return
            }
            query("0101") { status in
                query("03") { stored in
                    query("07") { pending in
                        let statusPayloads = OBD2HexParser.payloadsByECU(in: status, request: "0101")
                        let ecus = OBD2HexParser.ecuReports(
                            stored: stored,
                            pending: pending,
                            extraHeaders: Set(statusPayloads.keys)
                        )
                        guard !ecus.isEmpty else {
                            finish(nil)
                            return
                        }
                        var report = DiagnosticReport()
                        report.monitorStatus = OBD2HexParser.enginePayload(in: statusPayloads)
                            .flatMap { OBD2HexParser.monitorStatus(in: [$0]) }
                        report.ecus = ecus
                        finish(report)
                    }
                }
            }
        }
    }

    private func disableHeaders(completion: @escaping () -> Void) {
        sendExpectingOK("ATH0") { accepted in
            if accepted {
                self.headersMayBeActive = false
                completion()
            } else {
                // Die Werkseinstellung schaltet die Köpfe sicher ab.
                self.resetAdapterSettings {
                    self.headersMayBeActive = false
                    completion()
                }
            }
        }
    }

    private func readWithoutHeaders(completion: @escaping (DiagnosticReport) -> Void) {
        let isCAN = (6...9).contains(protocolNumber)

        func query(_ request: String, then: @escaping ([[UInt8]]?) -> Void) {
            sendRequest(request, timeout: 5) { response in
                if case .data(let payloads) = response {
                    then(payloads)
                } else {
                    then(nil)
                }
            }
        }

        query("0101") { status in
            query("03") { stored in
                query("07") { pending in
                    var report = DiagnosticReport()
                    report.monitorStatus = status.flatMap(OBD2HexParser.monitorStatus)
                    report.ecus = [ECUReport(
                        header: "",
                        storedCodes: stored.map { OBD2HexParser.troubleCodes(in: $0, isCAN: isCAN) },
                        pendingCodes: pending.map { OBD2HexParser.troubleCodes(in: $0, isCAN: isCAN) }
                    )]
                    completion(report)
                }
            }
        }
    }

    private func readDistances(into report: DiagnosticReport, completion: @escaping (DiagnosticReport) -> Void) {
        var report = report

        func queryDistance(_ pid: UInt8, then: @escaping (Int?) -> Void) {
            guard supportedPIDs.contains(pid) else {
                then(nil)
                return
            }
            sendRequest(String(format: "01%02X", Int(pid)), timeout: 5) { response in
                if case .data(let payloads) = response {
                    then(OBD2HexParser.distanceKilometers(in: payloads))
                } else {
                    then(nil)
                }
            }
        }

        queryDistance(0x31) { sinceClear in
            report.distanceSinceClearKm = sinceClear
            queryDistance(0x21) { withLamp in
                report.distanceWithLampKm = withLamp
                completion(report)
            }
        }
    }

    // MARK: Zustand

    private func updateState(_ change: (inout OBD2AdapterState) -> Void) {
        let previous = state
        change(&state)
        if state != previous {
            stateContinuation.yield(state)
        }
    }

    /// Meldet das Ende gültiger Messwerte genau einmal.
    private func setPhase(_ phase: OBD2Phase) {
        let wasLive = state.phase == .live
        updateState {
            $0.phase = phase
            if phase != .live { $0.isBoostAtSensorLimit = false }
            if phase != .waitingForVehicle { $0.standbyVoltage = nil }
        }
        if wasLive, phase != .live {
            session?.continuation.yield(.disconnected(reason: nil))
        }
    }

    // MARK: Sitzung

    private func beginSession(_ newSession: Session) {
        dropPeripheral()
        session = newSession
        if targetID == nil {
            targetID = RememberedAdapter.load()?.id
        }
        clearVehicleState()
        setPhase(.connecting)
        connectToTarget()
    }

    private func endSession(_ id: UUID) {
        guard session?.id == id else { return }
        session = nil
        dropPeripheral()
        setPhase(.idle)
        clearVehicleState()
        updateState { $0.activeDeviceID = nil }
    }

    /// Beendet die Sitzung mit einer Fehlermeldung, ohne neue Verbindungsversuche.
    private func failSession(_ reason: L10n) {
        guard let session else { return }
        session.continuation.yield(.disconnected(reason: reason))
        session.continuation.finish()
        endSession(session.id)
    }

    private func dropPeripheral() {
        resetLink()
        if let peripheral {
            self.peripheral = nil
            central?.cancelPeripheralConnection(peripheral)
        }
    }

    /// Verwirft alles, was zur aktuellen Verbindung gehört.
    private func resetLink() {
        linkID += 1
        setupTimer?.cancel()
        setupTimer = nil
        commandTimer?.cancel()
        commandTimer = nil
        activeCommand = nil
        pendingCommands = []
        receiveBuffer = ""
        undiscoveredServices = 0
        channels = []
        channelIndex = 0
        channel = nil
        isAwaitingNotifications = false
        values = [:]
        failures = [:]
        lastRead = [:]
        pausedUntil = [:]
        supportedPIDs = []
        silence = 0
        protocolName = nil
        isProtocolRequested = false
        responseTimes = []
        speedSample = nil
        headersMayBeActive = false
        isExtendedAddressActive = false
        abortExtraScan()
        finishDiagnostics(.failure(.interrupted))
        finishFreezeFrame(.failure(.interrupted))
    }

    /// Nach einem Abbruch darf nichts vom vorigen Fahrzeug stehen bleiben.
    private func clearVehicleState() {
        aspiration = AspirationDetector()
        updateState {
            $0.clearDetection()
            $0.vin = nil
            $0.reportsDiesel = false
        }
    }

    private func forget(_ key: String) {
        values[key] = nil
        failures[key] = nil
        lastRead[key] = nil
        pausedUntil[key] = nil
    }

    /// Führt `action` später aus, sofern die Verbindung bis dahin bestehen bleibt.
    @discardableResult
    private func schedule(after delay: TimeInterval, _ action: @escaping () -> Void) -> DispatchWorkItem {
        let expectedLink = linkID
        let item = DispatchWorkItem { [weak self] in
            guard let self, self.linkID == expectedLink else { return }
            action()
        }
        queue.asyncAfter(deadline: .now() + delay, execute: item)
        return item
    }

    private func startSetupTimer() {
        setupTimer?.cancel()
        setupTimer = schedule(after: Self.setupTimeout) { self.restartLink() }
    }

    // MARK: Bluetooth

    private func ensureCentral() -> CBCentralManager {
        if let central { return central }
        let manager = CBCentralManager(
            delegate: self,
            queue: queue,
            // Damit iOS die App nach einem Speicherabbruch im Hintergrund fortsetzen kann.
            options: [CBCentralManagerOptionRestoreIdentifierKey: Self.restoreIdentifier]
        )
        central = manager
        return manager
    }

    private func scanIfPossible() {
        let central = ensureCentral()
        guard wantsScan, central.state == .poweredOn else { return }

        // Ohne Dienstfilter, weil viele Adapter ihre Dienste nicht ankündigen.
        central.scanForPeripherals(withServices: nil, options: nil)
        let keptIDs = [state.activeDeviceID, RememberedAdapter.load()?.id]
        updateState {
            $0.isScanning = true
            $0.devices.removeAll { !keptIDs.contains($0.id) }
        }
        scanTimer?.cancel()
        let timer = DispatchWorkItem { [weak self] in self?.endScan() }
        scanTimer = timer
        queue.asyncAfter(deadline: .now() + Self.scanDuration, execute: timer)
    }

    private func endScan() {
        wantsScan = false
        scanTimer?.cancel()
        scanTimer = nil
        if let central, central.state == .poweredOn, central.isScanning {
            central.stopScan()
        }
        updateState { $0.isScanning = false }
    }

    private func connectToTarget() {
        guard session != nil else { return }
        guard let targetID else {
            failSession(.noAdapterSelected)
            return
        }
        updateState { $0.activeDeviceID = targetID }

        let central = ensureCentral()
        guard central.state == .poweredOn, peripheral == nil else { return }

        guard let found = peripherals[targetID]
            ?? central.retrievePeripherals(withIdentifiers: [targetID]).first else {
            // iOS kennt das Gerät nicht mehr. Sobald die Suche es findet, wird verbunden.
            wantsScan = true
            scanIfPossible()
            return
        }
        peripherals[targetID] = found
        peripheral = found
        found.delegate = self
        // Der Verbindungswunsch läuft nicht ab und gilt auch im Hintergrund.
        central.connect(found, options: nil)
    }

    /// Trennt und verbindet neu. Der neue Versuch startet in `didDisconnectPeripheral`.
    private func restartLink() {
        resetLink()
        setPhase(.connecting)
        clearVehicleState()
        if let peripheral {
            central?.cancelPeripheralConnection(peripheral)
        }
    }

    // MARK: Serielle Schnittstelle finden

    private func collectChannels(of peripheral: CBPeripheral) {
        var known: [SerialChannel] = []
        var other: [SerialChannel] = []

        for service in peripheral.services ?? [] {
            let serviceID = KnownAdapters.normalized(service.uuid)
            guard !KnownAdapters.ignoredServices.contains(serviceID) else { continue }

            let characteristics = service.characteristics ?? []
            let readable = characteristics.filter {
                $0.properties.contains(.notify) || $0.properties.contains(.indicate)
            }
            var found: [SerialChannel] = []
            for notify in readable {
                for write in characteristics {
                    if write.properties.contains(.writeWithoutResponse) {
                        found.append(SerialChannel(write: write, notify: notify, writeType: .withoutResponse))
                    }
                    if write.properties.contains(.write) {
                        found.append(SerialChannel(write: write, notify: notify, writeType: .withResponse))
                    }
                }
            }
            func isPreferred(_ channel: SerialChannel) -> Bool {
                KnownAdapters.preferredWrites.contains(KnownAdapters.normalized(channel.write.uuid))
            }
            found = found.filter(isPreferred) + found.filter { !isPreferred($0) }

            if KnownAdapters.services.contains(serviceID) {
                known += found
            } else {
                other += found
            }
        }
        channels = Array((known + other).prefix(12))
        openChannel(0)
    }

    /// Probiert die möglichen Schnittstellen der Reihe nach durch.
    private func openChannel(_ index: Int) {
        guard let peripheral else { return }
        guard channels.indices.contains(index) else {
            if RememberedAdapter.load()?.id == peripheral.identifier {
                // Der Adapter hat schon funktioniert, vermutlich hängt er nur.
                setupTimer?.cancel()
                setupTimer = schedule(after: 3) { self.restartLink() }
            } else {
                failSession(.notELM327(deviceName(peripheral)))
            }
            return
        }

        let next = channels[index]
        channelIndex = index
        channel = next
        receiveBuffer = ""
        startSetupTimer()

        if next.notify.isNotifying {
            initializeAdapter()
        } else {
            isAwaitingNotifications = true
            peripheral.setNotifyValue(true, for: next.notify)
        }
    }

    private func deviceName(_ peripheral: CBPeripheral) -> String {
        state.devices.first { $0.id == peripheral.identifier }?.name ?? peripheral.name ?? "OBD2-Adapter"
    }

    // MARK: Befehlswarteschlange

    private func send(
        _ text: String,
        timeout: TimeInterval,
        accepts: @escaping (String) -> Bool,
        completion: @escaping (Reply) -> Void
    ) {
        pendingCommands.append(Command(text: text, timeout: timeout, accepts: accepts, completion: completion))
        sendNextCommand()
    }

    private func sendAdapterCommand(
        _ text: String,
        timeout: TimeInterval = OBD2BLEDataSource.liveTimeout,
        completion: @escaping (Reply) -> Void
    ) {
        send(
            text,
            timeout: timeout,
            accepts: {
                !OBD2HexParser.cleanedLines($0, command: text).isEmpty && !OBD2HexParser.containsVehicleData($0)
            },
            completion: completion
        )
    }

    /// `nil` bedeutet Zeitüberschreitung.
    private func sendRequest(
        _ request: String,
        timeout: TimeInterval = OBD2BLEDataSource.liveTimeout,
        completion: @escaping (OBD2Response?) -> Void
    ) {
        send(
            request,
            timeout: timeout,
            accepts: { OBD2HexParser.response($0, to: request) != .unrelated },
            completion: { reply in
                switch reply {
                case .text(let raw): completion(OBD2HexParser.response(raw, to: request))
                case .timeout: completion(nil)
                }
            }
        )
    }

    /// Sendet erst, wenn der vorige Befehl beantwortet oder abgelaufen ist.
    private func sendNextCommand() {
        guard activeCommand == nil, !pendingCommands.isEmpty, let peripheral, let channel else { return }

        let command = pendingCommands.removeFirst()
        activeCommand = command
        receiveBuffer = ""
        commandTimer = schedule(after: command.timeout) {
            guard self.activeCommand?.id == command.id else { return }
            self.finishCommand(.timeout)
        }

        commandStarted = ProcessInfo.processInfo.systemUptime
        record(command.text, isSent: true)
        let bytes = Data((command.text + "\r").utf8)
        let chunkSize = max(min(peripheral.maximumWriteValueLength(for: channel.writeType), 20), 1)
        for start in stride(from: 0, to: bytes.count, by: chunkSize) {
            let chunk = bytes.subdata(in: start..<min(start + chunkSize, bytes.count))
            peripheral.writeValue(chunk, for: channel.write, type: channel.writeType)
        }
    }

    private func finishCommand(_ reply: Reply) {
        guard let command = activeCommand else { return }
        commandTimer?.cancel()
        commandTimer = nil
        activeCommand = nil
        receiveBuffer = ""
        switch reply {
        case .text(let raw):
            let now = ProcessInfo.processInfo.systemUptime
            responseTimes.append((now, now - commandStarted))
            responseTimes.removeAll { now - $0.uptime > Self.statisticsWindow }
            record(Self.traceText(raw), isSent: false)
        case .timeout:
            record(tr(.timeout), isSent: false)
        }
        command.completion(reply)
        sendNextCommand()
    }

    /// Setzt die Bluetooth-Pakete zusammen, bis das Prompt-Zeichen `>` kommt.
    private func receive(_ data: Data) {
        receiveBuffer += String(decoding: data, as: UTF8.self)
        if receiveBuffer.count > Self.maximumBufferLength {
            receiveBuffer = String(receiveBuffer.suffix(Self.maximumBufferLength / 2))
        }
        while let prompt = receiveBuffer.firstIndex(of: ">") {
            let answer = String(receiveBuffer[..<prompt])
            receiveBuffer = String(receiveBuffer[receiveBuffer.index(after: prompt)...])
            // Verspätete Antworten früherer Befehle werden verworfen.
            if let command = activeCommand, command.accepts(answer) {
                finishCommand(.text(answer))
            }
        }
    }

    // MARK: Adapter einrichten

    private func initializeAdapter() {
        setupTimer?.cancel()
        setupTimer = nil
        setPhase(.preparingAdapter)

        sendAdapterCommand("ATZ", timeout: 4) { resetReply in
            // Manche Adapter schicken nach dem Neustart noch Text hinterher.
            self.schedule(after: 0.3) {
                self.sendAdapterCommand("ATE0") { echoReply in
                    if case .timeout = resetReply, case .timeout = echoReply {
                        self.openChannel(self.channelIndex + 1)
                    } else {
                        self.sendSetupCommands(["ATL0", "ATS0", "ATH0", "ATSP0"])
                    }
                }
            }
        }
    }

    /// Einzelne unbekannte Befehle sind unkritisch, der Parser gleicht sie aus.
    private func sendSetupCommands(_ commands: [String]) {
        guard let command = commands.first else {
            rememberAdapter()
            detectVehicle()
            return
        }
        sendAdapterCommand(command) { _ in
            self.sendSetupCommands(Array(commands.dropFirst()))
        }
    }

    private func rememberAdapter() {
        guard let peripheral else { return }
        RememberedAdapter(id: peripheral.identifier, name: deviceName(peripheral)).save()
    }

    // MARK: Fahrzeug erkennen

    private func detectVehicle() {
        setPhase(.detectingVehicle)
        attemptDetection { self.waitForVehicle() }
    }

    /// Fragt die Bitmasken ab. Ohne Antwort auf `0100` wird `failed` aufgerufen.
    private func attemptDetection(failed: @escaping () -> Void) {
        lastVehicleAttempt = ProcessInfo.processInfo.systemUptime
        sendRequest(OBD2HexParser.supportMaskRequest(base: 0x00), timeout: Self.protocolSearchTimeout) { response in
            guard case .data(let payloads) = response else {
                failed()
                return
            }
            let supported = OBD2HexParser.supportedPIDs(in: payloads, base: 0x00)
            self.setPhase(.detectingVehicle)
            self.readSupportMasks(Array(OBD2HexParser.supportMaskBases.dropFirst()), supported: supported)
        }
    }

    private func readSupportMasks(_ bases: [UInt8], supported: Set<UInt8>) {
        guard let base = bases.first else {
            checkAdapterVoltage(supported: supported)
            return
        }
        sendRequest(OBD2HexParser.supportMaskRequest(base: base), timeout: 5) { response in
            var result = supported
            if case .data(let payloads) = response {
                result.formUnion(OBD2HexParser.supportedPIDs(in: payloads, base: base))
            }
            self.readSupportMasks(Array(bases.dropFirst()), supported: result)
        }
    }

    private func checkAdapterVoltage(supported: Set<UInt8>) {
        sendAdapterCommand("ATRV") { reply in
            var hasVoltage = false
            if case .text(let raw) = reply {
                hasVoltage = OBD2HexParser.adapterVoltage(raw) != nil
            }
            self.supportedPIDs = supported
            self.hasAdapterVoltage = hasVoltage
            self.readProtocol()
        }
    }

    /// Das Protokoll entscheidet, ob Sonder-PIDs den CAN-Header umschalten dürfen.
    private func readProtocol() {
        sendAdapterCommand("ATDPN") { reply in
            self.protocolNumber = 6
            if case .text(let raw) = reply,
               let line = OBD2HexParser.cleanedLines(raw, command: "ATDPN").first,
               let digit = line.last?.hexDigitValue {
                self.protocolNumber = digit
            }
            self.readProtocolName { self.readVehicleIdentification() }
        }
    }

    /// Genau einmal je Verbindungsaufbau, nie im Live-Betrieb.
    private func readVehicleIdentification() {
        let request = OBD2HexParser.vinRequest
        send(
            request,
            timeout: 5,
            accepts: { OBD2HexParser.response($0, to: request) != .unrelated },
            completion: { reply in
                if case .text(let raw) = reply, let vin = OBD2HexParser.vehicleIdentificationNumber(raw) {
                    self.updateState { $0.vin = vin }
                    self.session?.continuation.yield(.vehicleIdentified(vin))
                }
                self.readEngineType()
            }
        )
    }

    /// Diesel-Bit aus PID 0101 als Vorschlag für den Extra-Scanner. Einmal je Verbindungsaufbau.
    private func readEngineType() {
        guard supportedPIDs.contains(0x01) else {
            startLiveData()
            return
        }
        sendRequest("0101") { response in
            if case .data(let payloads) = response {
                let isDiesel = OBD2HexParser.reportsDiesel(in: payloads)
                self.updateState { $0.reportsDiesel = isDiesel }
            }
            self.startLiveData()
        }
    }

    // MARK: Abfrageplan

    private func customPID(for metric: TelemetryMetric) -> CustomPIDDefinition? {
        configuration.activeCustomPIDs.first { $0.targetMetric == metric }
    }

    /// Die Standard-Abfrage zu einer Messgröße, `nil` wenn es keine gibt.
    private func standardPID(for metric: TelemetryMetric) -> StandardPID? {
        switch metric {
        case .boost: return .manifoldPressure
        // Abgaswerte nur über eine übernommene Sonder-PID, nie von selbst.
        case .oilPressure, .transmissionTemp, .dpfSootMass, .dpfLoadPercent, .dpfDiffPressure,
             .dpfTemp, .dpfRegenDistance, .dpfRegenTime, .dpfRegenActive,
             .exhaustGasTemp1, .exhaustGasTemp2: return nil
        case .oilTemp: return .oilTemperature
        case .coolantTemp: return .coolantTemperature
        case .rpm: return .engineRPM
        case .intakeTemp: return .intakeAirTemperature
        case .voltage: return .controlModuleVoltage
        case .speed: return .vehicleSpeed
        case .engineLoad: return .engineLoad
        case .railPressure: return .fuelRailPressure
        case .gear: return nil
        case .massAirFlow: return .massAirFlow
        case .throttlePosition: return .throttlePosition
        case .timingAdvance: return .timingAdvance
        case .ambientTemp: return .ambientAirTemperature
        case .shortFuelTrim: return .shortTermFuelTrim
        case .longFuelTrim: return .longTermFuelTrim
        case .runTime: return .runTimeSinceStart
        case .fuelLevel: return .fuelTankLevel
        case .catalystTemp: return .catalystTemperature
        case .moduleVoltage: return .controlModuleVoltage
        case .commandedLambda: return .commandedEquivalenceRatio
        case .fuelRate: return .engineFuelRate
        case .demandTorque: return .driverDemandTorque
        case .actualTorque: return .actualEngineTorque
        case .lambdaActual1:
            return isSupported(.lambdaBank1Voltage) ? .lambdaBank1Voltage : .lambdaBank1Current
        case .lambdaActual2:
            return isSupported(lambdaBank2PIDs.voltage) ? lambdaBank2PIDs.voltage : lambdaBank2PIDs.current
        case .knockRetard, .misfireCount: return nil
        }
    }

    /// Welche PIDs Bank 2 Sonde 1 meinen, hängt von der Zählweise der Sonden ab (`011D`).
    private var lambdaBank2PIDs: (voltage: StandardPID, current: StandardPID) {
        supportedPIDs.contains(0x1D)
            ? (.lambdaBank2FourBankVoltage, .lambdaBank2FourBankCurrent)
            : (.lambdaBank2Voltage, .lambdaBank2Current)
    }

    private func isSupported(_ pid: StandardPID) -> Bool {
        supportedPIDs.contains(pid.rawValue)
    }

    private func standardItem(for metric: TelemetryMetric) -> PollItem? {
        if metric == .voltage, hasAdapterVoltage { return .adapterVoltage }
        guard let pid = standardPID(for: metric), isSupported(pid) else { return nil }
        return .standard(pid)
    }

    /// Teilt die sichtbaren Werte in die drei Tempo-Gruppen ein.
    private func buildPlan() {
        isPlanOutdated = false
        fastItems = []
        mediumItems = []
        slowItems = []
        mediumIndex = 0

        let needed = configuration.neededMetrics
        // Der Umgebungsdruck steht vorn, damit schon der erste Ladedruck stimmt.
        if needed.contains(.boost), isSupported(.ambientPressure) {
            slowItems.append(.standard(.ambientPressure))
        }

        for metric in TelemetryMetric.allCases where needed.contains(metric) {
            var items: [PollItem] = []
            if let definition = customPID(for: metric) {
                if metric == .boost {
                    // Ohne Vorrang dient die Sonder-PID nur als Ersatz für fehlendes 010B.
                    if configuration.preferCustomBoostPID || !isSupported(.manifoldPressure) {
                        items.append(.custom(definition))
                    }
                    if let standard = standardItem(for: metric) { items.append(standard) }
                } else {
                    items.append(.custom(definition))
                }
            } else if let standard = standardItem(for: metric) {
                items.append(standard)
            }

            for item in items {
                // Sonder-PIDs sind träge. Ausnahme: Ladedruck und Drehzahl ohne Header-Umschaltung.
                if case .custom(let definition) = item,
                   (metric != .boost && metric != .rpm) || definition.normalizedCANHeader != nil {
                    slowItems.append(item)
                    continue
                }
                switch metric {
                case .boost, .rpm: fastItems.append(item)
                case .speed, .engineLoad, .railPressure, .intakeTemp: mediumItems.append(item)
                case .oilPressure, .oilTemp, .coolantTemp, .voltage, .transmissionTemp,
                     .gear, .massAirFlow, .throttlePosition, .timingAdvance, .ambientTemp,
                     .shortFuelTrim, .longFuelTrim, .runTime, .fuelLevel, .catalystTemp,
                     .moduleVoltage, .commandedLambda, .fuelRate, .demandTorque, .actualTorque,
                     .dpfSootMass, .dpfLoadPercent, .dpfDiffPressure, .dpfTemp, .dpfRegenDistance,
                     .dpfRegenTime, .dpfRegenActive, .exhaustGasTemp1, .exhaustGasTemp2,
                     .lambdaActual1, .lambdaActual2, .knockRetard, .misfireCount:
                    slowItems.append(item)
                }
            }
        }

        // Ohne einen Fahrzeugwert fiele eine ausgeschaltete Zündung nicht auf.
        if !hasVehicleItems, isSupported(.engineRPM) {
            slowItems.append(.standard(.engineRPM))
        }

        // 0142 kann doppelt gefragt sein (Batterie ohne ATRV und Steuergeräte-Spannung).
        var seen = Set(fastItems.map(\.key) + mediumItems.map(\.key))
        slowItems = slowItems.filter { seen.insert($0.key).inserted }

        // Werte, die nicht mehr abgefragt werden, dürfen nicht stehen bleiben.
        let planned = Set((fastItems + mediumItems + slowItems).map(\.key))
        for key in Array(values.keys) where !planned.contains(key) {
            forget(key)
        }
    }

    private func startLiveData() {
        values = [:]
        failures = [:]
        lastRead = [:]
        pausedUntil = [:]
        silence = 0
        speedSample = nil
        aspiration = AspirationDetector()
        buildPlan()

        // Der erste Durchlauf liest alle Werte, danach beginnt die Anzeige.
        poll(slowItems + mediumItems + fastItems) {
            self.publishSensors()
            self.setPhase(.live)
            self.session?.continuation.yield(.connected)
            self.publishSample()
            self.runCycle()
        }
    }

    private func publishSensors() {
        func status(_ metric: TelemetryMetric) -> OBD2SensorStatus {
            if metric == .gear {
                return OBD2SensorStatus(
                    name: .gearCalculated,
                    request: "010C ÷ 010D",
                    isSupported: isSupported(.engineRPM) && isSupported(.vehicleSpeed),
                    metric: metric
                )
            }
            if let definition = customPID(for: metric),
               metric != .boost || configuration.preferCustomBoostPID || !isSupported(.manifoldPressure) {
                return OBD2SensorStatus(
                    name: .metricTitle(metric),
                    request: definition.normalizedCommand,
                    // Noch nicht abgefragte Sonder-PIDs gelten erst nach einer Antwort als vorhanden.
                    isSupported: values[PollItem.custom(definition).key] != nil,
                    metric: metric
                )
            }
            if metric == .voltage, hasAdapterVoltage {
                return OBD2SensorStatus(name: .metricTitle(metric), request: "ATRV", isSupported: true, metric: metric)
            }
            guard let pid = standardPID(for: metric) else {
                return OBD2SensorStatus(name: .metricTitle(metric), request: "", isSupported: false, metric: metric)
            }
            return OBD2SensorStatus(name: .metricTitle(metric), request: pid.request, isSupported: isSupported(pid), metric: metric)
        }

        let ambient = OBD2SensorStatus(
            name: .ambientPressure,
            request: StandardPID.ambientPressure.request,
            isSupported: isSupported(.ambientPressure)
        )
        updateState { $0.sensors = TelemetryMetric.allCases.map(status) + [ambient] }
    }

    // MARK: Auf Zündung warten

    private func waitForVehicle() {
        setPhase(.waitingForVehicle)
        abortExtraScan()
        finishDiagnostics(.failure(.interrupted))
        finishFreezeFrame(.failure(.interrupted))
        values = [:]
        updateState { $0.isBoostAtSensorLimit = false }
        waitingSince = ProcessInfo.processInfo.systemUptime
        standbyTimeouts = 0
        checkStandby()
    }

    /// Die Spannungsabfrage beantwortet der Adapter selbst. Das Auto wird nach einer
    /// Minute nur noch selten angesprochen, damit die Steuergeräte einschlafen können.
    private func checkStandby() {
        sendAdapterCommand("ATRV") { reply in
            var voltage: Double?
            switch reply {
            case .timeout:
                self.standbyTimeouts += 1
                if self.standbyTimeouts >= 3 {
                    self.restartLink()
                    return
                }
            case .text(let raw):
                self.standbyTimeouts = 0
                voltage = OBD2HexParser.adapterVoltage(raw)
            }
            self.updateState { $0.standbyVoltage = voltage }

            let now = ProcessInfo.processInfo.systemUptime
            let isCharging = (voltage ?? 0) >= 13
            let interval: TimeInterval = isCharging || now - self.waitingSince < 60 ? 5 : 30
            let checkAgain = {
                _ = self.schedule(after: 5) { self.checkStandby() }
            }
            if now - self.lastVehicleAttempt >= interval {
                self.attemptDetection(failed: checkAgain)
            } else {
                checkAgain()
            }
        }
    }

    // MARK: Live-Betrieb

    private func interval(of item: PollItem) -> TimeInterval {
        switch item {
        case .custom(let definition):
            return definition.pollingIntervalSeconds
        case .standard(.massAirFlow), .standard(.throttlePosition),
             .standard(.timingAdvance), .standard(.ambientAirTemperature):
            return Self.bonusInterval
        case .standard(let pid) where Self.extraPIDs.contains(pid):
            return Self.bonusInterval
        case .standard, .adapterVoltage:
            return Self.slowInterval
        }
    }

    private func isPaused(_ item: PollItem, at now: TimeInterval) -> Bool {
        (pausedUntil[item.key] ?? 0) > now
    }

    /// Ladedruck und Drehzahl in jedem Durchlauf, dazu reihum ein mittlerer Wert
    /// und höchstens ein fälliger träger Wert.
    private func runCycle() {
        // Sicherheitsnetz: Im Live-Betrieb dürfen die Köpfe nie aktiv sein.
        if headersMayBeActive {
            disableHeaders { self.runCycle() }
            return
        }
        if diagnosticsCompletion != nil {
            runDiagnosticsJob { outcome in
                self.finishDiagnostics(.success(outcome))
                self.schedule(after: 0.05) { self.runCycle() }
            }
            return
        }
        if freezeFrameCompletion != nil {
            readFreezeFrameEntries { frame in
                self.finishFreezeFrame(.success(frame))
                self.schedule(after: 0.05) { self.runCycle() }
            }
            return
        }
        if scanStart != nil {
            // Keine nächste Runde: `finishExtraScan()` startet die Schleife wieder.
            isScanHolding = true
            isScanTimeoutActive = true
            let timeoutCommand = isScanThorough ? Self.thoroughScanTimeoutCommand : Self.scanTimeoutCommand
            sendAdapterCommand(timeoutCommand) { reply in
                // "?": Der Adapter kennt den Befehl nicht, dann gibt es nichts zurückzusetzen.
                if case .text(let raw) = reply,
                   OBD2HexParser.cleanedLines(raw, command: timeoutCommand).contains("?") {
                    self.isScanTimeoutActive = false
                }
                // Bricht die Verbindung vorher ab, gibt `abortExtraScan()` den Aufruf frei.
                let start = self.scanStart
                self.scanStart = nil
                start?.resume(returning: true)
            }
            return
        }
        if isProtocolRequested {
            isProtocolRequested = false
            readProtocolName { self.runCycle() }
            return
        }
        if isPlanOutdated {
            buildPlan()
            publishSensors()
        }
        let now = ProcessInfo.processInfo.systemUptime

        // Liefert die bevorzugte Lade-Sonder-PID, wird 010B nicht zusätzlich gefragt.
        let hasCustomBoost = (fastItems + slowItems).contains { item in
            if case .custom(let definition) = item, definition.targetMetric == .boost {
                return !isPaused(item, at: now) && values[item.key] != nil
            }
            return false
        }
        var items = fastItems.filter { item in
            if hasCustomBoost, case .standard(.manifoldPressure) = item { return false }
            return !isPaused(item, at: now)
        }

        let medium = mediumItems.filter { !isPaused($0, at: now) }
        if !medium.isEmpty {
            items.append(medium[mediumIndex % medium.count])
            mediumIndex = (mediumIndex + 1) % medium.count
        }

        // Der am längsten überfällige träge Wert ist an der Reihe.
        func overdue(_ item: PollItem) -> TimeInterval {
            now - (lastRead[item.key] ?? 0) - interval(of: item)
        }
        func isExtra(_ item: PollItem) -> Bool {
            if case .standard(let pid) = item { return Self.extraPIDs.contains(pid) }
            return false
        }
        let extraAllowed = now - lastExtraRead >= Self.extraSpacing
        if let next = slowItems
            .filter({ !isPaused($0, at: now) && overdue($0) >= 0 && (extraAllowed || !isExtra($0)) })
            .max(by: { overdue($0) < overdue($1) }) {
            items.append(next)
            if isExtra(next) { lastExtraRead = now }
        }

        if configuration.prioritizeSpeed, isSupported(.vehicleSpeed) {
            items = speedFirstItems(at: now)
        }

        let isIdle = items.isEmpty
        poll(items) {
            self.publishSample()
            // Lässt der Bluetooth-Queue Luft und bremst Adapter ohne schnelle Werte.
            let pause = isIdle ? 0.25 : (self.fastItems.isEmpty ? 0.1 : 0.01)
            self.schedule(after: max(pause, self.configuration.cyclePause)) { self.runCycle() }
        }
    }

    /// `010D` in jedem Durchlauf, dazwischen reihum der am längsten nicht gelesene Wert,
    /// damit Warnungen weiter funktionieren.
    private func speedFirstItems(at now: TimeInterval) -> [PollItem] {
        let speed = PollItem.standard(.vehicleSpeed)
        var items = [speed]
        if now - lastPriorityOther >= Self.priorityOtherSpacing {
            let others = (fastItems + mediumItems + slowItems).filter {
                $0.key != speed.key && !isPaused($0, at: now)
            }
            if let next = others.min(by: { (lastRead[$0.key] ?? 0) < (lastRead[$1.key] ?? 0) }) {
                items.append(next)
                lastPriorityOther = now
            }
        }
        return items
    }

    private func poll(_ items: [PollItem], completion: @escaping () -> Void) {
        guard silence < Self.vehicleSilenceLimit else {
            waitForVehicle()
            return
        }
        guard let item = items.first else {
            completion()
            return
        }
        read(item) {
            self.poll(Array(items.dropFirst()), completion: completion)
        }
    }

    private func read(_ item: PollItem, completion: @escaping () -> Void) {
        lastRead[item.key] = ProcessInfo.processInfo.systemUptime

        switch item {
        case .adapterVoltage:
            sendAdapterCommand("ATRV") { reply in
                switch reply {
                case .timeout:
                    self.silence += 2
                    self.store(nil, for: item)
                case .text(let raw):
                    // Der Adapter antwortet auch bei stummem Auto, das zählt nur ohne Fahrzeugwerte.
                    self.store(OBD2HexParser.adapterVoltage(raw), for: item)
                    if !self.hasVehicleItems { self.silence = 0 }
                }
                completion()
            }
        case .standard(let pid):
            sendRequest(pid.request) { response in
                var value: Double?
                switch response {
                case .data(let payloads):
                    value = OBD2HexParser.value(of: pid, in: payloads)
                    self.silence = 0
                case .rejected:
                    // Auch ein "Nein" des Steuergeräts beweist, dass das Auto wach ist.
                    self.silence = 0
                case nil:
                    self.silence += 2
                default:
                    self.silence += 1
                }
                if pid == .vehicleSpeed, let value {
                    self.speedSample = SpeedSample(kmh: value, uptime: ProcessInfo.processInfo.systemUptime)
                }
                self.store(value, for: item)
                completion()
            }
        case .custom(let definition):
            readCustom(definition, item: item, completion: completion)
        }
    }

    /// Fehler einer Sonder-PID zählen nur für diese PID, nie gegen die Verbindung.
    private func finishCustom(_ value: Double?, item: PollItem) {
        store(value, for: item)
        if value != nil {
            silence = 0
            pausedUntil[item.key] = nil
        } else if (failures[item.key] ?? 0) >= Self.customFailureLimit {
            values[item.key] = nil
            pausedUntil[item.key] = ProcessInfo.processInfo.systemUptime + Self.customPause
        }
    }

    private func requestCustom(_ definition: CustomPIDDefinition, completion: @escaping (Double?) -> Void) {
        sendRequest(definition.normalizedCommand) { response in
            guard case .data(let payloads) = response else {
                completion(nil)
                return
            }
            completion(payloads.lazy.compactMap { definition.decode($0) }.first)
        }
    }

    private func readCustom(_ definition: CustomPIDDefinition, item: PollItem, completion: @escaping () -> Void) {
        guard let header = definition.normalizedCANHeader else {
            requestCustom(definition) { value in
                self.finishCustom(value, item: item)
                completion()
            }
            return
        }
        // Header gibt es nur auf CAN-Bussen.
        guard (6...9).contains(protocolNumber) else {
            finishCustom(nil, item: item)
            completion()
            return
        }

        func restoreAndFinish(_ value: Double?) {
            restoreStandardHeader {
                self.finishCustom(value, item: item)
                completion()
            }
        }

        func setFilterAndRequest() {
            guard let responseHeader = definition.normalizedResponseHeader else {
                requestCustom(definition, completion: restoreAndFinish)
                return
            }
            sendExpectingOK("ATCRA" + responseHeader) { accepted in
                guard accepted else {
                    restoreAndFinish(nil)
                    return
                }
                self.requestCustom(definition, completion: restoreAndFinish)
            }
        }

        sendExpectingOK("ATSH" + header) { accepted in
            guard accepted else {
                restoreAndFinish(nil)
                return
            }
            guard let address = definition.normalizedExtendedAddress else {
                setFilterAndRequest()
                return
            }
            self.selectExtendedAddress(address) { accepted in
                if accepted {
                    setFilterAndRequest()
                } else {
                    restoreAndFinish(nil)
                }
            }
        }
    }

    private func sendExpectingOK(_ command: String, completion: @escaping (Bool) -> Void) {
        sendAdapterCommand(command) { reply in
            guard case .text(let raw) = reply else {
                completion(false)
                return
            }
            completion(OBD2HexParser.cleanedLines(raw, command: command).contains("OK"))
        }
    }

    /// Zurück zu normalem OBD2: Empfangsfilter aus, funktionaler Sende-Header.
    private func restoreStandardHeader(completion: @escaping () -> Void) {
        let header = protocolNumber == 7 || protocolNumber == 9 ? "ATSHDB33F1" : "ATSH7DF"

        func setHeader() {
            sendExpectingOK(header) { accepted in
                if accepted {
                    completion()
                } else {
                    self.resetAdapterSettings(completion: completion)
                }
            }
        }

        func clearFilter() {
            sendExpectingOK("ATCRA") { cleared in
                if cleared {
                    setHeader()
                    return
                }
                // Manche Nachbauten kennen `ATCRA` ohne Angabe nicht.
                self.sendExpectingOK("ATAR") { _ in setHeader() }
            }
        }

        guard isExtendedAddressActive else {
            clearFilter()
            return
        }
        // `ATCEA` ohne Angabe schaltet die erweiterte Adressierung wieder ab.
        sendExpectingOK("ATCEA") { accepted in
            if accepted {
                self.isExtendedAddressActive = false
                clearFilter()
            } else {
                self.resetAdapterSettings(completion: completion)
            }
        }
    }

    /// Letzter Ausweg ohne Verbindungsabbruch: Adapter auf Werkseinstellung.
    private func resetAdapterSettings(completion: @escaping () -> Void) {
        func run(_ commands: [String]) {
            guard let command = commands.first else {
                // `ATD` hat auch die erweiterte Adresse gelöscht.
                isExtendedAddressActive = false
                completion()
                return
            }
            sendAdapterCommand(command) { _ in run(Array(commands.dropFirst())) }
        }
        run(["ATD", "ATE0", "ATL0", "ATS0", "ATH0", "ATSP0"])
    }

    private var hasVehicleItems: Bool {
        (fastItems + mediumItems + slowItems).contains {
            if case .standard = $0 { return true }
            return false
        }
    }

    /// Kurze Aussetzer überbrückt der letzte Wert, danach gilt er als nicht verfügbar.
    private func store(_ value: Double?, for item: PollItem) {
        if let value {
            values[item.key] = value
            failures[item.key] = 0
        } else {
            let count = (failures[item.key] ?? 0) + 1
            failures[item.key] = count
            if count >= Self.itemFailureLimit {
                values[item.key] = nil
            }
        }
    }

    private func publishSample() {
        func standard(_ pid: StandardPID) -> Double? {
            values[pid.request]
        }
        let ambient = standard(.ambientPressure).map { $0 / 100 } ?? configuration.ambientFallbackBar
        var boost = standard(.manifoldPressure).map { BoostReading(manifoldKPa: $0, ambientBar: ambient) }

        var data = CarTelemetryData(
            timestamp: Date(),
            boostPressure: boost?.pressure,
            oilPressure: nil,
            oilTemperature: standard(.oilTemperature),
            coolantTemperature: standard(.coolantTemperature),
            engineRPM: standard(.engineRPM),
            intakeAirTemperature: standard(.intakeAirTemperature),
            batteryVoltage: values[PollItem.adapterVoltage.key] ?? standard(.controlModuleVoltage),
            speed: standard(.vehicleSpeed),
            engineLoad: standard(.engineLoad),
            railPressure: standard(.fuelRailPressure),
            massAirFlow: standard(.massAirFlow),
            throttlePosition: standard(.throttlePosition),
            timingAdvance: standard(.timingAdvance),
            ambientTemperature: standard(.ambientAirTemperature),
            shortFuelTrim: standard(.shortTermFuelTrim),
            longFuelTrim: standard(.longTermFuelTrim),
            runTime: standard(.runTimeSinceStart),
            fuelLevel: standard(.fuelTankLevel),
            catalystTemperature: standard(.catalystTemperature),
            moduleVoltage: standard(.controlModuleVoltage),
            commandedLambda: standard(.commandedEquivalenceRatio),
            fuelRate: standard(.engineFuelRate),
            demandTorque: standard(.driverDemandTorque),
            actualTorque: standard(.actualEngineTorque)
        )
        data.speedSample = speedSample
        data.lambdaActual1 = standard(.lambdaBank1Voltage) ?? standard(.lambdaBank1Current)
        data.lambdaActual2 = standard(lambdaBank2PIDs.voltage) ?? standard(lambdaBank2PIDs.current)
        for definition in configuration.activeCustomPIDs {
            guard let value = values[PollItem.custom(definition).key] else { continue }
            let metric = definition.targetMetric
            data[metric] = metric == .boost && definition.isAbsolutePressure ? value - ambient : value
            // Der Wert stammt nicht vom Standardsensor, dessen Anschlag zählt dann nicht.
            if metric == .boost { boost = nil }
        }

        if let pressure = data.boostPressure, let rpm = data.engineRPM {
            aspiration.add(boost: pressure, rpm: rpm)
        }
        let isAtLimit = boost?.isAtSensorLimit ?? false
        updateState {
            $0.isBoostAtSensorLimit = isAtLimit
            $0.hasReachedSensorLimit = $0.hasReachedSensorLimit || isAtLimit
            $0.isLikelyNaturallyAspirated = aspiration.isLikelyNaturallyAspirated
        }
        session?.continuation.yield(.sample(data))
    }
}

// MARK: - CBCentralManagerDelegate

extension OBD2BLEDataSource: CBCentralManagerDelegate {
    func centralManager(_ central: CBCentralManager, willRestoreState dict: [String: Any]) {
        let restored = dict[CBCentralManagerRestoredStatePeripheralsKey] as? [CBPeripheral] ?? []
        for peripheral in restored {
            peripherals[peripheral.identifier] = peripheral
        }
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        let problem: L10n?
        switch central.state {
        case .poweredOn: problem = nil
        case .poweredOff: problem = .bluetoothOff
        case .unauthorized:
            problem = .bluetoothDenied
        case .unsupported: problem = .bluetoothUnsupported
        case .resetting, .unknown: problem = .bluetoothResetting
        @unknown default: problem = .bluetoothUnavailable
        }
        updateState { $0.bluetoothProblem = problem }

        guard central.state == .poweredOn else {
            // Alle bisherigen Geräteobjekte sind jetzt ungültig.
            resetLink()
            peripheral = nil
            peripherals = [:]
            clearVehicleState()
            updateState { $0.isScanning = false }
            if session != nil { setPhase(.connecting) }
            return
        }

        // Wiederhergestellte Verbindungen, die niemand mehr braucht.
        for (id, restored) in peripherals where session == nil || id != targetID {
            if restored.state != .disconnected {
                central.cancelPeripheralConnection(restored)
            }
        }
        scanIfPossible()
        connectToTarget()
    }

    func centralManager(
        _ central: CBCentralManager,
        didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any],
        rssi RSSI: NSNumber
    ) {
        let advertisedName = advertisementData[CBAdvertisementDataLocalNameKey] as? String
        let name = [advertisedName, peripheral.name].compactMap { $0 }.first { !$0.isEmpty }
        let services = advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID] ?? []
        let isCompatible = KnownAdapters.matches(name: name, services: services)
        guard name != nil || isCompatible || peripheral.identifier == targetID else { return }

        peripherals[peripheral.identifier] = peripheral
        // 127 bedeutet: Signalstärke unbekannt.
        let signal = RSSI.intValue == 127 ? nil : RSSI.intValue

        updateState { state in
            if let index = state.devices.firstIndex(where: { $0.id == peripheral.identifier }) {
                state.devices[index].name = name ?? state.devices[index].name
                state.devices[index].signalStrength = signal ?? state.devices[index].signalStrength
                state.devices[index].isCompatible = state.devices[index].isCompatible || isCompatible
            } else {
                state.devices.append(OBD2Device(
                    id: peripheral.identifier,
                    name: name ?? tr(.unnamedAdapter),
                    signalStrength: signal,
                    isCompatible: isCompatible
                ))
            }
        }

        if session != nil, self.peripheral == nil, peripheral.identifier == targetID {
            connectToTarget()
        }
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        guard session != nil, peripheral.identifier == self.peripheral?.identifier else {
            central.cancelPeripheralConnection(peripheral)
            return
        }
        endScan()
        resetLink()
        setPhase(.preparingAdapter)
        startSetupTimer()
        // Alle Dienste, weil manche Adapter eigene UUIDs verwenden.
        peripheral.discoverServices(nil)
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        handleLostConnection(to: peripheral, retryDelay: 2)
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        handleLostConnection(to: peripheral, retryDelay: 0)
    }

    private func handleLostConnection(to lost: CBPeripheral, retryDelay: TimeInterval) {
        guard lost.identifier == peripheral?.identifier else { return }
        resetLink()
        peripheral = nil
        clearVehicleState()
        guard session != nil else { return }
        setPhase(.connecting)
        if retryDelay > 0 {
            schedule(after: retryDelay) { self.connectToTarget() }
        } else {
            connectToTarget()
        }
    }
}

// MARK: - CBPeripheralDelegate

extension OBD2BLEDataSource: CBPeripheralDelegate {
    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard peripheral.identifier == self.peripheral?.identifier else { return }
        let services = peripheral.services ?? []
        guard error == nil, !services.isEmpty else {
            openChannel(0)
            return
        }
        undiscoveredServices = services.count
        for service in services {
            peripheral.discoverCharacteristics(nil, for: service)
        }
    }

    func peripheral(
        _ peripheral: CBPeripheral,
        didDiscoverCharacteristicsFor service: CBService,
        error: Error?
    ) {
        guard peripheral.identifier == self.peripheral?.identifier, undiscoveredServices > 0 else { return }
        undiscoveredServices -= 1
        if undiscoveredServices == 0 {
            collectChannels(of: peripheral)
        }
    }

    func peripheral(
        _ peripheral: CBPeripheral,
        didUpdateNotificationStateFor characteristic: CBCharacteristic,
        error: Error?
    ) {
        guard isAwaitingNotifications, characteristic.uuid == channel?.notify.uuid else { return }
        isAwaitingNotifications = false
        if error == nil {
            initializeAdapter()
        } else {
            openChannel(channelIndex + 1)
        }
    }

    func peripheral(
        _ peripheral: CBPeripheral,
        didUpdateValueFor characteristic: CBCharacteristic,
        error: Error?
    ) {
        guard peripheral.identifier == self.peripheral?.identifier,
              characteristic.uuid == channel?.notify.uuid,
              error == nil, let data = characteristic.value else { return }
        receive(data)
    }
}
