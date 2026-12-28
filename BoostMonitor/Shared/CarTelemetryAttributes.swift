import ActivityKit
import Foundation

/// Beschreibt die Live Activity. Die Daten fließen ausschließlich lokal über
/// `ContentState`, es werden weder App Groups noch Push-Nachrichten benötigt.
struct CarTelemetryAttributes: ActivityAttributes, Sendable {
    /// Bewusst klein gehalten: nur Zahlen, Bools, Enums und ein kurzer Text.
    /// Messwerte sind `nil`, wenn das Fahrzeug sie nicht liefert.
    struct ContentState: Codable, Hashable, Sendable {
        var boostPressure: Double?
        var oilPressure: Double?
        var oilTemperature: Double?
        var coolantTemperature: Double?
        var engineRPM: Int?
        var intakeAirTemperature: Double?
        var batteryVoltage: Double?

        var peakBoostPressure: Double?

        var isConnected: Bool
        var isSimulated: Bool
        var warningLevel: TelemetryWarningLevel
        var warningMessage: String

        // Darstellung: reist im ContentState mit, damit keine App Group nötig ist.
        var accentTheme: AccentTheme = .gtRed
        /// Nur die aktive eigene Farbe (7 Byte), nie die gespeicherten Farbplätze.
        var customAccentHex: String = HexColor.defaultCustomHex
        var fontStyle: DisplayFontStyle = .modernRounded
        /// 2 bis 4 Werte der CarPlay-Kachel in Anzeigereihenfolge.
        var carPlayMetrics: [TelemetryMetric] = [.boost, .oilPressure, .oilTemp, .coolantTemp]
        var pressureUnit: PressureUnit = .bar
        var temperatureUnit: TemperatureUnit = .celsius
        var tileLayout: TileLayout = .grid4

        /// Öltemperatur in °C, ab der der Motor als warm gilt.
        var warmOilTemperature: Double = Theme.warmOilTemperature

        var speed: Double? = nil
        var engineLoad: Double? = nil
        var railPressure: Double? = nil
        var transmissionTemperature: Double? = nil
        /// Kurzname des aktiven Fahrzeug-Profils, höchstens 16 Zeichen.
        var profileName: String? = nil

        var gear: Double? = nil
        var massAirFlow: Double? = nil
        var throttlePosition: Double? = nil
        var timingAdvance: Double? = nil
        var ambientTemperature: Double? = nil
        /// Sprache der Kachel-Texte ("de" oder "en"), ohne Angabe Deutsch.
        var languageCode: String? = nil
    }

    /// Bleibt für die gesamte Laufzeit der Live Activity gleich.
    var vehicleName: String
}

extension CarTelemetryAttributes.ContentState {
    /// Darstellungsfelder dürfen fehlen (z. B. bei einer Live Activity, die noch
    /// von der vorherigen App-Version stammt) und erhalten dann den Standard.
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)

        boostPressure = try container.decodeIfPresent(Double.self, forKey: .boostPressure)
        oilPressure = try container.decodeIfPresent(Double.self, forKey: .oilPressure)
        oilTemperature = try container.decodeIfPresent(Double.self, forKey: .oilTemperature)
        coolantTemperature = try container.decodeIfPresent(Double.self, forKey: .coolantTemperature)
        engineRPM = try container.decodeIfPresent(Int.self, forKey: .engineRPM)
        intakeAirTemperature = try container.decodeIfPresent(Double.self, forKey: .intakeAirTemperature)
        batteryVoltage = try container.decodeIfPresent(Double.self, forKey: .batteryVoltage)
        peakBoostPressure = try container.decodeIfPresent(Double.self, forKey: .peakBoostPressure)
        isConnected = try container.decode(Bool.self, forKey: .isConnected)
        isSimulated = try container.decode(Bool.self, forKey: .isSimulated)
        warningLevel = try container.decode(TelemetryWarningLevel.self, forKey: .warningLevel)
        warningMessage = try container.decode(String.self, forKey: .warningMessage)

        let storedHex = try? container.decode(String.self, forKey: .customAccentHex)
        let accent = AccentTheme.migrated(
            rawValue: (try? container.decode(String.self, forKey: .accentTheme)) ?? AccentTheme.gtRed.rawValue,
            customHex: storedHex
        )
        accentTheme = accent.theme
        customAccentHex = accent.customHex ?? HexColor.defaultCustomHex
        fontStyle = (try? container.decode(DisplayFontStyle.self, forKey: .fontStyle)) ?? .modernRounded
        let ids = (try? container.decode([String].self, forKey: .carPlayMetrics)) ?? []
        carPlayMetrics = ids.isEmpty
            ? DashboardConfig().carPlayMetrics
            : DashboardConfig.normalizedCarPlayMetrics(ids.compactMap(TelemetryMetric.init(rawValue:)))
        pressureUnit = (try? container.decode(PressureUnit.self, forKey: .pressureUnit)) ?? .bar
        temperatureUnit = (try? container.decode(TemperatureUnit.self, forKey: .temperatureUnit)) ?? .celsius
        tileLayout = (try? container.decode(TileLayout.self, forKey: .tileLayout)) ?? .grid4
        warmOilTemperature = (try? container.decode(Double.self, forKey: .warmOilTemperature))
            ?? Theme.warmOilTemperature
        speed = try? container.decode(Double.self, forKey: .speed)
        engineLoad = try? container.decode(Double.self, forKey: .engineLoad)
        railPressure = try? container.decode(Double.self, forKey: .railPressure)
        transmissionTemperature = try? container.decode(Double.self, forKey: .transmissionTemperature)
        profileName = try? container.decode(String.self, forKey: .profileName)
        gear = try? container.decode(Double.self, forKey: .gear)
        massAirFlow = try? container.decode(Double.self, forKey: .massAirFlow)
        throttlePosition = try? container.decode(Double.self, forKey: .throttlePosition)
        timingAdvance = try? container.decode(Double.self, forKey: .timingAdvance)
        ambientTemperature = try? container.decode(Double.self, forKey: .ambientTemperature)
        languageCode = try? container.decodeIfPresent(String.self, forKey: .languageCode)
    }

    init(
        data: CarTelemetryData,
        peakBoostPressure: Double?,
        connection: TelemetryConnection,
        warning: TelemetryWarning,
        settings: DisplaySettings = DisplaySettings(),
        config: DashboardConfig = DashboardConfig(),
        warmOilTemperature: Double = Theme.warmOilTemperature,
        profileName: String? = nil
    ) {
        self.init(
            boostPressure: data.boostPressure,
            oilPressure: data.oilPressure,
            oilTemperature: data.oilTemperature,
            coolantTemperature: data.coolantTemperature,
            engineRPM: data.engineRPM.map { Int($0.rounded()) },
            intakeAirTemperature: data.intakeAirTemperature,
            batteryVoltage: data.batteryVoltage,
            peakBoostPressure: peakBoostPressure,
            isConnected: connection.isConnected,
            isSimulated: connection.isSimulated,
            warningLevel: warning.level,
            warningMessage: warning.message,
            accentTheme: config.accentTheme,
            customAccentHex: config.customAccentHex,
            fontStyle: config.fontStyle,
            carPlayMetrics: config.carPlayMetrics,
            pressureUnit: settings.pressureUnit,
            temperatureUnit: settings.temperatureUnit,
            tileLayout: config.carPlayLayout,
            warmOilTemperature: warmOilTemperature,
            speed: data.speed,
            engineLoad: data.engineLoad,
            railPressure: data.railPressure,
            transmissionTemperature: data.transmissionTemperature,
            profileName: profileName.map { String($0.prefix(16)) },
            gear: data.gear,
            massAirFlow: data.massAirFlow,
            throttlePosition: data.throttlePosition,
            timingAdvance: data.timingAdvance,
            ambientTemperature: data.ambientTemperature,
            languageCode: config.appLanguage.code
        )
    }

    /// Messwert in der Basiseinheit, `nil` wenn das Fahrzeug ihn nicht liefert.
    func value(for metric: TelemetryMetric) -> Double? {
        switch metric {
        case .boost: return boostPressure
        case .oilPressure: return oilPressure
        case .oilTemp: return oilTemperature
        case .coolantTemp: return coolantTemperature
        case .rpm: return engineRPM.map(Double.init)
        case .intakeTemp: return intakeAirTemperature
        case .voltage: return batteryVoltage
        case .speed: return speed
        case .engineLoad: return engineLoad
        case .railPressure: return railPressure
        case .transmissionTemp: return transmissionTemperature
        case .gear: return gear
        case .massAirFlow: return massAirFlow
        case .throttlePosition: return throttlePosition
        case .timingAdvance: return timingAdvance
        case .ambientTemp: return ambientTemperature
        // Diese Werte reisen bewusst nicht in der Live Activity mit.
        case .shortFuelTrim, .longFuelTrim, .runTime, .fuelLevel, .catalystTemp,
             .moduleVoltage, .commandedLambda, .fuelRate, .demandTorque, .actualTorque,
             .dpfSootMass, .dpfLoadPercent, .dpfDiffPressure, .dpfTemp, .dpfRegenDistance,
             .dpfRegenTime, .dpfRegenActive, .exhaustGasTemp1, .exhaustGasTemp2,
             .lambdaActual1, .lambdaActual2, .knockRetard, .misfireCount:
            return nil
        }
    }

    var language: AppLanguage { AppLanguage(code: languageCode) }

    /// Die mitgereisten Einheiten, inklusive Umrechnung und Formatierung.
    var displaySettings: DisplaySettings {
        DisplaySettings(pressureUnit: pressureUnit, temperatureUnit: temperatureUnit)
    }
}
