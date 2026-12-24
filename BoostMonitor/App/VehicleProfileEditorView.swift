import SwiftUI

// MARK: - Profil-Editor

/// Bearbeitet eine Kopie des Profils. Gespeichert wird erst mit „Sichern“.
struct VehicleProfileEditorView: View {
    @Environment(TelemetryManager.self) private var manager
    @Environment(\.dismiss) private var dismiss
    @State private var draft: VehicleProfile
    @State private var isConfirmingDeletion = false

    init(profile: VehicleProfile) {
        _draft = State(initialValue: profile)
    }

    private var accent: Color { manager.config.accentColor }

    var body: some View {
        Form {
            baseSection
            identificationSection
            scaleSection
            temperatureScaleSection
            shiftLightSection
            gearSection
            temperatureLimitSection
            otherLimitSection
            obdSection
            layoutSection
            if draft.usesOwnLayout {
                layoutValueSection
                carPlaySection
            }
            actionSection
        }
        .dashFont(16)
        .scrollContentBackground(.hidden)
        .background(Theme.Colors.background)
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle(draft.name.isEmpty ? "Fahrzeug" : draft.name)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { manager.setGearCalibration(active: true) }
        .onDisappear { manager.setGearCalibration(active: false) }
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Sichern") {
                    manager.profileStore.update(draft)
                    dismiss()
                }
            }
        }
    }

    // MARK: Stammdaten

    private var baseSection: some View {
        Section("Stammdaten") {
            TextField("Name", text: $draft.name)
            TextField("Notizen", text: $draft.notes, axis: .vertical)
            Picker("Kraftstoff", selection: $draft.fuelType) {
                ForEach(FuelType.allCases) { fuel in
                    Text(fuel.title).tag(fuel)
                }
            }
            Toggle("Peaks beim Wechsel zurücksetzen", isOn: $draft.resetPeaksOnSwitch)
                .tint(accent)
        }
        .listRowBackground(Theme.Colors.card)
    }

    private var identificationSection: some View {
        let vin = manager.adapterState.vin

        return Section {
            TextField("FIN (17 Zeichen)", text: optionalText(\.linkedVIN))
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
            Button("Aktuell verbundene FIN übernehmen") {
                draft.linkedVIN = vin
            }
            .disabled(vin == nil)
            LabeledContent("Verbundenes Auto", value: vin ?? "keine FIN")
            Button("Aktuellen Adapter merken") {
                draft.linkedAdapterIdentifier = manager.adapterState.activeDeviceID?.uuidString
            }
            .disabled(manager.adapterState.activeDeviceID == nil)
            if draft.linkedAdapterIdentifier != nil {
                Button("Adapter-Zuordnung entfernen", role: .destructive) {
                    draft.linkedAdapterIdentifier = nil
                }
            }
        } header: {
            Text("Fahrzeug-Erkennung")
        } footer: {
            Text("Mit FIN schaltet die App beim Verbinden automatisch auf dieses Profil. Der gemerkte Adapter dient nur zur Information.")
        }
        .listRowBackground(Theme.Colors.card)
    }

    // MARK: Skalen

    private var scaleSection: some View {
        Section {
            NumberRow("Ladedruck min (bar)", value: $draft.scales.boostMinBar)
            NumberRow("Ladedruck max (bar)", value: $draft.scales.boostMaxBar)
            NumberRow("Öldruck max (bar)", value: $draft.scales.oilPressureMaxBar)
            NumberRow("Drehzahl max (U/min)", value: $draft.scales.rpmMax)
            NumberRow("Raildruck max (bar)", value: $draft.scales.railPressureMaxBar)
            NumberRow("Geschwindigkeit max (km/h)", value: $draft.scales.speedMax)
            NumberRow("Spannung min (V)", value: $draft.scales.voltageMin)
            NumberRow("Spannung max (V)", value: $draft.scales.voltageMax)
        } header: {
            Text("Skalen")
        } footer: {
            Text("Alle Angaben in bar, °C und km/h. Unsinnige Bereiche werden beim Sichern korrigiert.")
        }
        .listRowBackground(Theme.Colors.card)
    }

    private var temperatureScaleSection: some View {
        Section("Temperatur-Skalen (°C)") {
            NumberRow("Öl min", value: $draft.scales.oilTempMinC)
            NumberRow("Öl max", value: $draft.scales.oilTempMaxC)
            NumberRow("Wasser min", value: $draft.scales.coolantTempMinC)
            NumberRow("Wasser max", value: $draft.scales.coolantTempMaxC)
            NumberRow("Getriebe min", value: $draft.scales.transmissionTempMinC)
            NumberRow("Getriebe max", value: $draft.scales.transmissionTempMaxC)
            NumberRow("Ansaugluft min", value: $draft.scales.intakeTempMinC)
            NumberRow("Ansaugluft max", value: $draft.scales.intakeTempMaxC)
        }
        .listRowBackground(Theme.Colors.card)
    }

    private var shiftLightSection: some View {
        Section("Shift-Light") {
            NumberRow("Erste LED ab (U/min)", value: $draft.scales.shiftLightStartRpm)
            NumberRow("Blinken ab (U/min)", value: $draft.scales.shiftLightRedlineRpm)
            NumberRow("Bei Ladedruck: blinken ab (bar)", value: $draft.scales.shiftLightBoostMaxBar)
        }
        .listRowBackground(Theme.Colors.card)
    }

    // MARK: Gänge

    private var gearSection: some View {
        let ratio = manager.currentGearRatio

        return Section {
            LabeledContent("Aktuell (U/min pro km/h)") {
                Text(ratio.map { TelemetryMetric.format($0, digits: 1) } ?? "––")
                    .monospacedDigit()
            }
            ForEach(Array(VehicleProfile.gearNumbers), id: \.self) { gear in
                VStack(alignment: .leading, spacing: 6) {
                    OptionalNumberRow("Gang \(gear)", value: gearRatio(gear))
                    Button("Gang \(gear) übernehmen") {
                        if let current = manager.currentGearRatio {
                            draft.gearRatios[gear] = (current * 10).rounded() / 10
                        }
                    }
                    // Ohne eigenen Stil würde ein Tipp auf die Zeile den Wert übernehmen.
                    .buttonStyle(.borderless)
                    .disabled(ratio == nil)
                }
            }
            NumberRow("Toleranz (± %)", value: $draft.gearTolerancePercent)
            if !draft.gearRatios.isEmpty {
                Button("Alle Gänge löschen", role: .destructive) {
                    draft.gearRatios = [:]
                }
            }
        } header: {
            Text("Gang-Erkennung")
        } footer: {
            Text("Beim Fahren im konstanten Gang mit eingekuppeltem Motor übernehmen, am besten durch den Beifahrer. Danach „Sichern“. Leere Gänge werden nie angezeigt. Den Wert „Gang“ unter „Sichtbare Werte“ einschalten.")
        }
        .listRowBackground(Theme.Colors.card)
    }

    private func gearRatio(_ gear: Int) -> Binding<Double?> {
        Binding(
            get: { draft.gearRatios[gear] },
            set: { draft.gearRatios[gear] = $0 }
        )
    }

    // MARK: Warnschwellen

    private var temperatureLimitSection: some View {
        Section {
            OptionalNumberRow("Warmfahren bis Öl", value: $draft.limits.warmUpOilTempC)
            OptionalNumberRow("Öl Achtung", value: $draft.limits.oilTempCautionC)
            OptionalNumberRow("Öl Kritisch", value: $draft.limits.oilTempCriticalC)
            OptionalNumberRow("Wasser Achtung", value: $draft.limits.coolantTempCautionC)
            OptionalNumberRow("Wasser Kritisch", value: $draft.limits.coolantTempCriticalC)
            OptionalNumberRow("Getriebe Achtung", value: $draft.limits.transmissionTempCautionC)
            OptionalNumberRow("Getriebe Kritisch", value: $draft.limits.transmissionTempCriticalC)
            OptionalNumberRow("Ansaugluft Achtung", value: $draft.limits.intakeTempCautionC)
            OptionalNumberRow("Ansaugluft Kritisch", value: $draft.limits.intakeTempCriticalC)
        } header: {
            Text("Warnschwellen Temperatur (°C)")
        } footer: {
            Text("Ein leeres Feld bedeutet: keine Warnung.")
        }
        .listRowBackground(Theme.Colors.card)
    }

    private var otherLimitSection: some View {
        Section("Weitere Warnschwellen") {
            OptionalNumberRow("Ladedruck (bar)", value: $draft.limits.boostWarningBar)
            OptionalNumberRow("Drehzahl (U/min)", value: $draft.limits.rpmWarningRpm)
            Toggle("Öldruck-Warnung aktiv", isOn: $draft.limits.oilPressureWarningEnabled)
                .tint(accent)
            OptionalNumberRow("Öldruck mindestens (bar)", value: $draft.limits.oilPressureWarningLowBar)
            OptionalNumberRow("Spannung min, Motor läuft (V)", value: $draft.limits.voltageLowRunningV)
            OptionalNumberRow("Spannung min, Leerlauf (V)", value: $draft.limits.voltageLowIdleV)
            OptionalNumberRow("Spannung max (V)", value: $draft.limits.voltageHighV)
        }
        .listRowBackground(Theme.Colors.card)
    }

    // MARK: OBD2 und Sonder-PIDs

    private var obdSection: some View {
        Section {
            NumberRow("Umgebungsdruck-Fallback (bar)", value: $draft.ambientPressureFallbackBar)
            Toggle("Lade-Sonder-PID bevorzugen", isOn: $draft.preferCustomBoostPID)
                .tint(accent)
            ForEach(draft.customPIDs) { definition in
                NavigationLink {
                    CustomPIDEditorView(definition: pidBinding(definition.id))
                } label: {
                    pidLabel(definition)
                }
                .swipeActions {
                    Button("Löschen", role: .destructive) {
                        draft.customPIDs.removeAll { $0.id == definition.id }
                    }
                }
            }
            Button {
                draft.customPIDs.append(CustomPIDDefinition())
            } label: {
                Label("Sonder-PID hinzufügen", systemImage: "plus")
            }
        } header: {
            Text("OBD2 & Sonder-PIDs")
        } footer: {
            Text("Trage nur Adressen ein, die für genau dein Steuergerät bestätigt sind. Änderungen erst mit „Sichern“ übernehmen.")
        }
        .listRowBackground(Theme.Colors.card)
    }

    private func pidLabel(_ definition: CustomPIDDefinition) -> some View {
        let error = definition.validationError
        let state = definition.isEnabled ? "" : " · aus"
        let summary = "\(definition.targetMetric.title) · \(definition.normalizedCommand)\(state)"
        let color = error == nil ? Theme.Colors.textSecondary : Theme.Colors.statusCaution

        return VStack(alignment: .leading, spacing: 2) {
            Text(definition.name)
            Text(error ?? summary)
                .dashFont(12)
                .foregroundStyle(color)
        }
    }

    private func pidBinding(_ id: UUID) -> Binding<CustomPIDDefinition> {
        Binding(
            get: { draft.customPIDs.first { $0.id == id } ?? CustomPIDDefinition() },
            set: { newValue in
                if let index = draft.customPIDs.firstIndex(where: { $0.id == id }) {
                    draft.customPIDs[index] = newValue
                }
            }
        )
    }

    private func optionalText(_ keyPath: WritableKeyPath<VehicleProfile, String?>) -> Binding<String> {
        Binding(
            get: { draft[keyPath: keyPath] ?? "" },
            set: { draft[keyPath: keyPath] = $0.isEmpty ? nil : $0 }
        )
    }

    // MARK: Eigenes Layout

    private var layoutSection: some View {
        Section {
            Toggle(
                "Eigenes Layout für dieses Auto verwenden",
                isOn: Binding(
                    get: { draft.usesOwnLayout },
                    set: { isOn in
                        draft.usesOwnLayout = isOn
                        if isOn, draft.layout == nil {
                            draft.layout = manager.config.metricLayout
                        }
                    }
                )
            )
            .tint(accent)
            if draft.usesOwnLayout {
                Picker("Instrument 1", selection: Binding(
                    get: { layoutConfig.slot1 },
                    set: { metric in changeLayout { $0.setSlot1(metric) } }
                )) {
                    ForEach(layoutConfig.visibleMetrics) { metric in
                        Text(metric.title).tag(metric)
                    }
                }
                if let second = layoutConfig.slot2 {
                    Picker("Instrument 2", selection: Binding(
                        get: { second },
                        set: { metric in changeLayout { $0.setSlot2(metric) } }
                    )) {
                        ForEach(layoutConfig.visibleMetrics) { metric in
                            Text(metric.title).tag(metric)
                        }
                    }
                }
            }
        } header: {
            Text("Layout")
        }
        .listRowBackground(Theme.Colors.card)
    }

    /// Das Layout des Entwurfs, verpackt in die Logik der Dashboard-Konfiguration.
    private var layoutConfig: DashboardConfig {
        var config = DashboardConfig()
        if let layout = draft.layout {
            config.metricLayout = layout
        }
        return config
    }

    private func changeLayout(_ change: (inout DashboardConfig) -> Void) {
        var config = layoutConfig
        change(&config)
        draft.layout = config.metricLayout
    }

    private var layoutValueSection: some View {
        Section("Sichtbare Werte & Reihenfolge") {
            ForEach(layoutConfig.metricOrder) { metric in
                layoutRow(metric)
            }
        }
        .listRowBackground(Theme.Colors.card)
    }

    private func layoutRow(_ metric: TelemetryMetric) -> some View {
        HStack(spacing: 12) {
            Toggle(metric.title, isOn: Binding(
                get: { layoutConfig.isVisible(metric) },
                set: { isOn in changeLayout { $0.setVisible(isOn, for: metric) } }
            ))
            .tint(accent)

            Button {
                changeLayout { $0.move(metric, by: -1) }
            } label: {
                Image(systemName: "chevron.up")
                    .frame(width: 30, height: 34)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("\(metric.title) nach oben")

            Button {
                changeLayout { $0.move(metric, by: 1) }
            } label: {
                Image(systemName: "chevron.down")
                    .frame(width: 30, height: 34)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("\(metric.title) nach unten")
        }
    }

    private var carPlaySection: some View {
        Section("CarPlay-Kachel (2 bis 4 Werte)") {
            ForEach(layoutConfig.metricOrder.filter { !TelemetryMetric.addedInPhase6.contains($0) }) { metric in
                carPlayRow(metric)
            }
        }
        .listRowBackground(Theme.Colors.card)
    }

    private func carPlayRow(_ metric: TelemetryMetric) -> some View {
        let position = layoutConfig.carPlayMetrics.firstIndex(of: metric)

        return Button {
            changeLayout { $0.toggleCarPlayMetric(metric) }
        } label: {
            HStack {
                Text(metric.title)
                    .foregroundStyle(Theme.Colors.textPrimary)
                Spacer()
                Image(systemName: position.map { "\($0 + 1).circle.fill" } ?? "circle")
                    .foregroundStyle(position == nil ? Theme.Colors.textInactive : accent)
            }
        }
    }

    // MARK: Aktionen

    private var actionSection: some View {
        Section {
            ShareLink(
                item: manager.profileStore.exportData(of: draft),
                preview: SharePreview(draft.name)
            ) {
                Label("Dieses Profil exportieren", systemImage: "square.and.arrow.up")
            }
            Button("Duplizieren") {
                manager.profileStore.duplicate(draft.id)
                dismiss()
            }
            if manager.profileStore.profiles.count > 1 {
                Button("Profil löschen", role: .destructive) {
                    isConfirmingDeletion = true
                }
                .confirmationDialog(
                    "Profil löschen?",
                    isPresented: $isConfirmingDeletion,
                    titleVisibility: .visible
                ) {
                    Button("Löschen", role: .destructive) {
                        manager.profileStore.delete(draft.id)
                        dismiss()
                    }
                    Button("Abbrechen", role: .cancel) {}
                }
            }
        }
        .listRowBackground(Theme.Colors.card)
    }
}

// MARK: - Sonder-PID-Editor

private struct CustomPIDEditorView: View {
    @Binding var definition: CustomPIDDefinition
    @State private var sampleHex = "0A 28"

    var body: some View {
        Form {
            querySection
            headerSection
            formulaSection
            testSection
        }
        .dashFont(16)
        .scrollContentBackground(.hidden)
        .background(Theme.Colors.background)
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("Sonder-PID")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var querySection: some View {
        Section {
            TextField("Name", text: $definition.name)
            Picker("Zielwert", selection: $definition.targetMetric) {
                ForEach(TelemetryMetric.allCases.filter { $0 != .gear }) { metric in
                    Text(metric.title).tag(metric)
                }
            }
            Toggle("Aktiv", isOn: $definition.isEnabled)
            hexField("Befehl, z. B. 22 xx xx", text: $definition.command)
            if definition.targetMetric == .boost {
                Toggle("Formel liefert Absolutdruck", isOn: $definition.isAbsolutePressure)
            }
        } header: {
            Text("Abfrage")
        } footer: {
            if let error = definition.validationError {
                Text(error)
                    .foregroundStyle(Theme.Colors.statusCaution)
            }
        }
        .listRowBackground(Theme.Colors.card)
    }

    private var headerSection: some View {
        Section {
            hexField("CAN-Header, z. B. 7E1", text: optionalText(\.canHeader))
            hexField("Antwort-Header, z. B. 7E9", text: optionalText(\.responseHeader))
            NumberRow("Abfrage alle (Sekunden)", value: $definition.pollingIntervalSeconds)
        } header: {
            Text("Steuergerät (optional)")
        } footer: {
            Text("7E0 ist üblicherweise der Motor, 7E1 das Getriebe. Ohne Header wird normal abgefragt.")
        }
        .listRowBackground(Theme.Colors.card)
    }

    private var formulaSection: some View {
        Section {
            hexField("Formel, z. B. (A*256+B)/10-40", text: $definition.formula)
            Picker("Datenbytes mindestens", selection: byteCount) {
                Text("egal").tag(0)
                ForEach(1...8, id: \.self) { count in
                    Text("\(count)").tag(count)
                }
            }
            TextField("Notiz zur Umrechnung", text: $definition.unitConversionNote, axis: .vertical)
        } header: {
            Text("Formel")
        } footer: {
            Text("Erlaubt sind A, B, C, D, Zahlen, + - * / und Klammern. Das Ergebnis muss in bar, °C, U/min, km/h, % oder V sein.")
        }
        .listRowBackground(Theme.Colors.card)
    }

    private var testSection: some View {
        Section {
            hexField("Beispiel-Bytes, z. B. 0A 28", text: $sampleHex)
            LabeledContent("Ergebnis", value: testResult)
        } header: {
            Text("Live-Formel-Tester")
        } footer: {
            Text("Gib nur die Datenbytes hinter Modus und PID ein. A ist das erste Byte.")
        }
        .listRowBackground(Theme.Colors.card)
    }

    private var testResult: String {
        let compact = sampleHex.filter { !$0.isWhitespace }
        guard !compact.isEmpty, let bytes = OBD2HexParser.bytes(fromHex: compact) else {
            return "Ungültige Hex-Bytes"
        }
        if let expected = definition.expectedByteCount, bytes.count < expected {
            return "Zu wenige Bytes"
        }
        switch FormulaEvaluator.evaluate(definition.formula, bytes: bytes) {
        case .success(let value):
            let target = definition.targetMetric
            let text = "\(TelemetryMetric.format(value, digits: 2)) \(target.unit)"
            return definition.plausibleRange.contains(value) ? text : "\(text) (unplausibel)"
        case .failure(let error):
            return error.message
        }
    }

    private var byteCount: Binding<Int> {
        Binding(
            get: { definition.expectedByteCount ?? 0 },
            set: { definition.expectedByteCount = $0 == 0 ? nil : $0 }
        )
    }

    private func optionalText(_ keyPath: WritableKeyPath<CustomPIDDefinition, String?>) -> Binding<String> {
        Binding(
            get: { definition[keyPath: keyPath] ?? "" },
            set: { definition[keyPath: keyPath] = $0.isEmpty ? nil : $0 }
        )
    }

    private func hexField(_ title: String, text: Binding<String>) -> some View {
        TextField(title, text: text)
            .textInputAutocapitalization(.characters)
            .autocorrectionDisabled()
            .keyboardType(.asciiCapable)
    }
}

// MARK: - Zahlenfelder

/// Zahlenfeld, das bei jedem Tastendruck übernimmt. Leer bedeutet `nil`.
private struct OptionalNumberRow: View {
    let title: String
    @Binding var value: Double?
    @State private var text = ""

    init(_ title: String, value: Binding<Double?>) {
        self.title = title
        _value = value
    }

    var body: some View {
        LabeledContent(title) {
            TextField("aus", text: $text)
                .multilineTextAlignment(.trailing)
                .keyboardType(.numbersAndPunctuation)
                .autocorrectionDisabled()
                .frame(maxWidth: 110)
        }
        .onAppear {
            text = value.map { Self.format($0) } ?? ""
        }
        .onChange(of: value) { _, newValue in
            // Von außen gesetzte Werte anzeigen, ohne die laufende Eingabe zu stören.
            let typed = Double(text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: "."))
            if typed != newValue {
                text = newValue.map { Self.format($0) } ?? ""
            }
        }
        .onChange(of: text) { _, newText in
            let trimmed = newText.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty {
                value = nil
            } else if let number = Double(trimmed.replacingOccurrences(of: ",", with: ".")), number.isFinite {
                // Unveränderter Anzeigetext darf den genaueren Wert nicht runden.
                if value.map({ Self.format($0) }) != trimmed {
                    value = number
                }
            }
        }
    }

    private nonisolated static func format(_ number: Double) -> String {
        number.formatted(
            .number.precision(.fractionLength(0...3)).grouping(.never).locale(Locale(identifier: "de_DE"))
        )
    }
}

/// Pflicht-Zahlenfeld: Ein leeres Feld lässt den bisherigen Wert stehen.
private struct NumberRow: View {
    let title: String
    @Binding var value: Double

    init(_ title: String, value: Binding<Double>) {
        self.title = title
        _value = value
    }

    var body: some View {
        OptionalNumberRow(title, value: Binding<Double?>(
            get: { value },
            set: { newValue in
                if let newValue { value = newValue }
            }
        ))
    }
}
