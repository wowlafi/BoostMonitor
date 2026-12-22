import SwiftUI

struct SettingsView: View {
    @Environment(TelemetryManager.self) private var manager
    @AppStorage(SettingsKey.keepDisplayAwake) private var keepDisplayAwake = false
    @AppStorage(SettingsKey.shiftLightSource) private var shiftLightSource = ShiftLightSource.engineRPM
    @AppStorage(SettingsKey.shiftPointRPM) private var shiftPointRPM = 6_200.0

    var body: some View {
        NavigationStack {
            Form {
                dataSourceSection
                liveActivitySection
                appearanceSection
                thresholdSection
                shiftLightSection
                displaySection
            }
            .scrollContentBackground(.hidden)
            .background(Theme.Colors.background)
            .navigationTitle("Einstellungen")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    // MARK: Datenquelle

    private var dataSourceSection: some View {
        @Bindable var manager = manager

        return Section {
            Picker("Datenquelle", selection: $manager.dataSourceMode) {
                ForEach(DataSourceMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)

            Button(manager.isRunning ? "Simulation stoppen" : "Simulation starten") {
                manager.toggleDataSource()
            }
            .disabled(manager.dataSourceMode == .obd2)
        } header: {
            Text("Datenquelle")
        } footer: {
            Text("Die Bluetooth-Verbindung zum echten OBD2-Adapter folgt in Phase 4.")
        }
        .listRowBackground(Theme.Colors.card)
    }

    private var liveActivitySection: some View {
        Section("Live Activity (CarPlay)") {
            Button(manager.isLiveActivityActive ? "Live Activity stoppen" : "Live Activity starten") {
                manager.toggleLiveActivity()
            }
            if let errorMessage = manager.errorMessage {
                Text(errorMessage)
                    .foregroundStyle(Theme.Colors.statusCritical)
                Button("Meldung ausblenden") {
                    manager.clearError()
                }
            }
        }
        .listRowBackground(Theme.Colors.card)
    }

    // MARK: Darstellung

    private var appearanceSection: some View {
        @Bindable var manager = manager

        return Section("Darstellung") {
            Picker("CarPlay-Layout", selection: $manager.displaySettings.tileLayout) {
                ForEach(TileLayout.allCases) { layout in
                    Text(layout.title).tag(layout)
                }
            }
            Picker("Akzentfarbe", selection: $manager.displaySettings.accentTheme) {
                ForEach(AccentTheme.allCases) { theme in
                    Text(theme.title).tag(theme)
                }
            }
            Picker("Druck", selection: $manager.displaySettings.pressureUnit) {
                ForEach(PressureUnit.allCases) { unit in
                    Text(unit.symbol).tag(unit)
                }
            }
            Picker("Temperatur", selection: $manager.displaySettings.temperatureUnit) {
                ForEach(TemperatureUnit.allCases) { unit in
                    Text(unit.symbol).tag(unit)
                }
            }
        }
        .listRowBackground(Theme.Colors.card)
    }

    // MARK: Schwellen

    private var thresholdSection: some View {
        @Bindable var manager = manager

        return Section {
            temperatureSlider(
                "Öltemperatur-Warnung",
                value: $manager.thresholds.oilTemperature,
                range: WarningThresholds.oilRange
            )
            temperatureSlider(
                "Wassertemperatur-Warnung",
                value: $manager.thresholds.coolantTemperature,
                range: WarningThresholds.coolantRange
            )
            temperatureSlider(
                "Warmfahr-Temperatur (Öl)",
                value: $manager.thresholds.warmOilTemperature,
                range: WarningThresholds.warmUpRange
            )
            Button("Standardwerte wiederherstellen") {
                manager.thresholds = WarningThresholds()
            }
        } header: {
            Text("Warnschwellen")
        } footer: {
            Text("„Kritisch“ liegt beim Öl 10 °C und beim Wasser 7 °C über der Warnschwelle.")
        }
        .listRowBackground(Theme.Colors.card)
    }

    private func temperatureSlider(
        _ title: String,
        value: Binding<Double>,
        range: ClosedRange<Double>
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            LabeledContent(title) {
                Text(manager.displaySettings.formatted(value.wrappedValue, for: .oilTemperature))
                    .monospacedDigit()
            }
            Slider(value: value, in: range, step: 1) {
                Text(title)
            }
        }
    }

    // MARK: LED-Leiste

    private var shiftLightSection: some View {
        Section("LED-Leiste") {
            Picker("Gekoppelt an", selection: $shiftLightSource) {
                ForEach(ShiftLightSource.allCases) { source in
                    Text(source.title).tag(source)
                }
            }
            if shiftLightSource == .engineRPM {
                VStack(alignment: .leading, spacing: 4) {
                    LabeledContent("Schaltpunkt") {
                        Text("\(Int(shiftPointRPM)) rpm")
                            .monospacedDigit()
                    }
                    Slider(value: $shiftPointRPM, in: 3_000...8_000, step: 100) {
                        Text("Schaltpunkt")
                    }
                }
            }
        }
        .listRowBackground(Theme.Colors.card)
    }

    private var displaySection: some View {
        Section {
            Toggle("Display wach halten", isOn: $keepDisplayAwake)
        } footer: {
            Text("Verhindert die automatische Bildschirmsperre, solange BoostMonitor geöffnet ist.")
        }
        .listRowBackground(Theme.Colors.card)
    }
}
