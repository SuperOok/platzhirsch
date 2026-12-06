import Foundation
import SwiftData

/// Je Kino, Saal und Platz gibt es nur noch eine Bewertung. Ältere Mehrfachbewertungen
/// werden beim Start zu einer zusammengeführt: Die jüngste Angabe je Kriterium gewinnt,
/// Kommentare werden aneinandergehängt, das jüngste Foto bleibt.
enum RatingConsolidation {
    static func run(_ context: ModelContext) {
        guard let cinemas = try? context.fetch(FetchDescriptor<Cinema>()) else { return }
        for cinema in cinemas {
            for (_, group) in Dictionary(grouping: cinema.ratings, by: \.byBuddy) {
                mergeCinemaRatings(group, in: context)
            }
            for hall in cinema.halls {
                for (_, group) in Dictionary(grouping: hall.comments, by: \.byBuddy) {
                    mergeHallComments(group, in: context)
                }
                for (_, group) in Dictionary(grouping: hall.ratings, by: { "\($0.position.key)|\($0.byBuddy)" }) {
                    mergeSeatRatings(group, in: context)
                }
            }
        }
        if context.hasChanges { try? context.save() }
    }

    private static func joined(_ texts: [String]) -> String {
        var seen: [String] = []
        for t in texts.map({ $0.trimmingCharacters(in: .whitespacesAndNewlines) }) where !t.isEmpty && !seen.contains(t) {
            seen.append(t)
        }
        return seen.joined(separator: "\n\n")
    }

    private static func mergeSeatRatings(_ group: [SeatRating], in context: ModelContext) {
        guard group.count > 1 else { return }
        let sorted = group.sorted { $0.date > $1.date }
        let keep = sorted[0], older = sorted.dropFirst()
        for c in Criterion.allCases where keep.value(for: c) == 0 {
            keep[keyPath: c.keyPath] = older.map { $0.value(for: c) }.first { $0 > 0 } ?? 0
        }
        keep.comment = joined(sorted.map(\.comment))
        if keep.photoData == nil { keep.photoData = older.compactMap(\.photoData).first }
        older.forEach(context.delete)
    }

    private static func mergeHallComments(_ group: [HallComment], in context: ModelContext) {
        guard group.count > 1 else { return }
        let sorted = group.sorted { $0.date > $1.date }
        let keep = sorted[0], older = sorted.dropFirst()
        for t in HallTopic.allCases {
            let value = sorted.map { $0.value(for: t) }.first { $0 > 0 } ?? 0
            keep.setValue(value, for: t)
        }
        for f in HallFeature.allCases {
            keep.setAnswer(sorted.map { $0.answer(for: f) }.first { $0 != .unknown } ?? .unknown, for: f)
        }
        keep.rating = 0
        keep.topicRaw = "other"
        keep.text = joined(sorted.map(\.text))
        older.forEach(context.delete)
    }

    private static func mergeCinemaRatings(_ group: [CinemaRating], in context: ModelContext) {
        guard group.count > 1 else { return }
        let sorted = group.sorted { $0.date > $1.date }
        let keep = sorted[0], older = sorted.dropFirst()
        for c in CinemaCriterion.allCases where keep[keyPath: c.keyPath] == 0 {
            keep[keyPath: c.keyPath] = older.map { $0[keyPath: c.keyPath] }.first { $0 > 0 } ?? 0
        }
        for f in CinemaFeature.allCases where keep.answer(for: f) == .unknown {
            keep[keyPath: f.keyPath] = (older.map { $0.answer(for: f) }.first { $0 != .unknown } ?? .unknown).rawValue
        }
        keep.text = joined(sorted.map(\.text))
        older.forEach(context.delete)
    }
}
