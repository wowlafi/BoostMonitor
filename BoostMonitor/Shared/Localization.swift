import Foundation
import Observation

// MARK: - Sprache

/// Menüsprache der App. Einheiten und CSV-Format hängen bewusst nicht davon ab.
enum AppLanguage: String, CaseIterable, Codable, Sendable {
    case system
    case de
    case en

    /// Die tatsächlich angezeigte Sprache, nie `.system`.
    var resolved: AppLanguage {
        guard self == .system else { return self }
        let preferred = Locale.preferredLanguages.first?.lowercased() ?? "de"
        return preferred.hasPrefix("de") ? .de : .en
    }

    /// Sprachcode, der in der Live Activity mitreist.
    var code: String { resolved == .en ? "en" : "de" }

    /// Liest den Code aus der Live Activity, ohne Angabe gilt Deutsch.
    init(code: String?) {
        self = code == "en" ? .en : .de
    }

    /// Für Zahlen und Datumsangaben in der Oberfläche.
    var locale: Locale { Locale(identifier: resolved == .en ? "en_US" : "de_DE") }

    /// Stimme der Sprachansage.
    var speechCode: String { resolved == .en ? "en-US" : "de-DE" }
}

/// Die aktive Sprache der App. Wer beim Zeichnen übersetzt, liest sie hier und wird
/// dadurch bei einem Wechsel automatisch neu gezeichnet, ohne App-Neustart.
///
/// Auch die Bluetooth-Warteschlange liest sie, darum ist der Zugriff gesperrt.
final class LanguageCenter: Observable, @unchecked Sendable {
    static let shared = LanguageCenter()

    private let registrar = ObservationRegistrar()
    private let lock = NSLock()
    private var storage = AppLanguage.system.resolved

    var language: AppLanguage {
        get {
            registrar.access(self, keyPath: \.language)
            lock.lock()
            defer { lock.unlock() }
            return storage
        }
        set {
            let resolved = newValue.resolved
            registrar.withMutation(of: self, keyPath: \.language) {
                lock.lock()
                defer { lock.unlock() }
                storage = resolved
            }
        }
    }
}

// MARK: - Texteintrag

/// Ein übersetzbarer Text. Eine weitere Sprache braucht hier ein Feld und einen
/// Fall in `text(_:)`, der Compiler zeigt dann jeden Eintrag ohne Übersetzung.
struct L10n: Hashable, Sendable {
    let de: String
    let en: String

    init(_ de: String, _ en: String) {
        self.de = de
        self.en = en
    }

    /// Für Namen, die in jeder Sprache gleich sind.
    static func same(_ text: String) -> L10n { L10n(text, text) }

    func text(_ language: AppLanguage) -> String {
        switch language.resolved {
        case .de, .system: return de
        case .en: return en
        }
    }

    var text: String { text(LanguageCenter.shared.language) }
}

/// Kurzform für den Text in der aktiven Sprache.
func tr(_ entry: L10n) -> String { entry.text }

// MARK: - Design

extension L10n {
    static let accentRed = L10n("Rot", "Red")
    static let accentBlue = L10n("Blau", "Blue")
    static let accentSilver = L10n("Weiß/Silber", "White/Silver")
    static let accentCustom = L10n("Eigene Farbe", "Custom color")
    static let fontMotorsport = L10n("Motorsport (schmal)", "Motorsport (condensed)")
    static let fontSupercar = L10n("Supercar (breit)", "Supercar (expanded)")
    static let fontRounded = L10n("Modern (rund)", "Modern (rounded)")
    static let weightSemibold = L10n("Halbfett", "Semibold")
    static let weightHeavy = L10n("Fett", "Heavy")
    static let scaleCompact = L10n("Kompakt", "Compact")
    static let scaleLarge = L10n("Groß", "Large")
    static let cardFlat = L10n("OLED flach", "OLED flat")
    static let cardCarbon = L10n("Carbon-Verlauf", "Carbon gradient")
    static let cardMinimal = L10n("Minimal ohne Rahmen", "Minimal, borderless")
    static let gaugeNeedle = L10n("Zeiger-Instrument", "Needle gauge")
    static let gaugeArc = L10n("Digitaler Lichtbogen", "Digital arc")
    static let gaugeBar = L10n("Zahl mit Balken", "Number with bar")
    static let tileGrid = L10n("Raster", "Grid")
    static let tileFocus = L10n("Erster Wert groß", "First value large")
}

// MARK: - Werte-Layout

extension L10n {
    static let groupEngine = L10n("Motor & Ladedruck", "Engine & boost")
    static let groupTemperatures = L10n("Temperaturen", "Temperatures")
    static let groupExhaust = L10n("Abgas & Partikelfilter", "Exhaust & particulate filter")
    static let groupMixture = L10n("Gemisch & Elektrik", "Mixture & electrics")
    static let groupPerformance = L10n("Performance & Diagnose", "Performance & diagnostics")
    static let layoutClassic = L10n("Klassisch (2 Instrumente)", "Classic (2 gauges)")
    static let layoutSingle = L10n("Ein großes Instrument", "One large gauge")
    static let layoutGrid = L10n("Digital-Raster", "Digital grid")
    static let layoutList = L10n("Kompakte Liste", "Compact list")
    static let holdUntilReset = L10n("Bis Reset", "Until reset")
    static func holdSeconds(_ seconds: Int) -> L10n { L10n("\(seconds) Sek.", "\(seconds) sec") }
}

// MARK: - Messgrößen

extension L10n {
    // Die deutschen Namen stehen in `MetricSpec`. Die englischen Warnmeldungen müssen
    // mit dem englischen Namen beginnen, daran erkennt die Anzeige den betroffenen Wert.
    static func metricTitle(_ metric: TelemetryMetric) -> L10n {
        let english: String
        switch metric {
        case .boost: english = "Boost pressure"
        case .oilPressure: english = "Oil pressure"
        case .oilTemp: english = "Oil temperature"
        case .coolantTemp: english = "Coolant temperature"
        case .rpm: english = "RPM"
        case .intakeTemp: english = "Intake air"
        case .voltage: english = "Battery"
        case .speed: english = "Speed"
        case .engineLoad: english = "Engine load"
        case .railPressure: english = "Rail pressure"
        case .transmissionTemp: english = "Transmission temperature"
        case .gear: english = "Gear"
        case .massAirFlow: english = "Mass air flow"
        case .throttlePosition: english = "Throttle"
        case .timingAdvance: english = "Timing advance"
        case .ambientTemp: english = "Ambient temperature"
        case .shortFuelTrim: english = "Short-term fuel trim"
        case .longFuelTrim: english = "Long-term fuel trim"
        case .runTime: english = "Engine run time"
        case .fuelLevel: english = "Fuel level"
        case .catalystTemp: english = "Catalyst temperature"
        case .moduleVoltage: english = "ECU voltage"
        case .commandedLambda: english = "Commanded lambda"
        case .fuelRate: english = "Fuel rate"
        case .demandTorque: english = "Demand torque"
        case .actualTorque: english = "Actual torque"
        case .dpfSootMass: english = "DPF soot mass"
        case .dpfLoadPercent: english = "DPF load"
        case .dpfDiffPressure: english = "DPF differential pressure"
        case .dpfTemp: english = "DPF temperature"
        case .dpfRegenDistance: english = "Distance since regeneration"
        case .dpfRegenTime: english = "Time since regeneration"
        case .dpfRegenActive: english = "DPF regeneration active"
        case .exhaustGasTemp1: english = "Exhaust gas temperature bank 1"
        case .exhaustGasTemp2: english = "Exhaust gas temperature bank 2"
        case .lambdaActual1: english = "Actual lambda bank 1"
        case .lambdaActual2: english = "Actual lambda bank 2"
        case .knockRetard: english = "Knock ignition retard"
        case .misfireCount: english = "Misfires"
        }
        return L10n(metric.spec.title, english)
    }

    static func metricShortLabel(_ metric: TelemetryMetric) -> L10n {
        let english: String
        switch metric {
        case .boost: english = "BOOST"
        case .oilPressure: english = "OIL P"
        case .oilTemp: english = "OIL T"
        case .coolantTemp: english = "H₂O"
        case .rpm: english = "RPM"
        case .intakeTemp: english = "IAT"
        case .voltage: english = "BATT"
        case .speed: english = "SPEED"
        case .engineLoad: english = "LOAD"
        case .railPressure: english = "RAIL"
        case .transmissionTemp: english = "TRANS"
        case .gear: english = "GEAR"
        case .massAirFlow: english = "MAF"
        case .throttlePosition: english = "THR"
        case .timingAdvance: english = "TIMING"
        case .ambientTemp: english = "AMB"
        case .shortFuelTrim: english = "STFT"
        case .longFuelTrim: english = "LTFT"
        case .runTime: english = "RUN"
        case .fuelLevel: english = "FUEL"
        case .catalystTemp: english = "CAT"
        case .moduleVoltage: english = "ECU V"
        case .commandedLambda: english = "λ CMD"
        case .fuelRate: english = "RATE"
        case .demandTorque: english = "TQ DEM"
        case .actualTorque: english = "TQ ACT"
        case .dpfSootMass: english = "SOOT"
        case .dpfLoadPercent: english = "DPF %"
        case .dpfDiffPressure: english = "DPF Δp"
        case .dpfTemp: english = "DPF T"
        case .dpfRegenDistance: english = "REG km"
        case .dpfRegenTime: english = "REG min"
        case .dpfRegenActive: english = "REGEN"
        case .exhaustGasTemp1: english = "EGT 1"
        case .exhaustGasTemp2: english = "EGT 2"
        case .lambdaActual1: english = "λ 1"
        case .lambdaActual2: english = "λ 2"
        case .knockRetard: english = "KNOCK"
        case .misfireCount: english = "MISF"
        }
        return L10n(metric.spec.shortLabel, english)
    }
}

// MARK: - Status

extension L10n {
    static let simulationActive = L10n("Simulation aktiv", "Simulation active")
    static let connected = L10n("Verbunden", "Connected")
    static let notConnected = L10n("Nicht verbunden", "Not connected")
    static let levelCaution = L10n("Achtung", "Caution")
    static let levelCritical = L10n("Kritisch", "Critical")
}

// MARK: - Formel

extension L10n {
    static let formulaEmpty = L10n("Die Formel ist leer.", "The formula is empty.")
    static let formulaTooLong = L10n("Die Formel ist zu lang.", "The formula is too long.")
    static let formulaTooDeep = L10n("Die Formel ist zu tief verschachtelt.", "The formula is nested too deeply.")
    static let formulaEnd = L10n("Die Formel ist unvollständig.", "The formula is incomplete.")
    static let formulaDivision = L10n("Division durch 0.", "Division by 0.")
    static let formulaNotFinite = L10n("Das Ergebnis ist keine gültige Zahl.", "The result is not a valid number.")
    static func formulaCharacter(_ text: String) -> L10n { L10n("Unerwartetes Zeichen „\(text)“.", "Unexpected character “\(text)”.") }
    static func formulaByte(_ name: String) -> L10n { L10n("Byte \(name) ist in der Antwort nicht vorhanden.", "Byte \(name) is missing in the response.") }
}

// MARK: - Fahrzeug-Profile (Modell)

extension L10n {
    static let customPID = L10n("Sonder-PID", "Custom PID")
    static let pidCommandFormat = L10n("Der Befehl muss aus 4 bis 12 Hex-Zeichen bestehen, zum Beispiel 22 xx xx.", "The command needs 4 to 12 hex characters, for example 22 xx xx.")
    static let pidReadOnly = L10n("Erlaubt sind nur Lese-Dienste (01, 09, 1A, 21, 22).", "Only read services are allowed (01, 09, 1A, 21, 22).")
    static let pidCANHeader = L10n("Der CAN-Header braucht 3 oder 6 Hex-Zeichen, zum Beispiel 7E1.", "The CAN header needs 3 or 6 hex characters, for example 7E1.")
    static let pidResponseHeader = L10n("Der Antwort-Header braucht 3 oder 8 Hex-Zeichen, zum Beispiel 7E9.", "The response header needs 3 or 8 hex characters, for example 7E9.")
    static let pidResponseNeedsCAN = L10n("Ein Antwort-Header braucht auch einen CAN-Header.", "A response header also needs a CAN header.")
    static let fuelGasoline = L10n("Benzin", "Petrol")
    static let fuelOther = L10n("Sonstige", "Other")
    static let vehicle = L10n("Fahrzeug", "Vehicle")
    static let templateEveryday = L10n("Alltag / Serie (Standard)", "Daily / stock (default)")
    static let templateSporty = L10n("Turbobenziner sportlich (z. B. Golf 7 R)", "Sporty turbo petrol (e.g. Golf 7 R)")
    static let templateDiesel = L10n("Diesel SUV / 3.0 TDI–CDI (z. B. Q7 / GLK)", "Diesel SUV / 3.0 TDI–CDI (e.g. Q7 / GLK)")
    static let templateTrack = L10n("Tracktool / Stark getunt", "Track car / heavily tuned")
    static let nameEveryday = L10n("Alltag / Serie", "Daily / stock")
    static let nameSporty = L10n("Turbobenziner sportlich", "Sporty turbo petrol")
    static let templateDisclaimer = L10n("Richtwerte. Es gelten die Vorgaben von Hersteller bzw. Tuner.", "Guide values. The manufacturer's or tuner's specifications apply.")
    static let templateTrackNote = L10n("Ladedruck über 1,5 bar braucht eine Sonder-PID, weil der Standard bei 255 kPa endet.", "Boost above 1.5 bar needs a custom PID because the standard one ends at 255 kPa.")
}

// MARK: - Profil-Speicher

extension L10n {
    static let importTooLarge = L10n("Die Datei ist zu groß für eine Profil-Datei.", "The file is too large for a profile file.")
    static let importNoProfiles = L10n("Die Datei enthält keine gültigen Fahrzeug-Profile.", "The file contains no valid vehicle profiles.")
    static let copySuffix = L10n("Kopie", "copy")
    static let allVehicles = L10n("Alle Fahrzeuge", "All vehicles")
}

// MARK: - CSV

extension L10n {
    static let csvGerman = L10n("Deutsches Excel ( ; und , )", "German Excel ( ; and , )")
    static let csvInternational = L10n("International ( , und . )", "International ( , and . )")
    static func recordingStartFailed(_ reason: String) -> L10n { L10n("Aufzeichnung konnte nicht gestartet werden: \(reason)", "Recording could not be started: \(reason)") }
    static func writeFailed(_ reason: String) -> L10n { L10n("Schreiben fehlgeschlagen: \(reason)", "Writing failed: \(reason)") }
    static func deleteFailed(_ reason: String) -> L10n { L10n("Löschen fehlgeschlagen: \(reason)", "Deleting failed: \(reason)") }
    static let csvUnreadable = L10n("Die Datei konnte nicht gelesen werden.", "The file could not be read.")
    static let csvEmpty = L10n("Die Datei enthält keine Messzeilen.", "The file contains no data rows.")
    static let csvNoValues = L10n("Die Datei enthält keine lesbaren Zahlenwerte.", "The file contains no readable numbers.")
}

// MARK: - Diagnose-Parser

extension L10n {
    static let monitorCatalyst = L10n("Katalysator", "Catalyst")
    static let monitorCatalystHeater = L10n("Katalysator-Heizung", "Heated catalyst")
    static let monitorEvap = L10n("Tankentlüftung (EVAP)", "Evaporative system (EVAP)")
    static let monitorSecondaryAir = L10n("Sekundärluft", "Secondary air")
    static let monitorACFilter = L10n("Klimakältemittel / Partikelfilter", "A/C refrigerant / particulate filter")
    static let monitorOxygenSensor = L10n("Lambdasonde", "Oxygen sensor")
    static let monitorOxygenHeater = L10n("Lambdasonden-Heizung", "Oxygen sensor heater")
    static let monitorEGR = L10n("AGR / Ventiltrieb", "EGR / VVT")
    static let monitorNMHC = L10n("NMHC-Katalysator", "NMHC catalyst")
    static let monitorNOx = L10n("NOx-Nachbehandlung (SCR)", "NOx aftertreatment (SCR)")
    static let monitorBoost = L10n("Ladedruckregelung", "Boost pressure control")
    static let monitorExhaustSensors = L10n("Abgassensoren", "Exhaust gas sensors")
    static let monitorParticulate = L10n("Partikelfilter", "Particulate filter")
    static let monitorMisfire = L10n("Zündaussetzer", "Misfire")
    static let monitorFuelSystem = L10n("Kraftstoffsystem", "Fuel system")
    static let monitorComponents = L10n("Komponenten", "Components")
    static let ecuAll = L10n("OBD2-Gesamtabfrage", "OBD2 combined request")
    static let ecuEngine = L10n("Motor (ECM)", "Engine (ECM)")
    static let ecuTransmission = L10n("Getriebe (TCM)", "Transmission (TCM)")
    static let ecuOther = L10n("Weiteres Steuergerät", "Other control unit")
}

// MARK: - Adapter

extension L10n {
    static let phaseConnecting = L10n("Verbinde mit Adapter …", "Connecting to adapter …")
    static let phasePreparing = L10n("Adapter wird eingerichtet …", "Setting up adapter …")
    static let phaseDetecting = L10n("Fahrzeug wird erkannt …", "Detecting vehicle …")
    static let phaseWaiting = L10n("Warte auf Zündung", "Waiting for ignition")
    static let noAdapterSelected = L10n("Es ist noch kein Adapter ausgewählt.", "No adapter has been selected yet.")
    static func notELM327(_ name: String) -> L10n { L10n("„\(name)“ antwortet nicht wie ein ELM327-Adapter.", "“\(name)” does not respond like an ELM327 adapter.") }
    static let timeout = L10n("(Zeitüberschreitung)", "(timeout)")
    static let gearCalculated = L10n("Gang (berechnet)", "Gear (calculated)")
    static let customPIDOnly = L10n("nur Sonder-PID", "custom PID only")
    static let ambientPressure = L10n("Umgebungsdruck", "Ambient pressure")
    static let bluetoothOff = L10n("Bluetooth ist ausgeschaltet.", "Bluetooth is turned off.")
    static let bluetoothDenied = L10n("Bluetooth ist für PurrSpec nicht erlaubt. Aktiviere es in den iOS-Einstellungen unter PurrSpec.", "Bluetooth is not allowed for PurrSpec. Enable it in the iOS Settings under PurrSpec.")
    static let bluetoothUnsupported = L10n("Dieses Gerät unterstützt kein Bluetooth LE.", "This device does not support Bluetooth LE.")
    static let bluetoothResetting = L10n("Bluetooth startet neu …", "Bluetooth is restarting …")
    static let bluetoothUnavailable = L10n("Bluetooth ist nicht verfügbar.", "Bluetooth is not available.")
    static let unnamedAdapter = L10n("Unbenannter Adapter", "Unnamed adapter")
}

// MARK: - Manager

extension L10n {
    static let obd2Adapter = L10n("OBD2-Adapter", "OBD2 adapter")
    static let seaLevel = L10n("Meereshöhe", "sea level")
    static let warnOilPressure = L10n("Öldruck zu niedrig", "Oil pressure too low")
    static let warnCoolant = L10n("Wassertemperatur zu hoch", "Coolant temperature too high")
    static let warnOilTemp = L10n("Öltemperatur zu hoch", "Oil temperature too high")
    static let warnTransmission = L10n("Getriebetemperatur zu hoch", "Transmission temperature too high")
    static let warnBoost = L10n("Ladedruck zu hoch", "Boost pressure too high")
    static let warnRPM = L10n("Drehzahl zu hoch", "RPM too high")
    static let warnIntake = L10n("Ansaugluft zu heiß", "Intake air too hot")
    static let warnVoltageLow = L10n("Batteriespannung zu niedrig", "Battery voltage too low")
    static let warnVoltageHigh = L10n("Batteriespannung zu hoch", "Battery voltage too high")
    static func vehicleDetected(_ name: String) -> L10n { L10n("Fahrzeug erkannt: \(name)", "Vehicle detected: \(name)") }
    static let bluetoothNotReady = L10n("Bluetooth nicht bereit", "Bluetooth not ready")
    static let chooseAdapterFirst = L10n("Wähle zuerst deinen Adapter aus: im Cockpit über „Adapter verbinden“ oder im Tab Setup unter „Verbindung & Adapter“.", "Choose your adapter first: in the cockpit via “Connect adapter” or in the Setup tab under “Connection & adapter”.")
    static let liveActivitiesDisabled = L10n("Live-Aktivitäten sind deaktiviert. Aktiviere sie in den iOS-Einstellungen unter PurrSpec.", "Live Activities are turned off. Enable them in the iOS Settings under PurrSpec.")
    static let myVehicle = L10n("Mein Fahrzeug", "My vehicle")
    static func liveActivityFailed(_ reason: String) -> L10n { L10n("Live Activity konnte nicht gestartet werden: \(reason)", "Live Activity could not be started: \(reason)") }
}

// MARK: - Sprachansage

extension L10n {
    static func speakCritical(_ names: [String]) -> L10n { L10n("Achtung: \(names.joined(separator: " und ")) kritisch", "Warning: \(names.joined(separator: " and ")) critical") }
    static let speakTest = L10n("Test: Wassertemperatur kritisch", "Test: coolant temperature critical")
    static let speakOilWarm = L10n("Öl warm", "Oil warm")
    static func soundFailed(_ reason: String) -> L10n { L10n("Ton konnte nicht abgespielt werden: \(reason)", "Sound could not be played: \(reason)") }
}

// MARK: - Diagnose

extension L10n {
    static let diagNotReady = L10n("Keine Verbindung zum Fahrzeug. Verbinde den Adapter und schalte die Zündung ein.", "No connection to the vehicle. Connect the adapter and switch the ignition on.")
    static let diagBusy = L10n("Es läuft bereits eine Abfrage.", "A request is already running.")
    static let diagInterrupted = L10n("Die Verbindung wurde während der Abfrage unterbrochen.", "The connection was interrupted during the request.")
    static let diagCodeFallback = L10n("Herstellerspezifische Prüfung per Werkstatt/VCDS/OBDeleven empfohlen", "Manufacturer-specific check via workshop/VCDS/OBDeleven recommended")
    static let diagTitle = L10n("Diagnose", "Diagnostics")
    static let clearQuestion = L10n("Fehlerspeicher löschen?", "Clear fault memory?")
    static let next = L10n("Weiter", "Continue")
    static let cancel = L10n("Abbrechen", "Cancel")
    static let clearExplanation = L10n("Wurde die Fehlerursache behoben? Sonst kommt der Fehler wieder. Gelöscht werden alle abgasrelevanten OBD2-Steuergeräte gleichzeitig (Motor, ggf. Getriebe), nicht ABS, Airbag oder Komfort.", "Has the cause of the fault been fixed? Otherwise it will come back. All emission-related OBD2 control units are cleared at once (engine, possibly transmission), not ABS, airbag or comfort systems.")
    static let lastWarning = L10n("Letzte Warnung", "Final warning")
    static let clearNow = L10n("Jetzt löschen", "Clear now")
    static let clearConsequence = L10n("Alle HU/AU-Readiness-Monitore (0101) werden zurückgesetzt und springen auf „Offen“. Bis sie wieder durchgelaufen sind, kann die Abgasuntersuchung scheitern. Das lässt sich nicht rückgängig machen.", "All inspection readiness monitors (0101) are reset to “Open”. Until they have run again, the emissions test may fail. This cannot be undone.")
    static let readCodes = L10n("Fehlerspeicher auslesen", "Read fault memory")
    static let diagNeedsAdapter = L10n("Die Diagnose braucht den OBD2-Adapter als Datenquelle.", "Diagnostics need the OBD2 adapter as the data source.")
    static let readFooter = L10n("Auslesen ändert nichts am Fahrzeug. Die Live-Werte pausieren währenddessen kurz. Bei manchen Fahrzeugen antwortet über Standard-OBD2 nur das Motorsteuergerät (7E8).", "Reading changes nothing on the vehicle. Live values pause briefly meanwhile. On some vehicles only the engine control unit (7E8) answers over standard OBD2.")
    static let mil = L10n("Motorkontrollleuchte", "Check engine light")
    static let milOn = L10n("AN", "ON")
    static let off = L10n("Aus", "Off")
    static let stateOn = L10n("An", "On")
    static let codeCountECU = L10n("Anzahl laut Motorsteuergerät", "Count reported by engine ECU")
    static let noAnswerLower = L10n("keine Antwort", "no response")
    static let sinceClear = L10n("Seit Fehlerlöschen", "Since codes cleared")
    static let withMIL = L10n("Mit leuchtender MIL", "With MIL on")
    static let storedCodes = L10n("Gespeichert (Mode 03)", "Stored (mode 03)")
    static let pendingCodes = L10n("Schwebend (Mode 07)", "Pending (mode 07)")
    static func faultCount(_ count: Int) -> L10n { L10n("\(count) Fehler", count == 1 ? "1 fault" : "\(count) faults") }
    static let noFaults = L10n("Keine Fehler", "No faults")
    static let pendingNoAnswer = L10n("Schwebende Codes (Mode 07): keine Antwort", "Pending codes (mode 07): no response")
    static let storedNoAnswer = L10n("Keine schwebenden Codes. Gespeicherte Codes (Mode 03): keine Antwort", "No pending codes. Stored codes (mode 03): no response")
    static let noUsableAnswer = L10n("Keine verwertbare Antwort auf die Fehlerabfrage", "No usable response to the fault request")
    static let nothing = L10n("Keine", "None")
    static let noAnswer = L10n("Keine Antwort", "No response")
    static let noMonitors = L10n("Das Fahrzeug meldet keine Readiness-Monitore.", "The vehicle reports no readiness monitors.")
    static let ready = L10n("Bereit", "Ready")
    static let open = L10n("Offen", "Open")
    static let sparkIgnition = L10n("Otto", "Petrol")
    static let openExplanation = L10n("„Offen“ heißt: Die Selbstprüfung ist seit dem letzten Löschen noch nicht durchgelaufen.", "“Open” means the self-test has not completed since codes were last cleared.")
    static let clearCodes = L10n("Fehlerspeicher löschen (Mode 04)", "Clear fault memory (mode 04)")
    static let expertMode04 = L10n("Experte / Tuner · Mode 04", "Expert / tuner · mode 04")
    static let clearOnlyStopped = L10n("Nur bei stehendem Motor (Zündung EIN, RPM = 0) mit verbundenem Adapter.", "Only with the engine off (ignition ON, RPM = 0) and a connected adapter.")
    static let clearedPartly = L10n("Gelöscht, aber mindestens ein Steuergerät hat abgelehnt. Bitte die Karten prüfen.", "Cleared, but at least one control unit refused. Please check the cards.")
    static let cleared = L10n("Fehlerspeicher gelöscht. Der Stand oben wurde neu ausgelesen.", "Fault memory cleared. The state above has been read again.")
    static let clearRejected = L10n("Das Steuergerät hat das Löschen abgelehnt. Zündung EIN und Motor AUS prüfen.", "The control unit refused to clear. Check ignition ON and engine OFF.")
    static let clearNoAnswer = L10n("Keine Bestätigung erhalten. Die Karten oben zeigen den aktuellen Stand.", "No confirmation received. The cards above show the current state.")
    static let clearNotStopped = L10n("Nicht gelöscht: Die Drehzahl war nicht sicher 0.", "Not cleared: engine speed was not reliably 0.")
    static let notSupported = L10n("nicht unterstützt", "not supported")
    static let pollRate = L10n("Abfragerate", "Polling rate")
    static let responseTime = L10n("Ø Antwortzeit", "Avg. response time")
    static let protocolLabel = L10n("Protokoll", "Protocol")
    static let queryProtocol = L10n("Protokoll neu abfragen (ATDP)", "Query protocol again (ATDP)")
    static let noTraffic = L10n("Noch keine Kommunikation.", "No communication yet.")
    static let copied = L10n("Kopiert", "Copied")
    static let freezeRead = L10n("Freeze-Frame auslesen (Mode 02)", "Read freeze frame (mode 02)")
    static let freezeFooter = L10n("Momentaufnahme, die das Motorsteuergerät beim Auftreten eines Fehlers gespeichert hat (Frame 00). Wird nur gelesen, die Live-Werte laufen danach weiter.", "Snapshot the engine control unit stored when a fault occurred (frame 00). Read-only, live values continue afterwards.")
    static let freezeNone = L10n("Keine Freeze-Frame-Daten gespeichert", "No freeze frame data stored")
    static let freezeNoAnswer = L10n("Keine Antwort auf die Freeze-Frame-Abfrage. Bitte erneut versuchen.", "No response to the freeze frame request. Please try again.")
    static let freezeCode = L10n("Auslösender Fehlercode", "Triggering fault code")
    static let freezeManifold = L10n("Saugrohrdruck (absolut)", "Manifold pressure (absolute)")
    static let copyClipboard = L10n("In Zwischenablage kopieren", "Copy to clipboard")
    static let clearTrace = L10n("Leeren", "Clear")
}

// MARK: - Aufzeichnung

extension L10n {
    static let recordingTitle = L10n("Aufzeichnung", "Recording")
    static let stopRecording = L10n("Aufzeichnung stoppen", "Stop recording")
    static let startRecording = L10n("Aufzeichnung starten", "Start recording")
    static let runningFor = L10n("Läuft seit", "Running for")
    static let rows = L10n("Zeilen", "Rows")
    static let csvFormat = L10n("CSV-Format", "CSV format")
    static let recordingFooter = L10n("Eine Datei entsteht nur, wenn du die Aufnahme startest. Trennt die Verbindung, endet die Aufnahme. Nicht gelieferte Werte bleiben leer. Ein geändertes Format gilt ab der nächsten Aufnahme.", "A file is only created when you start recording. If the connection drops, recording ends. Values not delivered stay empty. A changed format applies from the next recording.")
    static let recordingScope = L10n("Aufnahme-Umfang", "Recording scope")
    static let scopeAll = L10n("Alle verfügbaren Werte", "All available values")
    static let scopeVisible = L10n("Nur im Cockpit sichtbare Werte", "Only values visible in the cockpit")
    static let scopeCustom = L10n("Eigene Auswahl", "Custom selection")
    static let scopeSelectAll = L10n("Alle", "All")
    static let scopeSelectNone = L10n("Keine", "None")
    static let scopeFooter = L10n("Gilt ab der nächsten Aufnahme. Ist nichts ausgewählt, werden alle verfügbaren Werte aufgezeichnet.", "Applies from the next recording. With nothing selected, all available values are recorded.")
    static let scopeLocked = L10n("Während der Aufnahme ist die Auswahl gesperrt.", "The selection is locked while recording.")
    static let noRecordings = L10n("Noch keine Aufzeichnungen.", "No recordings yet.")
    static let delete = L10n("Löschen", "Delete")
    static let logsFooter = L10n("Antippen zeigt die Kurven. Zum Löschen nach links wischen.", "Tap to see the curves. Swipe left to delete.")
    static let showsCurves = L10n("Zeigt die Kurven an", "Shows the curves")
    static let shareLog = L10n("Log teilen", "Share log")
}

// MARK: - Log-Viewer

extension L10n {
    static let loading = L10n("Lade …", "Loading …")
    static let done = L10n("Fertig", "Done")
    static let measurement = L10n("Messwert", "Measurement")
    static let duration = L10n("Dauer", "Duration")
    static func skippedRows(_ count: Int) -> L10n { L10n("\(count) beschädigte Zeilen übersprungen.", "\(count) damaged rows skipped.") }
    static let time = L10n("Zeit", "Time")
    static let valueAxis = L10n("Wert", "Value")
    static let selection = L10n("Auswahl", "Selection")
}

// MARK: - Verlauf

extension L10n {
    static let tabHistory = L10n("Verlauf", "History")
    static let timeWindow = L10n("Zeitfenster", "Time window")
    static let chartNoData = L10n("Noch keine Daten – starte die Verbindung oder Simulation im Cockpit.", "No data yet – start the connection or simulation in the cockpit.")
    static func chartUnsupported(_ name: String) -> L10n { L10n("Dieses Fahrzeug liefert keinen Wert für \(name).", "This vehicle delivers no value for \(name).") }
    static let baseline = L10n("Basis", "Baseline")
    static let threshold = L10n("Warnschwelle", "Warning threshold")
}

// MARK: - Beschleunigung

extension L10n {
    static let measurementRun = L10n("Messung", "Run")
    static let startSimulation = L10n("Simulation starten", "Start simulation")
    static let connectAdapter = L10n("Adapter verbinden", "Connect adapter")
    static let noSpeed = L10n("Dieses Fahrzeug liefert keine Geschwindigkeit (010D).", "This vehicle delivers no speed (010D).")
    static let timerSimulation = L10n("Simulation: Nach dem Scharfschalten fährt eine Testfahrt los.", "Simulation: a test drive starts after arming.")
    static let timerDisclaimer = L10n("OBD2-Messung über 010D (ca. ±0,3–0,8 s Toleranz) · Nur für abgesperrte Strecken", "OBD2 measurement via 010D (approx. ±0.3–0.8 s tolerance) · Closed tracks only")
    static let acceleration = L10n("Beschleunigung", "Acceleration")
    static let armedGo = L10n("Scharf – Gas geben!", "Armed – go!")
    static let armedAt100 = L10n("Scharf – Start bei 100 km/h", "Armed – starts at 100 km/h")
    static let armedStop = L10n("Scharf – erst anhalten (0 km/h)", "Armed – stop first (0 km/h)")
    static let armedBelow100 = L10n("Scharf – erst unter 100 km/h", "Armed – drop below 100 km/h first")
    static let timerRunning = L10n("Läuft", "Running")
    static let armAgain = L10n("Erneut scharf", "Arm again")
    static let arm = L10n("Scharfschalten", "Arm")
    static let recentRuns = L10n("Letzte Versuche", "Recent runs")
    static let runsVolatile = L10n("Die Liste verschwindet beim Beenden der App.", "The list disappears when the app quits.")
}

// MARK: - Cockpit

extension L10n {
    static let recordings = L10n("Aufzeichnungen", "Recordings")
    static let nightDimmer = L10n("Nacht-Dimmer", "Night dimmer")
    static let brightness = L10n("Helligkeit", "Brightness")
    static let closeSlider = L10n("Regler schließen", "Close slider")
    static let unlockKeys = L10n("Tastensperre aufheben", "Unlock controls")
    static let lockKeys = L10n("Tasten sperren", "Lock controls")
    static let vehicleProfile = L10n("Fahrzeug-Profil", "Vehicle profile")
    static let stopActivity = L10n("Live Activity beenden", "End Live Activity")
    static let startActivity = L10n("Live Activity starten", "Start Live Activity")
    static let disconnectedHint = L10n("Verbinde deinen OBD2-Adapter oder probiere alles mit der Simulation aus.", "Connect your OBD2 adapter or try everything with the simulation.")
    static let cancelConnect = L10n("Verbindungsversuch abbrechen", "Cancel connection attempt")
    static let sensorLimit = L10n("Drucksensor am Limit (255 kPa) – echter Ladedruck kann höher sein", "Pressure sensor at its limit (255 kPa) – actual boost may be higher")
    static func muteAlarms(_ count: Int) -> L10n { L10n("Ton quittieren (\(count))", "Mute alarm (\(count))") }
    static let muteAlarm = L10n("Ton quittieren", "Mute alarm")
    static let stop = L10n("Stopp", "Stop")
    static let connect = L10n("Verbinden", "Connect")
    static let peaksReset = L10n("Peaks Reset", "Reset peaks")
    static let stopLog = L10n("Stopp Log", "Stop log")
    static let record = L10n("Aufnahme", "Record")
    static let stopScan = L10n("Suche stoppen", "Stop scan")
    static let scan = L10n("Nach Adaptern suchen", "Scan for adapters")
    static let foundDevices = L10n("Gefundene Geräte", "Devices found")
    static let scanning = L10n("Suche läuft …", "Scanning …")
    static let noDevices = L10n("Noch keine Geräte gefunden.", "No devices found yet.")
    static let obdCompatible = L10n("OBD2-kompatibel", "OBD2 compatible")
    static let otherDevice = L10n("Anderes Bluetooth-Gerät", "Other Bluetooth device")
    static let connecting = L10n("Verbinde …", "Connecting …")
    static let noData = L10n("Keine Daten", "No data")
    static func readyOil(_ value: String) -> L10n { L10n("Frei – Öl \(value)", "Ready – oil \(value)") }
    static func warmingOil(_ value: String) -> L10n { L10n("Warmfahren – Öl \(value)", "Warming up – oil \(value)") }
}

// MARK: - Tools

extension L10n {
    static let toolDiagnostics = L10n("Diagnose & Fehlerspeicher", "Diagnostics & fault memory")
    static let toolDiagnosticsSubtitle = L10n("Steuergeräte, Readiness, Fehlercodes", "Control units, readiness, fault codes")
    static let toolTimer = L10n("Beschleunigungs-Timer", "Acceleration timer")
    static let toolTimerSubtitle = L10n("0–100 und 100–200 km/h", "0–100 and 100–200 km/h")
    static let data = L10n("Daten", "Data")
    static let toolRecording = L10n("Aufzeichnung & Logs", "Recording & logs")
    static let recordingActive = L10n("Aufnahme läuft", "Recording")
    static let toolRecordingSubtitle = L10n("CSV aufnehmen, ansehen und teilen", "Record, view and share CSV")
    static let sessionRange = L10n("Min / Max (Sitzung)", "Min / max (session)")
    static let sessionRangeEmpty = L10n("Noch keine Werte in dieser Sitzung.", "No values in this session yet.")
    static let sessionRangeReset = L10n("Min / Max zurücksetzen", "Reset min / max")
    static let sessionRangeHint = L10n("Nur im Arbeitsspeicher. Fahrzeugwechsel oder Trennen setzt die Werte zurück.", "Memory only. Switching vehicles or disconnecting resets the values.")
    static let adapterDiagnostics = L10n("Adapter-Diagnose", "Adapter diagnostics")
    static let adapterDiagnosticsSubtitle = L10n("Abfragerate, Protokoll, Rohdaten (nur im Speicher)", "Polling rate, protocol, raw data (memory only)")
    static let expert = L10n("Experte / Tuner", "Expert / tuner")
    static let onlyWithAdapter = L10n("Nur mit dem OBD2-Adapter als Quelle.", "Only with the OBD2 adapter as the source.")
}

// MARK: - Setup

extension L10n {
    static let sectionConnection = L10n("Verbindung & Adapter", "Connection & adapter")
    static let sectionVehicle = L10n("Fahrzeug-Profile & Gang", "Vehicle profiles & gears")
    static let sectionDesign = L10n("Design & Schrift", "Design & font")
    static let sectionLayout = L10n("Layout & Sichtbare Werte", "Layout & visible values")
    static let carPlayTile = L10n("CarPlay-Kachel", "CarPlay tile")
    static let sectionAlerts = L10n("Warnschwellen, Ton & Haptik", "Thresholds, sound & haptics")
    static let sectionRecording = L10n("Aufzeichnung & CSV", "Recording & CSV")
    static let sectionSystem = L10n("System & Automation", "System & automation")
    static let sectionInfo = L10n("Info & Lizenzen", "Info & licenses")
    static let appVersion = L10n("App-Version", "App version")
    static let dataSources = L10n("Datenquellen", "Data sources")
    static let standardSource = L10n("Standard-Messwerte und Diagnose nach SAE J1979", "Standard values and diagnostics according to SAE J1979")
    static let obdbPending = L10n("OBDb (CC BY-SA 4.0): noch keine Daten enthalten", "OBDb (CC BY-SA 4.0): no data included yet")
    static let settings = L10n("Einstellungen", "Settings")
    static let searchPrompt = L10n("Einstellung oder Sensor suchen", "Search setting or sensor")
    static let expandAll = L10n("Alle aufklappen", "Expand all")
    static let collapseAll = L10n("Alle zuklappen", "Collapse all")
    static func activeCount(_ active: Int, _ total: Int) -> L10n { L10n("\(active) / \(total) aktiv", "\(active) / \(total) active") }
    static func valueCount(_ count: Int) -> L10n { L10n("\(count) Werte", "\(count) values") }
    static let oil = L10n("Öl", "Oil")
    static let soundOn = L10n("Ton an", "Sound on")
    static let soundOff = L10n("Ton aus", "Sound off")
    static let csvShortGerman = L10n("CSV deutsch", "CSV German")
    static let autoStartOn = L10n("Auto-Start an", "Auto-start on")
    static let autoStartOff = L10n("Auto-Start aus", "Auto-start off")
    static let source = L10n("Quelle", "Source")
    static let liveActivityToggle = L10n("Live Activity (CarPlay-Kachel)", "Live Activity (CarPlay tile)")
    static let hideMessage = L10n("Meldung ausblenden", "Dismiss message")
    static let start = L10n("Starten", "Start")
    static let disconnect = L10n("Trennen", "Disconnect")
    static let adapterHint = L10n("Tippe auf deinen Adapter, um ihn zu verbinden. Nötig ist ein Adapter mit Bluetooth LE, eine Kopplung in den iOS-Einstellungen ist nicht erforderlich.", "Tap your adapter to connect. You need a Bluetooth LE adapter; pairing in the iOS Settings is not required.")
    static let switchToAdapter = L10n("Stelle oben die Quelle auf „Adapter“, um zu suchen und zu verbinden.", "Set the source above to “Adapter” to scan and connect.")
    static let supportedSensors = L10n("Unterstützte Sensoren dieses Fahrzeugs", "Sensors supported by this vehicle")
    static let detailConnecting = L10n("Steckt der Adapter und ist er mit keinem anderen Gerät verbunden?", "Is the adapter plugged in and not connected to another device?")
    static let detailDetecting = L10n("Das kann beim ersten Mal bis zu 20 Sekunden dauern.", "The first time this can take up to 20 seconds.")
    static let detailWaiting = L10n("Adapter ist verbunden, das Auto antwortet noch nicht.", "Adapter connected, the car is not responding yet.")
    static let sensorsAfterConnect = L10n("Wird nach dem Verbinden bei eingeschalteter Zündung angezeigt.", "Shown after connecting with the ignition on.")
    static let supported = L10n("unterstützt", "supported")
    static let sensorLimitReached = L10n("Der Drucksensor hat sein Limit von 255 kPa erreicht (rund 1,5 bar Ladedruck). Höhere Werte kann dieses Auto über den Standard nicht melden.", "The pressure sensor has reached its 255 kPa limit (about 1.5 bar of boost). This car cannot report higher values over the standard.")
    static let naturallyAspirated = L10n("Auch bei Volllast entsteht kein Überdruck. Vermutlich ist das ein Saugmotor, angezeigt wird dann der Saugrohr-Unterdruck.", "No boost even at full load. This is probably a naturally aspirated engine, so manifold vacuum is shown.")
    static let unsupportedHint = L10n("Nicht unterstützte Werte erscheinen als „n/a“ und lösen keine Warnung aus.", "Unsupported values show as “n/a” and trigger no warning.")
    static let openGarage = L10n("Garage öffnen, Export & Import", "Open garage, export & import")
    static func editProfile(_ name: String) -> L10n { L10n("„\(name)“ bearbeiten & Gang anlernen", "Edit “\(name)” & teach gears") }
    static let perVehicleHint = L10n("Skalen, Warnschwellen, Gänge und Sonder-PIDs gelten je Fahrzeug.", "Scales, thresholds, gears and custom PIDs apply per vehicle.")
    static let fontFamily = L10n("Schriftart", "Font")
    static let fontWeightLabel = L10n("Schriftstärke", "Font weight")
    static let textSize = L10n("Textgröße", "Text size")
    static let cardStyleLabel = L10n("Karten-Stil", "Card style")
    static let gaugeStyleLabel = L10n("Instrumenten-Stil", "Gauge style")
    static let peakHold = L10n("Peak-Hold-Timer", "Peak hold timer")
    static let peakHint = L10n("Doppeltipp auf ein Instrument setzt dessen Peak sofort zurück.", "Double-tap a gauge to reset its peak immediately.")
    static let layoutTemplate = L10n("Layout-Vorlage", "Layout preset")
    static func slot(_ number: Int) -> L10n { .same("Slot \(number)") }
    static func ownLayoutHint(_ name: String) -> L10n { L10n("„\(name)“ hat ein eigenes Layout. Werte, Reihenfolge, Instrumente und CarPlay-Auswahl gelten nur für dieses Fahrzeug.", "“\(name)” has its own layout. Values, order, gauges and CarPlay selection apply to this vehicle only.") }
    static let shiftLightBar = L10n("Shift-Light-Leiste", "Shift light bar")
    static let shiftLightSource = L10n("Shift-Light-Quelle", "Shift light source")
    static let shiftPoint = L10n("Schaltpunkt", "Shift point")
    static let warmUpDisplay = L10n("Warmfahr-Anzeige", "Warm-up indicator")
    static let showPeaks = L10n("Peak-Werte anzeigen", "Show peak values")
    static let pressure = L10n("Druck", "Pressure")
    static let temperature = L10n("Temperatur", "Temperature")
    static let orderOfValues = L10n("Reihenfolge der aktiven Werte", "Order of active values")
    static let visibleHint = L10n("Mindestens ein Wert bleibt aktiv. Vom Auto werden nur sichtbare Werte abgefragt, ausgeblendete können deshalb nicht warnen.", "At least one value stays active. Only visible values are requested from the car, so hidden ones cannot warn.")
    static func moveUp(_ name: String) -> L10n { L10n("\(name) nach oben", "Move \(name) up") }
    static func moveDown(_ name: String) -> L10n { L10n("\(name) nach unten", "Move \(name) down") }
    static let arrangement = L10n("Anordnung", "Arrangement")
    static func position(_ number: Int) -> L10n { L10n("Platz \(number)", "Position \(number)") }
    static let addValue = L10n("Wert hinzufügen", "Add value")
    static let removeLast = L10n("Letzten entfernen", "Remove last")
    static func thresholdsFor(_ name: String) -> L10n { L10n("Schwellen für „\(name)“", "Thresholds for “\(name)”") }
    static let oilTempWarning = L10n("Öltemperatur-Warnung", "Oil temperature warning")
    static let coolantWarning = L10n("Wassertemperatur-Warnung", "Coolant temperature warning")
    static let transmissionWarning = L10n("Getriebetemperatur-Warnung", "Transmission temperature warning")
    static let warmUpTemperature = L10n("Warmfahr-Temperatur (Öl)", "Warm-up temperature (oil)")
    static let restoreDefaults = L10n("Standardwerte wiederherstellen", "Restore defaults")
    static let warmUpHint = L10n("Warmfahr-Hinweis", "Warm-up notice")
    static let criticalWarning = L10n("Kritische Temperaturwarnung", "Critical temperature warning")
    static let voiceAnnouncement = L10n("Zusätzlich Sprachansage", "Voice announcement too")
    static let stopTestHint = L10n("Test-Hinweis stoppen", "Stop test notice")
    static let playTestHint = L10n("Test-Hinweis abspielen", "Play test notice")
    static let stopTestWarning = L10n("Test-Warnton stoppen", "Stop test alarm")
    static let playTestWarning = L10n("Test-Warnton abspielen", "Play test alarm")
    static let alarmExplanation = L10n("Der kritische Alarm wiederholt sich etwa alle 11 Sekunden, bis du ihn im Cockpit quittierst. Die rote Warnung bleibt sichtbar. Mit dem Adapter ertönt er auch bei gesperrtem iPhone, mit der Simulation nur bei geöffneter App. Vibration gibt es nur bei geöffneter App. Weitere Schwellen und „Kritisch“-Werte stehen im Profil-Editor.", "The critical alarm repeats about every 11 seconds until you mute it in the cockpit. The red warning stays visible. With the adapter it also sounds while the iPhone is locked, with the simulation only while the app is open. Vibration only while the app is open. More thresholds and “critical” values are in the profile editor.")
    static let hapticFeedback = L10n("Haptik-Feedback", "Haptic feedback")
    static let hapticHint = L10n("Kurzes Antippen bei Profilwechsel, Aufnahme, Ton quittieren, Entsperren, Fehlerlöschen und Timer.", "A short tap on profile change, recording, muting, unlocking, clearing codes and the timer.")
    static let toolsHint = L10n("Diagnose, Logs und Timer findest du im Tab „Tools“.", "Diagnostics, logs and timer are in the “Tools” tab.")
    static let csvOnlyOnDemand = L10n("CSV-Dateien entstehen nur, wenn du die Aufnahme selbst startest.", "CSV files are only created when you start recording yourself.")
    static let keepAwake = L10n("Display wach halten", "Keep display awake")
    static let autoStartActivity = L10n("Live Activity beim App-Start starten", "Start Live Activity on app launch")
    static let autoConnectAdapter = L10n("Zuletzt verbundenen Adapter automatisch verbinden", "Connect last used adapter automatically")
    static let resetDesign = L10n("Design & Layout zurücksetzen", "Reset design & layout")
    static let resetDesignQuestion = L10n("Design & Layout zurücksetzen?", "Reset design & layout?")
    static let reset = L10n("Zurücksetzen", "Reset")
    static let resetKeeps = L10n("Einheiten, gespeicherte Farben, Fahrzeug-Profile und Warnschwellen bleiben erhalten.", "Units, saved colors, vehicle profiles and thresholds are kept.")
    static let preview = L10n("Vorschau", "Preview")
    static let tooDark = L10n("Diese Farbe ist für Schwarz sehr dunkel und wird deshalb etwas heller angezeigt.", "This color is very dark on black and is therefore shown a bit lighter.")
    static let ambientFallback = L10n("Umgebungsdruck-Fallback", "Ambient pressure fallback")
    static func ownColorHint(_ name: String) -> L10n { L10n("„\(name)“ hat eine eigene Akzentfarbe. Änderungen hier gelten nur für dieses Fahrzeug.", "“\(name)” has its own accent color. Changes here apply to this vehicle only.") }
    static let saveColor = L10n("Aktuelle Farbe speichern", "Save current color")
    static let slotsFull = L10n("5/5 belegt — per langem Drücken ersetzen", "5/5 used — long-press to replace")
    static let adjustColor = L10n("Aktuelle Farbe anpassen", "Adjust current color")
    static let overwriteColor = L10n("Mit aktueller Farbe überschreiben", "Overwrite with current color")
    static func savedColor(_ hex: String) -> L10n { L10n("Gespeicherte Farbe \(hex)", "Saved color \(hex)") }
}

// MARK: - Garage

extension L10n {
    static let garage = L10n("Garage", "Garage")
    static let vehicleProfiles = L10n("Fahrzeug-Profile", "Vehicle profiles")
    static let deleteProfileQuestion = L10n("Profil löschen?", "Delete profile?")
    static func deleteNamed(_ name: String) -> L10n { L10n("„\(name)“ löschen", "Delete “\(name)”") }
    static let activatesProfile = L10n("Aktiviert dieses Fahrzeug", "Activates this vehicle")
    static func sensorCount(_ count: Int) -> L10n { L10n(count == 1 ? "1 Sensor" : "\(count) Sensoren", count == 1 ? "1 sensor" : "\(count) sensors") }
    static func editNamed(_ name: String) -> L10n { L10n("\(name) bearbeiten", "Edit \(name)") }
    static let activeMarker = L10n("Aktiv", "Active")
    static let vinLinked = L10n("FIN hinterlegt", "VIN linked")
    static let noVIN = L10n("Ohne FIN", "No VIN")
    static let edit = L10n("Bearbeiten", "Edit")
    static let duplicate = L10n("Duplizieren", "Duplicate")
    static let exportProfile = L10n("Dieses Profil exportieren", "Export this profile")
    static func moreActions(_ name: String) -> L10n { L10n("Weitere Aktionen für \(name)", "More actions for \(name)") }
    static let newFromTemplate = L10n("Neu aus Vorlage", "New from template")
    static let templatesHint = L10n("Vorlagen sind Richtwerte und frei änderbar. Es gelten die Vorgaben von Hersteller bzw. Tuner.", "Templates are guide values and freely editable. The manufacturer's or tuner's specifications apply.")
    static let backupTransfer = L10n("Sichern & Übertragen", "Backup & transfer")
    static let exportAll = L10n("Alle Profile exportieren", "Export all profiles")
    static let importProfiles = L10n("Profile importieren", "Import profiles")
    static func importedProfiles(_ count: Int) -> L10n { L10n(count == 1 ? "1 Profil importiert." : "\(count) Profile importiert.", count == 1 ? "1 profile imported." : "\(count) profiles imported.") }
    static func importFailed(_ reason: String) -> L10n { L10n("Import fehlgeschlagen: \(reason)", "Import failed: \(reason)") }
}

// MARK: - Profil-Editor

extension L10n {
    static let save = L10n("Sichern", "Save")
    static let masterData = L10n("Stammdaten", "Basics")
    static let notes = L10n("Notizen", "Notes")
    static let fuel = L10n("Kraftstoff", "Fuel")
    static let resetPeaksOnSwitch = L10n("Peaks beim Wechsel zurücksetzen", "Reset peaks on switch")
    static let vinField = L10n("FIN (17 Zeichen)", "VIN (17 characters)")
    static let takeVIN = L10n("Aktuell verbundene FIN übernehmen", "Use connected VIN")
    static let connectedCar = L10n("Verbundenes Auto", "Connected car")
    static let noVINValue = L10n("keine FIN", "no VIN")
    static let rememberAdapter = L10n("Aktuellen Adapter merken", "Remember current adapter")
    static let forgetAdapter = L10n("Adapter-Zuordnung entfernen", "Remove adapter link")
    static let vehicleDetection = L10n("Fahrzeug-Erkennung", "Vehicle detection")
    static let vinHint = L10n("Mit FIN schaltet die App beim Verbinden automatisch auf dieses Profil. Der gemerkte Adapter dient nur zur Information.", "With a VIN the app switches to this profile automatically on connect. The remembered adapter is for information only.")
    static let boostMin = L10n("Ladedruck min (bar)", "Boost min (bar)")
    static let boostMax = L10n("Ladedruck max (bar)", "Boost max (bar)")
    static let oilPressureMax = L10n("Öldruck max (bar)", "Oil pressure max (bar)")
    static let rpmMax = L10n("Drehzahl max (U/min)", "RPM max")
    static let railMax = L10n("Raildruck max (bar)", "Rail pressure max (bar)")
    static let speedMax = L10n("Geschwindigkeit max (km/h)", "Speed max (km/h)")
    static let voltageMin = L10n("Spannung min (V)", "Voltage min (V)")
    static let voltageMax = L10n("Spannung max (V)", "Voltage max (V)")
    static let scales = L10n("Skalen", "Scales")
    static let scalesHint = L10n("Alle Angaben in bar, °C und km/h. Unsinnige Bereiche werden beim Sichern korrigiert.", "All values in bar, °C and km/h. Nonsensical ranges are corrected on save.")
    static let temperatureScales = L10n("Temperatur-Skalen (°C)", "Temperature scales (°C)")
    static let oilMin = L10n("Öl min", "Oil min")
    static let oilMax = L10n("Öl max", "Oil max")
    static let waterMin = L10n("Wasser min", "Coolant min")
    static let waterMax = L10n("Wasser max", "Coolant max")
    static let transMin = L10n("Getriebe min", "Transmission min")
    static let transMax = L10n("Getriebe max", "Transmission max")
    static let intakeMin = L10n("Ansaugluft min", "Intake air min")
    static let intakeMax = L10n("Ansaugluft max", "Intake air max")
    static let firstLED = L10n("Erste LED ab (U/min)", "First LED from (RPM)")
    static let blinkFrom = L10n("Blinken ab (U/min)", "Blink from (RPM)")
    static let blinkBoost = L10n("Bei Ladedruck: blinken ab (bar)", "Boost mode: blink from (bar)")
    static let currentRatio = L10n("Aktuell (U/min pro km/h)", "Current (RPM per km/h)")
    static func gearNumber(_ gear: Int) -> L10n { L10n("Gang \(gear)", "Gear \(gear)") }
    static func takeGear(_ gear: Int) -> L10n { L10n("Gang \(gear) übernehmen", "Capture gear \(gear)") }
    static let tolerance = L10n("Toleranz (± %)", "Tolerance (± %)")
    static let deleteGears = L10n("Alle Gänge löschen", "Delete all gears")
    static let gearDetection = L10n("Gang-Erkennung", "Gear detection")
    static let gearHint = L10n("Beim Fahren im konstanten Gang mit eingekuppeltem Motor übernehmen, am besten durch den Beifahrer. Danach „Sichern“. Leere Gänge werden nie angezeigt. Den Wert „Gang“ unter „Sichtbare Werte“ einschalten.", "Capture while driving in a steady gear with the clutch engaged, ideally by your passenger. Then “Save”. Empty gears are never shown. Enable “Gear” under visible values.")
    static let warmUpUntil = L10n("Warmfahren bis Öl", "Warm-up until oil")
    static let oilCaution = L10n("Öl Achtung", "Oil caution")
    static let oilCritical = L10n("Öl Kritisch", "Oil critical")
    static let waterCaution = L10n("Wasser Achtung", "Coolant caution")
    static let waterCritical = L10n("Wasser Kritisch", "Coolant critical")
    static let transCaution = L10n("Getriebe Achtung", "Transmission caution")
    static let transCritical = L10n("Getriebe Kritisch", "Transmission critical")
    static let intakeCaution = L10n("Ansaugluft Achtung", "Intake air caution")
    static let intakeCritical = L10n("Ansaugluft Kritisch", "Intake air critical")
    static let temperatureThresholds = L10n("Warnschwellen Temperatur (°C)", "Temperature thresholds (°C)")
    static let emptyMeansOff = L10n("Ein leeres Feld bedeutet: keine Warnung.", "An empty field means: no warning.")
    static let otherThresholds = L10n("Weitere Warnschwellen", "Other thresholds")
    static let boostBar = L10n("Ladedruck (bar)", "Boost (bar)")
    static let rpmLimit = L10n("Drehzahl (U/min)", "RPM")
    static let oilPressureEnabled = L10n("Öldruck-Warnung aktiv", "Oil pressure warning on")
    static let oilPressureLow = L10n("Öldruck mindestens (bar)", "Minimum oil pressure (bar)")
    static let voltageRunning = L10n("Spannung min, Motor läuft (V)", "Voltage min, engine running (V)")
    static let voltageIdle = L10n("Spannung min, Leerlauf (V)", "Voltage min, idle (V)")
    static let useOwnLayout = L10n("Eigenes Layout für dieses Auto verwenden", "Use own layout for this car")
    static func instrument(_ number: Int) -> L10n { L10n("Instrument \(number)", "Gauge \(number)") }
    static let visibleValuesOrder = L10n("Sichtbare Werte & Reihenfolge", "Visible values & order")
    static let carPlayChoice = L10n("CarPlay-Kachel (2 bis 4 Werte)", "CarPlay tile (2 to 4 values)")
    static let deleteProfile = L10n("Profil löschen", "Delete profile")
    static let targetValue = L10n("Zielwert", "Target value")
    static let commandField = L10n("Befehl, z. B. 22 xx xx", "Command, e.g. 22 xx xx")
    static let absolutePressure = L10n("Formel liefert Absolutdruck", "Formula yields absolute pressure")
    static let request = L10n("Abfrage", "Request")
    static let canHeaderField = L10n("CAN-Header, z. B. 7E1", "CAN header, e.g. 7E1")
    static let responseHeaderField = L10n("Antwort-Header, z. B. 7E9", "Response header, e.g. 7E9")
    static let interval = L10n("Abfrage alle (Sekunden)", "Request every (seconds)")
    static let ecuOptional = L10n("Steuergerät (optional)", "Control unit (optional)")
    static let headerHint = L10n("7E0 ist üblicherweise der Motor, 7E1 das Getriebe. Ohne Header wird normal abgefragt.", "7E0 is usually the engine, 7E1 the transmission. Without a header the request is sent normally.")
    static let formulaField = L10n("Formel, z. B. (A*256+B)/10-40", "Formula, e.g. (A*256+B)/10-40")
    static let minimumBytes = L10n("Datenbytes mindestens", "Minimum data bytes")
    static let anyCount = L10n("egal", "any")
    static let conversionNote = L10n("Notiz zur Umrechnung", "Conversion note")
    static let formula = L10n("Formel", "Formula")
    static let formulaHint = L10n("Erlaubt sind die Datenbytes A bis Z, Zahlen, + - * / und Klammern. Das Ergebnis muss in der Einheit des Zielwerts sein, zum Beispiel bar, °C, U/min, km/h, %, V, g, hPa, km oder min.", "Allowed: data bytes A to Z, numbers, + - * / and parentheses. The result must be in the unit of the target value, for example bar, °C, RPM, km/h, %, V, g, hPa, km or min.")
    static let sampleBytes = L10n("Beispiel-Bytes, z. B. 0A 28", "Sample bytes, e.g. 0A 28")
    static let result = L10n("Ergebnis", "Result")
    static let formulaTester = L10n("Live-Formel-Tester", "Live formula tester")
    static let sampleHint = L10n("Gib nur die Datenbytes hinter Modus und PID ein. A ist das erste Byte.", "Enter only the data bytes after mode and PID. A is the first byte.")
    static let invalidHex = L10n("Ungültige Hex-Bytes", "Invalid hex bytes")
    static let tooFewBytes = L10n("Zu wenige Bytes", "Too few bytes")
    static let implausible = L10n("unplausibel", "implausible")
    static let offPlaceholder = L10n("aus", "off")
    static let ownAccent = L10n("Eigene Akzentfarbe für dieses Auto", "Own accent color for this car")
    static let accentColor = L10n("Akzentfarbe", "Accent color")
    static let ownAccentHint = L10n("Gilt in App und CarPlay-Kachel, solange dieses Auto aktiv ist. Die globale Farbe und die Speicherplätze bleiben erhalten. Übernommen wird mit „Sichern“.", "Applies in the app and the CarPlay tile while this car is active. The global color and saved slots are kept. Applied with “Save”.")
    static let ambientFallbackBar = L10n("Umgebungsdruck-Fallback 0133 (bar)", "Ambient pressure fallback 0133 (bar)")
    static let preferBoostPID = L10n("Lade-Sonder-PID bevorzugen", "Prefer custom boost PID")
    static let addPID = L10n("Sonder-PID hinzufügen", "Add custom PID")
    static let pidHint = L10n("Trage nur Adressen ein, die für genau dein Steuergerät bestätigt sind. Änderungen erst mit „Sichern“ übernehmen.", "Only enter addresses confirmed for exactly your control unit. Changes apply after “Save”.")
}

// MARK: - Live Activity

extension L10n {
    static let staleData = L10n("Daten veraltet", "Stale data")
    static let warmingUp = L10n("Warmfahren", "Warming up")
}

// MARK: - Kurzbefehle

extension L10n {
    static let intentNotReady = L10n("PurrSpec ist noch nicht bereit. Öffne die App und versuche es erneut.", "PurrSpec is not ready yet. Open the app and try again.")
}

// MARK: - Fahrzeugwechsel

extension L10n {
    static let guestName = L10n("Gast", "Guest")
    static let guestMode = L10n("Standard / Gast (ohne Profil)", "Standard / guest (no profile)")
    static let guestHint = L10n("Nur Standard-OBD2, ändert kein gespeichertes Profil", "Standard OBD2 only, changes no saved profile")
    static let newVehicle = L10n("Neues Fahrzeug anlegen", "Add new vehicle")
    static let newVehicleTitle = L10n("Neues Fahrzeug", "New vehicle")
    static let manageGarage = L10n("Garage verwalten", "Manage garage")
    static let switchVehicle = L10n("Fahrzeug wechseln", "Switch vehicle")
    static let newCarDetected = L10n("Neues Auto erkannt", "New car detected")
    static let vinShort = L10n("FIN", "VIN")
    static let createAsProfile = L10n("Als neues Profil anlegen", "Create new profile")
    static let useStandard = L10n("Standard nutzen", "Use standard")
    static func linkWith(_ name: String) -> L10n { L10n("Mit „\(name)“ verknüpfen", "Link to “\(name)”") }
    static let shortNameField = L10n("Kurzname fürs Cockpit (optional)", "Short name for cockpit (optional)")
    static let guestEditHint = L10n("Gast-Modus: Änderungen gelten nur bis zum nächsten Fahrzeugwechsel oder App-Neustart.", "Guest mode: changes last only until the next vehicle switch or app restart.")
}

// MARK: - Aufzeichnungen ansehen

extension L10n {
    static let zoomAll = L10n("Gesamt", "All")
    static let zoomReset = L10n("Zoom zurücksetzen", "Reset zoom")
    static let chartGestureHint = L10n("Zwei Finger zoomen, wischen verschiebt, antippen zeigt den Wert.", "Pinch to zoom, swipe to pan, tap to show the value.")
    static func valueEndsAt(_ last: String, _ end: String) -> L10n {
        L10n("Dieser Messwert wurde nur bis \(last) geliefert, die Datei läuft bis \(end).", "This value was only delivered until \(last), the file runs to \(end).")
    }
    static let rpmUnit = L10n("U/min", "rpm")
}

// MARK: - Sensorliste

extension L10n {
    static let moreSensors = L10n("Weitere Sensoren (nicht unterstützt / Code nötig)", "More sensors (unsupported / code needed)")
    static let sensorNotReported = L10n("Nicht gemeldet", "Not reported")
    static let sensorNeedsPID = L10n("Sonder-PID nötig", "Custom PID needed")
    static func activeAvailable(_ active: Int, _ available: Int) -> L10n {
        L10n("\(active) aktiv (\(available) verfügbar)", "\(active) active (\(available) available)")
    }
}

// MARK: - Extra-Sensoren

extension L10n {
    static func standardLimitReached(_ value: String) -> L10n { L10n("Standard-Limit \(value) erreicht", "Standard limit of \(value) reached") }
    static let searchExtras = L10n("Nach Extras suchen", "Search for extras")
    static let extrasTitle = L10n("Extra-Sensoren", "Extra sensors")
    static let extrasBrand = L10n("Marke", "Brand")
    static let extrasBrandUnknown = L10n("Andere / unbekannt", "Other / unknown")
    static let extrasStart = L10n("Suche starten", "Start search")
    static let extrasIntro = L10n("Liest nur. Die Live-Werte pausieren währenddessen ein paar Sekunden.", "Read-only. Live values pause for a few seconds meanwhile.")
    static let extrasNeedsConnection = L10n("Verbinde zuerst den Adapter und schalte die Zündung ein.", "Connect the adapter and switch the ignition on first.")
    static let extrasInterrupted = L10n("Die Suche wurde unterbrochen. Bitte erneut starten.", "The search was interrupted. Please start again.")
    static let extrasCancelled = L10n("Suche abgebrochen.", "Search cancelled.")
    static let extrasSimulation = L10n("Simulation: Das sind Beispieltreffer.", "Simulation: these are sample results.")
    static func extrasSummary(_ checked: Int, _ hits: Int) -> L10n { L10n("\(checked) geprüft · \(hits) Treffer", "\(checked) checked · \(hits) found") }
    static let extrasCheckValue = L10n("Kurz auf Plausibilität prüfen", "Briefly check that it is plausible")
    static let extrasMoreCodes = L10n("Weitere markenspezifische Codes können über „Experte / Tuner“ oder ein JSON-Profil ergänzt werden.", "More brand-specific codes can be added via “Expert / tuner” or a JSON profile.")
    static let extrasNoBoost = L10n("Kein erweiterter Ladedruck gefunden. Eigene Codes: „Experte / Tuner“ im Fahrzeug-Profil.", "No extended boost found. Own codes: “Expert / tuner” in the vehicle profile.")
    static let extrasEngine = L10n("Motorart", "Engine type")
    static let extrasEngineAll = L10n("Alle", "All")
    static let extrasEngineGasoline = L10n("Benziner", "Petrol")
    static let extrasEngineDiesel = L10n("Diesel", "Diesel")
    static let extrasEngineSuggested = L10n("Vorschlag für dieses Auto, jederzeit umschaltbar", "Suggested for this car, can be changed any time")
    static let extrasEngineHint = L10n("Überspringt Werte, die nicht zur Motorart passen.", "Skips values that do not match the engine type.")
    static let extrasSelectHint = L10n("Community-Werte und Werte mit Prüfhinweis sind nicht vorausgewählt. Hake an, was stimmt.", "Community values and values with a note are not preselected. Tick what is correct.")
    static let extrasCheckAll = L10n("Alle prüfen", "Check all")
    static let extrasCheckAllHint = L10n("Aus: Nach dem ersten Treffer je Messwert werden Ersatz-Vorlagen übersprungen. An: prüft alles und wartet länger auf langsame Steuergeräte.", "Off: after the first match per value, alternative templates are skipped. On: checks everything and waits longer for slow control units.")
    static func extrasSkipped(_ count: Int) -> L10n { L10n("\(count) übersprungen", "\(count) skipped") }
    static let extrasCommunity = L10n("Community-Vorlage — bitte kurz prüfen", "Community template — please check briefly")
    static func extrasModelYears(_ first: Int, _ last: Int) -> L10n { L10n("Modelljahre \(first)–\(last)", "Model years \(first)–\(last)") }
    static let extendedAddressField = L10n("Erweiterte Adresse (BMW, optional)", "Extended address (BMW, optional)")
    static let pidExtendedAddress = L10n("Erweiterte Adresse: 2 Hex-Zeichen, nur mit CAN-Header.", "Extended address: 2 hex characters, only with a CAN header.")
    static let extrasModel = L10n("Modell", "Model")
    static let extrasModelAll = L10n("Nicht gewählt", "Not selected")
    static let extrasModelHint = L10n("Mit gewähltem Modell probiert die Suche zusätzlich dessen Community-Codes, und zwar zuerst.", "With a model selected, the search also tries its community codes, and tries them first.")
    static func extrasSource(_ name: String) -> L10n { L10n("Quelle: \(name)", "Source: \(name)") }
    static let extrasAdopt = L10n("Ausgewählte übernehmen", "Add selected")
    static func extrasSavedTo(_ name: String) -> L10n { L10n("Wird im Profil „\(name)“ gespeichert.", "Saved to the profile “\(name)”.") }
    static let extraOilTemp = L10n("Motoröltemperatur (Standard)", "Engine oil temperature (standard)")
    static let extraBoostExtended = L10n("Ladedruck erweitert", "Extended boost pressure")
    static let extraOilTempVAG1 = L10n("Motoröltemperatur (VAG 11BE)", "Engine oil temperature (VAG 11BE)")
    static let extraOilTempVAG2 = L10n("Motoröltemperatur (VAG 11BD)", "Engine oil temperature (VAG 11BD)")
    static let extraDSGTemp = L10n("DSG-Öltemperatur", "DSG oil temperature")
    static func extraEGT(bank: Int, sensor: Int) -> L10n { L10n("Abgastemperatur Bank \(bank) (Sensor \(sensor))", "Exhaust gas temperature bank \(bank) (sensor \(sensor))") }
    static let extraDPFPressure = L10n("DPF-Differenzdruck (Standard)", "DPF differential pressure (standard)")
    static let extraDPFTempInlet = L10n("DPF-Temperatur (Eingang)", "DPF temperature (inlet)")
    static let extraDPFTempOutlet = L10n("DPF-Temperatur (Ausgang)", "DPF temperature (outlet)")
    static let extraNoteDashOil = L10n("Bitte kurz gegen Tacho-Öltemp prüfen", "Please compare with the oil temperature in the dashboard")
    static let extraNoteDSG = L10n("Nur bei passendem DSG — kurz prüfen", "Only with a matching DSG — please check")
}
