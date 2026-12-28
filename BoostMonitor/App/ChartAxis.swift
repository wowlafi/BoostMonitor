import Foundation

/// Rechnen für die Zeitachse der gespeicherten Aufzeichnungen.
enum ChartAxisMath {
    /// Sekunden als "MM:SS".
    static func clock(_ seconds: Double) -> String {
        TelemetryMetric.durationText(max(seconds, 0))
    }

    /// Glatter Abstand der Beschriftungen, so dass höchstens rund fünf sichtbar sind.
    static func step(forVisible seconds: Double) -> Double {
        let steps: [Double] = [1, 2, 5, 10, 15, 30, 60, 120, 300, 600, 900, 1_800, 3_600]
        return steps.first { seconds / $0 <= 5 } ?? 3_600
    }

    /// Beschriftete Zeiten innerhalb der Datei, an vollen Schritten.
    static func ticks(in range: ClosedRange<Double>, step: Double) -> [Double] {
        guard step > 0 else { return [] }
        let first = (range.lowerBound / step).rounded(.up) * step
        return Array(stride(from: first, through: range.upperBound, by: step))
    }

    /// Linker Rand des sichtbaren Ausschnitts, ohne über die Datei hinauszulaufen.
    static func clampedStart(_ start: Double, length: Double, range: ClosedRange<Double>) -> Double {
        min(max(start, range.lowerBound), max(range.upperBound - length, range.lowerBound))
    }

    /// Mitte eines Schilds, so dass es ganz in der Breite bleibt.
    static func clampedCenter(_ x: Double, width: Double, container: Double) -> Double {
        min(max(x, width / 2), max(container - width / 2, width / 2))
    }

    /// Messwert mit sinnvoller Genauigkeit je Größe, mit Einheit.
    static func valueText(
        _ value: Double,
        metric: TelemetryMetric?,
        withUnit: Bool = true,
        language: AppLanguage = LanguageCenter.shared.language
    ) -> String {
        guard let metric else { return TelemetryMetric.format(value, digits: 2, language: language) }
        switch metric {
        case .gear:
            return TelemetryMetric.gearText(value)
        case .runTime:
            return TelemetryMetric.durationText(value)
        case .dpfRegenActive:
            return TelemetryMetric.switchText(value, language: language)
        case .rpm:
            // Ohne Tausenderpunkt, "3.450" läse sich wie eine Kommazahl.
            let text = String(format: "%.0f", value)
            return withUnit ? "\(text) \(L10n.rpmUnit.text(language))" : text
        default:
            let text = TelemetryMetric.format(value, digits: metric.spec.fractionDigits, language: language)
            return withUnit && !metric.unit.isEmpty ? "\(text) \(metric.unit)" : text
        }
    }
}
