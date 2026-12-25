import Foundation

// Kinos, die nur aus einem Saal bestehen: Der Saal tritt nicht als eigene Ebene auf,
// Kino und Saal haben eine gemeinsame Bewertung. Gespeichert wird weiterhin getrennt
// (`CinemaRating` und `HallComment`), damit sich der Modus verlustfrei abschalten lässt.

extension Cinema {
    /// Ein-Saal-Kino. Kommen weitere Säle dazu (z. B. vom Buddy), gilt wieder die normale Darstellung.
    var isSingleHall: Bool { singleHall && halls.count <= 1 }

    /// Der eine Saal eines Ein-Saal-Kinos, sofern schon angelegt.
    var onlyHall: Hall? { isSingleHall ? halls.first : nil }

    /// Eigene gemeinsame Bewertung von Kino und Saal.
    var combinedRating: CombinedRating? { CombinedRating(cinema: rating, hall: onlyHall?.comment) }

    /// Gemeinsame Bewertung des Buddys.
    var buddyCombinedRating: CombinedRating? { CombinedRating(cinema: buddyRating, hall: onlyHall?.buddyComment) }
}

extension Hall {
    static let onlyHallName = "Saal"

    var isOnlyHall: Bool { cinema?.isSingleHall == true }

    /// Saalname für Aufzählungen neben dem Kinonamen; entfällt im Ein-Saal-Kino.
    var shownName: String? { isOnlyHall ? nil : name }

    /// Bezeichnung, wenn der Saal allein steht: im Ein-Saal-Kino der Kinoname.
    var standaloneName: String { isOnlyHall ? (cinema?.name ?? name) : name }

    /// „Kino · Saal“ bzw. nur das Kino.
    var fullName: String { [cinema?.name, shownName].compactMap { $0 }.joined(separator: " · ") }
}

/// Kriterien der gemeinsamen Bewertung. Sauberkeit und Atmosphäre gelten für Kino und Saal zugleich.
nonisolated enum CombinedCriterion: String, CaseIterable, Identifiable {
    case filmSelection, snacks, service
    case cleanliness, atmosphere
    case climate, sound, picture

    static let aroundCinema: [Self] = [.filmSelection, .snacks, .service]
    static let shared: [Self] = [.cleanliness, .atmosphere]
    static let inHall: [Self] = [.climate, .sound, .picture]

    var id: String { rawValue }

    var cinemaCriterion: CinemaCriterion? {
        switch self {
        case .filmSelection: .filmSelection
        case .snacks: .snacks
        case .service: .service
        case .cleanliness: .cleanliness
        case .atmosphere: .atmosphere
        case .climate, .sound, .picture: nil
        }
    }

    var hallTopic: HallTopic? {
        switch self {
        case .filmSelection, .snacks, .service: nil
        case .cleanliness: .cleanliness
        case .atmosphere: .flair
        case .climate: .climate
        case .sound: .sound
        case .picture: .picture
        }
    }

    var title: String { cinemaCriterion?.title ?? hallTopic?.title ?? "" }
    var symbol: String { cinemaCriterion?.symbol ?? hallTopic?.symbol ?? "star" }

    var hint: String {
        switch self {
        case .cleanliness: "Foyer, Toiletten, Boden und Sitze im Saal"
        case .atmosphere: "Stimmung, Gestaltung, Licht, Publikum"
        default: cinemaCriterion?.hint ?? hallTopic?.hint ?? ""
        }
    }
}

/// Kino- und Saalbewertung als eine: Doppelte Kriterien werden gemittelt,
/// die Gesamtnote ist der Schnitt aller bewerteten Kriterien.
nonisolated struct CombinedRating {
    let values: [CombinedCriterion: Double]
    let text: String
    let date: Date

    init?(cinema: CinemaRating?, hall: HallComment?) {
        guard let date = [cinema?.date, hall?.date].compactMap({ $0 }).max() else { return nil }
        self.date = date
        var values: [CombinedCriterion: Double] = [:]
        for c in CombinedCriterion.allCases {
            let parts = [c.cinemaCriterion.flatMap { k in cinema?[keyPath: k.keyPath] },
                         c.hallTopic.flatMap { t in hall?.value(for: t) }]
                .compactMap { $0 }.filter { $0 > 0 }
            if !parts.isEmpty { values[c] = Double(parts.reduce(0, +)) / Double(parts.count) }
        }
        self.values = values
        var texts: [String] = []
        for t in [cinema?.text, hall?.text].compactMap({ $0 }) where !t.isEmpty && !texts.contains(t) { texts.append(t) }
        text = texts.joined(separator: "\n\n")
    }

    var overall: Double? {
        values.isEmpty ? nil : values.values.reduce(0, +) / Double(values.count)
    }
}
