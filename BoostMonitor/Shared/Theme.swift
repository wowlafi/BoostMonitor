import SwiftUI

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
    case neonGreen

    var id: String { rawValue }

    var title: String {
        switch self {
        case .gtRed: return "GT-Rot"
        case .oemBlue: return "OEM-Blau"
        case .neonGreen: return "Neon-Grün"
        }
    }

    var color: Color {
        switch self {
        case .gtRed: return Theme.rgb(0xFF2D1F)
        case .oemBlue: return Theme.rgb(0x2E9BFF)
        case .neonGreen: return Theme.rgb(0x39FF14)
        }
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
    /// Vier gleich große Werte: Ladedruck, Öldruck, Öltemperatur, Wassertemperatur.
    case grid4
    /// Ladedruck groß, daneben Öltemperatur und Öldruck.
    case boostOilFocus

    var id: String { rawValue }

    var title: String {
        switch self {
        case .grid4: return "4 Werte"
        case .boostOilFocus: return "Fokus Ladedruck + Öl"
        }
    }
}

// MARK: - Anzeige-Einstellungen

/// Alle vom Nutzer wählbaren Darstellungsoptionen.
struct DisplaySettings: Codable, Hashable, Sendable {
    var accentTheme: AccentTheme = .gtRed
    var pressureUnit: PressureUnit = .bar
    var temperatureUnit: TemperatureUnit = .celsius
    var tileLayout: TileLayout = .grid4

    /// Rechnet einen Messwert aus der Basiseinheit in die gewählte Einheit um.
    func converted(_ value: Double, for metric: TelemetryMetric) -> Double {
        switch metric {
        case .boostPressure, .oilPressure:
            return pressureUnit.convert(fromBar: value)
        case .oilTemperature, .coolantTemperature, .intakeAirTemperature:
            return temperatureUnit.convert(fromCelsius: value)
        case .engineRPM, .batteryVoltage:
            return value
        }
    }

    func unitSymbol(for metric: TelemetryMetric) -> String {
        switch metric {
        case .boostPressure, .oilPressure: return pressureUnit.symbol
        case .oilTemperature, .coolantTemperature, .intakeAirTemperature: return temperatureUnit.symbol
        case .engineRPM, .batteryVoltage: return metric.unit
        }
    }

    private func fractionDigits(for metric: TelemetryMetric) -> Int {
        guard pressureUnit == .psi else { return metric.fractionDigits }
        switch metric {
        case .boostPressure: return 1
        case .oilPressure: return 0
        default: return metric.fractionDigits
        }
    }

    /// Umgerechneter Zahlenwert ohne Einheit, zum Beispiel "1,25".
    func formattedValue(_ value: Double, for metric: TelemetryMetric) -> String {
        let digits = fractionDigits(for: metric)
        let scale = pow(10.0, Double(digits))
        let rounded = (converted(value, for: metric) * scale).rounded() / scale
        // Verhindert die Anzeige "-0,00" bei Werten knapp unter null.
        let cleaned = rounded == 0 ? 0 : rounded
        return String(
            format: "%.\(digits)f",
            locale: Locale(identifier: "de_DE"),
            cleaned
        )
    }

    /// Umgerechneter Zahlenwert mit Einheit, zum Beispiel "18,1 psi".
    func formatted(_ value: Double, for metric: TelemetryMetric) -> String {
        "\(formattedValue(value, for: metric)) \(unitSymbol(for: metric))"
    }
}
