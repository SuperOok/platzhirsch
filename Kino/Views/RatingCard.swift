import SwiftUI

struct RatingCardItem: Identifiable {
    let id: String
    let title: String
    let symbol: String
    let value: Int
    /// Gemittelter Wert, falls nicht ganzzahlig.
    var exact: Double? = nil

    var text: String { RatingCardItem.text(value, exact) }

    static func text(_ value: Int, _ exact: Double?) -> String {
        if let exact, exact != exact.rounded() { return exact.scoreText }
        return "\(value)"
    }
}

struct RatingFeatureItem: Identifiable {
    let id: String
    let title: String
    let symbol: String
    let answer: YesNo
}

/// Goldene Sterne mit halben Schritten.
struct GoldStars: View {
    let value: Double
    var size: CGFloat = 14

    var body: some View {
        HStack(spacing: size * 0.18) {
            ForEach(1...5, id: \.self) { star in
                let fill = value - Double(star - 1)
                Image(systemName: fill >= 0.75 ? "star.fill" : fill >= 0.25 ? "star.leadinghalf.filled" : "star")
                    .font(.system(size: size))
                    .foregroundStyle(fill >= 0.25 ? Theme.gold : Theme.gold.opacity(0.35))
            }
        }
        .accessibilityElement()
        .accessibilityLabel("\(value.scoreText) von 5 Sternen")
    }
}

/// Fünf Balken als Wertanzeige (1…5).
struct ScoreMeter: View {
    let value: Int

    var body: some View {
        HStack(spacing: 3) {
            ForEach(1...5, id: \.self) { i in
                Capsule()
                    .fill(i <= value ? Theme.gold : Color.white.opacity(0.14))
                    .frame(width: 13, height: 5)
            }
        }
        .accessibilityHidden(true)
    }
}

/// Bewertung von Kino, Saal oder Platz als Samtkarte: große Note, Sterne,
/// ausklappbar mit Kriterien, Ausstattung und Kommentar.
struct RatingCard: View {
    let hasRating: Bool
    let overall: Double?
    let items: [RatingCardItem]
    var features: [RatingFeatureItem] = []
    var comment: String = ""
    var date: Date? = nil
    var emptyHint: String = ""
    @Binding var isExpanded: Bool
    let rateTitle: String
    let onEdit: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if hasRating {
                header
                if isExpanded { details }
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    GoldStars(value: 0, size: 20)
                    Text("Noch nicht bewertet")
                        .font(.system(.title3, design: .serif).bold())
                        .foregroundStyle(.white)
                    if !emptyHint.isEmpty {
                        Text(emptyHint)
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.6))
                    }
                }
            }
            footer
        }
        .padding(18)
        .background(
            LinearGradient(colors: [Theme.velvet, Theme.velvetDark], startPoint: .topLeading, endPoint: .bottomTrailing),
            in: RoundedRectangle(cornerRadius: 22, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(Theme.gold.opacity(0.3), lineWidth: 1)
        )
        .environment(\.colorScheme, .dark)
    }

    private var header: some View {
        Button {
            withAnimation(.snappy) { isExpanded.toggle() }
        } label: {
            HStack(spacing: 16) {
                Text(overall?.scoreText ?? "–")
                    .font(.system(size: 46, weight: .bold, design: .serif))
                    .foregroundStyle(Theme.gold)
                    .shadow(color: Theme.gold.opacity(0.35), radius: 8)
                VStack(alignment: .leading, spacing: 5) {
                    GoldStars(value: overall ?? 0, size: 16)
                    let rated = items.filter { $0.value > 0 }.count
                    Text(rated == 0 ? "OHNE STERNE" : "GESAMTNOTE")
                        .lineLimit(1)
                        .fixedSize()
                        .font(.caption2.weight(.semibold))
                        .tracking(1.5)
                        .foregroundStyle(.white.opacity(0.6))
                }
                Spacer()
                Image(systemName: "chevron.down")
                    .font(.footnote.bold())
                    .foregroundStyle(.white.opacity(0.6))
                    .rotationEffect(.degrees(isExpanded ? 180 : 0))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint(isExpanded ? "Details einklappen" : "Details ausklappen")
    }

    @ViewBuilder
    private var details: some View {
        Rectangle()
            .fill(Theme.gold.opacity(0.25))
            .frame(height: 1)
        VStack(spacing: 11) {
            ForEach(items) { item in
                HStack(spacing: 10) {
                    Image(systemName: item.symbol)
                        .foregroundStyle(Theme.gold)
                        .frame(width: 24)
                    Text(item.title)
                        .foregroundStyle(.white)
                    Spacer()
                    if item.value > 0 {
                        ScoreMeter(value: item.value)
                        Text(item.text)
                            .font(.subheadline.monospacedDigit().bold())
                            .foregroundStyle(Theme.gold)
                            .frame(minWidth: 14, alignment: .trailing)
                    } else {
                        Text("–").foregroundStyle(.white.opacity(0.4))
                    }
                }
                .font(.subheadline)
                .accessibilityElement(children: .combine)
            }
        }
        if !features.isEmpty {
            FlowLayout(spacing: 8, lineSpacing: 8) {
                ForEach(features) { f in
                    HStack(spacing: 5) {
                        Image(systemName: f.symbol)
                        Text(f.title)
                        Image(systemName: f.answer == .yes ? "checkmark" : "xmark")
                            .font(.caption2.bold())
                    }
                    .font(.caption)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(.white.opacity(f.answer == .yes ? 0.12 : 0.05)))
                    .foregroundStyle(f.answer == .yes ? Theme.gold : .white.opacity(0.5))
                    .fixedSize()
                    .accessibilityLabel("\(f.title): \(f.answer.title)")
                }
            }
        }
        if !comment.isEmpty {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "quote.opening")
                    .font(.caption)
                    .foregroundStyle(Theme.gold)
                Text(comment)
                    .font(.system(.callout, design: .serif).italic())
                    .foregroundStyle(.white.opacity(0.9))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var footer: some View {
        HStack {
            if let date, hasRating {
                Text("Stand \(date.formatted(date: .abbreviated, time: .omitted))")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.5))
            }
            Spacer()
            Button(action: onEdit) {
                Label(hasRating ? "Anpassen" : rateTitle, systemImage: hasRating ? "pencil" : "star")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(Capsule().fill(hasRating ? Color.clear : Theme.gold.opacity(0.15)))
                    .overlay(Capsule().strokeBorder(Theme.gold.opacity(0.7), lineWidth: 1))
                    .foregroundStyle(Theme.gold)
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
        }
    }
}

extension View {
    /// Stellt eine Karte randlos und ohne Listenhintergrund in eine List-Zeile.
    func cardRow() -> some View {
        self
            .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
    }
}

// MARK: - Saaltüren

/// Tür mit rundem Bogen oben.
nonisolated struct DoorShape: Shape {
    func path(in rect: CGRect) -> Path {
        let r = rect.width / 2
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.minY + r))
        p.addArc(center: CGPoint(x: rect.midX, y: rect.minY + r), radius: r,
                 startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false)
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}

/// Saal als Foyertür: Einlass-Lampe, Nummernschild, Plakette mit der Gesamtnote der Saalbewertung.
struct HallDoor: View {
    let hall: Hall
    private let size = CGSize(width: 100, height: 146)

    var body: some View {
        VStack(spacing: 8) {
            Text("EINLASS")
                .font(.system(size: 9, weight: .heavy))
                .tracking(1.5)
                .foregroundStyle(Theme.gold)
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(Capsule().fill(Theme.gold.opacity(0.18)))
                .shadow(color: Theme.gold.opacity(0.9), radius: 6)

            ZStack {
                DoorShape()
                    .fill(LinearGradient(colors: [Theme.velvet, Theme.velvetDark], startPoint: .top, endPoint: .bottom))
                if let data = hall.coverPhoto, let image = UIImage(data: data) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: size.width, height: size.height)
                        .clipShape(DoorShape())
                        .overlay(DoorShape().fill(.black.opacity(0.45)))
                }
                // Türfüllungen
                VStack(spacing: 8) {
                    DoorShape()
                        .stroke(.white.opacity(0.12), lineWidth: 1)
                        .frame(width: size.width - 28, height: size.height * 0.48)
                    RoundedRectangle(cornerRadius: 4)
                        .stroke(.white.opacity(0.12), lineWidth: 1)
                        .frame(width: size.width - 28, height: size.height * 0.3)
                }
                .padding(.top, 8)
                // Nummernschild
                Text(hall.doorPlate)
                    .font(.system(size: 18, weight: .bold, design: .serif))
                    .foregroundStyle(Theme.velvetDark)
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(Theme.gold))
                    .shadow(color: .black.opacity(0.4), radius: 2, y: 1)
                    .offset(y: -size.height * 0.2)
                // Griff
                Capsule()
                    .fill(Theme.gold)
                    .frame(width: 4, height: 18)
                    .offset(x: size.width / 2 - 12, y: size.height * 0.1)
                // Plakette
                if let overall = hall.comment?.overall {
                    HStack(spacing: 3) {
                        Image(systemName: "star.fill").font(.system(size: 8))
                        Text(overall.scoreText).font(.caption2.bold().monospacedDigit())
                    }
                    .foregroundStyle(Theme.gold)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(.black.opacity(0.45)))
                    .offset(y: size.height / 2 - 16)
                }
            }
            .frame(width: size.width, height: size.height)
            .overlay(DoorShape().stroke(Theme.gold.opacity(0.55), lineWidth: 1.5))
            .shadow(color: .black.opacity(0.4), radius: 6, y: 3)

            VStack(spacing: 1) {
                Text(hall.name)
                    .font(.system(.subheadline, design: .serif).bold())
                    .lineLimit(1)
                Text(hallSubtitle(hall, short: true))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .frame(width: size.width + 16)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

extension Hall {
    /// Nummer aus dem Saalnamen („Saal 3“ → „3“), sonst der Anfangsbuchstabe.
    var doorPlate: String {
        let digits = name.filter(\.isNumber)
        if !digits.isEmpty { return String(digits.prefix(2)) }
        return name.first.map { String($0).uppercased() } ?? "?"
    }
}

/// Gestrichelte Tür zum Anlegen eines neuen Saals.
struct AddHallDoor: View {
    var body: some View {
        VStack(spacing: 8) {
            Text(" ").font(.system(size: 9)).padding(.vertical, 2)
            DoorShape()
                .stroke(.secondary, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                .frame(width: 100, height: 146)
                .overlay {
                    Image(systemName: "plus")
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
            VStack(spacing: 1) {
                Text("Neuer Saal")
                    .font(.system(.subheadline, design: .serif).bold())
                Text(" ").font(.caption2)
            }
            .foregroundStyle(.secondary)
        }
        .frame(width: 116)
        .contentShape(Rectangle())
    }
}
