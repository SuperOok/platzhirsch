import Foundation
import FoundationModels

/// Ergänzt die regelbasierte Ticket-Erkennung mit dem Sprachmodell auf dem Gerät
/// (Apple Intelligence, Foundation Models). Läuft offline. Nur Felder, die die Regeln nicht
/// gefunden haben, werden aus der Antwort übernommen. Ohne Apple Intelligence passiert nichts.
nonisolated enum TicketAssistant {

    @Generable
    struct Fields {
        @Guide(description: "Name des Kinos ohne Ort, z. B. \"Metro Kino\" oder \"Schauburg\". Leer, wenn nicht erkennbar.")
        var cinemaName: String
        @Guide(description: "Stadt des Kinos, z. B. \"Kiel\". Leer, wenn nicht erkennbar.")
        var city: String
        @Guide(description: "Saal mit Bezeichnung, z. B. \"Saal 2\" oder \"Kino 4\". Leer, wenn nicht erkennbar.")
        var hall: String
        @Guide(description: "Reihe als Zahl oder Buchstabe, z. B. \"7\" oder \"G\". Leer, wenn nicht erkennbar.")
        var row: String
        @Guide(description: "Platz- bzw. Sitznummern auf dem Ticket. Leer, wenn nicht erkennbar.")
        var seats: [Int]
        @Guide(description: "Titel des Films, so wie auf dem Ticket. Leer, wenn nicht erkennbar.")
        var movieTitle: String
        @Guide(description: "Datum der Vorstellung als JJJJ-MM-TT. Fehlt das Jahr, das angegebene Referenzjahr verwenden. Leer, wenn nicht erkennbar.")
        var date: String
        @Guide(description: "Beginn der Vorstellung als HH:MM im 24-Stunden-Format. Leer, wenn nicht erkennbar.")
        var time: String
    }

    static var isAvailable: Bool {
        SystemLanguageModel.default.availability == .available
    }

    /// Füllt fehlende Felder in `info` aus dem erkannten Text.
    static func complete(_ info: TicketInfo, now: Date = .now) async -> TicketInfo {
        guard isAvailable, !info.lines.isEmpty, isIncomplete(info) else { return info }
        let year = Calendar.current.component(.year, from: now)
        let session = LanguageModelSession(instructions: """
            Aus dem per Texterkennung gelesenen Text eines Kinotickets werden Angaben herausgesucht. \
            Nur Angaben übernehmen, die im Text stehen; nichts erfinden. Referenzjahr: \(year).
            """)
        let prompt = "Text des Tickets:\n" + info.lines.joined(separator: "\n")
        guard let fields = try? await session.respond(to: prompt, generating: Fields.self).content else { return info }
        return merge(info, fields, now: now)
    }

    private static func isIncomplete(_ info: TicketInfo) -> Bool {
        info.cinemaName == nil || info.hallName == nil || info.rowLabel == nil
            || info.seatNumbers.isEmpty || info.movieTitle == nil || info.date == nil
    }

    private static func merge(_ info: TicketInfo, _ f: Fields, now: Date) -> TicketInfo {
        var result = info
        let allText = info.lines.joined(separator: " ").lowercased()
        /// Nur übernehmen, was tatsächlich im Text vorkommt – schützt vor erfundenen Angaben.
        func present(_ value: String) -> String? {
            let v = value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !v.isEmpty else { return nil }
            let words = v.lowercased().split(separator: " ").filter { $0.count > 1 }
            return words.allSatisfy { allText.contains($0) } ? v : nil
        }

        if result.cinemaName == nil, result.suggestedCinemaName == nil { result.suggestedCinemaName = present(f.cinemaName) }
        if result.suggestedCity == nil { result.suggestedCity = present(f.city) }
        if result.hallName == nil, let hall = present(f.hall) { result.hallName = numeralsToDigits(hall) }
        if result.rowLabel == nil, let row = present(f.row) {
            // „R7“, „Reihe 7“ → „7“
            let cleaned = row.replacingOccurrences(of: #"(?i)^(reihe|row|r)\.?\s*"#, with: "", options: .regularExpression)
            if (1...2).contains(cleaned.count), cleaned.allSatisfy({ $0.isNumber || $0.isLetter }) {
                result.rowLabel = cleaned.uppercased()
            }
        }
        if result.seatNumbers.isEmpty {
            result.seatNumbers = f.seats.filter { $0 > 0 && $0 < 200 && allText.contains(String($0)) }
        }
        if result.movieTitle == nil { result.movieTitle = present(f.movieTitle) }

        if result.date == nil {
            let parts = f.date.split(separator: "-").compactMap { Int($0) }
            let time = f.time.split(separator: ":").compactMap { Int($0) }
            if parts.count == 3, (1...12).contains(parts[1]), (1...31).contains(parts[2]) {
                var comps = DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 20, minute: 0)
                if time.count == 2, time[0] < 24, time[1] < 60 { comps.hour = time[0]; comps.minute = time[1] }
                result.date = Calendar.current.date(from: comps)
            }
        }
        result.usedAssistant = true
        return result
    }

    /// „Saal Zwei“ → „Saal 2“, damit der Abgleich mit vorhandenen Sälen klappt.
    private static func numeralsToDigits(_ s: String) -> String {
        let words = ["eins": 1, "ein": 1, "zwei": 2, "drei": 3, "vier": 4, "fünf": 5, "sechs": 6, "sieben": 7,
                     "acht": 8, "neun": 9, "zehn": 10, "elf": 11, "zwölf": 12]
        return s.split(separator: " ").map { word in
            words[word.lowercased()].map(String.init) ?? String(word)
        }.joined(separator: " ")
    }
}
