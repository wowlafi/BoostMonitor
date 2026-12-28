import SwiftUI

/// Schlichtes 1-Tipp-Sheet „Nach Extras suchen“.
struct ExtraSensorScanView: View {
    @Environment(TelemetryManager.self) private var manager
    @Environment(\.dismiss) private var dismiss
    @State private var scanner = ExtraSensorScanner()
    /// Von Hand gewählte Marke, `nil` = aus der FIN übernehmen.
    @State private var chosenBrand: VehicleBrandGroup?
    @State private var checksAll = false
    /// Gewähltes Modell für die OBDb-Vorlagen, leer = keines.
    @State private var model = ""

    private var accent: Color { manager.config.accentColor }

    private var detectedBrand: VINBrandDetector.Brand? {
        // In der Simulation gibt es kein verbundenes Auto.
        let connected = manager.dataSourceMode == .obd2 ? manager.adapterState.vin : nil
        return VINBrandDetector.brand(of: connected ?? manager.profile.linkedVIN)
    }

    private var brand: VehicleBrandGroup {
        chosenBrand ?? detectedBrand?.group ?? .unknown
    }

    /// Im Profil gewählte Motorart, sonst der Vorschlag.
    private var engine: ScanEngineFilter {
        manager.profile.scanEngineFilter ?? manager.suggestedScanEngine
    }

    private var isEngineSuggested: Bool {
        manager.profile.scanEngineFilter == nil && engine != .all
    }

    private var slugs: [String] {
        VINBrandDetector.templateSlugs(group: brand, detected: detectedBrand)
    }

    private var models: [String] {
        PIDTemplateCatalog.models(slugs: slugs)
    }

    /// `nil`, solange keines gewählt ist oder es nicht zur Marke passt.
    private var chosenModel: String? {
        models.contains(model) ? model : nil
    }

    private var canScan: Bool {
        manager.dataSourceMode == .simulation || (manager.isRunning && manager.adapterState.phase == .live)
    }

    var body: some View {
        NavigationStack {
            Form {
                controlSection
                if !scanner.hits.isEmpty {
                    resultSection
                }
                if scanner.outcome == .finished {
                    hintSection
                }
            }
            .dashFont(16)
            .scrollContentBackground(.hidden)
            .background(Theme.Colors.background)
            .navigationTitle(tr(.extrasTitle))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(tr(.done)) { dismiss() }
                }
            }
        }
        .tint(accent)
        .presentationDetents([.medium, .large])
        .onDisappear { scanner.cancel() }
    }

    private var controlSection: some View {
        Section {
            Picker(
                tr(.extrasBrand),
                selection: Binding(get: { brand }, set: { chosenBrand = $0 })
            ) {
                ForEach(VehicleBrandGroup.allCases) { group in
                    Text(title(of: group)).tag(group)
                }
            }
            .pickerStyle(.menu)
            .disabled(scanner.isRunning)

            if !models.isEmpty {
                Picker(selection: Binding(get: { chosenModel ?? "" }, set: { model = $0 })) {
                    Text(tr(.extrasModelAll)).tag("")
                    ForEach(models, id: \.self) { name in
                        Text(name).tag(name)
                    }
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(tr(.extrasModel))
                        Text(tr(.extrasModelHint))
                            .dashFont(12)
                            .foregroundStyle(Theme.Colors.textSecondary)
                    }
                }
                .pickerStyle(.menu)
                .disabled(scanner.isRunning)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(tr(.extrasEngine))
                Picker(
                    tr(.extrasEngine),
                    selection: Binding(get: { engine }, set: { manager.setScanEngine($0) })
                ) {
                    ForEach(ScanEngineFilter.allCases) { filter in
                        Text(filter.title).tag(filter)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                Text(tr(isEngineSuggested ? .extrasEngineSuggested : .extrasEngineHint))
                    .dashFont(12)
                    .foregroundStyle(Theme.Colors.textSecondary)
            }
            .disabled(scanner.isRunning)

            Toggle(isOn: $checksAll) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(tr(.extrasCheckAll))
                    Text(tr(.extrasCheckAllHint))
                        .dashFont(12)
                        .foregroundStyle(Theme.Colors.textSecondary)
                }
            }
            .disabled(scanner.isRunning)

            if scanner.isRunning, scanner.outcome != .cancelled {
                ProgressView(value: Double(scanner.checked + scanner.skipped), total: Double(max(scanner.total, 1)))
                Button(tr(.cancel), role: .cancel) {
                    scanner.cancel()
                }
            } else {
                Button {
                    scanner.start(
                        manager: manager,
                        brand: brand,
                        slugs: slugs,
                        model: chosenModel,
                        engine: engine,
                        checksAll: checksAll
                    )
                } label: {
                    Label(tr(.extrasStart), systemImage: "sparkle.magnifyingglass")
                }
                .disabled(scanner.isRunning || !canScan)
            }
            status
        }
        .listRowBackground(Theme.Colors.card)
    }

    /// Bei einer erkannten Marke ohne eigenen Menüpunkt (z. B. Ford) steht deren Name da.
    private func title(of group: VehicleBrandGroup) -> String {
        guard group == .unknown, let detectedBrand, detectedBrand.group == .unknown else { return group.title }
        return detectedBrand.name
    }

    private var status: some View {
        Text(statusText)
            .dashFont(12)
            .foregroundStyle(Theme.Colors.textSecondary)
    }

    private var statusText: String {
        switch scanner.outcome {
        case .finished:
            let summary = tr(.extrasSummary(scanner.checked, scanner.hits.count))
            return scanner.skipped == 0 ? summary : summary + " · " + tr(.extrasSkipped(scanner.skipped))
        case .cancelled: return tr(.extrasCancelled)
        case .interrupted: return tr(.extrasInterrupted)
        case .notReady: return tr(.extrasNeedsConnection)
        case .none: return canScan ? tr(.extrasIntro) : tr(.extrasNeedsConnection)
        }
    }

    private var resultSection: some View {
        Section {
            ForEach(scanner.hits) { hit in
                row(hit)
            }
            if !scanner.isRunning {
                Button {
                    manager.adoptExtras(scanner.selectedTemplates)
                    dismiss()
                } label: {
                    Text(tr(.extrasAdopt))
                        .dashFont(16, .value)
                        .foregroundStyle(manager.config.onAccentColor)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(accent, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(scanner.selectedTemplates.isEmpty)
                .opacity(scanner.selectedTemplates.isEmpty ? 0.45 : 1)
            }
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                if scanner.hits.contains(where: { !$0.template.isTrusted }) {
                    Text(tr(.extrasSelectHint))
                }
                Text(tr(.extrasSavedTo(manager.profile.name)))
                if manager.dataSourceMode == .simulation {
                    Text(tr(.extrasSimulation))
                }
            }
        }
        .listRowBackground(Theme.Colors.card)
    }

    private func row(_ hit: ExtraSensorHit) -> some View {
        let isSelected = scanner.selection.contains(hit.id)
        let metric = hit.template.targetMetric
        let settings = manager.displaySettings

        return Button {
            scanner.toggle(hit)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(isSelected ? accent : Theme.Colors.textInactive)
                VStack(alignment: .leading, spacing: 2) {
                    Text(tr(hit.template.titleKey))
                        .foregroundStyle(Theme.Colors.textPrimary)
                    Text(hit.template.addressText)
                        .dashFont(11)
                        .monospacedDigit()
                        .foregroundStyle(Theme.Colors.textInactive)
                    ForEach(notes(for: hit.template), id: \.self) { note in
                        Text(note)
                            .dashFont(12)
                            .foregroundStyle(Theme.Colors.textSecondary)
                    }
                }
                Spacer(minLength: 8)
                Text(settings.formatted(hit.value, for: metric))
                    .dashFont(16, .value)
                    .monospacedDigit()
                    .foregroundStyle(Theme.Colors.textPrimary)
            }
        }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func notes(for template: ExtraPIDTemplate) -> [String] {
        var result: [String] = []
        if let key = template.noteKey { result.append(tr(key)) }
        if template.isCommunityUnverified {
            result.append(tr(.extrasCommunity))
        } else if template.noteKey == nil, template.isManufacturerSpecific {
            result.append(tr(.extrasCheckValue))
        }
        if let years = template.modelYearRange {
            result.append(tr(.extrasModelYears(years.lowerBound, years.upperBound)))
        }
        if let source = template.sourceAttribution {
            result.append(tr(.extrasSource(source)))
        }
        return result
    }

    /// Ruhige Hinweise nach der Suche.
    @ViewBuilder
    private var hintSection: some View {
        let missesBoost = manager.dataSourceMode == .obd2
            && manager.adapterState.hasReachedSensorLimit
            && !scanner.hits.contains { $0.template.targetMetric == .boost }
        let lacksCodes = !PIDTemplateCatalog.hasManufacturerCodes(for: brand, slugs: slugs)

        if missesBoost || lacksCodes {
            Section {
                if missesBoost {
                    Text(tr(.extrasNoBoost))
                }
                if lacksCodes {
                    Text(tr(.extrasMoreCodes))
                }
            }
            .dashFont(12)
            .foregroundStyle(Theme.Colors.textSecondary)
            .listRowBackground(Theme.Colors.card)
        }
    }
}
