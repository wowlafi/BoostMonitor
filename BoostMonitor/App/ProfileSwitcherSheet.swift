import SwiftUI

// MARK: - Schnellwechsel

/// Kompakte Fahrzeugauswahl direkt aus dem Cockpit.
struct ProfileSwitcherSheet: View {
    @Environment(TelemetryManager.self) private var manager
    @Environment(\.dismiss) private var dismiss
    @State private var newProfile: VehicleProfile?
    @State private var isShowingExtraScan = false

    private var accent: Color { manager.config.accentColor }

    var body: some View {
        let store = manager.profileStore

        NavigationStack {
            Form {
                Section {
                    ForEach(store.profiles) { profile in
                        row(
                            id: profile.id,
                            title: profile.name,
                            detail: "\(profile.fuelType.title) · \(profile.linkedVIN == nil ? tr(.noVIN) : tr(.vinLinked))",
                            symbol: "car.fill"
                        )
                    }
                    row(
                        id: VehicleProfile.guestID,
                        title: tr(.guestMode),
                        detail: tr(.guestHint),
                        symbol: "person.crop.circle.dashed"
                    )
                }
                .listRowBackground(Theme.Colors.card)

                Section {
                    Button {
                        isShowingExtraScan = true
                    } label: {
                        Label(tr(.searchExtras), systemImage: "sparkle.magnifyingglass")
                    }
                    Button {
                        newProfile = VehicleProfile(name: "")
                    } label: {
                        Label(tr(.newVehicle), systemImage: "plus.circle.fill")
                    }
                    NavigationLink {
                        VehicleProfilesView()
                    } label: {
                        Label(tr(.manageGarage), systemImage: "car.2")
                    }
                }
                .listRowBackground(Theme.Colors.card)
            }
            .dashFont(16)
            .scrollContentBackground(.hidden)
            .background(Theme.Colors.background)
            .navigationTitle(tr(.switchVehicle))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(tr(.done)) { dismiss() }
                }
            }
        }
        .tint(accent)
        .presentationDetents([.medium, .large])
        .sheet(item: $newProfile) { draft in
            NewVehicleSheet(profile: draft) { dismiss() }
        }
        .sheet(isPresented: $isShowingExtraScan) {
            ExtraSensorScanView()
        }
    }

    private func row(id: UUID, title: String, detail: String, symbol: String) -> some View {
        let isActive = manager.profileStore.activeID == id

        return Button {
            manager.activateProfile(id)
            dismiss()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .foregroundStyle(isActive ? accent : Theme.Colors.textSecondary)
                    .frame(width: 26)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .foregroundStyle(Theme.Colors.textPrimary)
                    Text(detail)
                        .dashFont(12)
                        .foregroundStyle(Theme.Colors.textSecondary)
                }
                Spacer(minLength: 8)
                if isActive {
                    Text(tr(.activeMarker))
                        .dashFont(12, .value)
                        .foregroundStyle(manager.config.onAccentColor)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 3)
                        .background(accent, in: Capsule())
                }
            }
        }
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }
}

// MARK: - Neues Fahrzeug

/// Der Profil-Editor im Neu-Modus. Gespeichert wird erst mit „Sichern“.
struct NewVehicleSheet: View {
    let profile: VehicleProfile
    var onSaved: () -> Void = {}

    var body: some View {
        NavigationStack {
            VehicleProfileEditorView(profile: profile, isNew: true, onSaved: onSaved)
        }
    }
}

// MARK: - Unbekanntes Auto

/// Ruhige Karte im Cockpit, wenn die gemeldete FIN zu keinem Profil gehört.
struct UnknownVehicleCard: View {
    @Environment(TelemetryManager.self) private var manager
    @State private var newProfile: VehicleProfile?
    @State private var isShowingExtraScan = false

    let vin: String

    var body: some View {
        let accent = manager.config.accentColor

        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: "car.badge.gearshape")
                    .foregroundStyle(accent)
                VStack(alignment: .leading, spacing: 1) {
                    Text(tr(.newCarDetected))
                        .dashFont(15, .value)
                    Text("\(tr(.vinShort)) \(vin)")
                        .dashFont(12)
                        .foregroundStyle(Theme.Colors.textSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                Spacer(minLength: 4)
                Button {
                    manager.dismissUnknownVehicle()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(Theme.Colors.textSecondary)
                        .frame(width: 30, height: 30)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tr(.hideMessage))
            }
            Button {
                var draft = VehicleProfile(name: "")
                draft.linkedVIN = vin
                newProfile = draft
            } label: {
                action(tr(.createAsProfile), foreground: manager.config.onAccentColor, background: accent)
            }
            .buttonStyle(.plain)
            HStack(spacing: 8) {
                Button {
                    manager.useGuestForUnknownVehicle()
                } label: {
                    action(tr(.useStandard), foreground: Theme.Colors.textPrimary, background: Theme.Colors.card)
                }
                .buttonStyle(.plain)
                if !manager.profileStore.isGuestActive {
                    Button {
                        manager.linkUnknownVehicleToActiveProfile()
                    } label: {
                        action(
                            tr(.linkWith(manager.profile.shortName)),
                            foreground: Theme.Colors.textPrimary,
                            background: Theme.Colors.card
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            Button {
                isShowingExtraScan = true
            } label: {
                action(tr(.searchExtras), foreground: Theme.Colors.textPrimary, background: Theme.Colors.card)
            }
            .buttonStyle(.plain)
        }
        .foregroundStyle(Theme.Colors.textPrimary)
        .padding(12)
        .cardSurface(manager.config.cardStyle, cornerRadius: 12)
        .sheet(item: $newProfile) { draft in
            NewVehicleSheet(profile: draft)
        }
        .sheet(isPresented: $isShowingExtraScan) {
            ExtraSensorScanView()
        }
    }

    private func action(_ title: String, foreground: Color, background: Color) -> some View {
        Text(title)
            .dashFont(13, .value)
            .lineLimit(2)
            .multilineTextAlignment(.center)
            .minimumScaleFactor(0.7)
            .foregroundStyle(foreground)
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, minHeight: 38)
            .background(background, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .contentShape(Rectangle())
    }
}
