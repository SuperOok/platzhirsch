import Foundation
import SwiftData

/// Erfassen beide das Ticket derselben Vorstellung, entstehen zwei Besuche mit verschiedenen
/// Kennungen. Hier werden sie als ein gemeinsamer Besuch erkannt und zusammengeführt.
enum VisitMerge {
    /// So weit dürfen die Anfangszeiten derselben Vorstellung auseinanderliegen.
    private static let tolerance: TimeInterval = 30 * 60

    /// Ob zwei Besuche im selben Kino dieselbe Vorstellung meinen. Mindestens einer muss gemeinsam sein.
    static func sameShow(date: Date, title: String, together: Bool,
                         otherDate: Date, otherTitle: String, otherTogether: Bool) -> Bool {
        guard together || otherTogether else { return false }
        let a = fold(title), b = fold(otherTitle)
        if !a.isEmpty, a == b, Calendar.current.isDate(date, inSameDayAs: otherDate) { return true }
        // Abweichend gelesener Titel: Zwei gemeinsame Besuche zur selben Zeit sind trotzdem derselbe.
        return together && otherTogether && abs(date.timeIntervalSince(otherDate)) <= tolerance
    }

    /// Führt doppelte eigene Besuche zusammen. `kept` bleibt als Objekt bestehen, falls er beteiligt ist.
    @MainActor
    static func run(_ context: ModelContext, keeping kept: Visit? = nil) {
        guard let cinemas = try? context.fetch(FetchDescriptor<Cinema>()) else { return }
        for cinema in cinemas {
            var unique: [Visit] = []
            for visit in cinema.visits.filter({ !$0.byBuddy }).sorted(by: { $0.date < $1.date }) {
                guard let i = unique.firstIndex(where: { isDuplicate($0, visit) }) else {
                    unique.append(visit)
                    continue
                }
                let other = unique[i]
                let keepsNew = visit === kept || (other !== kept && other.ticketPhoto == nil && visit.ticketPhoto != nil)
                let (keep, drop) = keepsNew ? (visit, other) : (other, visit)
                merge(drop, into: keep, in: context)
                unique[i] = keep
            }
        }
        if context.hasChanges { try? context.save() }
    }

    private static func isDuplicate(_ a: Visit, _ b: Visit) -> Bool {
        // Zwei Ticketfotos: nicht zusammenführen, sonst ginge eines verloren.
        if a.ticketPhoto != nil, b.ticketPhoto != nil { return false }
        return sameShow(date: a.date, title: a.movieTitle, together: a.withBuddy,
                        otherDate: b.date, otherTitle: b.movieTitle, otherTogether: b.withBuddy)
    }

    @MainActor
    private static func merge(_ drop: Visit, into keep: Visit, in context: ModelContext) {
        if keep.movieTitle.isEmpty { keep.movieTitle = drop.movieTitle }
        if keep.movieRating == 0 { keep.movieRating = drop.movieRating }
        if keep.buddyMovieRating == 0 { keep.buddyMovieRating = drop.buddyMovieRating }
        if keep.ticketPhoto == nil { keep.ticketPhoto = drop.ticketPhoto }
        if !drop.notes.isEmpty, drop.notes != keep.notes {
            keep.notes = keep.notes.isEmpty ? drop.notes : keep.notes + "\n\n" + drop.notes
        }
        keep.addSeats(drop.seatKeys, in: drop.hall)
        keep.withBuddy = true
        keep.reminderEnabled = keep.reminderEnabled && drop.reminderEnabled
        if !drop.planned { keep.planned = false }
        keep.adopt(ids: drop.allSharedIDs)
        VisitReminder.cancel(drop)
        context.delete(drop)
        if keep.planned {
            Task { await VisitReminder.schedule(keep) }
        } else {
            VisitReminder.cancel(keep)
        }
    }

    static func fold(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            .filter { $0.isLetter || $0.isNumber }
    }
}

extension Visit {
    /// Alle Kennungen, unter denen dieser gemeinsame Besuch bekannt ist.
    var allSharedIDs: Set<String> {
        Set(mergedIDs + [sharedID]).subtracting([""])
    }

    /// Übernimmt weitere Kennungen. Die kleinste führt, damit sich beide iPhones auf dieselbe einigen.
    @MainActor
    func adopt(ids: Set<String>) {
        let all = allSharedIDs.union(ids).sorted()
        guard let first = all.first else { return }
        if sharedID != first { sharedID = first }
        let rest = Array(all.dropFirst())
        if mergedIDs != rest { mergedIDs = rest }
        // Der Besuch besteht: Löschvermerke eines früheren Doppels gelten nicht mehr.
        let removed = Visit.removedSharedIDs
        if removed.contains(where: all.contains) { Visit.removedSharedIDs = removed.filter { !all.contains($0) } }
    }

    /// Ergänzt Plätze im selben Saal; ohne eigenen Platz werden Saal und Plätze übernommen.
    func addSeats(_ keys: [String], in other: Hall?) {
        if hall == nil || (seatKeys.isEmpty && other != nil) {
            hall = other ?? hall
            seatKeys = keys.isEmpty ? seatKeys : keys
        } else if hall === other {
            seatKeys += keys.filter { !seatKeys.contains($0) }
        }
    }
}
