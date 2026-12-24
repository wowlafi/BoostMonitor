import SwiftUI
import UniformTypeIdentifiers

/// Die Garage: eine Karte je Fahrzeug. Aktivieren, anlegen, bearbeiten, teilen und
/// importieren.
struct VehicleProfilesView: View {
    @Environment(TelemetryManager.self) private var manager
    @State private var isImporting = false
    @State private var alertText: String?
    @State private var pendingDeletion: VehicleProfile?
    @State private var editingID: UUID?

    private var store: VehicleProfileStore { manager.profileStore }
    private var accent: Color { manager.config.accentColor }
    private var cardStyle: CardSurfaceStyle { manager.config.cardStyle }

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                ForEach(store.profiles) { profile in
                    card(profile)
                }
                createSection
                transferSection
            }
            .padding(12)
            .animation(.easeInOut(duration: 0.25), value: store.activeID)
            .animation(.easeInOut(duration: 0.25), value: store.profiles.count)
        }
        .dashFont(16)
        .background(Theme.Colors.background)
        .navigationTitle(tr(.garage))
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $editingID) { id in
            if let profile = store.profiles.first(where: { $0.id == id }) {
                VehicleProfileEditorView(profile: profile)
            }
        }
        .fileImporter(isPresented: $isImporting, allowedContentTypes: [UTType.json]) { result in
            importFile(result)
        }
        .alert(
            tr(.vehicleProfiles),
            isPresented: Binding(
                get: { alertText != nil },
                set: { isShown in
                    if !isShown { alertText = nil }
                }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(alertText ?? "")
        }
        .confirmationDialog(
            tr(.deleteProfileQuestion),
            isPresented: Binding(
                get: { pendingDeletion != nil },
                set: { isShown in
                    if !isShown { pendingDeletion = nil }
                }
            ),
            titleVisibility: .visible,
            presenting: pendingDeletion
        ) { profile in
            Button(tr(.deleteNamed(profile.name)), role: .destructive) {
                store.delete(profile.id)
            }
            Button(tr(.cancel), role: .cancel) {}
        }
    }

    // MARK: Karte

    private func card(_ profile: VehicleProfile) -> some View {
        let isActive = profile.id == store.activeID
        let shape = RoundedRectangle(cornerRadius: Theme.Border.tileCornerRadius, style: .continuous)

        return VStack(alignment: .leading, spacing: 10) {
            // Tippen auf den oberen Teil aktiviert das Fahrzeug.
            Button {
                manager.activateProfile(profile.id)
            } label: {
                cardHeader(profile, isActive: isActive)
            }
            .buttonStyle(.plain)
            .accessibilityHint(isActive ? "" : tr(.activatesProfile))
            .accessibilityAddTraits(isActive ? .isSelected : [])

            HStack(spacing: 8) {
                Label(tr(.sensorCount(sensorCount(profile))), systemImage: "sensor")
                    .dashFont(13)
                    .foregroundStyle(Theme.Colors.textSecondary)
                Spacer(minLength: 4)
                Button {
                    editingID = profile.id
                } label: {
                    actionSymbol("pencil")
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tr(.editNamed(profile.name)))
                actionMenu(profile)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface(cardStyle)
        .overlay {
            if isActive {
                shape.strokeBorder(accent, lineWidth: 2)
            }
        }
    }

    private func cardHeader(_ profile: VehicleProfile, isActive: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Circle()
                    .fill(dotColor(profile))
                    .frame(width: 12, height: 12)
                    .accessibilityHidden(true)
                Text(profile.name)
                    .dashFont(22, .value)
                    .foregroundStyle(Theme.Colors.textPrimary)
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
                Spacer(minLength: 4)
                if isActive {
                    Text(tr(.activeMarker))
                        .dashFont(12, .value)
                        .foregroundStyle(manager.config.onAccentColor)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(accent, in: Capsule())
                }
            }
            HStack(spacing: 8) {
                badge(profile.fuelType.title, fuelSymbol(profile.fuelType), Theme.Colors.textPrimary)
                if profile.linkedVIN != nil {
                    badge(tr(.vinLinked), "checkmark.seal.fill", Theme.Colors.statusNormal)
                } else {
                    badge(tr(.noVIN), "seal", Theme.Colors.textInactive)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }

    private func badge(_ title: String, _ symbol: String, _ color: Color) -> some View {
        HStack(spacing: 5) {
            Image(systemName: symbol)
            Text(title)
        }
        .dashFont(12)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .foregroundStyle(color)
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(Theme.Colors.card, in: Capsule())
    }

    private func actionSymbol(_ name: String) -> some View {
        Image(systemName: name)
            .dashFont(16)
            .foregroundStyle(Theme.Colors.textPrimary)
            .frame(width: 44, height: 36)
            .background(Theme.Colors.card, in: Capsule())
            .contentShape(Capsule())
    }

    private func actionMenu(_ profile: VehicleProfile) -> some View {
        Menu {
            Button(tr(.edit), systemImage: "pencil") {
                editingID = profile.id
            }
            Button(tr(.duplicate), systemImage: "plus.square.on.square") {
                store.duplicate(profile.id)
            }
            ShareLink(item: store.exportData(of: profile), preview: SharePreview(profile.name)) {
                Label(tr(.exportProfile), systemImage: "square.and.arrow.up")
            }
            if store.profiles.count > 1 {
                Button(tr(.delete), systemImage: "trash", role: .destructive) {
                    pendingDeletion = profile
                }
            }
        } label: {
            actionSymbol("ellipsis")
        }
        .accessibilityLabel(tr(.moreActions(profile.name)))
    }

    private func dotColor(_ profile: VehicleProfile) -> Color {
        if let override = profile.accentOverride {
            return override.theme.color(customHex: override.customHex)
        }
        return manager.sharedConfig.accentColor
    }

    private func sensorCount(_ profile: VehicleProfile) -> Int {
        if profile.usesOwnLayout, let layout = profile.layout {
            return layout.metricOrder.filter { !layout.hiddenMetrics.contains($0) }.count
        }
        return manager.sharedConfig.visibleMetrics.count
    }

    private func fuelSymbol(_ fuel: FuelType) -> String {
        switch fuel {
        case .gasoline, .diesel: return "fuelpump.fill"
        case .hybrid: return "leaf.fill"
        case .other: return "car.fill"
        }
    }

    // MARK: Anlegen und Übertragen

    private var createSection: some View {
        VStack(spacing: 8) {
            Menu {
                ForEach(VehicleTemplate.allCases) { template in
                    Button(template.title) {
                        store.add(from: template)
                    }
                }
            } label: {
                Label(tr(.newFromTemplate), systemImage: "plus")
                    .dashFont(16, .value)
                    .foregroundStyle(manager.config.onAccentColor)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background(accent, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            footnote(tr(.templatesHint))
        }
    }

    private var transferSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(tr(.backupTransfer))
                .dashFont(13, .value)
                .foregroundStyle(Theme.Colors.textSecondary)
            ShareLink(item: store.exportAll(), preview: SharePreview(tr(.vehicleProfiles))) {
                Label(tr(.exportAll), systemImage: "square.and.arrow.up")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Button {
                isImporting = true
            } label: {
                Label(tr(.importProfiles), systemImage: "square.and.arrow.down")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .foregroundStyle(accent)
        .padding(14)
        .cardSurface(cardStyle)
    }

    private func footnote(_ text: String) -> some View {
        Text(text)
            .dashFont(12)
            .foregroundStyle(Theme.Colors.textSecondary)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func importFile(_ result: Result<URL, any Error>) {
        do {
            let url = try result.get()
            let hasAccess = url.startAccessingSecurityScopedResource()
            defer {
                if hasAccess { url.stopAccessingSecurityScopedResource() }
            }
            let count = try store.importProfiles(from: Data(contentsOf: url))
            alertText = tr(.importedProfiles(count))
        } catch {
            alertText = tr(.importFailed(error.localizedDescription))
        }
    }
}
