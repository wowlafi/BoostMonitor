import AudioToolbox
import AVFoundation
import Foundation
import Observation
import UIKit

/// Ton-, Haptik- und Sprachhinweise. Die Schalter liegen in den normalen
/// UserDefaults der App und sind anfangs aus.
@MainActor
@Observable
final class AlertFeedbackManager {
    private static let warmUpKey = "alertWarmUpEnabled"
    private static let speechKey = "alertWarmUpSpeechEnabled"
    private static let criticalKey = "alertCriticalEnabled"
    private static let criticalCooldown: TimeInterval = 60
    /// So weit muss das Öl wieder abkühlen, bevor der Hinweis erneut kommen kann.
    private static let rearmDistance = 10.0

    var isWarmUpEnabled = UserDefaults.standard.bool(forKey: AlertFeedbackManager.warmUpKey) {
        didSet {
            UserDefaults.standard.set(isWarmUpEnabled, forKey: Self.warmUpKey)
            resetWarmUp()
            onSettingsChange?()
        }
    }

    var isSpeechEnabled = UserDefaults.standard.bool(forKey: AlertFeedbackManager.speechKey) {
        didSet { UserDefaults.standard.set(isSpeechEnabled, forKey: Self.speechKey) }
    }

    var isCriticalEnabled = UserDefaults.standard.bool(forKey: AlertFeedbackManager.criticalKey) {
        didSet {
            UserDefaults.standard.set(isCriticalEnabled, forKey: Self.criticalKey)
            onSettingsChange?()
        }
    }

    private(set) var errorMessage: String?

    @ObservationIgnored var onSettingsChange: (() -> Void)?
    /// Erst wer unter dem Ziel war, bekommt beim Erreichen den Hinweis.
    @ObservationIgnored private var isWarmUpArmed = false
    @ObservationIgnored private var hasAnnouncedWarmUp = false
    @ObservationIgnored private var lastCritical = Date.distantPast
    @ObservationIgnored private var player: AVAudioPlayer?
    @ObservationIgnored private let synthesizer = AVSpeechSynthesizer()
    @ObservationIgnored private var deactivationTask: Task<Void, Never>?

    /// Neuer Kaltstart- oder Verbindungszyklus.
    func resetWarmUp() {
        isWarmUpArmed = false
        hasAnnouncedWarmUp = false
    }

    func evaluate(_ data: CarTelemetryData, limits: VehicleLimits) {
        if isWarmUpEnabled, let target = limits.warmUpOilTempC, let oil = data.oilTemperature {
            evaluateWarmUp(oil: oil, target: target)
        }
        if isCriticalEnabled {
            evaluateCritical(data, limits: limits)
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
            playWarmUpHint()
        }
    }

    private func evaluateCritical(_ data: CarTelemetryData, limits: VehicleLimits) {
        func exceeds(_ value: Double?, _ limit: Double?) -> Bool {
            guard let value, let limit else { return false }
            return value >= limit
        }
        guard exceeds(data.oilTemperature, limits.oilTempCriticalC)
            || exceeds(data.coolantTemperature, limits.coolantTempCriticalC),
            Date().timeIntervalSince(lastCritical) >= Self.criticalCooldown else { return }
        lastCritical = Date()
        playCriticalWarning()
    }

    // MARK: Ausgabe

    func playWarmUpHint() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        play(ToneFactory.wave(notes: [(880, 0.16), (1_320, 0.22)], volume: 0.5))
        if isSpeechEnabled {
            let utterance = AVSpeechUtterance(string: "Öl warm")
            utterance.voice = AVSpeechSynthesisVoice(language: "de-DE")
            utterance.preUtteranceDelay = 0.5
            synthesizer.speak(utterance)
        }
    }

    func playCriticalWarning() {
        UINotificationFeedbackGenerator().notificationOccurred(.error)
        AudioServicesPlaySystemSound(kSystemSoundID_Vibrate)
        let beep: [(Double, Double)] = [(1_760, 0.18), (0, 0.08)]
        play(ToneFactory.wave(notes: beep + beep + beep + beep, volume: 0.95))
    }

    /// Andere Wiedergabe wird nur leiser und danach wieder normal.
    private func play(_ wave: Data) {
        deactivationTask?.cancel()
        errorMessage = nil
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default, options: [.duckOthers])
            try session.setActive(true)
            let newPlayer = try AVAudioPlayer(data: wave)
            player = newPlayer
            newPlayer.play()
        } catch {
            errorMessage = "Ton konnte nicht abgespielt werden: \(error.localizedDescription)"
        }
        deactivateWhenFinished()
    }

    /// Gibt die Audio-Session nach Ton und Ansage wieder frei, damit andere Musik
    /// ihre normale Lautstärke zurückbekommt. Es läuft nie eine Stille-Schleife.
    private func deactivateWhenFinished() {
        deactivationTask = Task { [weak self] in
            // Zweimal in Folge still, damit die Pause vor der Ansage nicht als Ende zählt.
            var idleChecks = 0
            while idleChecks < 2 {
                try? await Task.sleep(for: .milliseconds(300))
                guard !Task.isCancelled, let self else { return }
                let isBusy = self.player?.isPlaying == true || self.synthesizer.isSpeaking
                idleChecks = isBusy ? 0 : idleChecks + 1
            }
            self?.player = nil

            // iOS lehnt das Deaktivieren ab, solange die Sprachausgabe noch ausklingt.
            for _ in 0..<5 {
                guard !Task.isCancelled else { return }
                do {
                    try AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
                    return
                } catch {
                    try? await Task.sleep(for: .milliseconds(500))
                }
            }
        }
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
