import ActivityKit
import Foundation

/// Beschreibt die Live Activity. Die Daten fließen ausschließlich lokal über
/// `ContentState`, es werden weder App Groups noch Push-Nachrichten benötigt.
struct CarTelemetryAttributes: ActivityAttributes, Sendable {
    /// Bewusst klein gehalten: nur Zahlen, Bools, ein Enum und ein kurzer Text.
    struct ContentState: Codable, Hashable, Sendable {
        var boostPressure: Double
        var oilPressure: Double
        var oilTemperature: Double
        var coolantTemperature: Double
        var engineRPM: Int
        var intakeAirTemperature: Double
        var batteryVoltage: Double

        var peakBoostPressure: Double

        var isConnected: Bool
        var isSimulated: Bool
        var warningLevel: TelemetryWarningLevel
        var warningMessage: String

        // Darstellung: reist im ContentState mit, damit keine App Group nötig ist.
        var accentTheme: AccentTheme = .gtRed
        var pressureUnit: PressureUnit = .bar
        var temperatureUnit: TemperatureUnit = .celsius
        var tileLayout: TileLayout = .grid4

        /// Öltemperatur in °C, ab der der Motor als warm gilt.
        var warmOilTemperature: Double = Theme.warmOilTemperature
    }

    /// Bleibt für die gesamte Laufzeit der Live Activity gleich.
    var vehicleName: String
}

extension CarTelemetryAttributes.ContentState {
    init(
        data: CarTelemetryData,
        peakBoostPressure: Double,
        connection: TelemetryConnection,
        warning: TelemetryWarning,
        settings: DisplaySettings = DisplaySettings(),
        warmOilTemperature: Double = Theme.warmOilTemperature
    ) {
        self.init(
            boostPressure: data.boostPressure,
            oilPressure: data.oilPressure,
            oilTemperature: data.oilTemperature,
            coolantTemperature: data.coolantTemperature,
            engineRPM: Int(data.engineRPM.rounded()),
            intakeAirTemperature: data.intakeAirTemperature,
            batteryVoltage: data.batteryVoltage,
            peakBoostPressure: peakBoostPressure,
            isConnected: connection.isConnected,
            isSimulated: connection.isSimulated,
            warningLevel: warning.level,
            warningMessage: warning.message,
            accentTheme: settings.accentTheme,
            pressureUnit: settings.pressureUnit,
            temperatureUnit: settings.temperatureUnit,
            tileLayout: settings.tileLayout,
            warmOilTemperature: warmOilTemperature
        )
    }

    /// Die mitgereisten Anzeige-Einstellungen, inklusive Umrechnung und Formatierung.
    var displaySettings: DisplaySettings {
        DisplaySettings(
            accentTheme: accentTheme,
            pressureUnit: pressureUnit,
            temperatureUnit: temperatureUnit,
            tileLayout: tileLayout
        )
    }
}
