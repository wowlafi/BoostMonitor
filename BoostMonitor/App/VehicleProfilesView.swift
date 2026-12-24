import SwiftUI
import UniformTypeIdentifiers

/// Liste aller Fahrzeuge: aktivieren, anlegen, bearbeiten, teilen und importieren.
struct VehicleProfilesView: View {
    @Environment(TelemetryManager.self) private var manager
    @State private var isImporting = false
    @State private var alertText: String?
    @State private var pendingDeletion: VehicleProfile?

    private var store: VehicleProfileStore { manager.profileStore }
    private var accent: Color { manager.config.accentTheme.color }

    var body: some View {
        Form {
            profileSection
            createSection
            transferSection
        }
        .dashFont(16)
        .scrollContentBackground(.hidden)
        .background(Theme.Colors.background)
        .navigationTitle("Fahrzeug-Profile")
        .navigationBarTitleDisplayMode(.inline)
        .fileImporter(isPresented: $isImporting, allowedContentTypes: [UTType.json]) { result in
            importFile(result)
        }
        .alert(
            "Fahrzeug-Profile",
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
            "Profil löschen?",
            isPresented: Binding(
                get: { pendingDeletion != nil },
                set: { isShown in
                    if !isShown { pendingDeletion = nil }
                }
            ),
            titleVisibility: .visible,
            presenting: pendingDeletion
        ) { profile in
            Button("„\(profile.name)“ löschen", role: .destructive) {
                store.delete(profile.id)
            }
            Button("Abbrechen", role: .cancel) {}
        }
    }

    private var profileSection: some View {
        Section {
            ForEach(store.profiles) { profile in
                row(profile)
            }
        } header: {
            Text("Meine Fahrzeuge")
        } footer: {
            Text("Der Kreis aktiviert ein Fahrzeug, die Zeile öffnet den Editor. Wischen zum Duplizieren oder Löschen.")
        }
        .listRowBackground(Theme.Colors.card)
    }

    private func row(_ profile: VehicleProfile) -> some View {
        let isActive = profile.id == store.activeID

        return HStack(spacing: 12) {
            Button {
                manager.activateProfile(profile.id)
            } label: {
                Image(systemName: isActive ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(isActive ? accent : Theme.Colors.textInactive)
            }
            // Ohne eigenen Stil würde die ganze Zeile den Knopf auslösen.
            .buttonStyle(.borderless)
            .accessibilityLabel(isActive ? "\(profile.name) ist aktiv" : "\(profile.name) aktivieren")

            NavigationLink {
                VehicleProfileEditorView(profile: profile)
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(profile.name)
                        .foregroundStyle(Theme.Colors.textPrimary)
                    Text(detail(profile))
                        .dashFont(12)
                        .foregroundStyle(Theme.Colors.textSecondary)
                }
            }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if store.profiles.count > 1 {
                Button("Löschen") {
                    pendingDeletion = profile
                }
                .tint(Theme.Colors.statusCritical)
            }
            Button("Duplizieren") {
                store.duplicate(profile.id)
            }
        }
    }

    private func detail(_ profile: VehicleProfile) -> String {
        var parts = [profile.fuelType.title]
        if profile.linkedVIN != nil { parts.append("FIN verknüpft") }
        if !profile.customPIDs.isEmpty { parts.append("\(profile.customPIDs.count) Sonder-PID") }
        if profile.usesOwnLayout { parts.append("eigenes Layout") }
        return parts.joined(separator: " · ")
    }

    private var createSection: some View {
        Section {
            Menu {
                ForEach(VehicleTemplate.allCases) { template in
                    Button(template.title) {
                        store.add(from: template)
                    }
                }
            } label: {
                Label("Neu aus Vorlage", systemImage: "plus")
            }
        } footer: {
            Text("Vorlagen sind Richtwerte und frei änderbar. Es gelten die Vorgaben von Hersteller bzw. Tuner.")
        }
        .listRowBackground(Theme.Colors.card)
    }

    private var transferSection: some View {
        Section("Sichern & Übertragen") {
            ShareLink(item: store.exportAll(), preview: SharePreview("PurrSpec Fahrzeug-Profile")) {
                Label("Alle Profile exportieren", systemImage: "square.and.arrow.up")
            }
            Button {
                isImporting = true
            } label: {
                Label("Profile importieren", systemImage: "square.and.arrow.down")
            }
        }
        .listRowBackground(Theme.Colors.card)
    }

    private func importFile(_ result: Result<URL, any Error>) {
        do {
            let url = try result.get()
            let hasAccess = url.startAccessingSecurityScopedResource()
            defer {
                if hasAccess { url.stopAccessingSecurityScopedResource() }
            }
            let count = try store.importProfiles(from: Data(contentsOf: url))
            alertText = count == 1 ? "1 Profil importiert." : "\(count) Profile importiert."
        } catch {
            alertText = "Import fehlgeschlagen: \(error.localizedDescription)"
        }
    }
}
