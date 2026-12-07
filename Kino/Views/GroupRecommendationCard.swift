import SwiftUI

/// „Wir sind zu …“: beste nebeneinanderliegende Plätze für eine Gruppe mit Lage im Saalplan.
struct GroupRecommendationCard: View {
    let hall: Hall
    var perspective: Perspective = .me

    @AppStorage("groupSize") private var groupSize = 2
    @State private var selectedID: String?

    var body: some View {
        let layout = hall.layout
        let scores = Dictionary(uniqueKeysWithValues: hall.rankedSeats(by: nil, perspective: perspective)
            .map { ($0.position, $0.average) })
        let suggestions = GroupRecommender.suggestions(layout: layout, scores: scores, size: groupSize)
        let selected = suggestions.first { $0.id == selectedID } ?? suggestions.first

        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Text("Wir sind zu")
                    .font(.headline)
                    .foregroundStyle(.white)
                Spacer()
                sizeButton("minus", enabled: groupSize > 2) { groupSize -= 1 }
                HStack(spacing: 1) {
                    ForEach(0..<groupSize, id: \.self) { _ in
                        Image(systemName: "person.fill").font(.system(size: 13))
                    }
                }
                .foregroundStyle(Theme.gold)
                .frame(minWidth: 60)
                .accessibilityElement()
                .accessibilityLabel("\(groupSize) Personen")
                sizeButton("plus", enabled: groupSize < 10) { groupSize += 1 }
            }

            if suggestions.isEmpty {
                Text("Keine \(groupSize) nebeneinanderliegenden Plätze in diesem Saal.")
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.6))
            } else {
                SeatMapView(layout: layout, ratings: hall.ratingsByPosition(perspective),
                            highlighted: Set(selected?.seats ?? []), hatchesBuddyOnly: perspective == .both) { _ in }
                    .allowsHitTesting(false)
                    .frame(maxWidth: .infinity)
                    .accessibilityHidden(true)

                VStack(spacing: 8) {
                    ForEach(Array(suggestions.enumerated()), id: \.element.id) { index, suggestion in
                        Button {
                            withAnimation(.snappy) { selectedID = suggestion.id }
                        } label: {
                            row(index: index, suggestion: suggestion, layout: layout,
                                isSelected: suggestion.id == selected?.id)
                        }
                        .buttonStyle(.plain)
                    }
                }

                if let selected {
                    SeatCardShareButton(hall: hall, seats: selected.seats)
                        .font(.subheadline.weight(.semibold))
                        .tint(Theme.gold)
                        .foregroundStyle(Theme.gold)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
        }
        .padding(16)
        .background(
            LinearGradient(colors: [Theme.velvet, Theme.velvetDark], startPoint: .topLeading, endPoint: .bottomTrailing),
            in: RoundedRectangle(cornerRadius: 22, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(Theme.gold.opacity(0.3), lineWidth: 1)
        )
        .environment(\.colorScheme, .dark)
        .onChange(of: groupSize) { selectedID = nil }
    }

    private func sizeButton(_ symbol: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: { withAnimation(.snappy) { action() } }) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .bold))
                .frame(width: 32, height: 32)
                .background(Circle().fill(.white.opacity(enabled ? 0.12 : 0.04)))
                .foregroundStyle(enabled ? Theme.gold : .white.opacity(0.3))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(symbol == "plus" ? "Eine Person mehr" : "Eine Person weniger")
    }

    private func row(index: Int, suggestion: GroupSuggestion, layout: HallLayout, isSelected: Bool) -> some View {
        HStack(spacing: 12) {
            Text("\(index + 1)")
                .font(.system(size: 15, weight: .bold, design: .serif))
                .foregroundStyle(isSelected ? Theme.velvetDark : .white)
                .frame(width: 28, height: 28)
                .background(Circle().fill(isSelected ? Theme.gold : .white.opacity(0.15)))
            VStack(alignment: .leading, spacing: 2) {
                Text(layout.seatsText(suggestion.seats))
                    .font(.system(size: 16, weight: .semibold, design: .serif))
                    .foregroundStyle(.white)
                Text(suggestion.ratedCount == suggestion.seats.count
                     ? "alle Plätze bewertet"
                     : suggestion.ratedCount == 0
                        ? "geschätzt aus Nachbarplätzen und Lage"
                        : "\(suggestion.ratedCount) von \(suggestion.seats.count) bewertet, Rest geschätzt")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.6))
            }
            Spacer()
            Text("★ \(suggestion.score.scoreText)")
                .font(.subheadline.bold())
                .foregroundStyle(Theme.gold)
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(.white.opacity(isSelected ? 0.1 : 0.04))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Theme.gold.opacity(isSelected ? 0.6 : 0), lineWidth: 1)
        )
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
