import Foundation
import SwiftData
import UIKit

#if DEBUG
/// Beispieldaten zum Ausprobieren. Start mit Launch-Argument `-seedSampleData`.
enum SampleData {
    /// Testhilfe: Start mit `-seedPlannedVisits` legt einen anstehenden und einen fälligen geplanten Besuch an.
    static func seedPlannedVisitsIfRequested(_ context: ModelContext) {
        guard ProcessInfo.processInfo.arguments.contains("-seedPlannedVisits"),
              let cinema = try? context.fetch(FetchDescriptor<Cinema>()).first(where: { $0.name == "Schauburg" }) else { return }
        let upcoming = Visit(date: .now.addingTimeInterval(2 * 86_400), movieTitle: "Das Kanu des Manitu")
        upcoming.planned = true
        upcoming.seatKeys = ["8:6", "8:7"]
        let due = Visit(date: .now.addingTimeInterval(-4 * 3600), movieTitle: "Zoomania 2")
        due.planned = true
        due.reminderID = "sample-due"   // zum Testen der Mitteilung: simctl push mit {"visit": "sample-due"}
        for v in [upcoming, due] {
            context.insert(v)
            v.cinema = cinema
            v.hall = cinema.halls.first
        }
        // Wie beim Erfassen: Erinnerung einplanen (fragt dabei nach der Erlaubnis für Mitteilungen).
        Task { await VisitReminder.schedule(upcoming) }
    }

    /// Relative Pfade beziehen sich auf den Dokumente-Ordner der App (für Dateien, die per
    /// `devicectl device copy to` aufs Gerät kopiert wurden).
    private static func resolve(_ path: String) -> URL {
        if path.hasPrefix("/") { return URL(fileURLWithPath: path) }
        return URL.documentsDirectory.appending(path: path)
    }

    /// Testhilfe: Start mit `-importBuddyPackage <Pfad>` liest ein Kino-Paket ein.
    static func importBuddyPackageIfRequested(_ context: ModelContext) {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-importBuddyPackage"), i + 1 < args.count,
              let package = try? BuddyExchange.readFile(resolve(args[i + 1])) else { return }
        if let summary = try? BuddyExchange.importPackage(package, into: context), !summary.sender.isEmpty {
            UserDefaults.standard.set(summary.sender, forKey: "buddyName")
        }
    }

    static func seedIfRequested(_ context: ModelContext) {
        guard ProcessInfo.processInfo.arguments.contains("-seedSampleData") else { return }
        let existing = (try? context.fetchCount(FetchDescriptor<Cinema>())) ?? 0
        guard existing == 0 else { return }

        let cinema = Cinema(name: "Schauburg", city: "Karlsruhe", notes: "Bar im Foyer, Parkhaus gegenüber.")
        cinema.snackTip = "Süßes Popcorn mit Meersalz, dazu ein Bier von der Bar"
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
            (7, 7, [5, 4, 3, 4, 3, 4], "Perfekte Mitte, Leinwand füllt das Blickfeld."),
            (7, 8, [5, 4, 3, 3, 3, 3], ""),
            (8, 6, [4, 5, 5, 5, 4, 4], "Viel Beinfreiheit, Jacke passt auf den Nachbarsitz."),
            (2, 7, [2, 3, 4, 3, 3, 4], "Zu nah, Nacken tut weh."),
            (11, 13, [3, 3, 2, 5, 5, 5], "Hinten am Gang: ruhig, viel Ablage, Sicht ok."),
            (5, 2, [3, 4, 3, 2, 2, 2], "Seitlich, Durchgangsverkehr zum Notausgang."),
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

        hall.bookmarkedCells = [SeatPosition(row: 6, column: 9).key, SeatPosition(row: 9, column: 7).key]

        let hallComment = HallComment(text: "Klimaanlage bläst von oben links, Jacke anlassen. Sound sehr klar. "
            + "Keine Garderobe, aber Haken an den Rückenlehnen; Getränke per Knopf am Platz.")
        context.insert(hallComment)
        hallComment.hall = hall
        for (topic, stars) in [(HallTopic.climate, 2), (.sound, 5), (.picture, 4), (.cleanliness, 4), (.flair, 5)] {
            hallComment.setValue(stars, for: topic)
        }
        hallComment.setAnswer(.no, for: .cloakroom)
        hallComment.setAnswer(.yes, for: .drinkService)

        let cinemaRating = CinemaRating()
        context.insert(cinemaRating)
        cinemaRating.cinema = cinema
        cinemaRating.filmSelection = 5
        cinemaRating.snacks = 3
        cinemaRating.cleanliness = 4
        cinemaRating.atmosphere = 5
        cinemaRating.priceValue = 4
        cinemaRating.service = 5
        cinemaRating.adSelection = 3
        cinemaRating.hasBar = YesNo.yes.rawValue
        cinemaRating.hasCinfinity = YesNo.yes.rawValue
        cinemaRating.text = "Programmkino mit vielen OmU-Vorstellungen, schöne alte Bar im Foyer."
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
