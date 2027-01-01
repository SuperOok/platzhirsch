import SwiftUI
import SwiftData

// MARK: - Gestaltung

enum Theme {
    static let gold = Color(red: 0.96, green: 0.76, blue: 0.38)
    static let velvet = Color(red: 0.45, green: 0.06, blue: 0.11)
    static let velvetDark = Color(red: 0.16, green: 0.02, blue: 0.05)
    static let bookmark = Color.blue
    static let midnight = [Color(red: 0.08, green: 0.14, blue: 0.36), Color(red: 0.02, green: 0.04, blue: 0.13)]
    static let bronze = [Color(red: 0.42, green: 0.27, blue: 0.06), Color(red: 0.13, green: 0.07, blue: 0.02)]
}

enum Appearance: String, CaseIterable, Identifiable {
    case dark, light, system

    var id: String { rawValue }

    var title: String {
        switch self {
        case .dark: "Dunkel"
        case .light: "Hell"
        case .system: "Wie System"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .dark: .dark
        case .light: .light
        case .system: nil
        }
    }
}

/// Eintrittskarte: abgerundetes Rechteck mit zwei Kerben an der Abrisskante zum Kontrollabschnitt.
nonisolated struct TicketShape: Shape {
    var stubWidth: CGFloat = 92
    var notch: CGFloat = 11
    var corner: CGFloat = 18

    func path(in rect: CGRect) -> Path {
        let x = rect.maxX - stubWidth
        let base = Path(roundedRect: rect, cornerRadius: corner, style: .continuous)
        var cuts = Path()
        cuts.addEllipse(in: CGRect(x: x - notch, y: rect.minY - notch, width: 2 * notch, height: 2 * notch))
        cuts.addEllipse(in: CGRect(x: x - notch, y: rect.maxY - notch, width: 2 * notch, height: 2 * notch))
        return base.subtracting(cuts)
    }
}

// MARK: - Startseite

/// Sammlung von Plätzen über alle Kinos hinweg.
enum SeatCollection: Hashable {
    case bookmarks, favorites

    var title: String {
        switch self {
        case .bookmarks: "Vorgemerkt"
        case .favorites: "Lieblingsplätze"
        }
    }

    func positions(in hall: Hall) -> [SeatPosition] {
        switch self {
        case .bookmarks: hall.bookmarks
        case .favorites: hall.favoriteSeat.map { [$0] } ?? []
        }
    }
}

enum CinemaSort: String, CaseIterable, Identifiable {
    case rating, city, name

    var id: String { rawValue }

    var title: String {
        switch self {
        case .rating: "Nach Bewertung"
        case .city: "Nach Stadt"
        case .name: "Alphabetisch"
        }
    }

    var symbol: String {
        switch self {
        case .rating: "star"
        case .city: "mappin.and.ellipse"
        case .name: "textformat"
        }
    }

    /// Sortierte Kinos, gruppiert (nur bei Stadt mit Überschrift).
    func groups(_ cinemas: [Cinema]) -> [(title: String?, cinemas: [Cinema])] {
        let byName: (Cinema, Cinema) -> Bool = { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        switch self {
        case .name:
            return [(nil, cinemas.sorted(by: byName))]
        case .rating:
            return [(nil, cinemas.sorted { a, b in
                switch (a.overall, b.overall) {
                case let (x?, y?) where x != y: x > y
                case (_?, nil): true
                case (nil, _?): false
                default: byName(a, b)
                }
            })]
        case .city:
            let grouped = Dictionary(grouping: cinemas) { $0.city.trimmingCharacters(in: .whitespaces) }
            return grouped.keys
                .sorted { a, b in
                    if a.isEmpty != b.isEmpty { return !a.isEmpty }
                    return a.localizedStandardCompare(b) == .orderedAscending
                }
                .map { (title: $0.isEmpty ? "Ohne Ort" : $0, cinemas: grouped[$0]!.sorted(by: byName)) }
        }
    }
}

struct CinemaListView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Cinema.name) private var cinemas: [Cinema]
    @AppStorage("appearance") private var appearance: Appearance = .dark
    @AppStorage("cinemaSort") private var sort: CinemaSort = .rating
    @State private var showingAdd = false
    @State private var capturingVisit = false
    @State private var showingBuddy = false
    @State private var playing: StoryRequest?
    @State private var deleting: Cinema?
    @Query private var visits: [Visit]

    private var visitCount: Int { visits.filter { !$0.byBuddy && !$0.planned }.count }
    /// Mit Buddy-Daten erzählt der Rückblick das gemeinsame Jahr.
    private var storyPerspective: Perspective {
        visits.contains { $0.byBuddy || $0.buddyMovieRating > 0 } ? .both : .me
    }
    /// Jahr des Rückblicks, solange Saison ist und genug Besuche vorliegen.
    private var storyYear: Int? {
        YearStory.seasonYear().flatMap { year in
            visits.seen(from: storyPerspective).inYear(year).count >= YearStory.minimumVisits ? year : nil
        }
    }
    private var plannedVisits: [Visit] { visits.filter(\.planned).sorted { $0.date < $1.date } }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 16) {
                    if !cinemas.isEmpty {
                        sectionHeading("Die besten Kinoplätze")
                        collectionCard(.favorites)
                        collectionCard(.bookmarks)
                        sectionHeading("Kinobesuche")
                            .padding(.top, 8)
                        if let storyYear {
                            Button {
                                playing = StoryRequest(year: storyYear, visits: visits, perspective: storyPerspective)
                            } label: {
                                YearStoryTicket(year: storyYear, perspective: storyPerspective)
                            }
                            .buttonStyle(.plain)
                        }
                        if !plannedVisits.isEmpty {
                            NavigationLink(value: PlannedVisitsRoute()) {
                                PlannedVisitsTicket(visits: plannedVisits)
                            }
                            .buttonStyle(.plain)
                        }
                        NavigationLink(value: VisitsRoute()) {
                            VisitsTicket(count: visitCount)
                        }
                        .buttonStyle(.plain)
                        HStack {
                            Text("Kinos")
                                .font(.system(.title3, design: .serif).bold())
                            Spacer()
                            Menu {
                                Picker("Sortierung", selection: $sort) {
                                    ForEach(CinemaSort.allCases) { Label($0.title, systemImage: $0.symbol).tag($0) }
                                }
                            } label: {
                                Label(sort.title, systemImage: "arrow.up.arrow.down")
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 11)
                                    .padding(.vertical, 6)
                                    .overlay(Capsule().strokeBorder(Theme.gold.opacity(0.5), lineWidth: 1))
                                    .foregroundStyle(Theme.gold)
                            }
                        }
                        .padding(.top, 8)
                    }
                    ForEach(Array(sort.groups(cinemas).enumerated()), id: \.offset) { _, group in
                    if let title = group.title {
                        Text(title.uppercased())
                            .font(.caption.weight(.heavy))
                            .tracking(2)
                            .foregroundStyle(Theme.gold)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, 4)
                    }
                    ForEach(group.cinemas) { cinema in
                        NavigationLink(value: cinema) {
                            CinemaTicket(cinema: cinema)
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button("Kino löschen", systemImage: "trash", role: .destructive) { deleting = cinema }
                        }
                    }
                    }
                }
                .padding(.horizontal)
                .padding(.bottom, 24)
            }
            .background {
                ZStack {
                    Color(.systemBackground)
                    LinearGradient(colors: [Theme.velvet.opacity(0.45), .clear],
                                   startPoint: .top, endPoint: .init(x: 0.5, y: 0.45))
                }
                .ignoresSafeArea()
            }
            .overlay {
                if cinemas.isEmpty {
                    ContentUnavailableView {
                        Label("Noch keine Kinos", systemImage: "ticket")
                    } description: {
                        Text("Lieblingskinos anlegen, ihre Säle dokumentieren und den besten Platz finden.")
                    } actions: {
                        Button("Kino hinzufügen") { showingAdd = true }
                            .buttonStyle(.borderedProminent)
                    }
                }
            }
            .navigationTitle("Kino Platzhirsch")
            .navigationDestination(for: Cinema.self) { CinemaDetailView(cinema: $0) }
            .navigationDestination(for: Hall.self) { HallDetailView(hall: $0) }
            .navigationDestination(for: SeatCollection.self) { SeatCollectionView(collection: $0) }
            .navigationDestination(for: VisitsRoute.self) { _ in VisitsView() }
            .navigationDestination(for: StatisticsRoute.self) { _ in StatisticsView() }
            .navigationDestination(for: PlannedVisitsRoute.self) { _ in PlannedVisitsView() }
            .navigationDestination(for: MapRoute.self) { _ in CinemaMapView() }
            .navigationDestination(for: Visit.self) { VisitDetailView(visit: $0) }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Menu("Darstellung", systemImage: "circle.lefthalf.filled") {
                        Picker("Darstellung", selection: $appearance) {
                            ForEach(Appearance.allCases) { Text($0.title).tag($0) }
                        }
                    }
                }
                ToolbarSpacer(.fixed, placement: .topBarLeading)
                ToolbarItem(placement: .topBarLeading) {
                    NavigationLink(value: MapRoute()) {
                        Label("Kinokarte", systemImage: "map")
                    }
                }
                ToolbarSpacer(.fixed, placement: .topBarLeading)
                ToolbarItem(placement: .topBarLeading) {
                    Button { showingBuddy = true } label: {
                        BuddyIcon(size: 26)
                    }
                    .accessibilityLabel("Kino-Buddy")
                }
                ToolbarItem(placement: .primaryAction) {
                    Button("Ticket erfassen", systemImage: "ticket") { capturingVisit = true }
                }
                ToolbarSpacer(.fixed, placement: .primaryAction)
                ToolbarItem(placement: .primaryAction) {
                    Button { showingAdd = true } label: {
                        ReelPlusIcon()
                    }
                    .accessibilityLabel("Kino hinzufügen")
                }
            }
            .sheet(isPresented: $showingAdd) { CinemaEditView(cinema: nil) }
            .sheet(isPresented: $capturingVisit) { VisitCaptureView() }
            .sheet(isPresented: $showingBuddy) { BuddyView() }
            .fullScreenCover(item: $playing) { YearStoryView(story: $0.story) }
            .confirmationDialog("„\(deleting?.name ?? "")“ löschen?",
                                isPresented: Binding { deleting != nil } set: { if !$0 { deleting = nil } },
                                titleVisibility: .visible, presenting: deleting) { cinema in
                Button("Löschen", role: .destructive) { cinema.delete(from: context) }
            } message: { cinema in
                Text(CinemaEditView.deleteMessage(for: cinema))
            }
        }
    }

    private func sectionHeading(_ title: String) -> some View {
        Text(title)
            .font(.system(.title3, design: .serif).bold())
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
    }

    private func collectionCard(_ collection: SeatCollection) -> some View {
        let count = cinemas.flatMap(\.halls).map { collection.positions(in: $0).count }.reduce(0, +)
        return NavigationLink(value: collection) {
            SeatCollectionTicket(collection: collection, count: count)
        }
        .buttonStyle(.plain)
    }
}

struct VisitsRoute: Hashable {}

/// Karte „Geplante Kinobesuche“: nächster Termin groß, offene Bewertungen markiert.
struct PlannedVisitsTicket: View {
    let visits: [Visit]
    private let stub: CGFloat = 92

    var body: some View {
        let due = visits.filter { VisitReminder.isDue($0) }
        let next = visits.first { !VisitReminder.isDue($0) } ?? visits.first
        HStack(spacing: 0) {
            HStack(spacing: 14) {
                ZStack(alignment: .topTrailing) {
                    Image(systemName: "calendar")
                        .font(.system(size: 34))
                        .foregroundStyle(.white.opacity(0.85))
                    Image(systemName: "popcorn.fill")
                        .font(.system(size: 18))
                        .foregroundStyle(Theme.gold)
                        .offset(x: 10, y: -8)
                }
                .frame(width: 70)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Geplante Kinobesuche")
                        .font(.system(.headline, design: .serif).bold())
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    if !due.isEmpty {
                        Label(due.count == 1 ? "1 Bewertung offen" : "\(due.count) Bewertungen offen", systemImage: "star.bubble")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Theme.gold)
                    } else if let next {
                        Text([next.movieTitle.isEmpty ? nil : next.movieTitle, next.cinema?.name].compactMap { $0 }.joined(separator: " · "))
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.8))
                            .lineLimit(1)
                        Text(next.date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute()))
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.6))
                    }
                }
            }
            .padding(.leading, 16)
            .padding(.trailing, 12)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity, alignment: .leading)

            TicketStub(value: "\(visits.count)", caption: "GEPLANT")
                .frame(width: stub)
        }
        .frame(minHeight: 92)
        .ticket(stub: stub) {
            LinearGradient(colors: [Color(red: 0.36, green: 0.13, blue: 0.42), Color(red: 0.1, green: 0.03, blue: 0.14)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        }
    }
}

/// Karte „Kinobesuche“ auf der Startseite: Filmstreifen-Motiv, Anzahl im Abschnitt.
struct VisitsTicket: View {
    let count: Int
    private let stub: CGFloat = 92

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: 14) {
                SeenFilmsIllustration(size: 58)
                    .frame(width: 86)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Gesehene Filme")
                        .font(.system(.headline, design: .serif).bold())
                        .foregroundStyle(.white)
                    Text(count == 0 ? "Ticket fotografieren, Film und Platz festhalten" : "Alle Besuche mit Statistik")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.7))
                        .lineLimit(2)
                }
            }
            .padding(.leading, 16)
            .padding(.trailing, 12)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity, alignment: .leading)

            TicketStub(value: count > 0 ? "\(count)" : nil,
                       caption: count == 1 ? "FILM" : "FILME",
                       placeholderSymbol: "film")
                .frame(width: stub)
        }
        .frame(minHeight: 92)
        .ticket(stub: stub) {
            LinearGradient(colors: [Color(red: 0.12, green: 0.3, blue: 0.26), Color(red: 0.03, green: 0.09, blue: 0.08)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        }
    }
}

/// Querformatige Karte mit drei Kinosesseln für vorgemerkte bzw. Lieblingsplätze.
struct SeatCollectionTicket: View {
    let collection: SeatCollection
    let count: Int
    private let stub: CGFloat = 92

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: 14) {
                SeatRowIllustration(accent: collection == .favorites ? .antlers : .popcorn, seatWidth: 26)
                VStack(alignment: .leading, spacing: 3) {
                    Text(collection.title)
                        .font(.system(.headline, design: .serif).bold())
                        .foregroundStyle(.white)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.7))
                        .lineLimit(2)
                }
            }
            .padding(.leading, 16)
            .padding(.trailing, 12)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity, alignment: .leading)

            TicketStub(value: count > 0 ? "\(count)" : nil,
                       caption: count == 1 ? "PLATZ" : "PLÄTZE",
                       placeholderSymbol: collection == .favorites ? "crown" : "bookmark")
                .frame(width: stub)
        }
        .frame(minHeight: 92)
        .ticket(stub: stub) {
            LinearGradient(colors: collection == .favorites ? Theme.bronze : Theme.midnight,
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        }
    }

    private var subtitle: String {
        switch collection {
        case .bookmarks: count == 0 ? "Plätze im Saalplan zum Ausprobieren vormerken" : "Beim nächsten Besuch ausprobieren"
        case .favorites: count == 0 ? "Der bestbewertete Platz je Saal erscheint hier" : "Der beste Platz in jedem Saal"
        }
    }
}

/// Kino als Eintrittskarte: links Name, Ort und Eckdaten, rechts im Abschnitt die Gesamtnote.
struct CinemaTicket: View {
    let cinema: Cinema
    private let stub: CGFloat = 92

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                Text(cinema.city.isEmpty ? "KINO" : cinema.city.uppercased())
                    .font(.caption2.weight(.semibold))
                    .tracking(2)
                    .foregroundStyle(Theme.gold)
                Text(cinema.name)
                    .font(.system(.title2, design: .serif).bold())
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                HStack(spacing: 12) {
                    Label(cinema.isSingleHall ? "Ein Saal" : cinema.halls.count == 1 ? "1 Saal" : "\(cinema.halls.count) Säle", systemImage: "film")
                    let marks = cinema.halls.map { $0.bookmarks.count }.reduce(0, +)
                    if marks > 0 {
                        Label("\(marks)", systemImage: "bookmark.fill")
                    }
                }
                .font(.caption)
                .foregroundStyle(.white.opacity(0.75))
                if !cinema.snackTip.isEmpty {
                    Label(cinema.snackTip, systemImage: "popcorn.fill")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.85))
                        .lineLimit(1)
                }
            }
            .padding(.leading, 18)
            .padding(.trailing, 14)
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity, alignment: .leading)

            TicketStub(value: cinema.overall?.scoreText, caption: cinema.overall == nil ? "OFFEN" : "NOTE")
                .frame(width: stub)
        }
        .frame(minHeight: 128)
        .ticket(stub: stub) {
            LinearGradient(colors: [Theme.velvet, Theme.velvetDark], startPoint: .topLeading, endPoint: .bottomTrailing)
            if let data = cinema.photoData, let image = UIImage(data: data) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()
                LinearGradient(colors: [.black.opacity(0.85), .black.opacity(0.35)],
                               startPoint: .leading, endPoint: .trailing)
            }
        }
    }
}

// MARK: - Vorgemerkte Plätze

struct BookmarkItem: Identifiable {
    let hall: Hall
    let position: SeatPosition
    var id: String { "\(hall.persistentModelID.hashValue)-\(position.key)" }
}

/// Alle vorgemerkten bzw. Lieblingsplätze, nach Kino gruppiert.
struct SeatCollectionView: View {
    let collection: SeatCollection
    @Query(sort: \Cinema.name) private var cinemas: [Cinema]
    @State private var selected: BookmarkItem?

    var body: some View {
        let groups = cinemas
            .map { cinema in
                (cinema, cinema.sortedHalls.flatMap { hall in collection.positions(in: hall).map { BookmarkItem(hall: hall, position: $0) } })
            }
            .filter { !$0.1.isEmpty }

        List {
            ForEach(groups, id: \.0.persistentModelID) { cinema, items in
                Section {
                    if collection == .bookmarks {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 14)], spacing: 14) {
                            ForEach(items) { item in
                                Button { selected = item } label: {
                                    SeatTicketMini(layout: item.hall.layout, position: item.position,
                                                   score: item.hall.rating(at: item.position)?.overall,
                                                   caption: item.hall.shownName)
                                }
                                .buttonStyle(.plain)
                                .contextMenu {
                                    Button("Vormerkung entfernen", systemImage: "bookmark.slash", role: .destructive) {
                                        item.hall.setBookmarked(false, item.position)
                                    }
                                }
                            }
                        }
                        .padding(.vertical, 6)
                        .environment(\.colorScheme, .dark)
                        .cardRow()
                    } else {
                        VStack(alignment: .leading, spacing: 16) {
                            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                                let hall = item.hall
                                let layout = hall.layout
                                if index > 0 {
                                    Rectangle().fill(Theme.gold.opacity(0.2)).frame(height: 1)
                                }
                                VStack(alignment: .leading, spacing: 8) {
                                    if let name = hall.shownName {
                                        Text(name.uppercased())
                                            .font(.caption.weight(.heavy))
                                            .tracking(1.5)
                                            .foregroundStyle(Theme.gold)
                                    }
                                    HStack(alignment: .bottom, spacing: 0) {
                                        ForEach(hall.rankedSeats(by: nil).prefix(5)) { score in
                                            let isFavorite = score.position == item.position
                                            Button {
                                                selected = BookmarkItem(hall: hall, position: score.position)
                                            } label: {
                                                SeatIcon(score: score.average,
                                                         mark: isFavorite ? .antlers : .none,
                                                         lines: ["Reihe \(layout.rowLabel(score.position.row))",
                                                                 "Platz \(layout.seatNumber(score.position))"],
                                                         highlight: isFavorite,
                                                         accessibilityText: "\(hall.standaloneName), \(layout.label(score.position)), Note \(score.average.scoreText)"
                                                            + (isFavorite ? ", Lieblingsplatz" : ""))
                                            }
                                            .buttonStyle(.plain)
                                            .frame(maxWidth: .infinity)
                                        }
                                        ForEach(0..<max(0, 5 - hall.rankedSeats(by: nil).prefix(5).count), id: \.self) { _ in
                                            Color.clear.frame(maxWidth: .infinity, maxHeight: 1)
                                        }
                                    }
                                }
                            }
                        }
                        .padding(14)
                        .background(
                            LinearGradient(colors: [Theme.velvet, Theme.velvetDark],
                                           startPoint: .topLeading, endPoint: .bottomTrailing),
                            in: RoundedRectangle(cornerRadius: 22, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 22, style: .continuous)
                                .strokeBorder(Theme.gold.opacity(0.3), lineWidth: 1)
                        )
                        .environment(\.colorScheme, .dark)
                        .cardRow()
                    }
                } header: {
                    Text(cinema.city.isEmpty ? cinema.name : "\(cinema.name) · \(cinema.city)")
                }
            }
        }
        .overlay {
            if groups.isEmpty {
                switch collection {
                case .bookmarks:
                    ContentUnavailableView("Nichts vorgemerkt", systemImage: "bookmark",
                                           description: Text("Im Saalplan einen Platz antippen und „Zum Ausprobieren vormerken“ wählen."))
                case .favorites:
                    ContentUnavailableView("Noch keine Lieblingsplätze", systemImage: "star",
                                           description: Text("Sobald in einem Saal Plätze bewertet sind, wird der beste zum Lieblingsplatz."))
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(VelvetBackdrop())
        .navigationTitle(collection.title)
        .sheet(item: $selected) { SeatDetailView(hall: $0.hall, position: $0.position, showsLocation: true) }
    }
}
