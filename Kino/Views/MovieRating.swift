import SwiftUI

/// Fünf Sterne mit exakter Teilfüllung (z. B. 3,7 Sterne).
struct PreciseStars: View {
    let value: Double
    var size: CGFloat = 16
    var spacing: CGFloat { size * 0.15 }

    var body: some View {
        let stars = HStack(spacing: spacing) {
            ForEach(0..<5, id: \.self) { _ in
                Image(systemName: "star.fill").font(.system(size: size))
            }
        }
        stars
            .foregroundStyle(Theme.gold.opacity(0.25))
            .overlay(alignment: .leading) {
                stars
                    .foregroundStyle(Theme.gold)
                    .mask(alignment: .leading) {
                        GeometryReader { geo in
                            Rectangle().frame(width: geo.size.width * fillFraction(width: geo.size.width))
                        }
                    }
            }
            .accessibilityElement()
            .accessibilityLabel(value > 0 ? "\(value.scoreText) von 5 Sternen" : "nicht bewertet")
    }

    /// Anteil der Breite, der gefüllt wird – berücksichtigt die Abstände zwischen den Sternen.
    private func fillFraction(width: CGFloat) -> CGFloat {
        let v = min(max(value, 0), 5)
        let starWidth = (width - 4 * spacing) / 5
        let whole = floor(v)
        let filled = whole * (starWidth + spacing) + (v - whole) * starWidth
        return width > 0 ? filled / width : 0
    }
}

/// Eingabe einer Filmnote von 0,1 bis 5,0 in Zehntelschritten:
/// über die Sterne wischen oder tippen, mit −/+ fein justieren.
struct MovieRatingInput: View {
    @Binding var value: Double
    private let starSize: CGFloat = 32

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 14) {
                PreciseStars(value: value, size: starSize)
                    .contentShape(Rectangle())
                    .overlay {
                        GeometryReader { geo in
                            Color.clear
                                .contentShape(Rectangle())
                                .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                                    set(fromX: drag.location.x, width: geo.size.width)
                                })
                        }
                    }
                Spacer(minLength: 0)
                Text(value > 0 ? value.scoreText : "–")
                    .font(.system(size: 30, weight: .bold, design: .serif))
                    .foregroundStyle(value > 0 ? Theme.gold : .secondary)
                    .monospacedDigit()
                    .frame(minWidth: 52, alignment: .trailing)
            }
            HStack(spacing: 10) {
                stepButton("minus", delta: -0.1)
                stepButton("plus", delta: 0.1)
                Spacer()
                if value > 0 {
                    Button("Entfernen", role: .destructive) { withAnimation { value = 0 } }
                        .font(.subheadline)
                        .buttonStyle(.borderless)
                }
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Filmbewertung")
        .accessibilityValue(value > 0 ? "\(value.scoreText) von 5 Sternen" : "nicht bewertet")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: step(0.1)
            case .decrement: step(-0.1)
            @unknown default: break
            }
        }
    }

    private func set(fromX x: CGFloat, width: CGFloat) {
        guard width > 0 else { return }
        let raw = Double(x / width) * 5
        value = min(5, max(0.1, (raw * 10).rounded() / 10))
    }

    private func step(_ delta: Double) {
        let base = value > 0 ? value : 3
        value = min(5, max(0.1, ((base + delta) * 10).rounded() / 10))
    }

    private func stepButton(_ symbol: String, delta: Double) -> some View {
        Button { step(delta) } label: {
            Label(delta < 0 ? "0,1 weniger" : "0,1 mehr", systemImage: symbol)
                .labelStyle(.iconOnly)
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(Theme.gold)
                .frame(width: 44, height: 32)
                .background(Capsule().fill(Theme.gold.opacity(0.18)))
        }
        // Eigener Stil statt .bordered: In einer Formularzeile lösen sonst beide Knöpfe gemeinsam aus.
        .buttonStyle(.plain)
    }
}
