import Charts
import SwiftUI

/// Unsichtbare Fläche über einem Diagramm: Antippen setzt das Fadenkreuz, waagerechtes
/// Ziehen bewegt es. Senkrechtes Wischen scrollt weiterhin die Seite.
struct ChartTouchLayer: View {
    let proxy: ChartProxy
    let onScrub: (Double) -> Void
    let onTap: (Double) -> Void

    var body: some View {
        GeometryReader { geometry in
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture { location in
                    if let x = value(at: location, in: geometry) { onTap(x) }
                }
                .simultaneousGesture(
                    DragGesture(minimumDistance: 8)
                        .onChanged { drag in
                            guard abs(drag.translation.width) >= abs(drag.translation.height),
                                  let x = value(at: drag.location, in: geometry) else { return }
                            onScrub(x)
                        }
                )
        }
    }

    private func value(at location: CGPoint, in geometry: GeometryProxy) -> Double? {
        guard let anchor = proxy.plotFrame else { return nil }
        let frame = geometry[anchor]
        let x = min(max(location.x - frame.origin.x, 0), frame.width)
        return proxy.value(atX: x, as: Double.self)
    }
}

/// Kleines Schild am Fadenkreuz mit Zeit und Messwert.
struct ChartCallout: View {
    let time: String
    let value: String
    let color: Color

    var body: some View {
        VStack(spacing: 1) {
            Text(value)
                .dashFont(15, .value)
                .foregroundStyle(Theme.Colors.textPrimary)
            Text(time)
                .dashFont(10)
                .foregroundStyle(Theme.Colors.textSecondary)
        }
        .monospacedDigit()
        // Das Schild nimmt immer seine volle Breite, nie "…".
        .lineLimit(1)
        .fixedSize(horizontal: true, vertical: true)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(Theme.Colors.card, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(color, lineWidth: 1))
    }
}
