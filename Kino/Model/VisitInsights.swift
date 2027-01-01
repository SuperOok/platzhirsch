import Foundation

/// Auswertungen der Kinobesuche für die Statistikseite.
extension Array where Element == Visit {
    /// Gesehene Filme aus der gewählten Sicht. Gemeinsame Besuche gehören zu beiden Sichten.
    func seen(from perspective: Perspective) -> [Visit] {
        filter { !$0.planned && (perspective.includes(byBuddy: $0.byBuddy) || ($0.withBuddy && !$0.byBuddy)) }
    }

    func inYear(_ year: Int) -> [Visit] {
        filter { Calendar.current.component(.year, from: $0.date) == year }
    }

    /// Jahre mit Besuchen, das jüngste zuerst.
    var years: [Int] {
        Set(map { Calendar.current.component(.year, from: $0.date) }).sorted(by: >)
    }

    /// Mittlere Filmnote der bewerteten Besuche.
    func averageMovieRating(for perspective: Perspective) -> Double? {
        let rated = map { $0.movieRating(for: perspective) }.filter { $0 > 0 }
        return rated.isEmpty ? nil : rated.reduce(0, +) / Double(rated.count)
    }

    /// Bewertete Besuche, beste Note zuerst; bei Gleichstand der jüngere.
    func rankedByRating(for perspective: Perspective) -> [Visit] {
        filter { $0.movieRating(for: perspective) > 0 }
            .sorted { ($0.movieRating(for: perspective), $0.date) > ($1.movieRating(for: perspective), $1.date) }
    }
}

/// Vergleich der Filmnoten mit dem Buddy. Filme werden über den Titel zusammengeführt,
/// damit auch getrennt gesehene zählen; bei mehreren Besuchen gilt die jüngste Note.
struct TasteComparison {
    struct Film: Identifiable {
        let id: String
        let title: String
        let own: Double
        let buddy: Double
        var gap: Double { abs(own - buddy) }
        var mean: Double { (own + buddy) / 2 }
    }

    /// Von beiden bewertete Filme.
    let films: [Film]
    /// Filme, die nur der Buddy bzw. nur man selbst bewertet hat.
    let missingOwn: Int
    let missingBuddy: Int

    init(_ visits: [Visit]) {
        var films: [Film] = []
        var missingOwn = 0, missingBuddy = 0
        let titled = visits.filter { !$0.planned && !$0.movieTitle.isEmpty }.sorted { $0.date > $1.date }
        for (key, group) in Dictionary(grouping: titled, by: { VisitMerge.fold($0.movieTitle) }) where !key.isEmpty {
            let own = group.map { $0.movieRating(for: .me) }.first { $0 > 0 }
            let buddy = group.map(\.ratingByBuddy).first { $0 > 0 }
            switch (own, buddy) {
            case let (own?, buddy?): films.append(Film(id: key, title: group[0].movieTitle, own: own, buddy: buddy))
            case (nil, _?): missingOwn += 1
            case (_?, nil): missingBuddy += 1
            case (nil, nil): break
            }
        }
        self.films = films.sorted { $0.title < $1.title }
        self.missingOwn = missingOwn
        self.missingBuddy = missingBuddy
    }

    var averageGap: Double { films.isEmpty ? 0 : films.map(\.gap).reduce(0, +) / Double(films.count) }
    /// 100 % = immer dieselbe Note, 0 % = immer der größtmögliche Abstand (0,1 gegen 5,0).
    var agreement: Double { max(0, 1 - averageGap / 4.9) }
    var ownAverage: Double { films.isEmpty ? 0 : films.map(\.own).reduce(0, +) / Double(films.count) }
    var buddyAverage: Double { films.isEmpty ? 0 : films.map(\.buddy).reduce(0, +) / Double(films.count) }

    /// Die größten Meinungsverschiedenheiten (ab einem halben Stern).
    var disputes: [Film] { Array(films.filter { $0.gap >= 0.45 }.sorted { $0.gap > $1.gap }.prefix(3)) }
    /// Film mit dem kleinsten Abstand (unter einem halben Stern), bei Gleichstand der besser bewertete.
    var closest: Film? {
        films.filter { $0.gap < 0.45 }.min {
            let (a, b) = (($0.gap * 10).rounded(), ($1.gap * 10).rounded())
            return a == b ? $0.mean > $1.mean : a < b
        }
    }
    /// Filme, die beide mit mindestens 3,5 bewertet haben und die kein Streitfall sind.
    var favorites: [Film] {
        let disputed = Set(disputes.map(\.id))
        return Array(films.filter { min($0.own, $0.buddy) >= 3.5 && !disputed.contains($0.id) }.sorted { $0.mean > $1.mean }.prefix(3))
    }
}

/// Kennzahlen eines Jahres (oder aller Jahre, `year == nil`).
struct YearReview {
    let year: Int?
    let visits: [Visit]
    let perspective: Perspective
    /// Besuche im Vorjahr; im laufenden Jahr nur bis zum selben Tag. `nil` ohne Vergleichsjahr.
    let previousCount: Int?
    let isRunning: Bool

    init(year: Int?, all: [Visit], perspective: Perspective, now: Date = .now) {
        self.year = year
        self.perspective = perspective
        guard let year else {
            visits = all
            previousCount = nil
            isRunning = false
            return
        }
        let calendar = Calendar.current
        visits = all.inYear(year)
        isRunning = calendar.component(.year, from: now) == year
        if let first = all.years.last, first < year {
            let previous = all.inYear(year - 1)
            let limit = isRunning ? calendar.date(byAdding: .year, value: -1, to: now) ?? now : .distantFuture
            previousCount = previous.filter { $0.date <= limit }.count
        } else {
            previousCount = nil
        }
    }

    var title: String { year.map(String.init) ?? "Alle Jahre" }
    var average: Double? { visits.averageMovieRating(for: perspective) }
    var best: Visit? { visits.rankedByRating(for: perspective).first }
    var weakest: Visit? {
        let ranked = visits.rankedByRating(for: perspective)
        return ranked.count > 1 ? ranked.last : nil
    }
    var topCinema: CinemaRank? { CinemaRank.ranking(visits, perspective: perspective).first }
    var together: Int { visits.filter { $0.withBuddy && !$0.byBuddy }.count }

    var comparison: String? {
        guard let year, let previousCount else { return nil }
        let delta = visits.count - previousCount
        let reference = isRunning ? "\(year - 1) bis zum selben Tag" : "\(year - 1)"
        if delta == 0 { return "genauso viele wie \(reference)" }
        return "\(abs(delta)) \(delta > 0 ? "mehr" : "weniger") als \(reference)"
    }

    /// Besuche je Monat (1…12) des Jahres.
    var months: [Int] {
        var counts = Array(repeating: 0, count: 12)
        for visit in visits { counts[Calendar.current.component(.month, from: visit.date) - 1] += 1 }
        return counts
    }
}

/// Ein Kino mit Besuchszahl und mittlerer Filmnote.
struct CinemaRank: Identifiable {
    let cinema: Cinema
    let visits: Int
    let rated: Int
    let average: Double?
    var id: ObjectIdentifier { ObjectIdentifier(cinema) }

    /// Meistbesuchte zuerst.
    static func ranking(_ visits: [Visit], perspective: Perspective) -> [CinemaRank] {
        Dictionary(grouping: visits.filter { $0.cinema != nil }, by: { ObjectIdentifier($0.cinema!) }).values
            .map { group in
                CinemaRank(cinema: group[0].cinema!, visits: group.count,
                           rated: group.filter { $0.movieRating(for: perspective) > 0 }.count,
                           average: group.averageMovieRating(for: perspective))
            }
            .sorted { ($0.visits, $0.average ?? 0) > ($1.visits, $1.average ?? 0) }
    }
}
