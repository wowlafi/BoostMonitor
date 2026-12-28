import CoreTransferable
import Foundation
import Observation
import UniformTypeIdentifiers

// MARK: - Export

/// Ein oder mehrere Profile als JSON-Datei zum Teilen.
struct VehicleProfileExport: Transferable, Sendable {
    let data: Data
    let fileName: String

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation<VehicleProfileExport>(exportedContentType: .json) { export in
            export.data
        }
        .suggestedFileName { export in
            export.fileName
        }
    }
}

private struct VehicleProfileFile: Codable {
    var version = 1
    var profiles: [VehicleProfile]
}

enum VehicleProfileImportError: LocalizedError {
    case tooLarge
    case noProfiles

    var errorDescription: String? {
        switch self {
        case .tooLarge: return tr(.importTooLarge)
        case .noProfiles: return tr(.importNoProfiles)
        }
    }
}

/// Überspringt einzelne defekte Einträge, statt die ganze Liste zu verwerfen.
private struct LossyProfile: Decodable {
    let profile: VehicleProfile?

    init(from decoder: any Decoder) throws {
        profile = try? VehicleProfile(from: decoder)
    }
}

// MARK: - Speicher

/// Verwaltet die Fahrzeug-Profile in den normalen UserDefaults der App.
/// Es gibt immer mindestens ein Profil.
@MainActor
@Observable
final class VehicleProfileStore {
    private static let profilesKey = "vehicleProfiles"
    private static let activeKey = "activeVehicleProfileID"
    private static let backupKey = "vehicleProfiles.backup"
    private static let maximumImportSize = 1_000_000

    private(set) var profiles: [VehicleProfile]
    private(set) var activeID: UUID

    /// Wird nach Änderungen am aktiven Profil aufgerufen. `true` beim Profilwechsel.
    @ObservationIgnored var onActiveProfileChange: ((Bool) -> Void)?

    /// Profil des Gast-Modus für fremde Autos. Es liegt nur im Arbeitsspeicher und
    /// steht nicht in `profiles`, gespeicherte Fahrzeuge bleiben unberührt.
    private(set) var guestProfile = VehicleProfileStore.makeGuestProfile()

    var isGuestActive: Bool { activeID == VehicleProfile.guestID }

    private static func makeGuestProfile() -> VehicleProfile {
        var profile = VehicleProfile(name: tr(.guestName))
        profile.id = VehicleProfile.guestID
        profile.fuelType = .other
        return profile
    }

    /// `makeInitialProfile` liefert beim allerersten Start das Profil mit den
    /// bisherigen Einstellungen.
    init(makeInitialProfile: () -> VehicleProfile) {
        let defaults = UserDefaults.standard
        var loaded: [VehicleProfile] = []
        if let data = defaults.data(forKey: Self.profilesKey) {
            let entries = (try? JSONDecoder().decode([LossyProfile].self, from: data)) ?? []
            loaded = entries.compactMap(\.profile)
            if loaded.count < entries.count || entries.isEmpty {
                // Unlesbare Daten aufheben, bevor sie überschrieben werden.
                defaults.set(data, forKey: Self.backupKey)
            }
        }
        if loaded.isEmpty {
            loaded = [makeInitialProfile()]
        }
        let storedID = defaults.string(forKey: Self.activeKey).flatMap(UUID.init(uuidString:))
        profiles = loaded
        activeID = storedID == VehicleProfile.guestID
            ? VehicleProfile.guestID
            : (loaded.first { $0.id == storedID }?.id ?? loaded[0].id)
        save()
    }

    var activeProfile: VehicleProfile {
        if isGuestActive {
            // Der Name folgt der Menüsprache.
            var guest = guestProfile
            guest.name = tr(.guestName)
            return guest
        }
        return profiles.first { $0.id == activeID } ?? profiles.first ?? VehicleProfile()
    }

    private func save() {
        if let data = try? JSONEncoder().encode(profiles) {
            UserDefaults.standard.set(data, forKey: Self.profilesKey)
        }
        UserDefaults.standard.set(activeID.uuidString, forKey: Self.activeKey)
    }

    func activate(_ id: UUID) {
        guard id != activeID else { return }
        guard id == VehicleProfile.guestID || profiles.contains(where: { $0.id == id }) else { return }
        // Jeder Gast beginnt mit den Standardwerten.
        if id == VehicleProfile.guestID { guestProfile = Self.makeGuestProfile() }
        activeID = id
        save()
        onActiveProfileChange?(true)
    }

    func update(_ profile: VehicleProfile) {
        if profile.id == VehicleProfile.guestID {
            let cleaned = profile.sanitized()
            guard guestProfile != cleaned else { return }
            guestProfile = cleaned
            if isGuestActive { onActiveProfileChange?(false) }
            return
        }
        guard let index = profiles.firstIndex(where: { $0.id == profile.id }) else { return }
        let cleaned = profile.sanitized()
        guard profiles[index] != cleaned else { return }
        profiles[index] = cleaned
        // Eine FIN gehört immer nur zu einem Fahrzeug.
        if let vin = cleaned.linkedVIN {
            for other in profiles.indices where other != index && profiles[other].linkedVIN == vin {
                profiles[other].linkedVIN = nil
            }
        }
        save()
        if cleaned.id == activeID {
            onActiveProfileChange?(false)
        }
    }

    /// Fügt ein im Editor neu angelegtes Fahrzeug hinzu.
    @discardableResult
    func add(_ profile: VehicleProfile) -> UUID {
        var added = profile
        if added.id == VehicleProfile.guestID { added.id = UUID() }
        let id = append(added)
        // Eine FIN gehört immer nur zu einem Fahrzeug.
        if let vin = VehicleProfile.normalizedVIN(added.linkedVIN) {
            for index in profiles.indices where profiles[index].id != id && profiles[index].linkedVIN == vin {
                profiles[index].linkedVIN = nil
            }
            save()
        }
        return id
    }

    @discardableResult
    func add(from template: VehicleTemplate) -> UUID {
        append(template.makeProfile())
    }

    func duplicate(_ id: UUID) {
        guard var copy = profiles.first(where: { $0.id == id }) else { return }
        copy.id = UUID()
        copy.name += " " + tr(.copySuffix)
        copy.linkedVIN = nil
        append(copy)
    }

    /// Das letzte Profil lässt sich nicht löschen.
    func delete(_ id: UUID) {
        guard profiles.count > 1, let index = profiles.firstIndex(where: { $0.id == id }) else { return }
        profiles.remove(at: index)
        let wasActive = id == activeID
        if wasActive {
            activeID = profiles[0].id
        }
        save()
        if wasActive {
            onActiveProfileChange?(true)
        }
    }

    /// Profil, dem diese FIN zugeordnet ist. Das aktive hat Vorrang.
    func profile(matchingVIN vin: String) -> VehicleProfile? {
        guard let wanted = VehicleProfile.normalizedVIN(vin) else { return nil }
        if VehicleProfile.normalizedVIN(activeProfile.linkedVIN) == wanted {
            return activeProfile
        }
        return profiles.first { VehicleProfile.normalizedVIN($0.linkedVIN) == wanted }
    }

    // MARK: Import und Export

    func exportData(of profile: VehicleProfile) -> VehicleProfileExport {
        export([profile], name: profile.name)
    }

    func exportAll() -> VehicleProfileExport {
        export(profiles, name: tr(.allVehicles))
    }

    private func export(_ selection: [VehicleProfile], name: String) -> VehicleProfileExport {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = (try? encoder.encode(VehicleProfileFile(profiles: selection))) ?? Data()
        let safe = String(name.map { $0.isLetter || $0.isNumber ? $0 : "-" }.prefix(40))
        return VehicleProfileExport(data: data, fileName: "PurrSpec-\(safe).json")
    }

    /// Fügt die Profile aus einer JSON-Datei hinzu und liefert ihre Anzahl.
    @discardableResult
    func importProfiles(from data: Data) throws -> Int {
        guard data.count <= Self.maximumImportSize else { throw VehicleProfileImportError.tooLarge }
        let decoder = JSONDecoder()
        var imported: [VehicleProfile] = []
        if let file = try? decoder.decode(VehicleProfileFile.self, from: data) {
            imported = file.profiles
        } else if let list = try? decoder.decode([VehicleProfile].self, from: data) {
            imported = list
        } else if let single = try? decoder.decode(VehicleProfile.self, from: data) {
            imported = [single]
        }
        guard !imported.isEmpty else { throw VehicleProfileImportError.noProfiles }

        for var profile in imported.prefix(50) {
            if profiles.contains(where: { $0.id == profile.id }) {
                profile.id = UUID()
                profile.name += " (Import)"
            }
            if let vin = VehicleProfile.normalizedVIN(profile.linkedVIN),
               profiles.contains(where: { $0.linkedVIN == vin }) {
                profile.linkedVIN = nil
            }
            append(profile)
        }
        return min(imported.count, 50)
    }

    @discardableResult
    private func append(_ profile: VehicleProfile) -> UUID {
        let cleaned = profile.sanitized()
        profiles.append(cleaned)
        save()
        return cleaned.id
    }
}
