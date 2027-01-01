import Foundation

/// Inhalt des animierten Jahresrückblicks. Enthält nur fertige Texte und Zahlen, damit die Ansicht
/// nicht auf Besuche zugreift, die ein Abgleich währenddessen löscht.
struct YearStory {
    struct RankedFilm: Identifiable {
        let id: Int          // Platzierung, 1 = bester
        let title: String
        let cinema: String
        let rating: Double
        let date: Date
    }

    /// Saal des Stammkinos als Foyertür.
    struct Door: Identifiable {
        let id: Int
        let name: String
        let plate: String
        let photo: Data?
    }

    /// Stammplatz: der im Jahr am häufigsten reservierte Platz.
    struct RegularSeat {
        let cinema: String
        let hall: String?
        let door: Door
        let layout: HallLayout
        let position: SeatPosition
        /// Bei 1 war kein Platz öfter dran; dann steht hier der bestbewertete der reservierten Plätze.
        let count: Int
    }

    enum Page: Equatable {
        case intro, count, month, cinema, seat, top, flop, duel, finale
    }

    /// Ab so vielen Besuchen lohnt sich der Rückblick.
    static let minimumVisits = 3

    let year: Int
    let perspective: Perspective
    let buddyName: String
    let visitCount: Int
    let comparison: String?
    let months: [Int]
    let bestMonth: Int
    let tiedMonth: Int?
    /// Kalendertage mit Besuch im stärksten Monat.
    let bestMonthDays: Set<Int>
    let cinemaName: String
    let cinemaVisits: Int
    let tiedCinema: String?
    let cinemaCount: Int
    /// Säle des Stammkinos, meistbesuchter zuerst; leer, wenn es von dort kein Foto gibt.
    let doors: [Door]
    let regularSeat: RegularSeat?
    let top: [RankedFilm]
    let flop: RankedFilm?
    let average: Double?
    let together: Int
    let taste: TasteComparison
    let pages: [Page]

    init?(year: Int, all: [Visit], perspective: Perspective, buddyName: String) {
        let review = YearReview(year: year, all: all.seen(from: perspective), perspective: perspective)
        let visits = review.visits
        guard visits.count >= Self.minimumVisits else { return nil }
        self.year = year
        self.perspective = perspective
        self.buddyName = buddyName
        visitCount = visits.count
        comparison = review.comparison

        months = review.months
        let most = review.months.max() ?? 0
        let strongest = review.months.indices.filter { review.months[$0] == most }
        bestMonth = strongest.first ?? 0
        tiedMonth = strongest.count == 2 ? strongest[1] : nil
        let month = (strongest.first ?? 0) + 1
        bestMonthDays = Set(visits.map { Calendar.current.dateComponents([.month, .day], from: $0.date) }
            .filter { $0.month == month }.compactMap(\.day))

        let ranking = CinemaRank.ranking(visits, perspective: perspective)
        cinemaName = ranking.first?.cinema.name ?? ""
        cinemaVisits = ranking.first?.visits ?? 0
        tiedCinema = ranking.count > 1 && ranking[1].visits == ranking[0].visits ? ranking[1].cinema.name : nil
        cinemaCount = ranking.count
        doors = Self.doors(of: ranking.first?.cinema, visits: visits)

        regularSeat = Self.regularSeat(visits, perspective: perspective)

        // Jeder Film nur einmal, mit seiner besten Platzierung.
        var titles = Set<String>()
        let films = visits.rankedByRating(for: perspective).filter { titles.insert(VisitMerge.fold($0.movieTitle)).inserted }
        let ranked = films.enumerated().map { index, visit in
            RankedFilm(id: index + 1, title: visit.movieTitle.isEmpty ? "Ohne Titel" : visit.movieTitle,
                       cinema: visit.cinema?.name ?? "", rating: visit.movieRating(for: perspective), date: visit.date)
        }
        top = Array(ranked.prefix(3))
        flop = ranked.count > 3 ? ranked.last : nil
        average = review.average
        together = perspective == .both ? review.together : 0
        taste = TasteComparison(all.inYear(year))

        var pages: [Page] = [.intro, .count]
        if most > 1 { pages.append(.month) }
        if !ranking.isEmpty { pages.append(.cinema) }
        if regularSeat != nil { pages.append(.seat) }
        if !top.isEmpty { pages.append(.top) }
        if flop != nil { pages.append(.flop) }
        if !taste.films.isEmpty { pages.append(.duel) }
        self.pages = pages + [.finale]
    }

    private static func photo(_ hall: Hall) -> Data? {
        hall.photoData ?? hall.photos.sorted { $0.date > $1.date }.lazy.compactMap(\.data).first ?? hall.buddyPhotoData
    }

    private static func regularSeat(_ visits: [Visit], perspective: Perspective) -> RegularSeat? {
        // Ein Platz gehört einer Person: Auch bei „Beide“ zählen die eigenen Besuche.
        let person: Perspective = perspective == .buddy ? .buddy : .me
        struct Candidate { let hall: Hall; let position: SeatPosition; var count: Int; var latest: Date; var rating: Double }
        var candidates: [String: Candidate] = [:]
        for visit in visits where person == .buddy || !visit.byBuddy {
            guard let hall = visit.hall, hall.hasPlan else { continue }
            let layout = hall.layout
            for position in Set(visit.seats) where layout.isSeat(position) {
                let key = "\(hall.persistentModelID.hashValue)|\(position.key)"
                if var known = candidates[key] {
                    known.count += 1
                    known.latest = max(known.latest, visit.date)
                    candidates[key] = known
                } else {
                    let rating = hall.ratingsByPosition(person)[position]?.seatScore(for: nil)?.value ?? 0
                    candidates[key] = Candidate(hall: hall, position: position, count: 1, latest: visit.date, rating: rating)
                }
            }
        }
        let best = candidates.values.max { a, b in
            (a.count, a.rating, a.latest, b.position.column) < (b.count, b.rating, b.latest, a.position.column)
        }
        // Lauter Einzelbesuche ohne Bewertung ergeben keinen Stammplatz.
        guard let best, best.count > 1 || best.rating > 0 else { return nil }
        let hall = best.hall
        let door = Door(id: 0, name: "", plate: hall.doorPlate, photo: photo(hall))
        return RegularSeat(cinema: hall.cinema?.name ?? "", hall: hall.shownName, door: door, layout: hall.layout, position: best.position, count: best.count)
    }

    private static func doors(of cinema: Cinema?, visits: [Visit]) -> [Door] {
        guard let cinema else { return [] }
        struct Candidate { let hall: Hall; let visits: Int; let photo: Data? }
        // Importierte Besuche nennen oft keinen Saal; dann zählen auch Säle, von denen es ein Foto gibt.
        var halls: [Candidate] = []
        for hall in cinema.halls {
            let candidate = Candidate(hall: hall, visits: visits.filter { $0.hall === hall }.count, photo: photo(hall))
            if candidate.visits > 0 || candidate.photo != nil { halls.append(candidate) }
        }
        halls.sort { a, b in
            if a.visits != b.visits { return a.visits > b.visits }
            // Bei gleich vielen Besuchen steht der Saal mit Foto vorn.
            if (a.photo == nil) != (b.photo == nil) { return a.photo != nil }
            return a.hall.name < b.hall.name
        }
        if halls.contains(where: { $0.photo != nil }) {
            return halls.prefix(3).enumerated().map {
                Door(id: $0, name: $1.hall.isOnlyHall ? "" : $1.hall.name, plate: $1.hall.doorPlate, photo: $1.photo)
            }
        }
        return cinema.photoData.map { [Door(id: 0, name: "", plate: "", photo: $0)] } ?? []
    }

    /// „Dein Kinojahr“, „Euer Kinojahr“ oder „Kinojahr von Jojo“.
    var headline: String {
        switch perspective {
        case .me: "Dein Kinojahr"
        case .both: "Euer Kinojahr"
        case .buddy: "Kinojahr von \(buddyName)"
        }
    }

    /// Jahr, für das die Startseite den Rückblick anbietet: nur vom 15. Dezember bis 15. Januar.
    static func seasonYear(now: Date = today) -> Int? {
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: now)
        guard let year = parts.year, let month = parts.month, let day = parts.day else { return nil }
        if month == 12, day >= 15 { return year }
        return month == 1 && day <= 15 ? year - 1 : nil
    }

    /// Abgeschlossene Jahre mit genug Besuchen, neueste zuerst; ganzjährig unter „Gesehene Filme“.
    /// Das laufende Jahr zählt ab dem 15. Dezember dazu.
    static func availableYears(in seen: [Visit], now: Date = today) -> [Int] {
        let current = Calendar.current.component(.year, from: now)
        let last = seasonYear(now: now) == current ? current : current - 1
        return seen.years.filter { $0 <= last && seen.inYear($0).count >= minimumVisits }
    }

    /// Heutiges Datum; zum Prüfen mit `-storyToday 2027-01-16` verstellbar (nur DEBUG).
    static var today: Date {
        #if DEBUG
        if let text = UserDefaults.standard.string(forKey: "storyToday"),
           let date = try? Date(text, strategy: .iso8601.year().month().day()) { return date.addingTimeInterval(12 * 3600) }
        #endif
        return .now
    }
}
