import SwiftUI
import SwiftData

/// Der Saal eines Ein-Saal-Kinos auf der Kinoseite: verkleinerter Saalplan in den Farben der
/// Platzbewertungen, oder die Einladung, einen Saalplan anzulegen.
struct SingleHallCard: View {
    let hall: Hall
    @AppStorage("perspective") private var storedPerspective: Perspective = .me
    @State private var width: CGFloat = 0

    var body: some View {
        let layout = hall.layout
        let perspective: Perspective = hall.ratings.contains(where: \.byBuddy) ? storedPerspective : .me
        VStack(spacing: 10) {
            SeatMapView(layout: layout, ratings: hall.ratingsByPosition(perspective), bookmarks: Set(hall.bookmarks),
                        favorite: hall.rankedSeats(by: nil, perspective: perspective).first?.position,
                        hatchesBuddyOnly: perspective == .both, fixedCellWidth: cellWidth(for: layout)) { _ in }
                .allowsHitTesting(false)
                .frame(maxWidth: .infinity)
                .clipped()
            HStack {
                Text(hallSubtitle(hall))
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.65))
                Spacer()
                HStack(spacing: 5) {
                    Text("Saalplan öffnen")
                    Image(systemName: "chevron.right").font(.caption.bold())
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.gold)
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .singleHallFrame()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Saalplan, \(hallSubtitle(hall))")
        .accessibilityAddTraits(.isButton)
    }

    /// Sitze so groß, dass der ganze Plan in die Karte passt, höchstens 14 pt.
    private func cellWidth(for layout: HallLayout) -> CGFloat {
        let available = width > 0 ? width : 320
        let columns = CGFloat(max(1, layout.columns))
        return min(14, max(2, (available - 44 - 8 - 4 * (columns + 1)) / columns))
    }
}

/// Ein-Saal-Kino ohne Saalplan.
struct AddPlanCard: View {
    var body: some View {
        VStack(spacing: 12) {
            Capsule()
                .fill(Theme.gold)
                .frame(height: 5)
                .shadow(color: Theme.gold.opacity(0.9), radius: 6)
                .padding(.horizontal, 30)
            Image(systemName: "plus")
                .font(.title2.weight(.semibold))
                .foregroundStyle(Theme.gold)
                .padding(.top, 10)
            Text("Saalplan anlegen")
                .font(.system(.title3, design: .serif).bold())
                .foregroundStyle(.white)
            Text("Danach lassen sich Plätze bewerten und vormerken.")
                .font(.caption)
                .foregroundStyle(.white.opacity(0.6))
                .multilineTextAlignment(.center)
        }
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .singleHallFrame()
        .accessibilityElement(children: .combine)
    }
}

private extension View {
    func singleHallFrame() -> some View {
        self
            .padding(16)
            .background(
                LinearGradient(colors: [Theme.velvet, Theme.velvetDark], startPoint: .top, endPoint: .bottom),
                in: RoundedRectangle(cornerRadius: 22, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(Theme.gold.opacity(0.3), lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .environment(\.colorScheme, .dark)
    }
}

/// Karte und Buddy-Zeile der gemeinsamen Bewertung auf der Kinoseite.
struct CombinedRatingRows: View {
    let cinema: Cinema
    @Binding var isExpanded: Bool
    let onEdit: () -> Void

    var body: some View {
        let rating = cinema.combinedRating
        RatingCard(
            hasRating: rating != nil,
            overall: rating?.overall,
            items: CombinedCriterion.allCases.map {
                let value = rating?.values[$0] ?? 0
                return RatingCardItem(id: $0.rawValue, title: $0.title, symbol: $0.symbol,
                                      value: Int(value.rounded()), exact: value)
            },
            features: features,
            comment: rating?.text ?? "",
            date: rating?.date,
            emptyHint: "Filmangebot, Snacks, Service, Sauberkeit, Atmosphäre, Klimatisierung, Sound und Bild bewerten.",
            isExpanded: $isExpanded,
            rateTitle: "Kino & Saal bewerten",
            onEdit: onEdit
        )
        .cardRow()
        if let buddy = cinema.buddyCombinedRating {
            BuddyRatingRow(
                overall: buddy.overall,
                items: CombinedCriterion.allCases.map {
                    let value = buddy.values[$0] ?? 0
                    return .init(id: $0.rawValue, symbol: $0.symbol, title: $0.title, value: Int(value.rounded()), exact: value)
                },
                comment: buddy.text
            )
        }
    }

    private var features: [RatingFeatureItem] {
        let ofCinema = CinemaFeature.allCases.map {
            RatingFeatureItem(id: $0.rawValue, title: $0.title, symbol: $0.symbol, answer: cinema.latestAnswer(for: $0))
        }
        let ofHall = HallFeature.allCases.map {
            RatingFeatureItem(id: $0.rawValue, title: $0.title, symbol: $0.symbol,
                              answer: cinema.onlyHall?.latestAnswer(for: $0) ?? .unknown)
        }
        return (ofCinema + ofHall).filter { $0.answer != .unknown }
    }
}

/// Gemeinsames Formular für Kino und Saal eines Ein-Saal-Kinos.
struct CombinedRatingEditView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let cinema: Cinema

    @State private var values: [CombinedCriterion: Int] = [:]
    @State private var cinemaAnswers: [CinemaFeature: YesNo] = [:]
    @State private var hallAnswers: [HallFeature: YesNo] = [:]
    @State private var text = ""
    @State private var confirmingDelete = false

    var body: some View {
        let existing = cinema.combinedRating
        NavigationStack {
            Form {
                Section("Rund ums Kino") {
                    rows(CombinedCriterion.aroundCinema)
                    ForEach(CinemaFeature.allCases) { f in
                        YesNoRow(title: f.title, symbol: f.symbol, hint: f.hint,
                                 answer: Binding { cinemaAnswers[f] ?? .unknown } set: { cinemaAnswers[f] = $0 })
                    }
                }
                Section("Kino und Saal") { rows(CombinedCriterion.shared) }
                Section {
                    rows(CombinedCriterion.inHall)
                    ForEach(HallFeature.allCases) { f in
                        YesNoRow(title: f.title, symbol: f.symbol, hint: f.hint,
                                 answer: Binding { hallAnswers[f] ?? .unknown } set: { hallAnswers[f] = $0 })
                    }
                } header: {
                    Text("Im Saal")
                } footer: {
                    Text("Nicht bewertete Kriterien zählen nicht in den Schnitt.")
                }
                Section("Kommentar") {
                    TextField("Was macht das Kino aus?", text: $text, axis: .vertical)
                        .lineLimit(3...10)
                }
                if existing != nil {
                    DeleteRatingButton(confirming: $confirmingDelete) {
                        if let rating = cinema.rating { context.delete(rating) }
                        if let comment = cinema.onlyHall?.comment { context.delete(comment) }
                        dismiss()
                    }
                }
            }
            .navigationTitle(existing == nil ? "Bewerten" : "Anpassen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Sichern", role: .confirm) { save() }
                        .disabled(isEmpty)
                }
            }
            .onAppear(perform: load)
        }
    }

    private func rows(_ criteria: [CombinedCriterion]) -> some View {
        ForEach(criteria) { c in
            StarCriterionRow(title: c.title, symbol: c.symbol, hint: c.hint,
                             value: Binding { values[c] ?? 0 } set: { values[c] = $0 })
        }
    }

    private var isEmpty: Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && values.values.allSatisfy { $0 == 0 }
            && cinemaAnswers.values.allSatisfy { $0 == .unknown }
            && hallAnswers.values.allSatisfy { $0 == .unknown }
    }

    private func load() {
        if let rating = cinema.combinedRating {
            for (c, value) in rating.values { values[c] = Int(value.rounded()) }
            text = rating.text
        }
        for f in CinemaFeature.allCases { cinemaAnswers[f] = cinema.latestAnswer(for: f) }
        for f in HallFeature.allCases { hallAnswers[f] = cinema.onlyHall?.latestAnswer(for: f) ?? .unknown }
    }

    private func save() {
        let rating = cinema.rating ?? {
            let r = CinemaRating()
            context.insert(r)
            r.cinema = cinema
            return r
        }()
        for c in CombinedCriterion.allCases {
            if let k = c.cinemaCriterion { rating[keyPath: k.keyPath] = values[c] ?? 0 }
        }
        for f in CinemaFeature.allCases { rating[keyPath: f.keyPath] = (cinemaAnswers[f] ?? .unknown).rawValue }
        cinema.cinfinity = (cinemaAnswers[.cinfinity] ?? .unknown).rawValue
        rating.text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        rating.date = .now
        saveHallPart()
        dismiss()
    }

    /// Saalkriterien liegen am Saal. Gibt es noch keinen, entsteht er hier ohne Saalplan.
    private func saveHallPart() {
        let hallOnly = CombinedCriterion.inHall.contains { (values[$0] ?? 0) > 0 }
            || hallAnswers.values.contains { $0 != .unknown }
        let shared = CombinedCriterion.shared.contains { (values[$0] ?? 0) > 0 }
        var hall = cinema.onlyHall
        if hall == nil, hallOnly {
            let new = Hall(name: Hall.onlyHallName, layout: .standard)
            new.hasPlan = false
            context.insert(new)
            new.cinema = cinema
            hall = new
        }
        guard let hall, hallOnly || shared || hall.comment != nil else { return }
        let comment = hall.comment ?? {
            let c = HallComment()
            context.insert(c)
            c.hall = hall
            return c
        }()
        for c in CombinedCriterion.allCases {
            if let t = c.hallTopic { comment.setValue(values[c] ?? 0, for: t) }
        }
        for f in HallFeature.allCases { comment.setAnswer(hallAnswers[f] ?? .unknown, for: f) }
        comment.rating = 0
        comment.topicRaw = "other"
        // Der gemeinsame Kommentar steht an der Kinobewertung.
        comment.text = ""
        comment.date = .now
    }
}
