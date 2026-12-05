import Foundation
import SwiftData
import UIKit

#if DEBUG
/// Beispieldaten zum Ausprobieren. Start mit Launch-Argument `-seedSampleData`.
enum SampleData {
    static func seedIfRequested(_ context: ModelContext) {
        guard ProcessInfo.processInfo.arguments.contains("-seedSampleData") else { return }
        let existing = (try? context.fetchCount(FetchDescriptor<Cinema>())) ?? 0
        guard existing == 0 else { return }

        let cinema = Cinema(name: "Schauburg", city: "Karlsruhe", notes: "Bar im Foyer, Parkhaus gegenüber.")
        context.insert(cinema)

        var layout = HallLayout(rows: 12, columns: 16, rowLetters: false, hidden: [])
        // Mittelgang zwischen Spalte 3 und 4 sowie 12 und 13, vordere Reihen schmaler.
        for row in 0..<12 {
            layout.hidden.insert(SeatPosition(row: row, column: 3).key)
            layout.hidden.insert(SeatPosition(row: row, column: 12).key)
        }
        for row in 0..<3 {
            for column in [0, 1, 14, 15] { layout.hidden.insert(SeatPosition(row: row, column: column).key) }
        }
        let hall = Hall(name: "Saal 1", layout: layout, notes: "Große Leinwand, gute Steigung ab Reihe 5.")
        context.insert(hall)
        hall.cinema = cinema

        let samples: [(Int, Int, [Int], String)] = [
            (7, 7, [5, 4, 4, 3, 4], "Perfekte Mitte, Leinwand füllt das Blickfeld."),
            (7, 8, [5, 4, 3, 3, 3], ""),
            (8, 6, [4, 5, 5, 4, 4], "Viel Beinfreiheit, Jacke passt auf den Nachbarsitz."),
            (2, 7, [2, 3, 3, 3, 4], "Zu nah, Nacken tut weh."),
            (11, 13, [3, 3, 5, 5, 5], "Hinten am Gang: ruhig, viel Ablage, Sicht ok."),
            (5, 2, [3, 4, 2, 2, 2], "Seitlich, Durchgangsverkehr zum Notausgang."),
        ]
        for (row, column, values, comment) in samples {
            let rating = SeatRating(position: SeatPosition(row: row, column: column))
            context.insert(rating)
            rating.hall = hall
            for (criterion, value) in zip(Criterion.allCases, values) {
                rating[keyPath: criterion.keyPath] = value
            }
            rating.comment = comment
            if row == 8 && column == 6 { rating.photoData = samplePhoto() }
            rating.date = .now.addingTimeInterval(-Double.random(in: 86_400...8_000_000))
        }

        let hallComments: [(HallTopic, Int, String)] = [
            (.climate, 2, "Klimaanlage bläst von oben links, im Winter Jacke anlassen."),
            (.sound, 5, "Dolby Atmos, sehr klar, angenehme Lautstärke."),
            (.cloakroom, 0, "Keine Garderobe, aber Haken an den Rückenlehnen."),
            (.drinks, 4, "Bestellung per Knopf am Platz, kommt bis zum Trailerende."),
        ]
        for (topic, stars, text) in hallComments {
            let comment = HallComment(topic: topic, text: text)
            context.insert(comment)
            comment.rating = stars
            comment.hall = hall
        }

        let night = MovieNight(date: .now.addingTimeInterval(3 * 86_400), movieTitle: "Dune: Teil Drei")
        context.insert(night)
        night.cinema = cinema
        night.hall = hall
        night.seat = SeatPosition(row: 8, column: 6)
        night.companions = "Anna, Tom"
    }

    /// Gezeichnetes Platzhalterbild: Leinwand und Sitzreihen davor.
    private static func samplePhoto() -> Data? {
        let size = CGSize(width: 1200, height: 800)
        let image = UIGraphicsImageRenderer(size: size).image { ctx in
            UIColor(white: 0.08, alpha: 1).setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            UIColor(red: 0.75, green: 0.82, blue: 0.95, alpha: 1).setFill()
            ctx.fill(CGRect(x: 180, y: 120, width: 840, height: 360))
            UIColor(red: 0.35, green: 0.08, blue: 0.1, alpha: 1).setFill()
            for row in 0..<3 {
                let y = 560 + CGFloat(row) * 80
                for seat in 0..<12 {
                    let x = CGFloat(seat) * 104 - CGFloat(row) * 30
                    UIBezierPath(roundedRect: CGRect(x: x, y: y, width: 90, height: 120), cornerRadius: 20).fill()
                }
            }
        }
        return image.jpegData(compressionQuality: 0.8)
    }
}
#endif
