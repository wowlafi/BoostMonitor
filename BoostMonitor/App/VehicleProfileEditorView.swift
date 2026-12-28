import SwiftUI

// MARK: - Profil-Editor

/// Bearbeitet eine Kopie des Profils. Gespeichert wird erst mit „Sichern“.
struct VehicleProfileEditorView: View {
    @Environment(TelemetryManager.self) private var manager
    @Environment(\.dismiss) private var dismiss
    @State private var draft: VehicleProfile
    @State private var isConfirmingDeletion = false
    @State private var isExpertOpen = false
    @State private var isMoreSensorsOpen = false

    /// Ein neues Fahrzeug steht noch nicht in der Garage.
    private let isNew: Bool
    private let onSaved: () -> Void

    init(profile: VehicleProfile, isNew: Bool = false, onSaved: @escaping () -> Void = {}) {
        _draft = State(initialValue: profile)
        self.isNew = isNew
        self.onSaved = onSaved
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
            accentSection
            layoutSection
            if draft.usesOwnLayout {
                layoutValueSection
                carPlaySection
            }
            expertSection
            if !isNew {
                actionSection
            }
        }
        .dashFont(16)
        .scrollContentBackground(.hidden)
        .background(Theme.Colors.background)
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle(isNew ? tr(.newVehicleTitle) : (draft.name.isEmpty ? tr(.vehicle) : draft.name))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { manager.setGearCalibration(active: true) }
        .onDisappear { manager.setGearCalibration(active: false) }
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(tr(.save)) {
                    if isNew {
                        manager.addProfile(draft)
                    } else {
                        manager.profileStore.update(draft)
                    }
                    dismiss()
                    onSaved()
                }
            }
            if isNew {
                ToolbarItem(placement: .cancellationAction) {
                    Button(tr(.cancel)) { dismiss() }
                }
            }
        }
    }

    // MARK: Stammdaten

    private var baseSection: some View {
        Section(tr(.masterData)) {
            TextField("Name", text: $draft.name)
            TextField(tr(.shortNameField), text: optionalText(\.customShortName))
            TextField(tr(.notes), text: $draft.notes, axis: .vertical)
            Picker(tr(.fuel), selection: $draft.fuelType) {
                ForEach(FuelType.allCases) { fuel in
                    Text(fuel.title).tag(fuel)
                }
            }
            Toggle(tr(.resetPeaksOnSwitch), isOn: $draft.resetPeaksOnSwitch)
                .tint(accent)
        }
        .listRowBackground(Theme.Colors.card)
    }

    private var identificationSection: some View {
        let vin = manager.adapterState.vin

        return Section {
            TextField(tr(.vinField), text: optionalText(\.linkedVIN))
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
            Button(tr(.takeVIN)) {
                draft.linkedVIN = vin
            }
            .disabled(vin == nil)
            LabeledContent(tr(.connectedCar), value: vin ?? tr(.noVINValue))
            Button(tr(.rememberAdapter)) {
                draft.linkedAdapterIdentifier = manager.adapterState.activeDeviceID?.uuidString
            }
            .disabled(manager.adapterState.activeDeviceID == nil)
            if draft.linkedAdapterIdentifier != nil {
                Button(tr(.forgetAdapter), role: .destructive) {
                    draft.linkedAdapterIdentifier = nil
                }
            }
        } header: {
            Text(tr(.vehicleDetection))
        } footer: {
            Text(tr(.vinHint))
        }
        .listRowBackground(Theme.Colors.card)
    }

    // MARK: Skalen

    private var scaleSection: some View {
        Section {
            NumberRow(tr(.boostMin), value: $draft.scales.boostMinBar)
            NumberRow(tr(.boostMax), value: $draft.scales.boostMaxBar)
            NumberRow(tr(.oilPressureMax), value: $draft.scales.oilPressureMaxBar)
            NumberRow(tr(.rpmMax), value: $draft.scales.rpmMax)
            NumberRow(tr(.railMax), value: $draft.scales.railPressureMaxBar)
            NumberRow(tr(.speedMax), value: $draft.scales.speedMax)
            NumberRow(tr(.voltageMin), value: $draft.scales.voltageMin)
            NumberRow(tr(.voltageMax), value: $draft.scales.voltageMax)
        } header: {
            Text(tr(.scales))
        } footer: {
            Text(tr(.scalesHint))
        }
        .listRowBackground(Theme.Colors.card)
    }

    private var temperatureScaleSection: some View {
        Section(tr(.temperatureScales)) {
            NumberRow(tr(.oilMin), value: $draft.scales.oilTempMinC)
            NumberRow(tr(.oilMax), value: $draft.scales.oilTempMaxC)
            NumberRow(tr(.waterMin), value: $draft.scales.coolantTempMinC)
            NumberRow(tr(.waterMax), value: $draft.scales.coolantTempMaxC)
            NumberRow(tr(.transMin), value: $draft.scales.transmissionTempMinC)
            NumberRow(tr(.transMax), value: $draft.scales.transmissionTempMaxC)
            NumberRow(tr(.intakeMin), value: $draft.scales.intakeTempMinC)
            NumberRow(tr(.intakeMax), value: $draft.scales.intakeTempMaxC)
        }
        .listRowBackground(Theme.Colors.card)
    }

    private var shiftLightSection: some View {
        Section("Shift-Light") {
            NumberRow(tr(.firstLED), value: $draft.scales.shiftLightStartRpm)
            NumberRow(tr(.blinkFrom), value: $draft.scales.shiftLightRedlineRpm)
            NumberRow(tr(.blinkBoost), value: $draft.scales.shiftLightBoostMaxBar)
        }
        .listRowBackground(Theme.Colors.card)
    }

    // MARK: Gänge

    private var gearSection: some View {
        Section {
            CurrentRatioRow()
            ForEach(Array(VehicleProfile.gearNumbers), id: \.self) { gear in
                VStack(alignment: .leading, spacing: 6) {
                    OptionalNumberRow(tr(.gearNumber(gear)), value: gearRatio(gear))
                    TakeGearButton(gear: gear) { current in
                        draft.gearRatios[gear] = (current * 10).rounded() / 10
                    }
                }
            }
            NumberRow(tr(.tolerance), value: $draft.gearTolerancePercent)
            if !draft.gearRatios.isEmpty {
                Button(tr(.deleteGears), role: .destructive) {
                    draft.gearRatios = [:]
                }
            }
        } header: {
            Text(tr(.gearDetection))
        } footer: {
            Text(tr(.gearHint))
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
            OptionalNumberRow(tr(.warmUpUntil), value: $draft.limits.warmUpOilTempC)
            OptionalNumberRow(tr(.oilCaution), value: $draft.limits.oilTempCautionC)
            OptionalNumberRow(tr(.oilCritical), value: $draft.limits.oilTempCriticalC)
            OptionalNumberRow(tr(.waterCaution), value: $draft.limits.coolantTempCautionC)
            OptionalNumberRow(tr(.waterCritical), value: $draft.limits.coolantTempCriticalC)
            OptionalNumberRow(tr(.transCaution), value: $draft.limits.transmissionTempCautionC)
            OptionalNumberRow(tr(.transCritical), value: $draft.limits.transmissionTempCriticalC)
            OptionalNumberRow(tr(.intakeCaution), value: $draft.limits.intakeTempCautionC)
            OptionalNumberRow(tr(.intakeCritical), value: $draft.limits.intakeTempCriticalC)
        } header: {
            Text(tr(.temperatureThresholds))
        } footer: {
            Text(tr(.emptyMeansOff))
        }
        .listRowBackground(Theme.Colors.card)
    }

    private var otherLimitSection: some View {
        Section(tr(.otherThresholds)) {
            OptionalNumberRow(tr(.boostBar), value: $draft.limits.boostWarningBar)
            OptionalNumberRow(tr(.rpmLimit), value: $draft.limits.rpmWarningRpm)
            Toggle(tr(.oilPressureEnabled), isOn: $draft.limits.oilPressureWarningEnabled)
                .tint(accent)
            OptionalNumberRow(tr(.oilPressureLow), value: $draft.limits.oilPressureWarningLowBar)
            OptionalNumberRow(tr(.voltageRunning), value: $draft.limits.voltageLowRunningV)
            OptionalNumberRow(tr(.voltageIdle), value: $draft.limits.voltageLowIdleV)
            OptionalNumberRow(tr(.voltageMax), value: $draft.limits.voltageHighV)
        }
        .listRowBackground(Theme.Colors.card)
    }

    // MARK: Akzentfarbe

    private var accentSection: some View {
        Section {
            Toggle(
                tr(.ownAccent),
                isOn: Binding(
                    get: { draft.useCustomAccent },
                    set: { isOn in
                        withAnimation(.easeInOut(duration: 0.25)) { draft.useCustomAccent = isOn }
                        // Start mit der globalen Farbe, damit sich nichts überraschend ändert.
                        if isOn, draft.accentThemeOverride == nil {
                            draft.accentThemeOverride = manager.sharedConfig.accentTheme
                            draft.customAccentHexOverride = manager.sharedConfig.customAccentHex
                        }
                    }
                )
            )
            .tint(accent)
            if draft.useCustomAccent {
                AccentColorEditor(
                    theme: draft.accentThemeOverride ?? manager.sharedConfig.accentTheme,
                    customHex: draft.customAccentHexOverride ?? manager.sharedConfig.customAccentHex,
                    selectPreset: { draft.accentThemeOverride = $0 },
                    selectCustom: { hex in
                        draft.customAccentHexOverride = hex
                        draft.accentThemeOverride = .custom
                    }
                )
            }
        } header: {
            Text(tr(.accentColor))
        } footer: {
            Text(tr(.ownAccentHint))
        }
        .listRowBackground(Theme.Colors.card)
    }

    // MARK: Experte / Tuner: OBD2 und Sonder-PIDs

    /// Anfangs eingeklappt. Header (`ATSH`/`ATCRA`) und Formel-Tester liegen in den
    /// einzelnen Sonder-PIDs.
    private var expertSection: some View {
        Section {
            DisclosureGroup(isExpanded: $isExpertOpen.animation(.easeInOut(duration: 0.25))) {
                NumberRow(tr(.ambientFallbackBar), value: $draft.ambientPressureFallbackBar)
                Toggle(tr(.preferBoostPID), isOn: $draft.preferCustomBoostPID)
                    .tint(accent)
                ForEach(draft.customPIDs) { definition in
                    NavigationLink {
                        CustomPIDEditorView(definition: pidBinding(definition.id))
                    } label: {
                        pidLabel(definition)
                    }
                    .swipeActions {
                        Button(tr(.delete), role: .destructive) {
                            draft.customPIDs.removeAll { $0.id == definition.id }
                        }
                    }
                }
                Button {
                    draft.customPIDs.append(CustomPIDDefinition())
                } label: {
                    Label(tr(.addPID), systemImage: "plus")
                }
                Text(tr(.pidHint))
                    .dashFont(12)
                    .foregroundStyle(Theme.Colors.textSecondary)
            } label: {
                HStack {
                    Label(tr(.expert), systemImage: "wrench.adjustable")
                    Spacer()
                    if !draft.customPIDs.isEmpty {
                        Text("\(draft.customPIDs.count) PID")
                            .dashFont(12)
                            .foregroundStyle(Theme.Colors.textSecondary)
                    }
                }
            }
        }
        .listRowBackground(Theme.Colors.card)
    }

    private func pidLabel(_ definition: CustomPIDDefinition) -> some View {
        let error = definition.validationError
        let state = definition.isEnabled ? "" : " · \(tr(.off))"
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
                tr(.useOwnLayout),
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
                Picker(tr(.instrument(1)), selection: Binding(
                    get: { layoutConfig.slot1 },
                    set: { metric in changeLayout { $0.setSlot1(metric) } }
                )) {
                    ForEach(layoutConfig.visibleMetrics) { metric in
                        Text(metric.title).tag(metric)
                    }
                }
                if let second = layoutConfig.slot2 {
                    Picker(tr(.instrument(2)), selection: Binding(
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
        Section(tr(.visibleValuesOrder)) {
            ForEach(listedMetrics) { metric in
                layoutRow(metric)
            }
            if !otherMetrics.isEmpty {
                DisclosureGroup(tr(.moreSensors), isExpanded: $isMoreSensorsOpen) {
                    ForEach(otherMetrics) { metric in
                        Toggle(isOn: Binding(
                            get: { isShown(metric) },
                            set: { isOn in
                                changeLayout {
                                    $0.setVisible(isOn, for: metric)
                                    if isOn { $0.pin(metric) }
                                }
                            }
                        )) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(metric.title)
                                Text(sensorState(metric) == .needsCustomPID ? tr(.sensorNeedsPID) : tr(.sensorNotReported))
                                    .dashFont(12)
                                    .foregroundStyle(Theme.Colors.textSecondary)
                            }
                        }
                        .tint(accent)
                    }
                }
            }
        }
        .listRowBackground(Theme.Colors.card)
    }

    /// Die Erkennung gehört zum verbundenen Auto, also nur zum aktiven oder neuen Profil.
    private func sensorState(_ metric: TelemetryMetric) -> SensorState {
        let isConnectedCar = isNew
            ? draft.linkedVIN != nil && draft.linkedVIN == manager.adapterState.vin
            : draft.id == manager.profileStore.activeID
        return SensorAvailability.state(
            of: metric,
            supported: isConnectedCar ? manager.supportedMetrics : nil,
            custom: Set(draft.activeCustomPIDs.map(\.targetMetric))
        )
    }

    /// Eingeschaltet und beim verbundenen Auto auch wirklich im Cockpit zu sehen.
    private func isShown(_ metric: TelemetryMetric) -> Bool {
        guard layoutConfig.isVisible(metric) else { return false }
        if layoutConfig.pinnedMetrics.contains(metric) || sensorState(metric) == .available { return true }
        let isConnectedCar = isNew
            ? draft.linkedVIN != nil && draft.linkedVIN == manager.adapterState.vin
            : draft.id == manager.profileStore.activeID
        return !isConnectedCar || manager.supportedMetrics == nil
    }

    private var listedMetrics: [TelemetryMetric] {
        layoutConfig.metricOrder.filter { isShown($0) || sensorState($0) == .available }
    }

    private var otherMetrics: [TelemetryMetric] {
        layoutConfig.metricOrder.filter { !listedMetrics.contains($0) }
    }

    /// Tauscht mit dem Nachbarn in der angezeigten Liste.
    private func move(_ metric: TelemetryMetric, by offset: Int) {
        let listed = listedMetrics
        guard let index = listed.firstIndex(of: metric), listed.indices.contains(index + offset) else { return }
        changeLayout { $0.swapOrder(metric, listed[index + offset]) }
    }

    private func layoutRow(_ metric: TelemetryMetric) -> some View {
        HStack(spacing: 12) {
            Toggle(metric.title, isOn: Binding(
                get: { layoutConfig.isVisible(metric) },
                set: { isOn in changeLayout { $0.setVisible(isOn, for: metric) } }
            ))
            .tint(accent)

            Button {
                move(metric, by: -1)
            } label: {
                Image(systemName: "chevron.up")
                    .frame(width: 30, height: 34)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(tr(.moveUp(metric.title)))

            Button {
                move(metric, by: 1)
            } label: {
                Image(systemName: "chevron.down")
                    .frame(width: 30, height: 34)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(tr(.moveDown(metric.title)))
        }
    }

    private var carPlaySection: some View {
        Section(tr(.carPlayChoice)) {
            ForEach(layoutConfig.metricOrder.filter { !TelemetryMetric.notInLiveActivity.contains($0) }) { metric in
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
                Label(tr(.exportProfile), systemImage: "square.and.arrow.up")
            }
            Button(tr(.duplicate)) {
                manager.profileStore.duplicate(draft.id)
                dismiss()
            }
            if manager.profileStore.profiles.count > 1 {
                Button(tr(.deleteProfile), role: .destructive) {
                    isConfirmingDeletion = true
                }
                .confirmationDialog(
                    tr(.deleteProfileQuestion),
                    isPresented: $isConfirmingDeletion,
                    titleVisibility: .visible
                ) {
                    Button(tr(.delete), role: .destructive) {
                        manager.profileStore.delete(draft.id)
                        dismiss()
                    }
                    Button(tr(.cancel), role: .cancel) {}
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
        .navigationTitle(tr(.customPID))
        .navigationBarTitleDisplayMode(.inline)
    }

    private var querySection: some View {
        Section {
            TextField("Name", text: $definition.name)
            Picker(tr(.targetValue), selection: $definition.targetMetric) {
                ForEach(TelemetryMetric.allCases.filter { $0 != .gear }) { metric in
                    Text(metric.title).tag(metric)
                }
            }
            Toggle(tr(.activeMarker), isOn: $definition.isEnabled)
            hexField(tr(.commandField), text: $definition.command)
            if definition.targetMetric == .boost {
                Toggle(tr(.absolutePressure), isOn: $definition.isAbsolutePressure)
            }
        } header: {
            Text(tr(.request))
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
            hexField(tr(.canHeaderField), text: optionalText(\.canHeader))
            hexField(tr(.responseHeaderField), text: optionalText(\.responseHeader))
            hexField(tr(.extendedAddressField), text: optionalText(\.extendedAddress))
            NumberRow(tr(.interval), value: $definition.pollingIntervalSeconds)
        } header: {
            Text(tr(.ecuOptional))
        } footer: {
            Text(tr(.headerHint))
        }
        .listRowBackground(Theme.Colors.card)
    }

    private var formulaSection: some View {
        Section {
            hexField(tr(.formulaField), text: $definition.formula)
            Picker(tr(.minimumBytes), selection: byteCount) {
                Text(tr(.anyCount)).tag(0)
                ForEach(1...max(26, definition.expectedByteCount ?? 1), id: \.self) { count in
                    Text("\(count)").tag(count)
                }
            }
            TextField(tr(.conversionNote), text: $definition.unitConversionNote, axis: .vertical)
        } header: {
            Text(tr(.formula))
        } footer: {
            Text(tr(.formulaHint))
        }
        .listRowBackground(Theme.Colors.card)
    }

    private var testSection: some View {
        Section {
            hexField(tr(.sampleBytes), text: $sampleHex)
            LabeledContent(tr(.result), value: testResult)
        } header: {
            Text(tr(.formulaTester))
        } footer: {
            Text(tr(.sampleHint))
        }
        .listRowBackground(Theme.Colors.card)
    }

    private var testResult: String {
        let compact = sampleHex.filter { !$0.isWhitespace }
        guard !compact.isEmpty, let bytes = OBD2HexParser.bytes(fromHex: compact) else {
            return tr(.invalidHex)
        }
        if let expected = definition.expectedByteCount, bytes.count < expected {
            return tr(.tooFewBytes)
        }
        switch definition.evaluate(bytes) {
        case .success(let value):
            let target = definition.targetMetric
            let text = target == .dpfRegenActive
                ? target.formattedValue(value)
                : "\(TelemetryMetric.format(value, digits: 2)) \(target.unit)"
            return definition.plausibleRange.contains(value) ? text : "\(text) (\(tr(.implausible)))"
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
            TextField(tr(.offPlaceholder), text: $text)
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
            .number.precision(.fractionLength(0...3)).grouping(.never).locale(LanguageCenter.shared.language.locale)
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

// MARK: - Live-Werte der Gang-Kalibrierung

// Eigene Views, damit neue Messwerte nicht das ganze Formular neu aufbauen.

private struct CurrentRatioRow: View {
    @Environment(TelemetryManager.self) private var manager

    var body: some View {
        LabeledContent(tr(.currentRatio)) {
            Text(manager.currentGearRatio.map { TelemetryMetric.format($0, digits: 1) } ?? "––")
                .monospacedDigit()
        }
    }
}

private struct TakeGearButton: View {
    @Environment(TelemetryManager.self) private var manager

    let gear: Int
    let take: (Double) -> Void

    var body: some View {
        Button(tr(.takeGear(gear))) {
            if let current = manager.currentGearRatio {
                take(current)
            }
        }
        // Ohne eigenen Stil würde ein Tipp auf die Zeile den Wert übernehmen.
        .buttonStyle(.borderless)
        .disabled(manager.currentGearRatio == nil)
    }
}
