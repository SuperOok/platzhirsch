import SwiftUI

/// Zeichnet einen Saalplan. Im Normalmodus als Heatmap der Bewertungen,
/// im Editiermodus zum Ein-/Ausblenden von Rasterzellen (Gänge, Lücken).
struct SeatMapView: View {
    let layout: HallLayout
    var ratings: [SeatPosition: [SeatRating]] = [:]
    var bookmarks: Set<SeatPosition> = []
    var favorite: SeatPosition? = nil
    var criterion: Criterion? = nil
    var selected: SeatPosition? = nil
    /// Weitere hervorgehobene Plätze, z. B. eine Gruppenempfehlung.
    var highlighted: Set<SeatPosition> = []
    var isEditing: Bool = false
    /// Feste Sitzbreite ohne Scrollen – für gerenderte Bilder (Platzkarte).
    var fixedCellWidth: CGFloat? = nil
    var onTap: (SeatPosition) -> Void

    @State private var availableWidth: CGFloat = 0

    private let spacing: CGFloat = 4
    private let labelWidth: CGFloat = 22

    /// Sitzgröße passt sich der Breite an (max. 26 pt); erst unter der Mindestgröße wird horizontal gescrollt.
    /// Beim Bearbeiten bleiben die Zellen fingergroß (24 pt), notfalls mit Scrollen.
    private var cellWidth: CGFloat {
        if let fixedCellWidth { return fixedCellWidth }
        let minimum: CGFloat = isEditing ? 24 : 14
        guard availableWidth > 0, layout.columns > 0 else { return 26 }
        let fixed = 2 * labelWidth + 8 + spacing * CGFloat(layout.columns + 1)
        return min(26, max(minimum, (availableWidth - fixed) / CGFloat(layout.columns)))
    }

    private var cellHeight: CGFloat { cellWidth * 0.92 }

    var body: some View {
        if fixedCellWidth != nil {
            map
        } else {
            scrollingMap
        }
    }

    private var scrollingMap: some View {
        ScrollView(.horizontal) {
            map.frame(minWidth: availableWidth)
        }
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { availableWidth = $0 }
    }

    private var map: some View {
        VStack(spacing: spacing) {
            screen
                .padding(.bottom, 10)
            ForEach(0..<layout.rows, id: \.self) { row in
                if isEditing {
                    editRow(row)
                } else {
                    HStack(spacing: spacing) {
                        rowLabel(row)
                        ForEach(0..<layout.columns, id: \.self) { column in
                            cell(SeatPosition(row: row, column: column))
                        }
                        rowLabel(row)
                    }
                }
            }
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 4)
    }

    private var screen: some View {
        VStack(spacing: 2) {
            Capsule()
                .fill(isEditing ? AnyShapeStyle(.secondary.opacity(0.5)) : AnyShapeStyle(Theme.gold))
                .frame(height: 5)
                .shadow(color: isEditing ? .clear : Theme.gold.opacity(0.9), radius: 6)
                .padding(.horizontal, 30)
            Text("LEINWAND")
                .font(.caption2.weight(.semibold))
                .tracking(2)
                .foregroundStyle(.secondary)
        }
    }

    /// Reihe im Editiermodus: Ein Tipp wird der nächstgelegenen Zelle zugeordnet, auch wenn er
    /// in den Zwischenraum fällt. So trifft man die gemeinte Zelle statt keine oder die Nachbarzelle.
    private func editRow(_ row: Int) -> some View {
        HStack(spacing: spacing) {
            rowLabel(row)
            ForEach(0..<layout.columns, id: \.self) { column in
                editCell(SeatPosition(row: row, column: column))
            }
            rowLabel(row)
        }
        .padding(.vertical, spacing / 2)
        .contentShape(Rectangle())
        .onTapGesture { location in
            let x = location.x - labelWidth - spacing / 2
            let column = Int((x / (cellWidth + spacing)).rounded(.down))
            guard (0..<layout.columns).contains(column) else { return }
            onTap(SeatPosition(row: row, column: column))
        }
        .padding(.vertical, -spacing / 2)
    }

    private func editCell(_ p: SeatPosition) -> some View {
        let isSeat = layout.isSeat(p)
        return RoundedRectangle(cornerRadius: 5)
            .fill(isSeat ? Color.accentColor : Color.clear)
            .overlay {
                if !isSeat {
                    RoundedRectangle(cornerRadius: 5)
                        .strokeBorder(.secondary.opacity(0.4), style: StrokeStyle(lineWidth: 1, dash: [3]))
                }
            }
            .overlay {
                if isSeat, let kind = layout.kinds(at: p).first {
                    Image(systemName: kind.symbol)
                        .font(.system(size: cellWidth * 0.45, weight: .bold))
                        .foregroundStyle(.white)
                }
            }
            .frame(width: cellWidth, height: cellHeight)
            .accessibilityElement()
            .accessibilityLabel(isSeat ? ([layout.label(p)] + layout.kinds(at: p).map(\.title)).joined(separator: ", ") : "Lücke")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { onTap(p) }
    }

    private func rowLabel(_ row: Int) -> some View {
        Text(layout.rowLabel(row))
            .font(.caption2.monospacedDigit())
            .foregroundStyle(.secondary)
            .frame(width: labelWidth)
    }

    @ViewBuilder
    private func cell(_ p: SeatPosition) -> some View {
        let isSeat = layout.isSeat(p)
        if isSeat {
            let score = ratings[p]?.average(for: criterion)
            let isSelected = p == selected || highlighted.contains(p)
            let kind = layout.kinds(at: p).first
            let isBookmarked = bookmarks.contains(p)
            let isFavorite = p == favorite
            Button { onTap(p) } label: {
                SeatShape()
                    .fill(score.map(ScoreColor.color(for:)) ?? (isBookmarked ? Color.blue : Color.secondary.opacity(0.18)))
                    .overlay {
                        if isFavorite {
                            AntlerShape()
                                .fill(Theme.gold)
                                .frame(width: cellWidth * 1.5, height: cellHeight * 0.8)
                                .shadow(color: .black.opacity(0.6), radius: 1)
                                .offset(y: -cellHeight * 0.55)
                        }
                        if isBookmarked {
                            Image(systemName: "bookmark.fill")
                                .font(.system(size: cellWidth * 0.42, weight: .bold))
                                .foregroundStyle(.white)
                                .shadow(color: .black.opacity(0.4), radius: 1)
                                .offset(y: -cellHeight * 0.08)
                        }
                        if let kind, !isBookmarked {
                            Image(systemName: kind.symbol)
                                .font(.system(size: cellWidth * 0.36, weight: .bold))
                                .foregroundStyle(.white.opacity(0.9))
                                .shadow(color: .black.opacity(0.5), radius: 1)
                                .offset(y: -cellHeight * 0.08)
                        }
                        if isSelected {
                            SeatShape()
                                .stroke(Theme.gold, lineWidth: 2.5)
                                .shadow(color: Theme.gold, radius: 4)
                                .shadow(color: Theme.gold.opacity(0.8), radius: 8)
                        }
                    }
                    .frame(width: cellWidth, height: cellHeight)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(layout.label(p))
            .accessibilityValue((score.map { "Bewertung \($0.scoreText) von 5" } ?? "nicht bewertet")
                                + (isBookmarked ? ", vorgemerkt" : "") + (isFavorite ? ", Lieblingsplatz" : "")
                                + layout.kinds(at: p).map { ", \($0.title)" }.joined())
        } else {
            Color.clear.frame(width: cellWidth, height: cellHeight)
        }
    }
}

/// Sitz mit angedeuteter Rückenlehne.
nonisolated struct SeatShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let back = CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height * 0.75)
        path.addRoundedRect(in: back, cornerSize: CGSize(width: 6, height: 6))
        let seat = CGRect(x: rect.minX + 2, y: rect.minY + rect.height * 0.6,
                          width: rect.width - 4, height: rect.height * 0.4)
        path.addRoundedRect(in: seat, cornerSize: CGSize(width: 3, height: 3))
        return path
    }
}

struct ScoreLegend: View {
    /// Besondere Platzarten, die im Saal vorkommen.
    var kinds: [SeatKind] = []

    var body: some View {
        VStack(spacing: 6) {
        HStack(spacing: 10) {
            ForEach(1...5, id: \.self) { score in
                HStack(spacing: 3) {
                    SeatShape().fill(ScoreColor.color(for: Double(score)))
                        .frame(width: 14, height: 13)
                    Text("\(score)").font(.caption2)
                }
            }
        }
        HStack(spacing: 12) {
            HStack(spacing: 3) {
                SeatShape().fill(Color.secondary.opacity(0.18))
                    .frame(width: 14, height: 13)
                Text("offen").font(.caption2)
            }
            HStack(spacing: 3) {
                SeatShape().fill(Color.blue)
                    .frame(width: 14, height: 13)
                    .overlay {
                        Image(systemName: "bookmark.fill")
                            .font(.system(size: 6, weight: .bold))
                            .foregroundStyle(.white)
                    }
                Text("vorgemerkt").font(.caption2)
            }
            HStack(spacing: 3) {
                AntlerShape().fill(Theme.gold).frame(width: 18, height: 10)
                Text("Lieblingsplatz").font(.caption2)
            }
        }
        if !kinds.isEmpty {
            HStack(spacing: 12) {
                ForEach(kinds) { kind in
                    HStack(spacing: 3) {
                        Image(systemName: kind.symbol).font(.system(size: 10, weight: .bold))
                        Text(kind.title).font(.caption2)
                    }
                }
            }
        }
        }
        .foregroundStyle(.secondary)
    }
}

/// Picker für Heatmap-Kriterium (nil = Gesamt).
struct CriterionPicker: View {
    @Binding var criterion: Criterion?

    var body: some View {
        Picker("Einfärben nach", selection: $criterion) {
            Label("Gesamt", systemImage: "star").tag(Criterion?.none)
            ForEach(Criterion.allCases) { c in
                Label(c.title, systemImage: c.symbol).tag(Optional(c))
            }
        }
    }
}
