import SwiftUI
import SwiftData

struct StatisticsRoute: Hashable {}

/// Ausführliche Statistik: Geschmacksvergleich mit dem Buddy, Jahresrückblick und Kino-Rangliste.
struct StatisticsView: View {
    @Query(sort: \Visit.date, order: .reverse) private var visits: [Visit]
    @AppStorage("perspective") private var storedPerspective: Perspective = .me

    private enum Period: Hashable { case newest, all, year(Int) }
    private enum Order: String, CaseIterable { case visits = "Besuche", rating = "Filmnote" }

    @State private var period: Period = .newest
    /// Jahr des Geschmacksvergleichs; `nil` = alle Jahre.
    @State private var tasteYear: Int?
    @State private var order: Order = .visits
    @State private var playing: StoryRequest?

    private var hasBuddy: Bool { visits.contains { $0.byBuddy || $0.buddyMovieRating > 0 } }
    private var perspective: Perspective { hasBuddy ? storedPerspective : .me }

    var body: some View {
        let seen = visits.seen(from: perspective)
        let years = seen.years
        let year: Int? = switch period {
        // Ein gerade begonnenes Jahr mit ein, zwei Besuchen gibt noch nichts her.
        case .newest: years.first { seen.inYear($0).count >= YearStory.minimumVisits } ?? years.first
        case .all: nil
        case .year(let value): value
        }
        let review = YearReview(year: year, all: seen, perspective: perspective)

        List {
            if hasBuddy {
                Section {
                    yearChips(visits.filter { !$0.planned }.years, selected: tasteYear) { tasteYear = $0 }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .cardRow()
                    TasteCard(comparison: TasteComparison(tasteYear.map { visits.inYear($0) } ?? visits)).cardRow()
                } header: {
                    Text("Geschmacksvergleich")
                }
            }

            Section {
                VStack(alignment: .leading, spacing: 10) {
                    if hasBuddy { PerspectiveChips(perspective: $storedPerspective) }
                    yearChips(years, selected: year) { period = $0.map { .year($0) } ?? .all }
                }
                // Abstand, damit die abgerundete Abschnittsecke die Knöpfe nicht anschneidet.
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .cardRow()
                if let year, review.visits.count >= YearStory.minimumVisits {
                    Button {
                        playing = StoryRequest(year: year, visits: visits, perspective: perspective)
                    } label: {
                        Label("Rückblick \(String(year)) abspielen", systemImage: "play.fill")
                            .font(.headline)
                            .foregroundStyle(Theme.velvetDark)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 13)
                            .background(Capsule().fill(Theme.gold))
                    }
                    .buttonStyle(.plain)
                    .cardRow()
                }
                YearReviewCard(review: review).cardRow()
                if !review.visits.isEmpty {
                    YearShareButton(review: review, visits: visits)
                        .font(.subheadline.weight(.semibold))
                        .tint(Theme.gold)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .padding(.vertical, 6)
                        .padding(.trailing, 10)
                        .cardRow()
                }
            } header: {
                Text("Jahresrückblick")
            }

            Section {
                Picker("Sortierung", selection: $order) {
                    ForEach(Order.allCases, id: \.self) { Text($0.rawValue) }
                }
                .pickerStyle(.segmented)
                .cardRow()
            } header: {
                Text("Kino-Rangliste · \(review.title)")
            }
            .listSectionSpacing(8)

            Section {
                let ranking = ranked(review.visits)
                let most = ranking.map(\.visits).max() ?? 1
                ForEach(Array(ranking.enumerated()), id: \.element.id) { index, rank in
                    NavigationLink(value: rank.cinema) {
                        CinemaRankRow(position: index + 1, rank: rank, share: order == .visits
                                      ? Double(rank.visits) / Double(most) : (rank.average ?? 0) / 5)
                    }
                }
            } footer: {
                Text("Die Filmnote ist der Durchschnitt der dort gesehenen und bewerteten Filme, nicht die Note des Kinos.")
            }
        }
        .scrollContentBackground(.hidden)
        .background(VelvetBackdrop())
        .navigationTitle("Kino-Statistik")
        .fullScreenCover(item: $playing) { YearStoryView(story: $0.story) }
    }

    private func ranked(_ visits: [Visit]) -> [CinemaRank] {
        let ranking = CinemaRank.ranking(visits, perspective: perspective)
        return order == .visits ? ranking : ranking.sorted { ($0.average ?? 0, $0.rated) > ($1.average ?? 0, $1.rated) }
    }

    private func yearChips(_ years: [Int], selected: Int?, action: @escaping (Int?) -> Void) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: 6) {
                ForEach(years, id: \.self) { value in
                    chip(String(value), selected: selected == value) { action(value) }
                }
                chip("Alle", selected: selected == nil) { action(nil) }
            }
        }
        .scrollIndicators(.hidden)
    }

    private func chip(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button { withAnimation(.snappy) { action() } } label: {
            Text(title)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .background(Capsule().fill(selected ? Theme.gold : Color.white.opacity(0.08)))
                .overlay(Capsule().strokeBorder(Theme.gold.opacity(selected ? 0 : 0.35), lineWidth: 1))
                .foregroundStyle(selected ? Theme.velvetDark : Color.white.opacity(0.85))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

// MARK: - Geschmacksvergleich

private struct TasteCard: View {
    let comparison: TasteComparison

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if comparison.films.isEmpty {
                Text("Noch kein Film mit Noten von beiden.")
                    .foregroundStyle(.white.opacity(0.7))
            } else {
                HStack(spacing: 16) {
                    Text(comparison.agreement.formatted(.percent.precision(.fractionLength(0))))
                        .font(.system(size: 46, weight: .bold, design: .serif))
                        .foregroundStyle(Theme.gold)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Übereinstimmung").font(.headline)
                        Text("im Schnitt \(comparison.averageGap.scoreText) Sterne auseinander, \(comparison.films.count) \(comparison.films.count == 1 ? "Film" : "Filme") mit beiden Noten")
                            .font(.caption)
                            .fixedSize(horizontal: false, vertical: true)
                            .foregroundStyle(.white.opacity(0.65))
                    }
                }
                Label(strictness, systemImage: "scalemass").font(.subheadline)
                films("Größte Streitfälle", comparison.disputes)
                films("Gemeinsame Lieblinge", comparison.favorites)
            }
            if comparison.missingOwn > 0 || comparison.missingBuddy > 0 {
                VStack(alignment: .leading, spacing: 2) {
                    if comparison.missingOwn > 0 { Text("Eigene Note fehlt bei \(count(comparison.missingOwn)), \(comparison.missingOwn == 1 ? "den" : "die") \(BuddySettings.name) bewertet hat.") }
                    if comparison.missingBuddy > 0 { Text("Note von \(BuddySettings.name) fehlt bei \(count(comparison.missingBuddy)).") }
                }
                .font(.caption)
                .foregroundStyle(.white.opacity(0.65))
            }
        }
        .statisticsCard(colors: [Theme.velvet, Theme.velvetDark])
    }

    private func count(_ n: Int) -> String { n == 1 ? "1 Film" : "\(n) Filmen" }

    private var strictness: String {
        let own = comparison.ownAverage, buddy = comparison.buddyAverage
        let numbers = "Ich \(own.scoreText), \(BuddySettings.name) \(buddy.scoreText)"
        if abs(own - buddy) < 0.2 { return "Etwa gleich streng: \(numbers)" }
        return own < buddy ? "Ich bewerte strenger: \(numbers)" : "\(BuddySettings.name) bewertet strenger: \(numbers)"
    }

    @ViewBuilder
    private func films(_ title: String, _ films: [TasteComparison.Film]) -> some View {
        if !films.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text(title.uppercased())
                    .font(.caption2.weight(.semibold)).tracking(1.5)
                    .foregroundStyle(Theme.gold)
                ForEach(films) { film in
                    HStack(spacing: 8) {
                        Text(film.title)
                            .font(.system(.subheadline, design: .serif).weight(.semibold))
                            .lineLimit(2)
                        Spacer(minLength: 4)
                        Text("Ich \(film.own.scoreText)").font(.caption.monospacedDigit())
                        HStack(spacing: 3) {
                            BuddyIcon(size: 15)
                            Text(film.buddy.scoreText).font(.caption.monospacedDigit())
                        }
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(film.title): ich \(film.own.scoreText), \(BuddySettings.name) \(film.buddy.scoreText)")
                }
            }
        }
    }
}

// MARK: - Jahresrückblick

/// Karte mit den Kennzahlen eines Jahres; dient auch als Bild zum Teilen.
struct YearReviewCard: View {
    let review: YearReview
    var isShared = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if isShared {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(headline).font(.caption2.weight(.heavy)).tracking(2.5).foregroundStyle(Theme.gold)
                        Text(review.title).font(.system(size: 30, weight: .bold, design: .serif))
                    }
                    Spacer()
                    AntlerShape().fill(Theme.gold).frame(width: 44, height: 24)
                }
            }
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("\(review.visits.count)")
                    .font(.system(size: 46, weight: .bold, design: .serif))
                    .foregroundStyle(Theme.gold)
                VStack(alignment: .leading, spacing: 2) {
                    Text(review.visits.count == 1 ? "Kinobesuch" : "Kinobesuche").font(.headline)
                    if let comparison = review.comparison {
                        Text(comparison).font(.caption).foregroundStyle(.white.opacity(0.65))
                    }
                }
            }
            if review.year != nil { months }
            VStack(alignment: .leading, spacing: 10) {
                if let best = review.best { film("star.fill", "Bester Film", best) }
                if let weakest = review.weakest { film("hand.thumbsdown", "Schwächster Film", weakest) }
                if let top = review.topCinema { fact("building.columns", "Stammkino", "\(top.cinema.name) · \(top.visits)×") }
                if let average = review.average { fact("chart.bar", "Ø Filmnote", average.scoreText) }
                if review.together > 0 { fact("person.2.fill", "Gemeinsam", "\(review.together)×") }
            }
            if isShared {
                Text("Kino Platzhirsch")
                    .font(.caption2.weight(.semibold)).tracking(1.5)
                    .foregroundStyle(.white.opacity(0.45))
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .statisticsCard(colors: Theme.bronze)
    }

    private var headline: String {
        let what = review.year == nil ? "KINOBESUCHE" : "KINOJAHR"
        return switch review.perspective {
        case .me: review.year == nil ? "MEINE \(what)" : "MEIN \(what)"
        case .buddy: "\(what) VON \(BuddySettings.name.uppercased())"
        case .both: review.year == nil ? "UNSERE \(what)" : "UNSER \(what)"
        }
    }

    private var months: some View {
        let counts = review.months
        let most = max(1, counts.max() ?? 1)
        let names = ["J", "F", "M", "A", "M", "J", "J", "A", "S", "O", "N", "D"]
        return HStack(alignment: .bottom, spacing: 6) {
            ForEach(0..<12, id: \.self) { i in
                VStack(spacing: 3) {
                    Text(counts[i] > 0 ? "\(counts[i])" : " ")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.white.opacity(0.7))
                    RoundedRectangle(cornerRadius: 3)
                        .fill(counts[i] > 0 ? Theme.gold : .white.opacity(0.12))
                        .frame(height: counts[i] > 0 ? 8 + 52 * CGFloat(counts[i]) / CGFloat(most) : 3)
                    Text(names[i]).font(.caption2).foregroundStyle(.white.opacity(0.55))
                }
                .frame(maxWidth: .infinity)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Besuche je Monat: " + zip(Calendar.current.monthSymbols, counts)
            .filter { $0.1 > 0 }.map { "\($0.0) \($0.1)" }.joined(separator: ", "))
    }

    private func film(_ symbol: String, _ title: String, _ visit: Visit) -> some View {
        fact(symbol, title, "\(visit.movieTitle.isEmpty ? "Ohne Titel" : visit.movieTitle)\u{00A0}·\u{00A0}\(visit.movieRating(for: review.perspective).scoreText)")
    }

    private func fact(_ symbol: String, _ title: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: symbol).foregroundStyle(Theme.gold).frame(width: 22)
            Text(title).foregroundStyle(.white.opacity(0.65)).fixedSize()
            Spacer(minLength: 8)
            Text(value).fontWeight(.semibold).lineLimit(2).multilineTextAlignment(.trailing)
        }
        .font(.subheadline)
        .accessibilityElement(children: .combine)
    }
}

/// Gibt den Jahresrückblick als Bild weiter.
/// Teilt ein einzelnes Jahr als Plakat; „Alle“ und Jahre mit zu wenigen Besuchen als schlichte Karte.
private struct YearShareButton: View {
    let review: YearReview
    let visits: [Visit]
    @State private var image: UIImage?

    private var key: String {
        "\(review.title)|\(review.perspective.rawValue)|\(review.visits.count)|\(review.average ?? 0)"
    }

    var body: some View {
        Group {
            if let image {
                ShareLink(item: Image(uiImage: image),
                          preview: SharePreview("Kinojahr \(review.title)", image: Image(uiImage: image))) {
                    Label("Rückblick teilen", systemImage: "square.and.arrow.up").foregroundStyle(Theme.gold)
                }
                .buttonStyle(.borderless)
            } else {
                Label("Rückblick teilen", systemImage: "square.and.arrow.up").foregroundStyle(.secondary)
            }
        }
        .task(id: key) {
            if let year = review.year,
               let story = YearStory(year: year, all: visits, perspective: review.perspective, buddyName: BuddySettings.name) {
                image = YearPoster.image(for: story)
                return
            }
            let renderer = ImageRenderer(content: YearReviewCard(review: review, isShared: true).frame(width: 380).padding(1))
            renderer.scale = 3
            image = renderer.uiImage
        }
    }
}

// MARK: - Kino-Rangliste

private struct CinemaRankRow: View {
    let position: Int
    let rank: CinemaRank
    /// Länge des Balkens, 0…1.
    let share: Double

    var body: some View {
        HStack(spacing: 12) {
            RankMedal(rank: position)
            VStack(alignment: .leading, spacing: 5) {
                Text(rank.cinema.name).font(.system(.body, design: .serif).weight(.semibold))
                GeometryReader { geo in
                    Capsule().fill(.white.opacity(0.1))
                        .overlay(alignment: .leading) {
                            Capsule().fill(Theme.gold).frame(width: geo.size.width * min(1, max(0, share)))
                        }
                }
                .frame(height: 5)
                Text(rank.cinema.city.isEmpty ? visitsText : "\(rank.cinema.city) · \(visitsText)")
                    .font(.caption).foregroundStyle(.secondary)
            }
            VStack(spacing: 1) {
                Text(rank.average.map { "★ \($0.scoreText)" } ?? "–")
                    .font(.subheadline.bold().monospacedDigit())
                    .foregroundStyle(Theme.gold)
                Text(rank.rated == 1 ? "1 Note" : "\(rank.rated) Noten")
                    .font(.caption2).foregroundStyle(.secondary)
            }
            .frame(minWidth: 54)
        }
        .padding(.vertical, 3)
        .accessibilityElement(children: .combine)
    }

    private var visitsText: String { rank.visits == 1 ? "1 Besuch" : "\(rank.visits) Besuche" }
}

private extension View {
    func statisticsCard(colors: [Color]) -> some View {
        self
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .foregroundStyle(.white)
            .background(
                LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing),
                in: RoundedRectangle(cornerRadius: 22, style: .continuous)
            )
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Theme.gold.opacity(0.3), lineWidth: 1))
            .environment(\.colorScheme, .dark)
    }
}
