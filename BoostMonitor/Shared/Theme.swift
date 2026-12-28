import SwiftUI
import UIKit

// MARK: - Design-Basis

/// Zentrale Farben, Schriftgrößen und Abstände für App und Widget.
enum Theme {
    enum Colors {
        /// Echtes OLED-Schwarz (#000000).
        static let background = Theme.rgb(0x000000)
        static let card = Theme.rgb(0x151517)
        static let textPrimary = Theme.rgb(0xFFFFFF)
        static let textSecondary = Theme.rgb(0xB4B4BC)
        static let textInactive = Theme.rgb(0x6E6E76)

        /// Grün = Normal.
        static let statusNormal = Theme.rgb(0x30D158)
        /// Gelb = Warmfahren oder Achtung.
        static let statusCaution = Theme.rgb(0xFFD60A)
        /// Rot = Warnung.
        static let statusCritical = Theme.rgb(0xFF453A)

        /// Fläche einer kritischen Warnung. Bewusst viel dunkler und satter als jedes
        /// Akzent-Rot, zusammen mit weißem Rahmen und gelbem Dreieck unverwechselbar.
        static let alarmHex = HexColor(red: 0x8E, green: 0x00, blue: 0x0C)
        static let alarmBackground = alarmHex.color
    }

    enum FontSize {
        static let tileHeader: CGFloat = 12
        static let tileLabel: CGFloat = 9
        static let tileValueCompact: CGFloat = 23
        static let tileValueRegular: CGFloat = 32
        static let tileHeroCompact: CGFloat = 36
        static let tileHeroRegular: CGFloat = 48

        static let title: CGFloat = 15
        static let label: CGFloat = 11
        static let value: CGFloat = 24
        static let heroValue: CGFloat = 32
        static let island: CGFloat = 15
    }

    enum Spacing {
        static let extraSmall: CGFloat = 2
        static let small: CGFloat = 4
        static let medium: CGFloat = 8
        static let large: CGFloat = 14
        static let tilePadding: CGFloat = 7
    }

    enum Border {
        static let tileCornerRadius: CGFloat = 16
        static let warningBorderWidth: CGFloat = 2
    }

    /// Unterhalb dieser Öltemperatur (°C) gilt der Motor als noch nicht warm.
    static let warmOilTemperature: Double = 70

    static func rgb(_ hex: UInt32) -> Color {
        Color(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: 1
        )
    }
}

// MARK: - Akzentfarbe

enum AccentTheme: String, CaseIterable, Codable, Hashable, Identifiable, Sendable {
    case gtRed
    case oemBlue
    case iceSilver
    /// Frei gewählte Farbe, der Hex-Wert steht in `customAccentHex`.
    case custom

    /// Die drei festen, nicht überschreibbaren Schnell-Farben.
    static let presets: [AccentTheme] = [.iceSilver, .gtRed, .oemBlue]

    /// Früher vorhandene Presets. Gespeicherte Einstellungen werden damit zu `.custom`.
    static let removedPresetHex: [String: String] = [
        "neonGreen": "#39FF14",
        "porscheAmber": "#FF9F0A",
        "violet": "#A66BFF"
    ]

    var id: String { rawValue }

    var title: String {
        switch self {
        case .gtRed: return tr(.accentRed)
        case .oemBlue: return tr(.accentBlue)
        case .iceSilver: return tr(.accentSilver)
        case .custom: return tr(.accentCustom)
        }
    }

    /// Hex-Wert der festen Presets, `nil` bei der eigenen Farbe.
    var presetHex: String? {
        switch self {
        case .gtRed: return "#FF2D1F"
        case .oemBlue: return "#2E9BFF"
        case .iceSilver: return "#D6E4F0"
        case .custom: return nil
        }
    }

    /// Gewählter Hex-Wert, bei `.custom` die eigene Farbe.
    func hex(custom: String) -> String {
        presetHex ?? HexColor(custom)?.hex ?? HexColor.defaultCustomHex
    }

    /// Anzeigefarbe. Sehr dunkle Farben werden für OLED-Schwarz aufgehellt.
    func color(customHex: String) -> Color {
        (HexColor(hex(custom: customHex)) ?? HexColor.fallback).readableOnBlack.color
    }

    /// Liest einen gespeicherten Rohwert, auch von entfernten Presets.
    static func migrated(rawValue: String, customHex: String?) -> (theme: AccentTheme, customHex: String?) {
        if let hex = removedPresetHex[rawValue] {
            return (.custom, hex)
        }
        return (AccentTheme(rawValue: rawValue) ?? .gtRed, customHex)
    }
}

// MARK: - Eigene Farben

/// sRGB-Farbe als "#RRGGBB".
struct HexColor: Hashable, Sendable {
    static let defaultCustomHex = "#4CD98A"
    static let fallback = HexColor(red: 0x4C, green: 0xD9, blue: 0x8A)
    /// Unterhalb dieser Helligkeit ist eine Farbe auf Schwarz schlecht lesbar.
    private static let minimumLuminance = 0.10

    let red: UInt8
    let green: UInt8
    let blue: UInt8

    init(red: UInt8, green: UInt8, blue: UInt8) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    init?(_ text: String) {
        var digits = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if digits.hasPrefix("#") { digits.removeFirst() }
        guard digits.count == 6, digits.allSatisfy(\.isHexDigit), let value = UInt32(digits, radix: 16) else {
            return nil
        }
        self.init(
            red: UInt8((value >> 16) & 0xFF),
            green: UInt8((value >> 8) & 0xFF),
            blue: UInt8(value & 0xFF)
        )
    }

    var hex: String {
        String(format: "#%02X%02X%02X", Int(red), Int(green), Int(blue))
    }

    var color: Color {
        Theme.rgb(UInt32(red) << 16 | UInt32(green) << 8 | UInt32(blue))
    }

    /// Relative Helligkeit nach WCAG, 0 (Schwarz) bis 1 (Weiß).
    var luminance: Double {
        func linear(_ channel: UInt8) -> Double {
            let value = Double(channel) / 255
            return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }

    var isTooDarkForBlack: Bool { luminance < Self.minimumLuminance }

    /// Mischt schrittweise Weiß bei, bis die Farbe auf Schwarz lesbar ist.
    var readableOnBlack: HexColor {
        var result = self
        var amount = 0.0
        while result.isTooDarkForBlack, amount < 1 {
            amount += 0.05
            func mix(_ channel: UInt8) -> UInt8 {
                UInt8(min(max(Double(channel) + (255 - Double(channel)) * amount, 0), 255).rounded())
            }
            result = HexColor(red: mix(red), green: mix(green), blue: mix(blue))
        }
        return result
    }

    /// `true`, wenn auf dieser Fläche schwarzer Text besser lesbar ist als weißer.
    var prefersBlackText: Bool { luminance > 0.179 }
}

extension HexColor {
    /// sRGB-Wert einer SwiftUI-Farbe, Werte außerhalb von sRGB werden begrenzt.
    init?(color: Color) {
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0
        guard UIColor(color).getRed(&red, green: &green, blue: &blue, alpha: &alpha) else { return nil }
        func byte(_ value: CGFloat) -> UInt8 {
            guard value.isFinite else { return 0 }
            return UInt8((min(max(Double(value), 0), 1) * 255).rounded())
        }
        self.init(red: byte(red), green: byte(green), blue: byte(blue))
    }
}

extension DashboardConfig {
    /// Aktive Akzentfarbe.
    var accentColor: Color { accentTheme.color(customHex: customAccentHex) }

    /// Textfarbe auf Flächen in der Akzentfarbe.
    var onAccentColor: Color {
        let base = HexColor(accentTheme.hex(custom: customAccentHex)) ?? HexColor.fallback
        return base.readableOnBlack.prefersBlackText ? .black : .white
    }
}

extension CarTelemetryAttributes.ContentState {
    var accentColor: Color { accentTheme.color(customHex: customAccentHex) }
}

// MARK: - Schrift

/// Schriftstile aus den iOS-Systemschriften, ganz ohne Font-Dateien.
enum DisplayFontStyle: String, CaseIterable, Codable, Hashable, Identifiable, Sendable {
    case oemClean
    case motorsportCondensed
    case supercarExpanded
    case digitalMono
    case modernRounded

    var id: String { rawValue }

    var title: String {
        switch self {
        case .oemClean: return "OEM Clean"
        case .motorsportCondensed: return tr(.fontMotorsport)
        case .supercarExpanded: return tr(.fontSupercar)
        case .digitalMono: return "Digital Mono"
        case .modernRounded: return tr(.fontRounded)
        }
    }

    var design: Font.Design {
        switch self {
        case .oemClean, .motorsportCondensed, .supercarExpanded: return .default
        case .digitalMono: return .monospaced
        case .modernRounded: return .rounded
        }
    }

    var width: Font.Width {
        switch self {
        case .motorsportCondensed: return .condensed
        case .supercarExpanded: return .expanded
        case .oemClean, .digitalMono, .modernRounded: return .standard
        }
    }
}

enum FontWeightPreset: String, CaseIterable, Codable, Hashable, Identifiable, Sendable {
    case regular
    case semibold
    case heavy

    var id: String { rawValue }

    var title: String {
        switch self {
        case .regular: return "Normal"
        case .semibold: return tr(.weightSemibold)
        case .heavy: return tr(.weightHeavy)
        }
    }

    /// Stärke der großen Messwerte.
    var valueWeight: Font.Weight {
        switch self {
        case .regular: return .regular
        case .semibold: return .semibold
        case .heavy: return .heavy
        }
    }

    /// Stärke der Beschriftungen, damit sie auch klein lesbar bleiben.
    var labelWeight: Font.Weight {
        switch self {
        case .regular: return .medium
        case .semibold: return .semibold
        case .heavy: return .bold
        }
    }
}

enum TextScalePreset: String, CaseIterable, Codable, Hashable, Identifiable, Sendable {
    case compact
    case normal
    case large

    var id: String { rawValue }

    var title: String {
        switch self {
        case .compact: return tr(.scaleCompact)
        case .normal: return "Normal"
        case .large: return tr(.scaleLarge)
        }
    }

    var factor: CGFloat {
        switch self {
        case .compact: return 0.88
        case .normal: return 1
        case .large: return 1.14
        }
    }
}

/// Rolle eines Textes, bestimmt die Schriftstärke.
enum TextRole: Sendable {
    case value
    case label
}

/// Die gewählte Schrift. Alle Views erzeugen ihre Schriften ausschließlich hierüber.
struct Typography: Hashable, Sendable {
    var style: DisplayFontStyle = .modernRounded
    var weight: FontWeightPreset = .heavy
    var scale: TextScalePreset = .normal

    func font(_ size: CGFloat, _ role: TextRole = .label) -> Font {
        Font.system(
            size: size * scale.factor,
            weight: role == .value ? weight.valueWeight : weight.labelWeight,
            design: style.design
        )
        .width(style.width)
    }
}

private struct TypographyKey: EnvironmentKey {
    static let defaultValue = Typography()
}

extension EnvironmentValues {
    var typography: Typography {
        get { self[TypographyKey.self] }
        set { self[TypographyKey.self] = newValue }
    }
}

private struct DashFontModifier: ViewModifier {
    @Environment(\.typography) private var typography

    let size: CGFloat
    let role: TextRole

    func body(content: Content) -> some View {
        content.font(typography.font(size, role))
    }
}

extension View {
    /// Schrift in der gewählten Art, Stärke und Größe. Zahlen zusätzlich mit
    /// `.monospacedDigit()` versehen.
    func dashFont(_ size: CGFloat, _ role: TextRole = .label) -> some View {
        modifier(DashFontModifier(size: size, role: role))
    }
}

// MARK: - Karten- und Instrumentenstil

enum CardSurfaceStyle: String, CaseIterable, Codable, Hashable, Identifiable, Sendable {
    case oledFlat
    case carbonGradient
    case minimalBorderless

    var id: String { rawValue }

    var title: String {
        switch self {
        case .oledFlat: return tr(.cardFlat)
        case .carbonGradient: return tr(.cardCarbon)
        case .minimalBorderless: return tr(.cardMinimal)
        }
    }
}

enum GaugeVisualStyle: String, CaseIterable, Codable, Hashable, Identifiable, Sendable {
    case analogNeedle
    case digitalArc
    case minimalBar

    var id: String { rawValue }

    var title: String {
        switch self {
        case .analogNeedle: return tr(.gaugeNeedle)
        case .digitalArc: return tr(.gaugeArc)
        case .minimalBar: return tr(.gaugeBar)
        }
    }
}

private struct CardSurfaceModifier: ViewModifier {
    let style: CardSurfaceStyle
    let cornerRadius: CGFloat
    let warningColor: Color?

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

        content
            .background {
                switch style {
                case .oledFlat:
                    shape.fill(Theme.rgb(0x0C0C0E))
                        .overlay(shape.strokeBorder(Theme.rgb(0x2C2C32), lineWidth: 1))
                case .carbonGradient:
                    shape.fill(LinearGradient(
                        colors: [Theme.rgb(0x2A2A30), Theme.rgb(0x151517), Theme.rgb(0x0A0A0C)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ))
                    .overlay(shape.strokeBorder(
                        LinearGradient(
                            colors: [Color.white.opacity(0.18), Color.white.opacity(0.02)],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 1
                    ))
                case .minimalBorderless:
                    shape.fill(Theme.Colors.background)
                }
            }
            .overlay {
                if let warningColor {
                    shape.strokeBorder(warningColor, lineWidth: Theme.Border.warningBorderWidth)
                }
            }
    }
}

extension View {
    /// Kartenhintergrund im gewählten Stil, optional mit Warnrahmen.
    func cardSurface(
        _ style: CardSurfaceStyle,
        cornerRadius: CGFloat = Theme.Border.tileCornerRadius,
        warningColor: Color? = nil
    ) -> some View {
        modifier(CardSurfaceModifier(style: style, cornerRadius: cornerRadius, warningColor: warningColor))
    }
}

// MARK: - Einheiten

enum PressureUnit: String, CaseIterable, Codable, Hashable, Identifiable, Sendable {
    case bar
    case psi

    var id: String { rawValue }

    var symbol: String { rawValue }

    /// Rechnet einen Wert aus bar (Basiseinheit) in diese Einheit um.
    func convert(fromBar value: Double) -> Double {
        switch self {
        case .bar: return value
        case .psi: return value * 14.503_773_773
        }
    }
}

enum TemperatureUnit: String, CaseIterable, Codable, Hashable, Identifiable, Sendable {
    case celsius
    case fahrenheit

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .celsius: return "°C"
        case .fahrenheit: return "°F"
        }
    }

    /// Rechnet einen Wert aus °C (Basiseinheit) in diese Einheit um.
    func convert(fromCelsius value: Double) -> Double {
        switch self {
        case .celsius: return value
        case .fahrenheit: return value * 9 / 5 + 32
        }
    }
}

// MARK: - Kachel-Layout

enum TileLayout: String, CaseIterable, Codable, Hashable, Identifiable, Sendable {
    /// Alle gewählten Werte gleich groß.
    case grid4
    /// Der erste gewählte Wert groß, die übrigen daneben.
    case boostOilFocus

    var id: String { rawValue }

    var title: String {
        switch self {
        case .grid4: return tr(.tileGrid)
        case .boostOilFocus: return tr(.tileFocus)
        }
    }
}

// MARK: - Einheiten-Einstellungen

/// Gewählte Einheiten samt Umrechnung und Formatierung.
struct DisplaySettings: Codable, Hashable, Sendable {
    var pressureUnit: PressureUnit = .bar
    var temperatureUnit: TemperatureUnit = .celsius

    /// Rechnet einen Messwert aus der Basiseinheit in die gewählte Einheit um.
    func converted(_ value: Double, for metric: TelemetryMetric) -> Double {
        switch metric.spec.kind {
        case .pressure: return pressureUnit.convert(fromBar: value)
        case .temperature: return temperatureUnit.convert(fromCelsius: value)
        case .plain: return value
        }
    }

    func unitSymbol(for metric: TelemetryMetric) -> String {
        switch metric.spec.kind {
        case .pressure: return pressureUnit.symbol
        case .temperature: return temperatureUnit.symbol
        case .plain: return metric.unit
        }
    }

    /// Instrumentenskala in der gewählten Einheit.
    func scale(for metric: TelemetryMetric) -> MetricScale {
        let spec = metric.spec
        let usesAlternate: Bool
        switch spec.kind {
        case .pressure: usesAlternate = pressureUnit == .psi
        case .temperature: usesAlternate = temperatureUnit == .fahrenheit
        case .plain: usesAlternate = false
        }
        return usesAlternate ? (spec.alternateScale ?? spec.scale) : spec.scale
    }

    private func fractionDigits(for metric: TelemetryMetric) -> Int {
        guard metric.spec.kind == .pressure, pressureUnit == .psi else { return metric.fractionDigits }
        // psi-Zahlen sind rund 14-mal größer, eine Stelle weniger genügt.
        return max(metric.fractionDigits - 1, 0)
    }

    /// Umgerechneter Zahlenwert ohne Einheit, zum Beispiel "1,25".
    func formattedValue(
        _ value: Double,
        for metric: TelemetryMetric,
        language: AppLanguage = LanguageCenter.shared.language
    ) -> String {
        if metric == .gear { return TelemetryMetric.gearText(value) }
        if metric == .dpfRegenActive { return TelemetryMetric.switchText(value, language: language) }
        if metric == .runTime { return TelemetryMetric.durationText(value) }
        return TelemetryMetric.format(
            converted(value, for: metric),
            digits: fractionDigits(for: metric),
            language: language
        )
    }

    /// Umgerechneter Zahlenwert mit Einheit, zum Beispiel "18,1 psi".
    func formatted(_ value: Double, for metric: TelemetryMetric) -> String {
        "\(formattedValue(value, for: metric)) \(unitSymbol(for: metric))"
    }
}
