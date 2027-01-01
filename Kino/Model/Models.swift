import Foundation
import SwiftData

// MARK: - Kino

@Model
final class Cinema {
    var name: String = ""
    var city: String = ""
    var notes: String = ""
    var createdAt: Date = Date.now
    /// Empfehlung für Snacks oder Getränke in diesem Kino.
    var snackTip: String = ""
    /// Website des Kinos (Programm, Tickets).
    var website: String = ""
    /// Eigenes Foto des Kinos (Fassade, Foyer …) – unabhängig von Platzfotos.
    @Attribute(.externalStorage) var photoData: Data?
    /// Anschrift (optional) – hilft beim Finden auf der Karte.
    var address: String = ""
    /// Position auf der Karte; wird beim ersten Anzeigen gesucht.
    var latitude: Double?
    var longitude: Double?
    /// Teilnahme am Cinfinity-Kinoabo (`YesNo`), eine Eigenschaft des Kinos selbst.
    var cinfinity: Int = 0
    /// Das Kino besteht nur aus einem Saal; siehe `isSingleHall`.
    var singleHall: Bool = false
    /// Wann die Angabe zuletzt geändert wurde – beim Abgleich mit dem Buddy gilt die jüngere.
    var singleHallDate: Date?

    @Relationship(deleteRule: .cascade, inverse: \Hall.cinema)
    var halls: [Hall] = []

    @Relationship(deleteRule: .cascade, inverse: \CinemaRating.cinema)
    var ratings: [CinemaRating] = []

    @Relationship(deleteRule: .cascade, inverse: \Visit.cinema)
    var visits: [Visit] = []

    init(name: String, city: String = "", notes: String = "") {
        self.name = name
        self.city = city
        self.notes = notes
    }

    var sortedHalls: [Hall] {
        halls.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// Eigene Bewertungen (ohne die des Buddys).
    var ownRatings: [CinemaRating] { ratings.filter { !$0.byBuddy } }

    func average(for criterion: CinemaCriterion) -> Double? {
        let values = ownRatings.map { $0[keyPath: criterion.keyPath] }.filter { $0 > 0 }
        return values.isEmpty ? nil : Double(values.reduce(0, +)) / Double(values.count)
    }

    /// Jüngste Ja/Nein-Angabe zu einer Ausstattung.
    func latestAnswer(for feature: CinemaFeature) -> YesNo {
        if feature == .cinfinity, let own = YesNo(rawValue: cinfinity), own != .unknown { return own }
        return ownRatings.sorted { $0.date > $1.date }
            .map { $0.answer(for: feature) }
            .first { $0 != .unknown } ?? .unknown
    }

    /// Website als aufrufbare Adresse; ergänzt fehlendes „https://“.
    var websiteURL: URL? {
        let trimmed = website.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let full = trimmed.contains("://") ? trimmed : "https://" + trimmed
        guard let url = URL(string: full), url.host() != nil else { return nil }
        return url
    }

    /// Die eine Kino-Bewertung (bei Altdaten die jüngste).
    var rating: CinemaRating? { ownRatings.max { $0.date < $1.date } }

    /// Bewertung des Kinos durch den Buddy.
    var buddyRating: CinemaRating? { ratings.filter(\.byBuddy).max { $0.date < $1.date } }

    /// Kinobesuche, neueste zuerst.
    var sortedVisits: [Visit] { visits.sorted { $0.date > $1.date } }

    /// Mittelwert über alle eigenen Kino-Bewertungen (Gesamtnoten).
    var overall: Double? {
        if isSingleHall { return combinedRating?.overall }
        let values = ownRatings.compactMap(\.overall)
        return values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
    }
}

/// Bewertung des Kinos als Ganzes (Sterne je Kriterium, Ausstattung als Ja/Nein).
@Model
final class CinemaRating {
    var date: Date = Date.now
    var text: String = ""
    // 0 = nicht bewertet, sonst 1...5
    var filmSelection: Int = 0
    var snacks: Int = 0
    var cleanliness: Int = 0
    var atmosphere: Int = 0
    var priceValue: Int = 0
    var service: Int = 0
    // Nicht mehr bewertet, nur für ältere Datenbestände erhalten.
    var adSelection: Int = 0
    // Ja/Nein, siehe `YesNo` (0 = offen, 1 = nein, 2 = ja)
    var hasBar: Int = 0
    var hasCinfinity: Int = 0
    /// Stammt aus dem Kino-Paket des Buddys.
    var byBuddy: Bool = false
    var cinema: Cinema?

    init() {}

    func answer(for feature: CinemaFeature) -> YesNo {
        YesNo(rawValue: self[keyPath: feature.keyPath]) ?? .unknown
    }

    var ratedCriteria: [CinemaCriterion] {
        CinemaCriterion.allCases.filter { self[keyPath: $0.keyPath] > 0 }
    }

    var overall: Double? {
        let values = ratedCriteria.map { Double(self[keyPath: $0.keyPath]) }
        return values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
    }
}

// MARK: - Saal

@Model
final class Hall {
    var name: String = ""
    /// Anzahl Reihen im Raster; Reihe 0 liegt vorne an der Leinwand.
    var rowCount: Int = 10
    /// Anzahl Spalten im Raster.
    var columnCount: Int = 14
    var rowLabelsAsLetters: Bool = false
    /// Platznummern zählen von rechts nach links statt von links nach rechts.
    var seatNumbersFromRight: Bool = false
    /// Rasterzellen ohne Sitz (Gänge, Lücken), als `SeatPosition.key`.
    var hiddenCells: [String] = []
    var notes: String = ""
    /// `false`, solange zum Saal eines Ein-Saal-Kinos nur eine Bewertung, aber noch kein Saalplan erfasst ist.
    var hasPlan: Bool = true
    /// Screenshot des Saalplans (z. B. von der Kino-Website), aus dem das Raster erkannt wurde.
    @Attribute(.externalStorage) var planImageData: Data?
    /// Eigenes Foto des Saals – unabhängig von Platzfotos.
    @Attribute(.externalStorage) var photoData: Data?
    /// Titelbild des Buddys aus dem iCloud-Abgleich; angezeigt nur ohne eigenes Foto (`coverPhoto`).
    @Attribute(.externalStorage) var buddyPhotoData: Data?
    var buddyPhotoVersion: String = ""
    /// Vorgemerkte Plätze („beim nächsten Mal ausprobieren“), als `SeatPosition.key`.
    var bookmarkedCells: [String] = []
    /// Besondere Plätze (Love Seat, Fußablage …) als „Art@Reihe:Spalte“.
    var specialCells: [String] = []
    var cinema: Cinema?

    @Relationship(deleteRule: .nullify, inverse: \Visit.hall)
    var visits: [Visit] = []

    @Relationship(deleteRule: .cascade, inverse: \SeatRating.hall)
    var ratings: [SeatRating] = []

    @Relationship(deleteRule: .cascade, inverse: \HallComment.hall)
    var comments: [HallComment] = []

    @Relationship(deleteRule: .cascade, inverse: \HallPhoto.hall)
    var photos: [HallPhoto] = []

    init(name: String, layout: HallLayout, notes: String = "") {
        self.name = name
        self.notes = notes
        self.layout = layout
    }

    var layout: HallLayout {
        get {
            HallLayout(rows: rowCount, columns: columnCount,
                       rowLetters: rowLabelsAsLetters, hidden: Set(hiddenCells), special: Set(specialCells),
                       numbersFromRight: seatNumbersFromRight)
        }
        set {
            rowCount = newValue.rows
            columnCount = newValue.columns
            rowLabelsAsLetters = newValue.rowLetters
            seatNumbersFromRight = newValue.numbersFromRight
            hiddenCells = newValue.hidden.sorted()
            specialCells = newValue.special.sorted()
        }
    }

    /// Eigene Platzbewertungen je Platz.
    var ratingsByPosition: [SeatPosition: [SeatRating]] { ratingsByPosition(.me) }

    /// Platzbewertungen je Platz aus Sicht von mir, dem Buddy oder beiden.
    func ratingsByPosition(_ perspective: Perspective) -> [SeatPosition: [SeatRating]] {
        Dictionary(grouping: ratings.filter { perspective.includes(byBuddy: $0.byBuddy) }, by: \.position)
    }

    /// Bewertete Plätze, beste zuerst.
    func rankedSeats(by criterion: Criterion?, perspective: Perspective = .me) -> [SeatScore] {
        let layout = self.layout
        return ratingsByPosition(perspective).compactMap { position, ratings in
            guard layout.contains(position), let avg = ratings.seatScore(for: criterion)?.value else { return nil }
            return SeatScore(position: position, average: avg, count: ratings.count,
                             latest: ratings.map(\.date).max() ?? .distantPast)
        }
        .sorted { ($0.average, $0.latest) > ($1.average, $1.latest) }
    }

    /// Lieblingsplatz: bestbewerteter Platz; bei Gleichstand der zuletzt bewertete.
    var favoriteSeat: SeatPosition? {
        rankedSeats(by: nil).first?.position
    }
}

/// Weiteres Foto eines Saals (Leinwand, Bestuhlung, Eingang …).
@Model
final class HallPhoto {
    @Attribute(.externalStorage) var data: Data?
    var date: Date = Date.now
    var hall: Hall?

    init(data: Data) {
        self.data = data
    }
}

// MARK: - Sitzbewertung

@Model
final class SeatRating {
    var row: Int = 0
    var column: Int = 0
    var date: Date = Date.now
    // 0 = nicht bewertet, sonst 1...5
    var view: Int = 0
    var comfort: Int = 0
    var legroom: Int = 0
    var jacketSpace: Int = 0
    var snackSpace: Int = 0
    var privacy: Int = 0
    var comment: String = ""
    /// Foto vom Platz aus (idealerweise mit Blick auf die Leinwand), als JPEG.
    @Attribute(.externalStorage) var photoData: Data?
    /// Stammt aus dem Kino-Paket des Buddys.
    var byBuddy: Bool = false
    var hall: Hall?

    init(position: SeatPosition) {
        self.row = position.row
        self.column = position.column
    }

    var position: SeatPosition { SeatPosition(row: row, column: column) }

    func value(for criterion: Criterion) -> Int {
        self[keyPath: criterion.keyPath]
    }

    /// Mittelwert über alle bewerteten Kriterien.
    var overall: Double? {
        let values = Criterion.allCases.map(value(for:)).filter { $0 > 0 }
        guard !values.isEmpty else { return nil }
        return Double(values.reduce(0, +)) / Double(values.count)
    }
}

nonisolated extension Array where Element == SeatRating {
    /// Durchschnitt für ein Kriterium oder – bei `nil` – für die Gesamtnote.
    func average(for criterion: Criterion?) -> Double? {
        let values: [Double] = compactMap { rating in
            if let criterion {
                let v = rating.value(for: criterion)
                return v > 0 ? Double(v) : nil
            }
            return rating.overall
        }
        guard !values.isEmpty else { return nil }
        return values.reduce(0, +) / Double(values.count)
    }

    /// Note eines Platzes über beide Personen: Haben beide bewertet, zählen der eigene Durchschnitt und der
    /// des Buddys je zur Hälfte (unabhängig davon, wie oft jemand bewertet hat). `buddyOnly` ist gesetzt,
    /// wenn nur der Buddy den Platz bewertet hat.
    func seatScore(for criterion: Criterion?) -> (value: Double, buddyOnly: Bool)? {
        let own = filter { !$0.byBuddy }.average(for: criterion)
        let buddy = filter(\.byBuddy).average(for: criterion)
        switch (own, buddy) {
        case let (o?, b?): return ((o + b) / 2, false)
        case let (o?, nil): return (o, false)
        case let (nil, b?): return (b, true)
        default: return nil
        }
    }
}

// MARK: - Saal-Kommentar

/// Bewertung des gesamten Saals: Sterne je Thema (Klima, Sound, Garderobe …) und ein Kommentar.
@Model
final class HallComment {
    var text: String = ""
    var date: Date = Date.now
    /// Stammt aus dem Kino-Paket des Buddys.
    var byBuddy: Bool = false
    var hall: Hall?

    // 0 = nicht bewertet, sonst 1...5
    var climate: Int = 0
    var sound: Int = 0
    var picture: Int = 0
    var cleanliness: Int = 0
    var flair: Int = 0

    // Ja/Nein, siehe `YesNo` (0 = offen, 1 = nein, 2 = ja)
    var hasCloakroom: Int = 0
    var hasDrinkService: Int = 0

    // Ältere Formate – nur noch gelesen bzw. ungenutzt.
    var cloakroom: Int = 0
    var drinks: Int = 0
    var topicRaw: String = "other"
    var rating: Int = 0

    init(text: String = "") {
        self.text = text
    }

    func value(for topic: HallTopic) -> Int {
        let v = self[keyPath: topic.keyPath]
        if v == 0 && rating > 0 && topicRaw == topic.rawValue { return rating }
        return v
    }

    func setValue(_ value: Int, for topic: HallTopic) {
        self[keyPath: topic.keyPath] = value
    }

    func answer(for feature: HallFeature) -> YesNo {
        YesNo(rawValue: self[keyPath: feature.keyPath]) ?? .unknown
    }

    func setAnswer(_ answer: YesNo, for feature: HallFeature) {
        self[keyPath: feature.keyPath] = answer.rawValue
    }

    var ratedTopics: [HallTopic] {
        HallTopic.allCases.filter { value(for: $0) > 0 }
    }

    var overall: Double? {
        let values = ratedTopics.map { Double(value(for: $0)) }
        return values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
    }
}

extension Hall {
    /// Die eine Saal-Bewertung (bei Altdaten die jüngste).
    var comment: HallComment? { ownComments.max { $0.date < $1.date } }

    /// Saal-Bewertung des Buddys.
    var buddyComment: HallComment? { comments.filter(\.byBuddy).max { $0.date < $1.date } }

    var ownComments: [HallComment] { comments.filter { !$0.byBuddy } }

    /// Die eine eigene Bewertung eines Platzes (bei Altdaten die jüngste).
    func rating(at position: SeatPosition) -> SeatRating? {
        ratings.filter { $0.position == position && !$0.byBuddy }.max { $0.date < $1.date }
    }

    /// Bewertung des Platzes durch den Buddy.
    func buddyRating(at position: SeatPosition) -> SeatRating? {
        ratings.filter { $0.position == position && $0.byBuddy }.max { $0.date < $1.date }
    }

    /// Besuche in diesem Saal, neueste zuerst.
    var sortedVisits: [Visit] { visits.sorted { $0.date > $1.date } }

    /// Vorgemerkte Plätze, die im aktuellen Raster als Sitz existieren – vorne zuerst.
    var bookmarks: [SeatPosition] {
        let layout = self.layout
        return bookmarkedCells.compactMap(SeatPosition.init(key:))
            .filter(layout.isSeat)
            .sorted { ($0.row, $0.column) < ($1.row, $1.column) }
    }

    func isBookmarked(_ position: SeatPosition) -> Bool {
        bookmarkedCells.contains(position.key)
    }

    func setBookmarked(_ bookmarked: Bool, _ position: SeatPosition) {
        bookmarkedCells.removeAll { $0 == position.key }
        if bookmarked { bookmarkedCells.append(position.key) }
    }

    /// Durchschnitt aller Saal-Bewertungen für ein Thema.
    func average(for topic: HallTopic) -> Double? {
        let values = ownComments.map { $0.value(for: topic) }.filter { $0 > 0 }
        return values.isEmpty ? nil : Double(values.reduce(0, +)) / Double(values.count)
    }

    /// Jüngste Ja/Nein-Angabe zu einer Ausstattung.
    func latestAnswer(for feature: HallFeature) -> YesNo {
        ownComments.sorted { $0.date > $1.date }
            .map { $0.answer(for: feature) }
            .first { $0 != .unknown } ?? .unknown
    }
}

// MARK: - Kinobesuch

/// Ein dokumentierter Kinobesuch – meist aus dem Foto des Tickets erfasst.
@Model
final class Visit {
    var date: Date = Date.now
    var movieTitle: String = ""
    /// Bewertung des Films, 0,1 bis 5,0 (0 = nicht bewertet).
    var movieRating: Double = 0
    var notes: String = ""
    /// Plätze des Besuchs als `SeatPosition.key`.
    var seatKeys: [String] = []
    /// Foto des Tickets.
    @Attribute(.externalStorage) var ticketPhoto: Data?
    /// Stammt aus dem Kino-Paket des Buddys.
    var byBuddy: Bool = false
    /// Geplanter Besuch (Reservierung oder vorab gekauftes Ticket), noch nicht bewertet.
    var planned: Bool = false
    /// Kennung der Erinnerungs-Mitteilung.
    var reminderID: String = ""
    /// Nach einem geplanten Besuch per Mitteilung ans Bewerten erinnern.
    var reminderEnabled: Bool = true
    /// Der Kino-Buddy kommt mit.
    var withBuddy: Bool = false
    /// Gemeinsame Kennung, wenn der Besuch per Kino-Paket mit dem Buddy geteilt wird.
    var sharedID: String = ""
    /// Weitere Kennungen, wenn beide denselben Besuch erfasst haben und er zusammengeführt wurde.
    var mergedIDs: [String] = []
    /// Filmbewertung des Buddys bei einem gemeinsamen Besuch, 0,1 bis 5,0 (0 = nicht bewertet).
    var buddyMovieRating: Double = 0
    var cinema: Cinema?
    var hall: Hall?

    init(date: Date = .now, movieTitle: String = "") {
        self.date = date
        self.movieTitle = movieTitle
    }

    /// Filmbewertung des Buddys, egal ob gemeinsam oder allein gesehen.
    var ratingByBuddy: Double { byBuddy ? movieRating : buddyMovieRating }

    /// Filmbewertung aus der gewählten Sicht; bei „Beide“ der Mittelwert der vorhandenen Noten (0 = keine).
    func movieRating(for perspective: Perspective) -> Double {
        let own = byBuddy ? 0 : movieRating
        switch perspective {
        case .me: return own
        case .buddy: return ratingByBuddy
        case .both:
            let given = [own, ratingByBuddy].filter { $0 > 0 }
            return given.isEmpty ? 0 : given.reduce(0, +) / Double(given.count)
        }
    }

    var seats: [SeatPosition] {
        seatKeys.compactMap(SeatPosition.init(key:)).sorted { ($0.row, $0.column) < ($1.row, $1.column) }
    }
}
