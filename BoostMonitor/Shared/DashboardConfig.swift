import Foundation

// MARK: - Messgrößen

/// Physikalische Art einer Messgröße. Sie bestimmt die Einheitenumrechnung.
enum MetricKind: Sendable {
    /// Basiseinheit bar, wahlweise psi.
    case pressure
    /// Basiseinheit °C, wahlweise °F.
    case temperature
    /// Wird nicht umgerechnet.
    case plain
}

/// Skala eines Instruments in der angezeigten Einheit.
struct MetricScale: Hashable, Sendable {
    let minimum: Double
    let maximum: Double
    let majorStep: Double
    let minorDivisions: Int

    init(_ minimum: Double, _ maximum: Double, step: Double, minor: Int) {
        self.minimum = minimum
        self.maximum = maximum
        majorStep = step
        minorDivisions = minor
    }

    func fraction(_ value: Double) -> Double {
        min(max((value - minimum) / (maximum - minimum), 0), 1)
    }
}

/// Alle festen Eigenschaften einer Messgröße an einer Stelle.
struct MetricSpec: Sendable {
    let title: String
    let shortLabel: String
    let symbolName: String
    /// Standard-Einheit (Basiseinheit der Messwerte).
    let unit: String
    let kind: MetricKind
    /// Nachkommastellen in der Basiseinheit.
    let fractionDigits: Int
    /// Skala in der Basiseinheit.
    let scale: MetricScale
    /// Skala in psi bzw. °F. `nil` bei Größen ohne Umrechnung.
    let alternateScale: MetricScale?
    /// Fenstergröße des gleitenden Mittelwerts.
    let smoothingWindow: Int
}

/// Alle Messgrößen, die BoostMonitor kennt.
///
/// Neuer Sensor: hier einen Fall mit seinem `spec` ergänzen und den Messwert in
/// `CarTelemetryData` und `CarTelemetryAttributes.ContentState` hinzufügen.
/// Dashboard, Verlauf und Einstellungen übernehmen ihn automatisch.
enum TelemetryMetric: String, CaseIterable, Codable, Hashable, Identifiable, Sendable {
    case boost
    case oilPressure
    case oilTemp
    case coolantTemp
    case rpm
    case intakeTemp
    case voltage

    var id: String { rawValue }

    var spec: MetricSpec {
        switch self {
        case .boost:
            return MetricSpec(
                title: "Ladedruck", shortLabel: "LADE", symbolName: "gauge.with.needle",
                unit: "bar", kind: .pressure, fractionDigits: 2,
                scale: MetricScale(-1, 2, step: 0.5, minor: 5),
                alternateScale: MetricScale(-15, 30, step: 5, minor: 5),
                smoothingWindow: 4
            )
        case .oilPressure:
            return MetricSpec(
                title: "Öldruck", shortLabel: "ÖLDR.", symbolName: "drop.fill",
                unit: "bar", kind: .pressure, fractionDigits: 1,
                scale: MetricScale(0, 7, step: 1, minor: 5),
                alternateScale: MetricScale(0, 100, step: 20, minor: 4),
                smoothingWindow: 4
            )
        case .oilTemp:
            return MetricSpec(
                title: "Öltemperatur", shortLabel: "ÖLT.", symbolName: "thermometer.medium",
                unit: "°C", kind: .temperature, fractionDigits: 0,
                scale: MetricScale(40, 160, step: 20, minor: 4),
                alternateScale: MetricScale(100, 320, step: 40, minor: 4),
                smoothingWindow: 12
            )
        case .coolantTemp:
            return MetricSpec(
                title: "Wassertemperatur", shortLabel: "H₂O", symbolName: "thermometer.and.liquid.waves",
                unit: "°C", kind: .temperature, fractionDigits: 0,
                scale: MetricScale(40, 130, step: 15, minor: 3),
                alternateScale: MetricScale(100, 280, step: 30, minor: 3),
                smoothingWindow: 12
            )
        case .rpm:
            return MetricSpec(
                title: "Drehzahl", shortLabel: "DREHZ.", symbolName: "speedometer",
                unit: "rpm", kind: .plain, fractionDigits: 0,
                scale: MetricScale(0, 8_000, step: 1_000, minor: 5),
                alternateScale: nil,
                smoothingWindow: 4
            )
        case .intakeTemp:
            return MetricSpec(
                title: "Ansaugluft", shortLabel: "LUFT", symbolName: "wind",
                unit: "°C", kind: .temperature, fractionDigits: 0,
                scale: MetricScale(0, 80, step: 20, minor: 4),
                alternateScale: MetricScale(20, 180, step: 40, minor: 4),
                smoothingWindow: 12
            )
        case .voltage:
            return MetricSpec(
                title: "Batterie", shortLabel: "BATT.", symbolName: "minus.plus.batteryblock.fill",
                unit: "V", kind: .plain, fractionDigits: 1,
                scale: MetricScale(10, 16, step: 1, minor: 5),
                alternateScale: nil,
                smoothingWindow: 8
            )
        }
    }

    var title: String { spec.title }
    var shortLabel: String { spec.shortLabel }
    var symbolName: String { spec.symbolName }
    var unit: String { spec.unit }
    var fractionDigits: Int { spec.fractionDigits }
    /// Wertebereich in der Basiseinheit.
    var valueRange: ClosedRange<Double> { spec.scale.minimum...spec.scale.maximum }

    /// Zahlenwert ohne Einheit, zum Beispiel "1,25".
    func formattedValue(_ value: Double) -> String {
        Self.format(value, digits: fractionDigits)
    }

    /// Zahlenwert mit Einheit, zum Beispiel "1,25 bar".
    func formatted(_ value: Double) -> String {
        "\(formattedValue(value)) \(unit)"
    }

    /// Deutsche Zahlendarstellung mit fester Anzahl Nachkommastellen.
    static func format(_ value: Double, digits: Int) -> String {
        let scale = pow(10.0, Double(digits))
        let rounded = (value * scale).rounded() / scale
        // Verhindert die Anzeige "-0,00" bei Werten knapp unter null.
        let cleaned = rounded == 0 ? 0 : rounded
        return String(
            format: "%.\(digits)f",
            locale: Locale(identifier: "de_DE"),
            cleaned
        )
    }
}

// MARK: - Layout-Optionen

enum DashboardLayoutPreset: String, CaseIterable, Codable, Hashable, Identifiable, Sendable {
    case classic
    case singleFocus
    case digitalGrid
    case compactList

    var id: String { rawValue }

    var title: String {
        switch self {
        case .classic: return "Klassisch (2 Instrumente)"
        case .singleFocus: return "Ein großes Instrument"
        case .digitalGrid: return "Digital-Raster"
        case .compactList: return "Kompakte Liste"
        }
    }
}

/// Größe, an die die LED-Leiste gekoppelt ist.
enum ShiftLightSource: String, CaseIterable, Codable, Hashable, Identifiable, Sendable {
    // Die Rohwerte entsprechen den in Phase 3 gespeicherten Werten.
    case engineRPM
    case boostPressure

    var id: String { rawValue }

    var title: String {
        switch self {
        case .engineRPM: return "Drehzahl"
        case .boostPressure: return "Ladedruck"
        }
    }
}

// MARK: - Dashboard-Konfiguration

/// Design und Layout. Wird als JSON in den normalen UserDefaults gespeichert.
struct DashboardConfig: Codable, Hashable, Sendable {
    static let carPlayMetricLimits: ClosedRange<Int> = 2...4
    static let shiftPointRange: ClosedRange<Double> = 3_000...8_000

    // Design
    var accentTheme: AccentTheme = .gtRed
    var fontStyle: DisplayFontStyle = .modernRounded
    var fontWeight: FontWeightPreset = .heavy
    var textScale: TextScalePreset = .normal
    var cardStyle: CardSurfaceStyle = .oledFlat
    var gaugeStyle: GaugeVisualStyle = .analogNeedle

    // Layout
    var layout: DashboardLayoutPreset = .classic
    private(set) var metricOrder: [TelemetryMetric] = TelemetryMetric.allCases
    /// Gespeichert werden die ausgeblendeten Werte, damit neue Sensoren sofort sichtbar sind.
    private(set) var hiddenMetrics: Set<TelemetryMetric> = []
    private(set) var primaryMetric: TelemetryMetric = .boost
    private(set) var secondaryMetric: TelemetryMetric = .oilPressure
    private(set) var chartMetrics: Set<TelemetryMetric> = [.boost, .oilTemp]

    // Extras
    var showShiftLight = true
    var shiftLightSource: ShiftLightSource = .engineRPM
    var shiftPointRPM: Double = 6_200
    var showWarmUpBadge = true
    var showPeaks = true

    // CarPlay-Kachel
    var carPlayLayout: TileLayout = .grid4
    private(set) var carPlayMetrics: [TelemetryMetric] = [.boost, .oilPressure, .oilTemp, .coolantTemp]

    init() {}

    var typography: Typography {
        Typography(style: fontStyle, weight: fontWeight, scale: textScale)
    }

    // MARK: Sichtbarkeit und Reihenfolge

    /// Aktive Werte in der gewählten Reihenfolge, immer mindestens einer.
    var visibleMetrics: [TelemetryMetric] {
        metricOrder.filter { !hiddenMetrics.contains($0) }
    }

    func isVisible(_ metric: TelemetryMetric) -> Bool {
        !hiddenMetrics.contains(metric)
    }

    /// Blendet einen Wert ein oder aus. Der letzte aktive Wert bleibt immer sichtbar.
    mutating func setVisible(_ visible: Bool, for metric: TelemetryMetric) {
        if visible {
            hiddenMetrics.remove(metric)
        } else if visibleMetrics.count > 1 {
            hiddenMetrics.insert(metric)
        }
    }

    /// Verschiebt einen Wert um `offset` Plätze (-1 = nach oben, 1 = nach unten).
    mutating func move(_ metric: TelemetryMetric, by offset: Int) {
        guard let index = metricOrder.firstIndex(of: metric) else { return }
        let target = index + offset
        guard metricOrder.indices.contains(target) else { return }
        metricOrder.swapAt(index, target)
    }

    // MARK: Instrumenten-Slots

    /// Wert im großen Instrument 1. Ist der Wunschwert ausgeblendet, rückt der erste aktive nach.
    var slot1: TelemetryMetric {
        let visible = visibleMetrics
        return visible.contains(primaryMetric) ? primaryMetric : (visible.first ?? primaryMetric)
    }

    /// Wert im großen Instrument 2, `nil` wenn nur ein Wert aktiv ist.
    var slot2: TelemetryMetric? {
        let first = slot1
        let visible = visibleMetrics
        if secondaryMetric != first, visible.contains(secondaryMetric) {
            return secondaryMetric
        }
        return visible.first { $0 != first }
    }

    mutating func setSlot1(_ metric: TelemetryMetric) {
        if metric == slot2 {
            secondaryMetric = slot1
        }
        primaryMetric = metric
    }

    mutating func setSlot2(_ metric: TelemetryMetric) {
        if metric == slot1, let previous = slot2 {
            primaryMetric = previous
        }
        secondaryMetric = metric
    }

    // MARK: Verlauf

    /// Werte, die im Verlauf gezeichnet werden: ausgewählt und sichtbar, mindestens einer.
    var visibleChartMetrics: [TelemetryMetric] {
        let visible = visibleMetrics
        let selected = visible.filter { chartMetrics.contains($0) }
        return selected.isEmpty ? Array(visible.prefix(1)) : selected
    }

    mutating func toggleChartMetric(_ metric: TelemetryMetric) {
        var selected = Set(visibleChartMetrics)
        if selected.contains(metric) {
            guard selected.count > 1 else { return }
            selected.remove(metric)
        } else {
            selected.insert(metric)
        }
        chartMetrics = selected
    }

    // MARK: CarPlay

    /// Fügt einen Wert zur Kachel hinzu oder entfernt ihn, immer 2 bis 4 Werte.
    mutating func toggleCarPlayMetric(_ metric: TelemetryMetric) {
        if let index = carPlayMetrics.firstIndex(of: metric) {
            guard carPlayMetrics.count > Self.carPlayMetricLimits.lowerBound else { return }
            carPlayMetrics.remove(at: index)
        } else if carPlayMetrics.count < Self.carPlayMetricLimits.upperBound {
            carPlayMetrics.append(metric)
        }
    }

    /// Bereinigt eine Auswahl: keine Doppelten, 2 bis 4 Einträge.
    static func normalizedCarPlayMetrics(_ metrics: [TelemetryMetric]) -> [TelemetryMetric] {
        var result: [TelemetryMetric] = []
        for metric in metrics where !result.contains(metric) {
            result.append(metric)
        }
        for metric in TelemetryMetric.allCases
        where result.count < carPlayMetricLimits.lowerBound && !result.contains(metric) {
            result.append(metric)
        }
        return Array(result.prefix(carPlayMetricLimits.upperBound))
    }

    // MARK: Laden

    private enum CodingKeys: String, CodingKey {
        case accentTheme, fontStyle, fontWeight, textScale, cardStyle, gaugeStyle
        case layout, metricOrder, hiddenMetrics, primaryMetric, secondaryMetric, chartMetrics
        case showShiftLight, shiftLightSource, shiftPointRPM, showWarmUpBadge, showPeaks
        case carPlayLayout, carPlayMetrics
    }

    /// Fehlende oder unbekannte Einträge fallen einzeln auf den Standard zurück,
    /// damit ein Update der App nie die ganze Konfiguration verwirft.
    init(from decoder: any Decoder) throws {
        self.init()
        let container = try decoder.container(keyedBy: CodingKeys.self)

        func read<T: Decodable>(_ key: CodingKeys, or fallback: T) -> T {
            (try? container.decode(T.self, forKey: key)) ?? fallback
        }
        func readMetrics(_ key: CodingKeys) -> [TelemetryMetric]? {
            (try? container.decode([String].self, forKey: key))?
                .compactMap(TelemetryMetric.init(rawValue:))
        }

        accentTheme = read(.accentTheme, or: accentTheme)
        fontStyle = read(.fontStyle, or: fontStyle)
        fontWeight = read(.fontWeight, or: fontWeight)
        textScale = read(.textScale, or: textScale)
        cardStyle = read(.cardStyle, or: cardStyle)
        gaugeStyle = read(.gaugeStyle, or: gaugeStyle)
        layout = read(.layout, or: layout)
        primaryMetric = read(.primaryMetric, or: primaryMetric)
        secondaryMetric = read(.secondaryMetric, or: secondaryMetric)
        showShiftLight = read(.showShiftLight, or: showShiftLight)
        shiftLightSource = read(.shiftLightSource, or: shiftLightSource)
        shiftPointRPM = read(.shiftPointRPM, or: shiftPointRPM)
        showWarmUpBadge = read(.showWarmUpBadge, or: showWarmUpBadge)
        showPeaks = read(.showPeaks, or: showPeaks)
        carPlayLayout = read(.carPlayLayout, or: carPlayLayout)

        if let stored = readMetrics(.metricOrder) {
            var order: [TelemetryMetric] = []
            for metric in stored + TelemetryMetric.allCases where !order.contains(metric) {
                order.append(metric)
            }
            metricOrder = order
        }
        if let stored = readMetrics(.hiddenMetrics), stored.count < TelemetryMetric.allCases.count {
            hiddenMetrics = Set(stored)
        }
        if let stored = readMetrics(.chartMetrics) {
            chartMetrics = Set(stored)
        }
        if let stored = readMetrics(.carPlayMetrics) {
            carPlayMetrics = Self.normalizedCarPlayMetrics(stored)
        }
    }
}
