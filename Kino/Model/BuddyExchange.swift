import Foundation
import SwiftData

/// Kino-Paket zum Austausch mit dem Kino-Buddy: eigene Kinos, Säle (mit Saalplan),
/// Bewertungen und Besuche – ohne Fotos. Beim Buddy werden die Bewertungen getrennt
/// als „Buddy“ geführt und ersetzen dort ein früher eingelesenes Paket.
nonisolated struct BuddyPackage: Codable {
    var version = 1
    var sender: String
    var created: Date

    var cinemas: [CinemaDTO]
    /// Kennungen gemeinsamer Besuche, die der Absender gelöscht hat. Fehlt in älteren Paketen.
    var removedShared: [String]? = nil

    struct CinemaDTO: Codable {
        var name: String
        var city: String
        var address: String
        var website: String
        var snackTip: String
        var latitude: Double?
        var longitude: Double?
        /// Ein-Saal-Kino mit Änderungsdatum; fehlt in Paketen älterer Versionen.
        var singleHall: Bool?
        var singleHallDate: Date?
        var rating: CinemaRatingDTO?
        var halls: [HallDTO]
        var visits: [VisitDTO]
    }

    struct CinemaRatingDTO: Codable {
        var date: Date
        var text: String
        var values: [String: Int]
    }

    struct HallDTO: Codable {
        var name: String
        var rows: Int
        var columns: Int
        var rowLetters: Bool
        /// Fehlt in Paketen älterer Versionen (dann von links nach rechts).
        var numbersFromRight: Bool?
        /// `false`: Saal ohne erfassten Saalplan. Fehlt in Paketen älterer Versionen.
        var hasPlan: Bool?
        var hidden: [String]
        var special: [String]
        var comment: HallCommentDTO?
        var seats: [SeatRatingDTO]
    }

    struct HallCommentDTO: Codable {
        var date: Date
        var text: String
        var values: [String: Int]
    }

    struct SeatRatingDTO: Codable {
        var row: Int
        var column: Int
        var date: Date
        var comment: String
        var values: [String: Int]
    }

    struct VisitDTO: Codable {
        var date: Date
        var movieTitle: String
        var movieRating: Double?
        var notes: String
        var hallName: String?
        var seatKeys: [String]
        /// Geplanter Besuch, zu dem der Buddy mitkommt – wird beim Buddy als eigener geplanter Besuch angelegt.
        var planned: Bool?
        var withBuddy: Bool?
        var sharedID: String?
        /// Weitere Kennungen eines zusammengeführten Besuchs. Fehlt in Paketen älterer Versionen.
        var mergedIDs: [String]? = nil

        var allIDs: Set<String> { Set((mergedIDs ?? []) + [sharedID ?? ""]).subtracting([""]) }
    }
}

enum BuddyExchange {

    struct ImportSummary {
        var sender: String
        var cinemas = 0
        var newCinemas = 0
        var seatRatings = 0
        var visits = 0
        var plannedTogether = 0
        var visitedTogether = 0
    }

    // MARK: Export

    @MainActor
    static func makePackage(from cinemas: [Cinema], sender: String) -> BuddyPackage {
        BuddyPackage(sender: sender, created: .now, cinemas: cinemas.map { cinema in
            BuddyPackage.CinemaDTO(
                name: cinema.name, city: cinema.city, address: cinema.address, website: cinema.website,
                snackTip: cinema.snackTip, latitude: cinema.latitude, longitude: cinema.longitude,
                singleHall: cinema.singleHall, singleHallDate: cinema.singleHallDate,
                rating: cinema.rating.map { r in
                    var values = Dictionary(uniqueKeysWithValues: CinemaCriterion.allCases.map { ($0.rawValue, r[keyPath: $0.keyPath]) })
                    for f in CinemaFeature.allCases { values[f.rawValue] = r[keyPath: f.keyPath] }
                    return .init(date: r.date, text: r.text, values: values)
                },
                halls: cinema.sortedHalls.map { hall in
                    let layout = hall.layout
                    return BuddyPackage.HallDTO(
                        name: hall.name, rows: layout.rows, columns: layout.columns, rowLetters: layout.rowLetters,
                        numbersFromRight: layout.numbersFromRight, hasPlan: hall.hasPlan,
                        hidden: layout.hidden.sorted(), special: layout.special.sorted(),
                        comment: hall.comment.map { c in
                            var values = Dictionary(uniqueKeysWithValues: HallTopic.allCases.map { ($0.rawValue, c.value(for: $0)) })
                            for f in HallFeature.allCases { values[f.rawValue] = c[keyPath: f.keyPath] }
                            return .init(date: c.date, text: c.text, values: values)
                        },
                        seats: hall.ratings.filter { !$0.byBuddy }.map { s in
                            .init(row: s.row, column: s.column, date: s.date, comment: s.comment,
                                  values: Dictionary(uniqueKeysWithValues: Criterion.allCases.map { ($0.rawValue, s.value(for: $0)) }))
                        }
                    )
                },
                // Besuchte Filme sowie geplante Besuche, zu denen der Buddy mitkommt.
                visits: cinema.visits.filter { !$0.byBuddy && (!$0.planned || $0.withBuddy) }.map { v in
                    if v.withBuddy, v.sharedID.isEmpty { v.sharedID = UUID().uuidString }
                    return .init(date: v.date, movieTitle: v.movieTitle, movieRating: v.movieRating > 0 ? v.movieRating : nil,
                                 notes: v.notes, hallName: v.hall?.name, seatKeys: v.seatKeys,
                                 planned: v.planned, withBuddy: v.withBuddy,
                                 sharedID: v.sharedID.isEmpty ? nil : v.sharedID,
                                 mergedIDs: v.mergedIDs.isEmpty ? nil : v.mergedIDs)
                }
            )
        }, removedShared: Visit.removedSharedIDs)
    }

    /// Schreibt das Paket als Datei zum Teilen (AirDrop, Nachrichten, Dateien).
    static func writeFile(_ package: BuddyPackage) throws -> URL {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(package)
        let safeName = package.sender.isEmpty ? "Kino-Paket" : "Kino-Paket von \(package.sender)"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(safeName).json")
        try data.write(to: url, options: .atomic)
        return url
    }

    // MARK: Import

    static func readFile(_ url: URL) throws -> BuddyPackage {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(BuddyPackage.self, from: Data(contentsOf: url))
    }

    /// Ersetzt alle bisherigen Buddy-Daten durch das Paket. Fehlende Kinos und Säle werden angelegt.
    @MainActor
    static func importPackage(_ package: BuddyPackage, into context: ModelContext) throws -> ImportSummary {
        try removeBuddyData(from: context)
        VisitMerge.run(context)
        var summary = ImportSummary(sender: package.sender)
        // Gemeinsame Besuche, die der Buddy gelöscht hat (z. B. doch nicht hingegangen): hier ebenfalls
        // entfernen, solange sie noch geplant sind. Schon besuchte bleiben.
        // Steht der Besuch unter einer anderen Kennung noch im Paket, wurde dort nur das Doppel gelöscht.
        let alive = package.cinemas.flatMap(\.visits).filter { $0.withBuddy == true }.reduce(into: Set<String>()) { $0.formUnion($1.allIDs) }
        let removedThere = Set(package.removedShared ?? []).subtracting(alive)
        if !removedThere.isEmpty {
            let own = try context.fetch(FetchDescriptor<Visit>(predicate: #Predicate { !$0.byBuddy && $0.planned }))
            for visit in own where !removedThere.isDisjoint(with: visit.allSharedIDs) && alive.isDisjoint(with: visit.allSharedIDs) {
                VisitReminder.cancel(visit)
                context.delete(visit)
            }
        }
        let removed = removedThere.union(Visit.removedSharedIDs)
        let existing = try context.fetch(FetchDescriptor<Cinema>())

        for dto in package.cinemas {
            summary.cinemas += 1
            let cinema: Cinema
            if let match = existing.first(where: { matches($0, name: dto.name, city: dto.city) }) {
                cinema = match
            } else {
                cinema = Cinema(name: dto.name, city: dto.city)
                cinema.address = dto.address
                cinema.website = dto.website
                cinema.snackTip = dto.snackTip
                cinema.latitude = dto.latitude
                cinema.longitude = dto.longitude
                context.insert(cinema)
                summary.newCinemas += 1
            }

            // Ein-Saal-Kino: Die jüngere Angabe gilt – einschalten aber nur, wenn hier nicht schon mehrere Säle stehen.
            if let single = dto.singleHall, let changed = dto.singleHallDate,
               changed > (cinema.singleHallDate ?? .distantPast), !single || cinema.halls.count <= 1 {
                cinema.singleHall = single
                cinema.singleHallDate = changed
            }

            if let r = dto.rating {
                let rating = CinemaRating()
                rating.date = r.date
                rating.text = r.text
                for c in CinemaCriterion.allCases { rating[keyPath: c.keyPath] = r.values[c.rawValue] ?? 0 }
                for f in CinemaFeature.allCases { rating[keyPath: f.keyPath] = r.values[f.rawValue] ?? 0 }
                rating.byBuddy = true
                context.insert(rating)
                rating.cinema = cinema
            }

            var hallsByName: [String: Hall] = [:]
            for hallDTO in dto.halls {
                let hall: Hall
                if let match = cinema.halls.first(where: { fold($0.name) == fold(hallDTO.name) }) {
                    hall = match
                } else if dto.halls.count == 1, let only = cinema.onlyHall {
                    // Ein-Saal-Kino: derselbe Saal, auch wenn er beim Buddy anders heißt.
                    hall = only
                } else {
                    hall = Hall(name: hallDTO.name,
                                layout: HallLayout(rows: hallDTO.rows, columns: hallDTO.columns, rowLetters: hallDTO.rowLetters,
                                                   hidden: Set(hallDTO.hidden), special: Set(hallDTO.special),
                                                   numbersFromRight: hallDTO.numbersFromRight ?? false))
                    hall.hasPlan = hallDTO.hasPlan ?? true
                    context.insert(hall)
                    hall.cinema = cinema
                }
                if !hall.hasPlan, hallDTO.hasPlan ?? true {
                    // Hier fehlt der Saalplan noch, der Buddy hat ihn erfasst.
                    hall.layout = HallLayout(rows: hallDTO.rows, columns: hallDTO.columns, rowLetters: hallDTO.rowLetters,
                                             hidden: Set(hallDTO.hidden), special: Set(hallDTO.special),
                                             numbersFromRight: hallDTO.numbersFromRight ?? false)
                    hall.hasPlan = true
                }
                hallsByName[fold(hallDTO.name)] = hall

                if let c = hallDTO.comment {
                    let comment = HallComment(text: c.text)
                    comment.date = c.date
                    for t in HallTopic.allCases { comment.setValue(c.values[t.rawValue] ?? 0, for: t) }
                    for f in HallFeature.allCases { comment[keyPath: f.keyPath] = c.values[f.rawValue] ?? 0 }
                    comment.byBuddy = true
                    context.insert(comment)
                    comment.hall = hall
                }
                for s in hallDTO.seats {
                    let rating = SeatRating(position: SeatPosition(row: s.row, column: s.column))
                    rating.date = s.date
                    rating.comment = s.comment
                    for c in Criterion.allCases { rating[keyPath: c.keyPath] = s.values[c.rawValue] ?? 0 }
                    rating.byBuddy = true
                    context.insert(rating)
                    rating.hall = hall
                    summary.seatRatings += 1
                }
            }

            for v in dto.visits {
                let hall = v.hallName.flatMap { name in hallsByName[fold(name)] ?? cinema.halls.first { fold($0.name) == fold(name) } }

                // Gemeinsamer Besuch (Buddy war bzw. ist dabei): beim Empfänger ein eigener Besuch.
                // Geplant → unter „Geplante Kinobesuche“ mit Erinnerung; schon besucht → unter „Gesehene Filme“.
                if v.withBuddy == true, !v.allIDs.isEmpty {
                    let own = try context.fetch(FetchDescriptor<Visit>(predicate: #Predicate { !$0.byBuddy }))
                    // Gleiche Kennung, sonst dieselbe Vorstellung, die beide erfasst haben.
                    let existing = own.first { !v.allIDs.isDisjoint(with: $0.allSharedIDs) }
                        ?? own.first {
                            $0.cinema === cinema && VisitMerge.sameShow(date: $0.date, title: $0.movieTitle, together: $0.withBuddy,
                                                                       otherDate: v.date, otherTitle: v.movieTitle, otherTogether: true)
                        }
                    // Hier oder beim Buddy gelöscht: nicht wieder anlegen.
                    if existing == nil, !removed.isDisjoint(with: v.allIDs) { continue }
                    let isPlanned = v.planned == true
                    if let existing {
                        // Kennt der Buddy den Besuch schon zusammengeführt, gilt sein Stand; sonst nur ergänzen.
                        let isCurrent = !existing.allSharedIDs.isEmpty && existing.allSharedIDs.isSubset(of: v.allIDs)
                        if existing.allSharedIDs.isDisjoint(with: v.allIDs) { existing.withBuddy = true }
                        existing.adopt(ids: v.allIDs)
                        if let rating = v.movieRating, rating > 0 { existing.buddyMovieRating = rating }
                        if !isCurrent {
                            if existing.movieTitle.isEmpty { existing.movieTitle = v.movieTitle }
                            existing.addSeats(v.seatKeys, in: hall)
                        }
                        if existing.planned {
                            if isPlanned, !isCurrent {
                                summary.plannedTogether += 1
                                Task { await VisitReminder.schedule(existing) }
                            } else if isPlanned {
                                // Termin, Film oder Plätze können sich geändert haben.
                                existing.date = v.date
                                if !v.movieTitle.isEmpty { existing.movieTitle = v.movieTitle }
                                existing.seatKeys = v.seatKeys
                                existing.hall = hall
                                summary.plannedTogether += 1
                                Task { await VisitReminder.schedule(existing) }
                            } else if v.date <= .now {
                                // Beim Buddy schon besucht: hier ebenfalls als gesehen einordnen.
                                existing.planned = false
                                VisitReminder.cancel(existing)
                                summary.visitedTogether += 1
                            }
                        }
                    } else {
                        let visit = Visit(date: v.date, movieTitle: v.movieTitle)
                        context.insert(visit)
                        visit.seatKeys = v.seatKeys
                        visit.planned = isPlanned
                        visit.withBuddy = true
                        visit.adopt(ids: v.allIDs)
                        visit.buddyMovieRating = v.movieRating ?? 0
                        visit.cinema = cinema
                        visit.hall = hall
                        if isPlanned {
                            summary.plannedTogether += 1
                            Task { await VisitReminder.schedule(visit) }
                        } else {
                            summary.visitedTogether += 1
                        }
                    }
                    continue
                }
                if v.planned == true { continue }

                let visit = Visit(date: v.date, movieTitle: v.movieTitle)
                visit.notes = v.notes
                visit.movieRating = v.movieRating ?? 0
                visit.seatKeys = v.seatKeys
                visit.byBuddy = true
                visit.withBuddy = v.withBuddy ?? false
                visit.sharedID = v.sharedID ?? ""
                context.insert(visit)
                visit.cinema = cinema
                visit.hall = hall
                summary.visits += 1
            }
        }
        try context.save()
        return summary
    }

    @MainActor
    static func removeBuddyData(from context: ModelContext) throws {
        // Einzeln löschen, damit die Beziehungen der geladenen Objekte stimmig bleiben.
        try context.fetch(FetchDescriptor<SeatRating>(predicate: #Predicate { $0.byBuddy })).forEach(context.delete)
        try context.fetch(FetchDescriptor<HallComment>(predicate: #Predicate { $0.byBuddy })).forEach(context.delete)
        try context.fetch(FetchDescriptor<CinemaRating>(predicate: #Predicate { $0.byBuddy })).forEach(context.delete)
        try context.fetch(FetchDescriptor<Visit>(predicate: #Predicate { $0.byBuddy })).forEach(context.delete)
        // Gemeinsame Besuche bleiben, nur die Filmbewertung des Buddys geht.
        try context.fetch(FetchDescriptor<Visit>(predicate: #Predicate { $0.buddyMovieRating > 0 })).forEach { $0.buddyMovieRating = 0 }
        try context.save()
    }

    /// Dasselbe Kino: gleicher Name, gleiche oder fehlende Stadt.
    static func matches(_ cinema: Cinema, name: String, city: String) -> Bool {
        fold(cinema.name) == fold(name) && (fold(cinema.city) == fold(city) || cinema.city.isEmpty || city.isEmpty)
    }

    static func fold(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            .trimmingCharacters(in: .whitespaces)
    }
}
