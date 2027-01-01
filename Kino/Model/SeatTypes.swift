import SwiftUI

/// Position im Saalraster (0-basiert). Reihe 0 ist vorne an der Leinwand.
nonisolated struct SeatPosition: Hashable, Identifiable, Codable {
    var row: Int
    var column: Int

    var id: String { key }
    var key: String { "\(row):\(column)" }

    init(row: Int, column: Int) {
        self.row = row
        self.column = column
    }

    init?(key: String) {
        let parts = key.split(separator: ":").compactMap { Int($0) }
        guard parts.count == 2 else { return nil }
        self.init(row: parts[0], column: parts[1])
    }
}

nonisolated struct SeatScore: Identifiable {
    let position: SeatPosition
    let average: Double
    let count: Int
    /// Zeitpunkt der jüngsten Bewertung – entscheidet bei Gleichstand.
    let latest: Date
    var id: SeatPosition { position }
}

/// Reine Wertbeschreibung eines Saalplans – auch ohne gespeichertes Modell nutzbar (Editor).
nonisolated struct HallLayout: Equatable {
    var rows: Int
    var columns: Int
    var rowLetters: Bool
    var hidden: Set<String>
    /// Besondere Plätze als „Art@Reihe:Spalte“, siehe `SeatKind`.
    var special: Set<String> = []
    /// Zählrichtung der Platznummern mit Blick zur Leinwand: `false` = Platz 1 links, `true` = Platz 1 rechts.
    var numbersFromRight: Bool = false

    static let standard = HallLayout(rows: 10, columns: 14, rowLetters: false, hidden: [])

    func contains(_ p: SeatPosition) -> Bool {
        p.row >= 0 && p.row < rows && p.column >= 0 && p.column < columns
    }

    func isSeat(_ p: SeatPosition) -> Bool {
        contains(p) && !hidden.contains(p.key)
    }

    var seatCount: Int {
        var count = 0
        for r in 0..<rows {
            for c in 0..<columns where isSeat(SeatPosition(row: r, column: c)) { count += 1 }
        }
        return count
    }

    func rowLabel(_ row: Int) -> String {
        rowLetters ? Self.letters(row) : "\(row + 1)"
    }

    /// Platznummer innerhalb der Reihe: Gänge/Lücken zählen nicht mit.
    func seatNumber(_ p: SeatPosition) -> Int {
        let counted = numbersFromRight ? p.column...max(p.column, columns - 1) : 0...p.column
        return counted.filter { isSeat(SeatPosition(row: p.row, column: $0)) }.count
    }

    /// Platznummern einer ganzen Reihe je Spalte; `nil` für Lücken.
    func seatNumbers(inRow row: Int) -> [Int?] {
        var numbers = [Int?](repeating: nil, count: columns)
        var count = 0
        for column in countingOrder where isSeat(SeatPosition(row: row, column: column)) {
            count += 1
            numbers[column] = count
        }
        return numbers
    }

    /// Spalten in der Reihenfolge, in der die Plätze gezählt werden.
    private var countingOrder: [Int] {
        numbersFromRight ? Array((0..<columns).reversed()) : Array(0..<columns)
    }

    func label(_ p: SeatPosition) -> String {
        "Reihe \(rowLabel(p.row)), Platz \(seatNumber(p))"
    }

    func shortLabel(_ p: SeatPosition) -> String {
        "\(rowLabel(p.row))/\(seatNumber(p))"
    }

    mutating func toggle(_ p: SeatPosition) {
        if hidden.contains(p.key) { hidden.remove(p.key) } else { hidden.insert(p.key) }
    }

    func kinds(at p: SeatPosition) -> [SeatKind] {
        SeatKind.allCases.filter { special.contains($0.tag(p)) }
    }

    mutating func toggle(_ kind: SeatKind, at p: SeatPosition) {
        let tag = kind.tag(p)
        if special.contains(tag) { special.remove(tag) } else { special.insert(tag) }
    }

    /// Alle Arten besonderer Plätze, die im Saal vorkommen.
    var usedKinds: [SeatKind] {
        SeatKind.allCases.filter { kind in special.contains { $0.hasPrefix(kind.rawValue + "@") } }
    }

    /// Rasterposition zu Reihenbezeichnung und Platznummer, wie sie auf einem Ticket stehen.
    func position(rowLabel: String, seatNumber: Int) -> SeatPosition? {
        let wanted = rowLabel.trimmingCharacters(in: .whitespaces).uppercased()
        guard let row = (0..<rows).first(where: { self.rowLabel($0).uppercased() == wanted }) else { return nil }
        return seatNumbers(inRow: row).firstIndex(of: seatNumber).map { SeatPosition(row: row, column: $0) }
    }

    private static func letters(_ index: Int) -> String {
        var n = index
        var result = ""
        repeat {
            result = String(Character(UnicodeScalar(UInt8(65 + n % 26)))) + result
            n = n / 26 - 1
        } while n >= 0
        return result
    }
}

/// Besondere Platzarten, die im Saalplan markiert werden können.
nonisolated enum SeatKind: String, CaseIterable, Identifiable {
    case loveSeat, footrest, recliner

    var id: String { rawValue }

    var title: String {
        switch self {
        case .loveSeat: "Love Seat"
        case .footrest: "Fußablage"
        case .recliner: "Liegesessel"
        }
    }

    var symbol: String {
        switch self {
        case .loveSeat: "heart.fill"
        case .footrest: "shoeprints.fill"
        case .recliner: "chair.lounge.fill"
        }
    }

    func tag(_ p: SeatPosition) -> String { "\(rawValue)@\(p.key)" }
}

/// Wessen Bewertungen gezeigt werden.
nonisolated enum Perspective: String, CaseIterable, Identifiable {
    case me, buddy, both

    var id: String { rawValue }

    func includes(byBuddy: Bool) -> Bool {
        switch self {
        case .me: !byBuddy
        case .buddy: byBuddy
        case .both: true
        }
    }
}

/// Bewertungskriterien für einen Sitzplatz.
nonisolated enum Criterion: String, CaseIterable, Identifiable {
    case view, comfort, legroom, jacketSpace, snackSpace, privacy

    var id: String { rawValue }

    var title: String {
        switch self {
        case .view: "Sicht"
        case .comfort: "Bequemlichkeit"
        case .legroom: "Beinfreiheit"
        case .jacketSpace: "Platz für Jacken"
        case .snackSpace: "Platz für Snacks"
        case .privacy: "Abstand zu anderen"
        }
    }

    var hint: String {
        switch self {
        case .view: "Blickwinkel, Abstand zur Leinwand, Köpfe davor"
        case .comfort: "Sitz, Lehne, Polsterung"
        case .legroom: "Platz für die Beine, Abstand zur Vorderreihe"
        case .jacketSpace: "Wohin mit Jacke und Tasche?"
        case .snackSpace: "Getränkehalter, Ablage für Popcorn"
        case .privacy: "5 = viel Ruhe, kaum Nachbarn oder Durchgangsverkehr"
        }
    }

    var symbol: String {
        switch self {
        case .view: "eye"
        case .comfort: "sofa"
        case .legroom: "figure.seated.side"
        case .jacketSpace: "tshirt"
        case .snackSpace: "popcorn"
        case .privacy: "person.2.slash"
        }
    }

    var keyPath: ReferenceWritableKeyPath<SeatRating, Int> {
        switch self {
        case .view: \.view
        case .comfort: \.comfort
        case .legroom: \.legroom
        case .jacketSpace: \.jacketSpace
        case .snackSpace: \.snackSpace
        case .privacy: \.privacy
        }
    }
}

enum ScoreColor {
    /// 1 = rot, 3 = gelb, 5 = grün.
    static func color(for score: Double) -> Color {
        let t = min(max((score - 1) / 4, 0), 1)
        return Color(hue: 0.33 * t, saturation: 0.75, brightness: 0.85)
    }
}

extension Double {
    var scoreText: String { formatted(.number.precision(.fractionLength(1))) }
}

/// Mit Sternen bewertete Themen einer Saal-Bewertung.
nonisolated enum HallTopic: String, CaseIterable, Identifiable {
    case climate, sound, picture, cleanliness, flair

    var id: String { rawValue }

    var title: String {
        switch self {
        case .climate: "Klimatisierung"
        case .sound: "Sound"
        case .picture: "Bild & Leinwand"
        case .cleanliness: "Sauberkeit"
        case .flair: "Ambiente"
        }
    }

    var symbol: String {
        switch self {
        case .climate: "thermometer.medium"
        case .sound: "speaker.wave.3"
        case .picture: "tv"
        case .cleanliness: "sparkles"
        case .flair: "paintpalette"
        }
    }

    var hint: String {
        switch self {
        case .climate: "Temperatur, Zugluft, Luftqualität"
        case .sound: "Klarheit, Lautstärke, Bass"
        case .picture: "Schärfe, Helligkeit, Leinwandgröße"
        case .cleanliness: "Boden, Sitze, Müll im Saal"
        case .flair: "Gestaltung, Licht, Vorhang – wie wirkt der Saal?"
        }
    }

    var keyPath: ReferenceWritableKeyPath<HallComment, Int> {
        switch self {
        case .climate: \.climate
        case .sound: \.sound
        case .picture: \.picture
        case .cleanliness: \.cleanliness
        case .flair: \.flair
        }
    }
}

/// Ausstattung eines Saals, beantwortet mit Ja/Nein.
nonisolated enum HallFeature: String, CaseIterable, Identifiable {
    case cloakroom, drinkService

    var id: String { rawValue }

    var title: String {
        switch self {
        case .cloakroom: "Garderobe"
        case .drinkService: "Getränkeservice"
        }
    }

    var symbol: String {
        switch self {
        case .cloakroom: "hanger"
        case .drinkService: "cup.and.saucer"
        }
    }

    var hint: String {
        switch self {
        case .cloakroom: "Garderobe oder Haken am Platz"
        case .drinkService: "Bestellung bzw. Lieferung an den Platz"
        }
    }

    var keyPath: ReferenceWritableKeyPath<HallComment, Int> {
        switch self {
        case .cloakroom: \.hasCloakroom
        case .drinkService: \.hasDrinkService
        }
    }
}

/// Antwort auf eine Ja/Nein-Frage; als Int gespeichert (0 = offen).
nonisolated enum YesNo: Int, CaseIterable, Identifiable {
    case unknown = 0, no = 1, yes = 2

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .unknown: "–"
        case .no: "Nein"
        case .yes: "Ja"
        }
    }
}

/// Kriterien für die Bewertung eines ganzen Kinos.
nonisolated enum CinemaCriterion: String, CaseIterable, Identifiable {
    case filmSelection, snacks, cleanliness, atmosphere, service

    var id: String { rawValue }

    var title: String {
        switch self {
        case .filmSelection: "Filmangebot"
        case .snacks: "Snackangebot"
        case .cleanliness: "Sauberkeit"
        case .atmosphere: "Atmosphäre"
        case .service: "Service"
        }
    }

    var symbol: String {
        switch self {
        case .filmSelection: "film.stack"
        case .snacks: "popcorn"
        case .cleanliness: "sparkles"
        case .atmosphere: "theatermasks"
        case .service: "person.crop.circle.badge.checkmark"
        }
    }

    var hint: String {
        switch self {
        case .filmSelection: "Auswahl, Originalfassungen, Programmkino"
        case .snacks: "Auswahl, Qualität, Preise"
        case .cleanliness: "Foyer, Toiletten, Treppen"
        case .atmosphere: "Stimmung, Foyer, Publikum"
        case .service: "Freundlichkeit, Kasse, Einlass"
        }
    }

    var keyPath: ReferenceWritableKeyPath<CinemaRating, Int> {
        switch self {
        case .filmSelection: \.filmSelection
        case .snacks: \.snacks
        case .cleanliness: \.cleanliness
        case .atmosphere: \.atmosphere
        case .service: \.service
        }
    }
}

/// Ausstattung eines Kinos, beantwortet mit Ja/Nein.
nonisolated enum CinemaFeature: String, CaseIterable, Identifiable {
    case bar, cinfinity

    var id: String { rawValue }

    var title: String {
        switch self {
        case .bar: "Bar"
        case .cinfinity: "Cinfinity-Kino"
        }
    }

    var symbol: String {
        switch self {
        case .bar: "wineglass"
        case .cinfinity: "ticket"
        }
    }

    var hint: String {
        switch self {
        case .bar: "Bar oder Lounge im Kino"
        case .cinfinity: "Nimmt am Cinfinity-Kinoabo teil"
        }
    }

    var keyPath: ReferenceWritableKeyPath<CinemaRating, Int> {
        switch self {
        case .bar: \.hasBar
        case .cinfinity: \.hasCinfinity
        }
    }
}

extension HallLayout {
    /// Kurzbeschreibung mehrerer Plätze, z. B. „Reihe 9 · Platz 5–8“.
    nonisolated func seatsText(_ seats: [SeatPosition]) -> String {
        let sorted = seats.sorted { ($0.row, $0.column) < ($1.row, $1.column) }
        guard let first = sorted.first else { return "" }
        if sorted.allSatisfy({ $0.row == first.row }) {
            let numbers = sorted.map(seatNumber).sorted()
            let consecutive = zip(numbers, numbers.dropFirst()).allSatisfy { $1 == $0 + 1 }
            let seatPart: String
            if numbers.count == 1 {
                seatPart = "Platz \(numbers[0])"
            } else if consecutive {
                seatPart = "Plätze \(numbers.first!)–\(numbers.last!)"
            } else {
                seatPart = "Plätze " + numbers.map(String.init).joined(separator: ", ")
            }
            return "Reihe \(rowLabel(first.row)) · \(seatPart)"
        }
        return sorted.map(shortLabel).joined(separator: ", ")
    }
}
