import SwiftUI

/// Position im Saalraster (0-basiert). Reihe 0 ist vorne an der Leinwand.
nonisolated struct SeatPosition: Hashable, Identifiable, Codable {
    var row: Int
    var column: Int

    var id: String { key }
    var key: String { "\(row):\(column)" }
}

nonisolated struct SeatScore: Identifiable {
    let position: SeatPosition
    let average: Double
    let count: Int
    var id: SeatPosition { position }
}

/// Reine Wertbeschreibung eines Saalplans – auch ohne gespeichertes Modell nutzbar (Editor).
nonisolated struct HallLayout: Equatable {
    var rows: Int
    var columns: Int
    var rowLetters: Bool
    var hidden: Set<String>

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
        (0...p.column).filter { isSeat(SeatPosition(row: p.row, column: $0)) }.count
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

/// Bewertungskriterien für einen Sitzplatz.
nonisolated enum Criterion: String, CaseIterable, Identifiable {
    case view, comfort, jacketSpace, snackSpace, privacy

    var id: String { rawValue }

    var title: String {
        switch self {
        case .view: "Sicht"
        case .comfort: "Bequemlichkeit"
        case .jacketSpace: "Platz für Jacken"
        case .snackSpace: "Platz für Snacks"
        case .privacy: "Abstand zu anderen"
        }
    }

    var hint: String {
        switch self {
        case .view: "Blickwinkel, Abstand zur Leinwand, Köpfe davor"
        case .comfort: "Sitz, Lehne, Beinfreiheit"
        case .jacketSpace: "Wohin mit Jacke und Tasche?"
        case .snackSpace: "Getränkehalter, Ablage für Popcorn"
        case .privacy: "5 = viel Ruhe, kaum Nachbarn oder Durchgangsverkehr"
        }
    }

    var symbol: String {
        switch self {
        case .view: "eye"
        case .comfort: "sofa"
        case .jacketSpace: "tshirt"
        case .snackSpace: "popcorn"
        case .privacy: "person.2.slash"
        }
    }

    var keyPath: ReferenceWritableKeyPath<SeatRating, Int> {
        switch self {
        case .view: \.view
        case .comfort: \.comfort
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

/// Themen für Kommentare zum gesamten Saal.
nonisolated enum HallTopic: String, CaseIterable, Identifiable {
    case climate, sound, picture, cloakroom, drinks, cleanliness, other

    var id: String { rawValue }

    var title: String {
        switch self {
        case .climate: "Klimatisierung"
        case .sound: "Sound"
        case .picture: "Bild & Leinwand"
        case .cloakroom: "Garderobe"
        case .drinks: "Getränkeservice"
        case .cleanliness: "Sauberkeit"
        case .other: "Sonstiges"
        }
    }

    var symbol: String {
        switch self {
        case .climate: "thermometer.medium"
        case .sound: "speaker.wave.3"
        case .picture: "tv"
        case .cloakroom: "hanger"
        case .drinks: "cup.and.saucer"
        case .cleanliness: "sparkles"
        case .other: "text.bubble"
        }
    }

    var placeholder: String {
        switch self {
        case .climate: "Zu kalt, zugig, stickig?"
        case .sound: "Dolby Atmos, zu laut, Bass?"
        case .picture: "Schärfe, Helligkeit, Leinwandgröße"
        case .cloakroom: "Vorhanden? Kostet etwas? Haken am Sitz?"
        case .drinks: "Bestellung am Platz, Bar, Pause?"
        case .cleanliness: "Boden, Sitze, Toiletten"
        case .other: "Was sonst auffiel"
        }
    }
}
