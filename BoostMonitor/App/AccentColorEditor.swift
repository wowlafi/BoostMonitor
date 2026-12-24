import SwiftUI

// MARK: - Farbsystem

/// Drei feste Presets, bis zu fünf eigene Speicherplätze und ein freier Farbwähler.
///
/// Wird für die globale Farbe und für die Farbe eines einzelnen Fahrzeugs benutzt.
/// Die Speicherplätze sind immer die gemeinsamen, globalen.
struct AccentColorEditor: View {
    @Environment(TelemetryManager.self) private var manager

    let theme: AccentTheme
    let customHex: String
    let selectPreset: (AccentTheme) -> Void
    let selectCustom: (String) -> Void

    private var activeHex: String { theme.hex(custom: customHex) }
    private var savedColors: [String] { manager.sharedConfig.savedCustomColors }

    private var canSave: Bool {
        theme == .custom
            && savedColors.count < DashboardConfig.savedColorLimit
            && !savedColors.contains(customHex)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(AccentTheme.presets) { preset in
                        Button {
                            selectPreset(preset)
                        } label: {
                            dot(preset.color(customHex: customHex), isSelected: theme == preset)
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(preset.title)
                    }

                    Divider()
                        .frame(height: 28)

                    ForEach(Array(savedColors.enumerated()), id: \.element) { index, hex in
                        savedDot(index: index, hex: hex)
                    }
                    if savedColors.count < DashboardConfig.savedColorLimit {
                        Button {
                            manager.saveColorSlot(customHex)
                        } label: {
                            Image(systemName: "plus.circle")
                                .font(.system(size: 30))
                                .frame(width: 38, height: 38)
                        }
                        .buttonStyle(.borderless)
                        .disabled(!canSave)
                        .accessibilityLabel(tr(.saveColor))
                    }
                }
            }
            .scrollIndicators(.hidden)

            if savedColors.count >= DashboardConfig.savedColorLimit {
                Text(tr(.slotsFull))
                    .dashFont(12)
                    .foregroundStyle(Theme.Colors.textSecondary)
            }

            ColorPicker(tr(.adjustColor), selection: pickerColor, supportsOpacity: false)

            Text(activeHex)
                .font(.system(size: 13, design: .monospaced))
                .foregroundStyle(Theme.Colors.textSecondary)
        }
    }

    /// Jede Änderung schaltet auf die eigene Farbe, gespeicherte Plätze bleiben unberührt.
    private var pickerColor: Binding<Color> {
        Binding(
            get: { (HexColor(activeHex) ?? HexColor.fallback).color },
            set: { color in
                guard let picked = HexColor(color: color), picked.hex != activeHex else { return }
                selectCustom(picked.hex)
            }
        )
    }

    /// Tippen wählt, langes Drücken öffnet das Menü.
    private func savedDot(index: Int, hex: String) -> some View {
        let isSelected = theme == .custom && customHex == hex

        return Menu {
            Button(tr(.overwriteColor), systemImage: "square.and.arrow.down") {
                manager.config.overwriteSavedColor(at: index, with: activeHex)
            }
            Button(tr(.delete), systemImage: "trash", role: .destructive) {
                manager.config.deleteSavedColor(at: index)
            }
        } label: {
            dot((HexColor(hex) ?? HexColor.fallback).color, isSelected: isSelected)
        } primaryAction: {
            selectCustom(hex)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(tr(.savedColor(hex)))
    }

    private func dot(_ color: Color, isSelected: Bool) -> some View {
        Circle()
            .fill(color)
            .frame(width: 30, height: 30)
            .padding(4)
            .overlay {
                if isSelected {
                    Circle().strokeBorder(Theme.Colors.textPrimary, lineWidth: 2)
                }
            }
    }
}
