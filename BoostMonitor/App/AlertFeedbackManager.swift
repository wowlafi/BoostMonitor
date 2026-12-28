import AudioToolbox
import AVFoundation
import Foundation
import Observation
import UIKit

/// Ton-, Haptik- und Sprachhinweise. Die Schalter liegen in den normalen
/// UserDefaults der App und sind anfangs aus.
///
/// Es gibt genau einen Ausgabekanal: Ein einziger Task arbeitet Töne und Ansagen
/// nacheinander ab, darum kann sich nie etwas überlagern.
@MainActor
@Observable
final class AlertFeedbackManager {
    /// Was gerade ausgegeben wird.
    enum Playback: Equatable, Sendable {
        case critical
        case warmUp
        case testHint
        case testWarning

        var isTest: Bool { self == .testHint || self == .testWarning }
    }

    private static let warmUpKey = "alertWarmUpEnabled"
    private static let speechKey = "alertWarmUpSpeechEnabled"
    private static let criticalKey = "alertCriticalEnabled"
    /// So weit muss das Öl wieder abkühlen, bevor der Hinweis erneut kommen kann.
    private static let rearmDistance = 10.0
    /// Rücksetz-Hysterese der kritischen Temperaturen in °C.
    private static let criticalHysteresis = 3.0
    /// Abstand zwischen den Starts zweier Alarm-Sequenzen.
    private static let repeatInterval: TimeInterval = 11
    /// Mindestpause nach einer Sequenz, in der Musik wieder normal läuft.
    private static let minimumPause: TimeInterval = 5
    /// Größen, die hörbar warnen, in der Reihenfolge der Ansage.
    private static let audibleMetrics: [TelemetryMetric] = [.coolantTemp, .oilTemp]

    var isWarmUpEnabled = UserDefaults.standard.bool(forKey: AlertFeedbackManager.warmUpKey) {
        didSet {
            UserDefaults.standard.set(isWarmUpEnabled, forKey: Self.warmUpKey)
            resetWarmUp()
            if !isWarmUpEnabled {
                if pending == .warmUp { pending = nil }
                if playing == .warmUp { stopPlayback() }
            }
            onSettingsChange?()
        }
    }

    var isSpeechEnabled = UserDefaults.standard.bool(forKey: AlertFeedbackManager.speechKey) {
        didSet { UserDefaults.standard.set(isSpeechEnabled, forKey: Self.speechKey) }
    }

    var isCriticalEnabled = UserDefaults.standard.bool(forKey: AlertFeedbackManager.criticalKey) {
        didSet {
            UserDefaults.standard.set(isCriticalEnabled, forKey: Self.criticalKey)
            if !isCriticalEnabled {
                clearCritical()
                if playing == .critical { stopPlayback() }
            }
            onSettingsChange?()
        }
    }

    private var errorNotice: L10n?
    var errorMessage: String? { errorNotice?.text }
    private(set) var playing: Playback?
    private(set) var activeCriticalMetrics: Set<TelemetryMetric> = []
    private(set) var acknowledgedCriticalMetrics: Set<TelemetryMetric> = []

    /// Kritische Größen, deren Ton noch nicht quittiert ist.
    var unacknowledgedCriticalMetrics: Set<TelemetryMetric> {
        activeCriticalMetrics.subtracting(acknowledgedCriticalMetrics)
    }

    @ObservationIgnored var onSettingsChange: (() -> Void)?
    /// Erst wer unter dem Ziel war, bekommt beim Erreichen den Hinweis.
    @ObservationIgnored private var isWarmUpArmed = false
    @ObservationIgnored private var hasAnnouncedWarmUp = false

    // Einzel-Kanal
    @ObservationIgnored private var worker: Task<Void, Never>?
    @ObservationIgnored private var pending: Playback?
    @ObservationIgnored private var nextCriticalDate = Date.distantPast
    /// Größen, die die letzte Sequenz bereits abgedeckt hat.
    @ObservationIgnored private var announced: Set<TelemetryMetric> = []
    @ObservationIgnored private var player: AVAudioPlayer?
    /// Entsteht erst bei der ersten Ansage, nicht schon beim App-Start.
    @ObservationIgnored private var synthesizer: AVSpeechSynthesizer?
    @ObservationIgnored private var speechObserver: SpeechObserver?
    @ObservationIgnored private var speakingID: ObjectIdentifier?
    @ObservationIgnored private var isSessionActive = false
    @ObservationIgnored private var deactivationTask: Task<Void, Never>?
    /// Zählt jede Aktivierung, damit eine verspätete Freigabe nichts verwechselt.
    @ObservationIgnored private var sessionGeneration = 0
    /// `setActive` blockiert, teils für Hunderte Millisekunden. Darum läuft es nie auf
    /// dem Hauptthread, und die Reihenfolge der Aufrufe bleibt erhalten.
    @ObservationIgnored private let sessionQueue = DispatchQueue(
        label: "BoostMonitor.AudioSession",
        qos: .userInitiated
    )

    init() {
        let observer = SpeechObserver { [weak self] id in
            Task { @MainActor [weak self] in
                self?.speechEnded(id)
            }
        }
        speechObserver = observer
    }

    // MARK: Steuerung

    /// Neuer Kaltstart- oder Verbindungszyklus.
    func resetWarmUp() {
        isWarmUpArmed = false
        hasAnnouncedWarmUp = false
    }

    /// Trennen, Stoppen, Profilwechsel: alles sofort still und Audio-Session frei.
    func stop() {
        pending = nil
        clearCritical()
        resetWarmUp()
        stopPlayback()
    }

    /// Quittiert nur die Größen, die in diesem Moment offen sind.
    func acknowledge() {
        let open = unacknowledgedCriticalMetrics
        guard !open.isEmpty else { return }
        acknowledgedCriticalMetrics.formUnion(open)
        Haptics.play(.success)
        announced = []
        nextCriticalDate = .distantPast
        if playing == .critical { stopPlayback() }
    }

    /// Test-Knopf: erneutes Tippen bricht ab, ein echter Alarm hat immer Vorrang.
    func toggleTest(_ test: Playback) {
        guard test.isTest, unacknowledgedCriticalMetrics.isEmpty, playing != .critical else { return }
        let isSameTest = playing == test || pending == test
        pending = nil
        stopPlayback()
        guard !isSameTest else { return }
        pending = test
        playing = test
        startWorker()
    }

    func evaluate(_ data: CarTelemetryData, limits: VehicleLimits) {
        if isCriticalEnabled {
            updateCritical(.coolantTemp, value: data.coolantTemperature, limit: limits.coolantTempCriticalC)
            updateCritical(.oilTemp, value: data.oilTemperature, limit: limits.oilTempCriticalC)
            if !unacknowledgedCriticalMetrics.isEmpty {
                // Ein laufender Test weicht dem echten Alarm.
                if playing?.isTest == true {
                    pending = nil
                    stopPlayback()
                }
                startWorker()
            }
        }
        if isWarmUpEnabled, let target = limits.warmUpOilTempC, let oil = data.oilTemperature {
            evaluateWarmUp(oil: oil, target: target)
        }
    }

    // MARK: Auswertung

    private func clearCritical() {
        activeCriticalMetrics = []
        acknowledgedCriticalMetrics = []
        announced = []
        nextCriticalDate = .distantPast
    }

    private func updateCritical(_ metric: TelemetryMetric, value: Double?, limit: Double?) {
        guard let value, let limit else {
            // Ohne Messwert kein Alarm, die Quittierung bleibt bestehen.
            if activeCriticalMetrics.contains(metric) { activeCriticalMetrics.remove(metric) }
            announced.remove(metric)
            return
        }
        if value >= limit {
            if !activeCriticalMetrics.contains(metric) { activeCriticalMetrics.insert(metric) }
        } else if value < limit - Self.criticalHysteresis {
            if activeCriticalMetrics.contains(metric) { activeCriticalMetrics.remove(metric) }
            if acknowledgedCriticalMetrics.contains(metric) { acknowledgedCriticalMetrics.remove(metric) }
            announced.remove(metric)
        }
    }

    private func evaluateWarmUp(oil: Double, target: Double) {
        if hasAnnouncedWarmUp {
            guard oil < target - Self.rearmDistance else { return }
            hasAnnouncedWarmUp = false
            isWarmUpArmed = true
        } else if oil < target {
            isWarmUpArmed = true
        } else if isWarmUpArmed {
            isWarmUpArmed = false
            hasAnnouncedWarmUp = true
            // Harmlose Hinweise werden bei aktivem Alarm verworfen.
            guard activeCriticalMetrics.isEmpty, pending == nil else { return }
            pending = .warmUp
            startWorker()
        }
    }

    // MARK: Einzel-Kanal

    private func startWorker() {
        guard worker == nil else { return }
        worker = Task { [weak self] in
            await self?.runQueue()
        }
    }

    private func runQueue() async {
        while !Task.isCancelled {
            let open = unacknowledgedCriticalMetrics
            if !open.isEmpty {
                if Date() >= nextCriticalDate || !open.isSubset(of: announced) {
                    await playCriticalSequence()
                } else {
                    // Pause zwischen zwei Sequenzen: Musik läuft wieder normal.
                    releaseSession()
                    await pause(milliseconds: 200)
                }
            } else if let request = pending {
                pending = nil
                await perform(request)
            } else {
                break
            }
        }
        // Nach einem Abbruch gehört der Kanal schon jemand anderem.
        guard !Task.isCancelled else { return }
        playing = nil
        releaseSession()
        worker = nil
    }

    private func playCriticalSequence() async {
        let start = Date()
        playing = .critical
        announced = unacknowledgedCriticalMetrics
        nextCriticalDate = start.addingTimeInterval(Self.repeatInterval)
        criticalHaptics()
        await playTone(Self.criticalWave)
        guard !Task.isCancelled else { return }
        if isSpeechEnabled {
            let open = unacknowledgedCriticalMetrics
            let names = Self.audibleMetrics.filter { open.contains($0) }.map(\.title)
            if !names.isEmpty {
                await speak(tr(.speakCritical(names)))
                guard !Task.isCancelled else { return }
            }
        }
        // Während der Sequenz hinzugekommene Werte sind damit ebenfalls abgedeckt.
        announced = unacknowledgedCriticalMetrics
        nextCriticalDate = max(
            start.addingTimeInterval(Self.repeatInterval),
            Date().addingTimeInterval(Self.minimumPause)
        )
        playing = nil
    }

    private func perform(_ request: Playback) async {
        switch request {
        case .critical:
            return
        case .warmUp:
            guard activeCriticalMetrics.isEmpty else { return }
            playing = .warmUp
            await playHint()
        case .testHint:
            playing = .testHint
            await playHint()
        case .testWarning:
            playing = .testWarning
            criticalHaptics()
            await playTone(Self.criticalWave)
            guard !Task.isCancelled else { return }
            if isSpeechEnabled {
                await speak(tr(.speakTest))
            }
        }
        guard !Task.isCancelled else { return }
        playing = nil
    }

    private func playHint() async {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        await playTone(Self.hintWave)
        guard !Task.isCancelled, isSpeechEnabled else { return }
        await speak(tr(.speakOilWarm))
    }

    private func criticalHaptics() {
        UINotificationFeedbackGenerator().notificationOccurred(.error)
        AudioServicesPlaySystemSound(kSystemSoundID_Vibrate)
    }

    /// Sechs kräftige Töne, rund 3,6 Sekunden. Wird nur einmal berechnet.
    private static let criticalWave: Data = {
        let beep: [(Double, Double)] = [(1_760, 0.38), (0, 0.22)]
        return ToneFactory.wave(notes: Array(repeating: beep, count: 6).flatMap { $0 }, volume: 0.95)
    }()

    private static let hintWave: Data = ToneFactory.wave(notes: [(880, 0.16), (1_320, 0.22)], volume: 0.5)

    /// Wartet, bis der Ton vollständig abgespielt ist.
    private func playTone(_ wave: Data) async {
        guard await activateSession(), !Task.isCancelled else { return }
        do {
            let newPlayer = try AVAudioPlayer(data: wave)
            player = newPlayer
            newPlayer.play()
        } catch {
            errorNotice = .soundFailed(error.localizedDescription)
            return
        }
        for _ in 0..<100 {
            await pause(milliseconds: 100)
            if Task.isCancelled || player?.isPlaying != true { break }
        }
    }

    /// Wartet auf die Rückmeldung des `AVSpeechSynthesizerDelegate`.
    private func speak(_ text: String) async {
        guard await activateSession(), !Task.isCancelled else { return }
        let synthesizer = self.synthesizer ?? makeSynthesizer()
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: LanguageCenter.shared.language.speechCode)
        utterance.preUtteranceDelay = 0.2
        let id = ObjectIdentifier(utterance)
        speakingID = id
        synthesizer.speak(utterance)
        // Obergrenze, falls iOS die Rückmeldung einmal nicht liefert.
        for _ in 0..<150 {
            await pause(milliseconds: 100)
            if Task.isCancelled || speakingID != id { break }
        }
    }

    private func makeSynthesizer() -> AVSpeechSynthesizer {
        let created = AVSpeechSynthesizer()
        created.delegate = speechObserver
        synthesizer = created
        return created
    }

    private func speechEnded(_ id: ObjectIdentifier) {
        if speakingID == id { speakingID = nil }
    }

    private func pause(milliseconds: Int) async {
        // Ein Abbruch beendet die Wartezeit sofort, die Aufrufer prüfen `isCancelled`.
        try? await Task.sleep(for: .milliseconds(milliseconds))
    }

    private func stopPlayback() {
        worker?.cancel()
        worker = nil
        player?.stop()
        player = nil
        speakingID = nil
        synthesizer?.stopSpeaking(at: .immediate)
        playing = nil
        releaseSession()
        if pending != nil { startWorker() }
    }

    // MARK: Audio-Session

    /// Andere Wiedergabe wird nur leiser und danach wieder normal. Aktiviert wird
    /// ausschließlich unmittelbar vor einem Warnton oder einer Ansage.
    private func activateSession() async -> Bool {
        deactivationTask?.cancel()
        deactivationTask = nil
        sessionGeneration += 1
        isSessionActive = true
        let failure: String? = await withCheckedContinuation { continuation in
            sessionQueue.async {
                do {
                    let session = AVAudioSession.sharedInstance()
                    try session.setCategory(.playback, mode: .default, options: [.duckOthers])
                    try session.setActive(true)
                    continuation.resume(returning: nil)
                } catch {
                    continuation.resume(returning: error.localizedDescription)
                }
            }
        }
        if let failure {
            errorNotice = .soundFailed(failure)
            releaseSession()
            return false
        }
        errorNotice = nil
        return true
    }

    private func deactivateSession() async -> Bool {
        await withCheckedContinuation { continuation in
            sessionQueue.async {
                do {
                    try AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
                    continuation.resume(returning: true)
                } catch {
                    continuation.resume(returning: false)
                }
            }
        }
    }

    /// Gibt die Audio-Session frei, damit Musik und Siri wieder normal laufen. Es läuft
    /// nie eine Stille-Schleife. Lehnt iOS ab (die Sprachausgabe klingt noch aus),
    /// wird weiter versucht, bis die Session wirklich frei ist.
    private func releaseSession() {
        guard isSessionActive, deactivationTask == nil else { return }
        let generation = sessionGeneration
        deactivationTask = Task { [weak self] in
            for attempt in 0..<60 {
                guard !Task.isCancelled, let self else { return }
                if await self.deactivateSession() {
                    if self.sessionGeneration == generation { self.isSessionActive = false }
                    break
                }
                try? await Task.sleep(for: .milliseconds(attempt < 8 ? 400 : 2_000))
            }
            guard !Task.isCancelled else { return }
            self?.deactivationTask = nil
        }
    }
}

/// Meldet das Ende einer Ansage. Hält selbst keinen veränderlichen Zustand.
private final class SpeechObserver: NSObject, AVSpeechSynthesizerDelegate, @unchecked Sendable {
    private let onEnd: @Sendable (ObjectIdentifier) -> Void

    init(onEnd: @escaping @Sendable (ObjectIdentifier) -> Void) {
        self.onEnd = onEnd
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        onEnd(ObjectIdentifier(utterance))
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        onEnd(ObjectIdentifier(utterance))
    }
}

/// Erzeugt kurze Sinustöne als WAV im Speicher, ohne Audiodateien im Projekt.
private enum ToneFactory {
    private static let sampleRate = 44_100

    /// Jede Note: Frequenz in Hz (0 = Pause) und Dauer in Sekunden.
    static func wave(notes: [(Double, Double)], volume: Double) -> Data {
        var samples: [Int16] = []
        for (frequency, duration) in notes {
            let count = Int(duration * Double(sampleRate))
            let fade = sampleRate / 200
            for index in 0..<count {
                // Kurzes Ein- und Ausblenden verhindert Knacken.
                let envelope = min(1, Double(min(index, count - index)) / Double(fade))
                let phase = 2 * Double.pi * frequency * Double(index) / Double(sampleRate)
                samples.append(Int16(sin(phase) * envelope * volume * Double(Int16.max)))
            }
        }

        let dataSize = samples.count * 2
        var result = Data()
        func append(_ text: String) { result.append(contentsOf: text.utf8) }
        func append32(_ value: Int) {
            withUnsafeBytes(of: UInt32(value).littleEndian) { result.append(contentsOf: $0) }
        }
        func append16(_ value: Int) {
            withUnsafeBytes(of: UInt16(value).littleEndian) { result.append(contentsOf: $0) }
        }
        append("RIFF")
        append32(36 + dataSize)
        append("WAVEfmt ")
        append32(16)
        append16(1)
        append16(1)
        append32(sampleRate)
        append32(sampleRate * 2)
        append16(2)
        append16(16)
        append("data")
        append32(dataSize)
        for sample in samples {
            withUnsafeBytes(of: sample.littleEndian) { result.append(contentsOf: $0) }
        }
        return result
    }
}
