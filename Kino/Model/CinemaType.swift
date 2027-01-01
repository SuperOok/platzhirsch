import Foundation

/// Kinotyp eines Jahres, abgeleitet aus Noten und Filmauswahl. Damit nicht jedes Jahr derselbe Titel
/// erscheint, sind die Typen der drei Vorjahre gesperrt.
struct CinemaType {
    enum Kind: CaseIterable {
        case disputes, harmony, goodAndBad
        case rollercoaster, pokerface, generous, strict, gold, brave, lateBloomer
        case encore, longTitles, doubleFeature, explorer, regular, weekday, allrounder
    }

    let kind: Kind
    let title: String
    let reason: String
    let symbol: String

    private static let blockedYears = 3

    /// Typ des Jahres für eine Sicht; bei `.both` in der Mehrzahl.
    static func of(year: Int, all: [Visit], perspective: Perspective, buddyName: String) -> CinemaType {
        let result = history(until: year, all: all, perspective: perspective, minimum: 0.8) {
            candidates(year: $0, all: all, perspective: perspective, buddyName: buddyName, ratingsOnly: false)
        }
        return result ?? CinemaType(kind: .allrounder, title: perspective == .both ? "Die Allesgucker" : "Allesgucker",
                                    reason: "Von allem etwas, und das mit Ausdauer.", symbol: "popcorn.fill")
    }

    /// Eigener Typ einer Person nur aus ihren Noten; `nil` bei weniger als vier bewerteten Filmen.
    static func personal(year: Int, all: [Visit], perspective: Perspective, buddyName: String, except: [Kind]) -> CinemaType? {
        history(until: year, all: all, perspective: perspective, minimum: 0.3) { candidateYear in
            candidates(year: candidateYear, all: all, perspective: perspective, buddyName: buddyName, ratingsOnly: true)
                .filter { candidateYear != year || !except.contains($0.type.kind) }
        }
    }

    /// Geht die Jahre der Reihe nach durch, damit feststeht, welche Typen zuletzt vergeben waren.
    private static func history(until year: Int, all: [Visit], perspective: Perspective, minimum: Double,
                                candidates: (Int) -> [(score: Double, type: CinemaType)]) -> CinemaType? {
        var used: [(year: Int, kind: Kind)] = []
        var latest: CinemaType?
        for current in all.seen(from: perspective).years.sorted() where current <= year {
            let blocked = Set(used.filter { current - $0.year <= blockedYears }.map(\.kind))
            let options = candidates(current).filter { $0.score >= minimum }
            // Sind alle passenden Typen gesperrt, darf sich einer wiederholen.
            let fresh = options.filter { !blocked.contains($0.type.kind) }
            let pick = (fresh.isEmpty ? options : fresh).max { $0.score < $1.score }?.type
            if let pick { used.append((current, pick.kind)) }
            latest = current == year ? pick : nil
        }
        return latest
    }

    /// Alle denkbaren Typen; 1 heißt „trifft deutlich zu“.
    private static func candidates(year: Int, all: [Visit], perspective: Perspective, buddyName: String,
                                   ratingsOnly: Bool) -> [(score: Double, type: CinemaType)] {
        let visits = all.seen(from: perspective).inYear(year).sorted { $0.date < $1.date }
        guard visits.count >= YearStory.minimumVisits else { return [] }
        let plural = perspective == .both
        var result: [(score: Double, type: CinemaType)] = []
        func add(_ kind: Kind, _ score: Double, _ many: String, _ one: String, _ reason: String, _ symbol: String) {
            result.append((score, CinemaType(kind: kind, title: plural ? many : one, reason: reason, symbol: symbol)))
        }

        // Noten
        let rated = visits.filter { $0.movieRating(for: perspective) > 0 }
        let ratings = rated.map { $0.movieRating(for: perspective) }
        if ratings.count >= 4, let low = ratings.min(), let high = ratings.max() {
            let count = Double(ratings.count)
            let mean = ratings.reduce(0, +) / count
            let spread = (ratings.map { ($0 - mean) * ($0 - mean) }.reduce(0, +) / count).squareRoot()
            add(.rollercoaster, (spread - 0.7) / 0.25, "Die Achterbahnfahrer", "Achterbahn-Herz",
                "Von \(low.scoreText) bis \(high.scoreText) Sterne war alles dabei.", "arrow.up.arrow.down")
            if high - low <= 2 {
                add(.pokerface, (0.75 - spread) / 0.25, "Die Diplomaten", "Pokerface",
                    "Alle Noten zwischen \(low.scoreText) und \(high.scoreText), bloß keine Extreme.", "theatermasks.fill")
            }
            add(.generous, (mean - 3.4) / 0.4, "Die Popcorn-Romantiker", "Weiches Popcornherz",
                "Im Schnitt \(mean.scoreText) Sterne: Hier wird Kino geliebt.", "heart.fill")
            add(.strict, (3.4 - mean) / 0.4, "Die Gnadenlosen", "Harte Nuss",
                "Im Schnitt nur \(mean.scoreText) Sterne. Regie, bitte anstrengen.", "scalemass.fill")
            let gold = ratings.filter { $0 >= 4.5 }.count
            if gold >= 2 {
                add(.gold, Double(gold) / count / 0.25, "Die Goldgräber", "Goldnase",
                    "\(gold) Filme mit 4,5 Sternen oder mehr aufgespürt.", "trophy.fill")
            }
            let weak = ratings.filter { $0 < 2.5 }.count
            if weak >= 2 {
                add(.brave, Double(weak) / count / 0.25, "Die Unerschrockenen", "Eisernes Sitzfleisch",
                    "\(weak) Filme unter 2,5 Sternen, und trotzdem wiedergekommen.", "shield.fill")
            }
            if ratings.count >= 6 {
                let half = ratings.count / 2
                let first = ratings.prefix(half).reduce(0, +) / Double(half)
                let second = ratings.suffix(half).reduce(0, +) / Double(half)
                add(.lateBloomer, (second - first) / 0.5, "Das Beste kommt zum Schluss", "Das Beste kommt zum Schluss",
                    "Erst \(first.scoreText) Sterne im Schnitt, am Jahresende \(second.scoreText).", "flag.checkered")
            }
        }
        if ratingsOnly { return result }

        // Zu zweit
        let taste = TasteComparison(all.inYear(year))
        if plural, taste.films.count >= 3 {
            if let dispute = taste.disputes.first {
                let gap = abs(dispute.own - dispute.buddy)
                add(.disputes, gap / 1.3, "Die Streithirsche", "",
                    "Bei „\(dispute.title)“ lagen \(gap.scoreText) Sterne zwischen euch.", "bolt.fill")
            }
            add(.harmony, (taste.agreement - 0.84) / 0.06, "Ein Herz und eine Popcorntüte", "",
                "\(Int((taste.agreement * 100).rounded())) % Einigkeit bei \(taste.films.count) Filmen.", "heart.circle.fill")
            let own = taste.films.map(\.own).reduce(0, +) / Double(taste.films.count)
            let buddy = taste.films.map(\.buddy).reduce(0, +) / Double(taste.films.count)
            add(.goodAndBad, abs(own - buddy) / 0.4, "Guter Hirsch, böser Hirsch", "",
                "Ich gebe im Schnitt \(own.scoreText) Sterne, \(buddyName) \(buddy.scoreText).", "theatermasks.fill")
        }

        // Filmauswahl
        let n = Double(visits.count)
        let titled = visits.filter { !$0.movieTitle.isEmpty }
        let films = Dictionary(grouping: titled) { VisitMerge.fold($0.movieTitle) }
        if let (_, repeated) = films.filter({ $0.value.count > 1 }).max(by: { ($0.value.count, $1.key) < ($1.value.count, $0.key) }) {
            add(.encore, 1.2, "Und täglich grüßt der Platzhirsch", "Und täglich grüßt der Platzhirsch",
                "„\(repeated[0].movieTitle)“ lief gleich \(repeated.count == 2 ? "zweimal" : "\(repeated.count) Mal").", "repeat")
        }
        let long = Set(titled.filter { $0.movieTitle.split(whereSeparator: \.isWhitespace).count >= 6 }.map(\.movieTitle))
        if long.count >= 2, let longest = long.max(by: { ($0.count, $0) < ($1.count, $1) }) {
            add(.longTitles, Double(long.count) / n / 0.25, "Die Langtitel-Liebhaber", "Schwäche für lange Titel",
                "Schon die Karte braucht zwei Zeilen: „\(longest)“.", "text.alignleft")
        }
        // Besuchsmuster bleiben unter 1, damit deutliche Ergebnisse aus Noten und Filmen vorgehen.
        func habit(_ score: Double) -> Double { min(0.95, score) }
        let calendar = Calendar.current
        let pairs = zip(visits, visits.dropFirst()).filter {
            (calendar.dateComponents([.day], from: calendar.startOfDay(for: $0.date), to: calendar.startOfDay(for: $1.date)).day ?? 9) <= 1
        }.count
        if pairs >= 2 {
            add(.doubleFeature, habit(Double(pairs) / 3), "Die Doppelpacker", "Doppelpack-Profi",
                "\(pairs) Mal zwei Filme innerhalb von zwei Tagen.", "square.on.square.fill")
        }
        let cinemas = Dictionary(grouping: visits.compactMap(\.cinema)) { $0.persistentModelID }
        add(.explorer, habit(Double(cinemas.count) / 6), "Die Kino-Nomaden", "Immer auf Wanderschaft",
            "\(cinemas.count) verschiedene Kinos in einem Jahr.", "map.fill")
        if let home = cinemas.values.max(by: { ($0.count, $1[0].name) < ($1.count, $0[0].name) }) {
            add(.regular, habit(Double(home.count) / n / 0.6), "Die Platzhirsche", "Platzhirsch",
                "\(home.count) von \(visits.count) Besuchen im Revier \(home[0].name).", "crown.fill")
        }
        let days = Dictionary(grouping: visits) { calendar.component(.weekday, from: $0.date) }.mapValues(\.count)
        if let day = days.max(by: { ($0.value, $1.key) < ($1.value, $0.key) }) {
            let name = calendar.standaloneWeekdaySymbols[day.key - 1]
            add(.weekday, habit(Double(day.value) / n / 0.4), "Die \(name)skinder", "\(name)skind",
                "\(day.value) von \(visits.count) Besuchen fielen auf einen \(name).", "calendar")
        }
        return result
    }
}
