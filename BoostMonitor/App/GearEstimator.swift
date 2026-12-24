import Foundation

/// Bestimmt den Gang aus Drehzahl und Geschwindigkeit, ohne zusätzliche OBD2-Abfrage.
///
/// Ein neuer Gang gilt erst, wenn er kurz stabil bleibt. Passt das Verhältnis zu
/// keinem Gang (Kupplung getreten, Schaltvorgang), wird der letzte Gang kurz gehalten.
struct GearEstimator: Sendable {
    /// Ergebnis für den Leerlauf beziehungsweise Stillstand.
    static let neutral = 0.0
    static let minimumSpeed = 5.0
    static let minimumRPM = 600.0
    private static let confirmation: TimeInterval = 0.35
    private static let holdTime: TimeInterval = 1.0

    private var current: Int?
    private var candidate: Int?
    private var candidateSince = Date.distantPast
    private var lastMatch = Date.distantPast

    mutating func reset() {
        current = nil
        candidate = nil
    }

    /// Gang mit der kleinsten relativen Abweichung innerhalb der Toleranz.
    static func matchingGear(ratio: Double, ratios: [Int: Double], tolerancePercent: Double) -> Int? {
        let deviations = ratios.compactMap { gear, target -> (gear: Int, deviation: Double)? in
            guard target > 0 else { return nil }
            let deviation = abs(ratio - target) / target
            return deviation <= tolerancePercent / 100 ? (gear, deviation) : nil
        }
        return deviations.min { $0.deviation < $1.deviation }?.gear
    }

    /// `nil` = unbekannt (Anzeige "—"), 0 = Leerlauf (Anzeige "N").
    mutating func update(
        rpm: Double?,
        speed: Double?,
        ratios: [Int: Double],
        tolerancePercent: Double,
        at now: Date
    ) -> Double? {
        guard !ratios.isEmpty, let rpm, let speed else {
            reset()
            return nil
        }
        guard speed >= Self.minimumSpeed, rpm >= Self.minimumRPM else {
            reset()
            return Self.neutral
        }

        guard let match = Self.matchingGear(ratio: rpm / speed, ratios: ratios, tolerancePercent: tolerancePercent) else {
            candidate = nil
            if now.timeIntervalSince(lastMatch) > Self.holdTime {
                current = nil
            }
            return current.map(Double.init)
        }

        if match == current {
            candidate = nil
            lastMatch = now
        } else if match != candidate {
            candidate = match
            candidateSince = now
        } else if now.timeIntervalSince(candidateSince) >= Self.confirmation {
            current = match
            candidate = nil
            lastMatch = now
        }
        return current.map(Double.init)
    }
}
