import Foundation
import SwiftData

// MARK: - Kino

@Model
final class Cinema {
    var name: String = ""
    var city: String = ""
    var notes: String = ""
    var createdAt: Date = Date.now

    @Relationship(deleteRule: .cascade, inverse: \Hall.cinema)
    var halls: [Hall] = []

    @Relationship(deleteRule: .nullify, inverse: \MovieNight.cinema)
    var nights: [MovieNight] = []

    init(name: String, city: String = "", notes: String = "") {
        self.name = name
        self.city = city
        self.notes = notes
    }

    var sortedHalls: [Hall] {
        halls.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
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
    /// Rasterzellen ohne Sitz (Gänge, Lücken), als `SeatPosition.key`.
    var hiddenCells: [String] = []
    var notes: String = ""
    var cinema: Cinema?

    @Relationship(deleteRule: .cascade, inverse: \SeatRating.hall)
    var ratings: [SeatRating] = []

    @Relationship(deleteRule: .nullify, inverse: \MovieNight.hall)
    var nights: [MovieNight] = []

    @Relationship(deleteRule: .cascade, inverse: \HallComment.hall)
    var comments: [HallComment] = []

    init(name: String, layout: HallLayout, notes: String = "") {
        self.name = name
        self.notes = notes
        self.layout = layout
    }

    var layout: HallLayout {
        get {
            HallLayout(rows: rowCount, columns: columnCount,
                       rowLetters: rowLabelsAsLetters, hidden: Set(hiddenCells))
        }
        set {
            rowCount = newValue.rows
            columnCount = newValue.columns
            rowLabelsAsLetters = newValue.rowLetters
            hiddenCells = newValue.hidden.sorted()
        }
    }

    var ratingsByPosition: [SeatPosition: [SeatRating]] {
        Dictionary(grouping: ratings, by: \.position)
    }

    /// Bewertete Plätze, beste zuerst.
    func rankedSeats(by criterion: Criterion?) -> [SeatScore] {
        let layout = self.layout
        return ratingsByPosition.compactMap { position, ratings in
            guard layout.contains(position), let avg = ratings.average(for: criterion) else { return nil }
            return SeatScore(position: position, average: avg, count: ratings.count)
        }
        .sorted { ($0.average, $0.count) > ($1.average, $1.count) }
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
    var jacketSpace: Int = 0
    var snackSpace: Int = 0
    var privacy: Int = 0
    var comment: String = ""
    /// Foto vom Platz aus (idealerweise mit Blick auf die Leinwand), als JPEG.
    @Attribute(.externalStorage) var photoData: Data?
    var hall: Hall?
    var night: MovieNight?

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
}

// MARK: - Saal-Kommentar

/// Kommentar zum gesamten Saal, z. B. zu Klimatisierung, Sound oder Garderobe.
@Model
final class HallComment {
    var topicRaw: String = HallTopic.other.rawValue
    var text: String = ""
    /// 0 = ohne Wertung, sonst 1...5
    var rating: Int = 0
    var date: Date = Date.now
    var hall: Hall?

    init(topic: HallTopic, text: String = "") {
        self.topicRaw = topic.rawValue
        self.text = text
    }

    var topic: HallTopic {
        get { HallTopic(rawValue: topicRaw) ?? .other }
        set { topicRaw = newValue.rawValue }
    }
}

// MARK: - Kinoabend

@Model
final class MovieNight {
    var date: Date = Date.now
    var movieTitle: String = ""
    var companions: String = ""
    var notes: String = ""
    var seatRow: Int?
    var seatColumn: Int?
    var cinema: Cinema?
    var hall: Hall?

    @Relationship(deleteRule: .nullify, inverse: \SeatRating.night)
    var ratings: [SeatRating] = []

    init(date: Date = .now, movieTitle: String = "") {
        self.date = date
        self.movieTitle = movieTitle
    }

    var seat: SeatPosition? {
        get {
            guard let seatRow, let seatColumn else { return nil }
            return SeatPosition(row: seatRow, column: seatColumn)
        }
        set {
            seatRow = newValue?.row
            seatColumn = newValue?.column
        }
    }

    var displayTitle: String {
        movieTitle.isEmpty ? "Kinoabend" : movieTitle
    }
}
