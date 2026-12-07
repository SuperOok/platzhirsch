import Foundation
import Vision
import CoreGraphics

/// Aus einem Kinoticket gelesene Angaben. Alles optional – Tickets sehen überall anders aus.
nonisolated struct TicketInfo: Equatable {
    var cinemaName: String?
    var hallName: String?
    var rowLabel: String?
    var seatNumbers: [Int] = []
    var date: Date?
    var movieTitle: String?
    /// Name und Ort eines noch nicht angelegten Kinos (vom Sprachmodell auf dem Gerät).
    var suggestedCinemaName: String?
    var suggestedCity: String?
    /// Ob das Sprachmodell auf dem Gerät fehlende Angaben ergänzt hat.
    var usedAssistant = false
    /// Alle erkannten Zeilen (zum Nachsehen und für den Kinoabgleich).
    var lines: [String] = []
}

/// Texterkennung auf dem Gerät (Vision) und einfache Regeln für typische Ticket-Angaben.
nonisolated enum TicketReader {

    struct Line {
        let text: String
        /// Höhe der Zeile relativ zum Bild – große Schrift ist oft der Filmtitel.
        let height: Double
    }

    static func recognizeLines(in image: CGImage) async -> [Line] {
        await withCheckedContinuation { continuation in
            let request = VNRecognizeTextRequest { request, _ in
                let observations = (request.results as? [VNRecognizedTextObservation]) ?? []
                let lines = observations
                    .sorted { $0.boundingBox.maxY > $1.boundingBox.maxY }
                    .compactMap { obs -> Line? in
                        guard let text = obs.topCandidates(1).first?.string else { return nil }
                        return Line(text: text, height: obs.boundingBox.height)
                    }
                continuation.resume(returning: lines)
            }
            request.recognitionLevel = .accurate
            request.recognitionLanguages = ["de-DE", "en-US"]
            request.usesLanguageCorrection = true
            let handler = VNImageRequestHandler(cgImage: image)
            do {
                try handler.perform([request])
            } catch {
                continuation.resume(returning: [])
            }
        }
    }

    /// Liest ein Ticket und gleicht den Kinonamen mit bekannten Kinos ab.
    static func read(_ image: CGImage, knownCinemas: [String]) async -> TicketInfo {
        let lines = await recognizeLines(in: image)
        return parse(lines, knownCinemas: knownCinemas)
    }

    static func parse(_ lines: [Line], knownCinemas: [String]) -> TicketInfo {
        var info = TicketInfo(lines: lines.map(\.text))
        let joined = lines.map(\.text).joined(separator: "\n")
        var used = Set<Int>()

        // Kino: bekannter Name kommt im Text vor.
        let folded = fold(joined)
        info.cinemaName = knownCinemas
            .filter { !$0.isEmpty && folded.contains(fold($0)) }
            .max { $0.count < $1.count }
        if let name = info.cinemaName {
            for (i, l) in lines.enumerated() where fold(l.text).contains(fold(name)) { used.insert(i) }
        }

        // Saal
        if let m = firstMatch(#"(?i)\b(saal|kino|studio|hall|screen)[\s.:]*([0-9]{1,2}|[A-Z])\b"#, in: joined) {
            let word = m[1].lowercased()
            let label = word == "saal" || word == "hall" || word == "screen" ? "Saal" : m[1].capitalized
            info.hallName = "\(label) \(m[2].uppercased())"
        }

        // Reihe und Platz – zusammen („Reihe 9 Platz 6“, „R 9 / P 6“) oder einzeln. Beschriftung und Wert
        // dürfen durch Punkt, Doppelpunkt oder Zeilenumbruch getrennt sein („Sitz:\n3“).
        let sep = #"[\s.:]*"#
        let seatValue = #"([0-9]{1,3}(?:\s*(?:[-,+&]|und|bis)\s*[0-9]{1,3})*)"#
        // Alle Paare einsammeln („Reihe 3, Sitz 4 | Reihe 3, Sitz 3“); Plätze derselben Reihe zusammenfassen.
        let pairs = allMatches(#"(?i)\b(?:reihe|rh|row|r)"# + sep + #"([0-9]{1,2}|[A-Z]{1,2})\b\s*[,/|-]?\s*(?:sitzplatz|platz|sitz|seat|pl|p|s)"# + sep + seatValue, in: joined)
        if let first = pairs.first {
            let row = first[1].uppercased()
            info.rowLabel = row
            var seats: [Int] = []
            for pair in pairs where pair[1].uppercased() == row {
                for n in seatList(pair[2]) where !seats.contains(n) { seats.append(n) }
            }
            info.seatNumbers = seats.sorted()
        } else {
            if let m = firstMatch(#"(?i)\b(?:reihe|rh|row)"# + sep + #"([0-9]{1,2}|[A-Z]{1,2})\b"#, in: joined) {
                info.rowLabel = m[1].uppercased()
            }
            if let m = firstMatch(#"(?i)\b(?:sitzplatz|plätze|platz|sitze|sitz|seats?)"# + sep + seatValue, in: joined) {
                info.seatNumbers = seatList(m[1])
            }
        }

        // Spaltenform ohne Wert in derselben Zeile: „Tisch  Platz  Preis“ darüber, „1  4  4.00 Eur“ darunter.
        if info.seatNumbers.isEmpty { tableSeats(lines, into: &info) }

        info.date = date(in: joined)

        // Typischer Aufbau gedruckter Tickets: Filmtitel, darunter Datum und Uhrzeit, darunter der Saal
        // („Das Flüstern der Wälder“ / „09.03.26 19:45 Uhr“ / „Truffaut“).
        var positionalTitle: String?
        if let dateIndex = lines.firstIndex(where: { isDateLine($0.text) }) {
            if dateIndex > 0, !used.contains(dateIndex - 1), isTitleCandidate(lines[dateIndex - 1].text) {
                positionalTitle = lines[dateIndex - 1].text
                used.insert(dateIndex - 1)
            }
            if info.hallName == nil, dateIndex + 1 < lines.count, isHallCandidate(lines[dateIndex + 1].text) {
                info.hallName = tidyTitle(lines[dateIndex + 1].text)
                used.insert(dateIndex + 1)
            }
        }

        // Filmtitel mit Beschriftung („Vorstellung: Sneak Preview | FSK 16“, „Film: …“) hat Vorrang.
        if let m = firstMatch(#"(?im)^\s*(?:vorstellung|film|filmtitel|titel|movie|veranstaltung)\s*:\s*(.+)$"#, in: joined) {
            let title = m[1]
                .components(separatedBy: "|").first!
                .replacingOccurrences(of: #"(?i)\s*[-–(]?\s*(fsk|ab)\s*\d+.*$"#, with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespaces)
            if title.filter(\.isLetter).count >= 2 {
                info.movieTitle = tidyTitle(title)
                return info
            }
        }

        if let positionalTitle {
            info.movieTitle = tidyTitle(positionalTitle)
            return info
        }

        // Sonst: größte Schrift unter den Zeilen, die nichts anderes beschreiben.
        let candidates = lines.enumerated().filter { i, line in !used.contains(i) && isTitleCandidate(line.text) }
        if let best = candidates.max(by: { ($0.element.height, $0.element.text.count) < ($1.element.height, $1.element.text.count) }) {
            info.movieTitle = tidyTitle(best.element.text)
        }
        return info
    }

    private static let noise = #"(?i)(reihe|platz|sitz|saal|kino\s*\d|ticket|eintritt|karte|erwachsen|kind|ermäßig|preis|eur|€|mwst|ust|steuer|www|http|\.de\b|kasse|datum|uhr|beginn|einlass|vorstellung|bon|beleg|nr\.|str\.|straße|tel|danke|viel spa|fsk|ab \d+|loge|parkett|rang|online|barcode|vielen|\brow\b|\bseat|\bscreen\b|\bdruck\b|\btisch\b|gültig|aufbewahren|filmtheater)"#

    /// Zeile, die als Filmtitel in Frage kommt: keine Beschriftung, kaum Ziffern.
    private static func isTitleCandidate(_ text: String) -> Bool {
        let t = text.trimmingCharacters(in: .whitespaces)
        guard t.count >= 2 else { return false }
        if t.range(of: noise, options: .regularExpression) != nil { return false }
        if t.hasSuffix("...") || t.hasSuffix("…") { return false }   // abgeschnittene Betreffzeilen
        let digits = t.filter(\.isNumber).count
        return Double(digits) / Double(t.count) < 0.3 && t.filter(\.isLetter).count >= 3
    }

    /// Kurzer Name ohne Ziffern direkt unter dem Datum, z. B. „Truffaut“ oder „Kino 2“.
    private static func isHallCandidate(_ text: String) -> Bool {
        let t = text.trimmingCharacters(in: .whitespaces)
        guard (3...24).contains(t.count), t.filter(\.isLetter).count >= 3 else { return false }
        if t.range(of: noise, options: .regularExpression) != nil { return false }
        if t.range(of: #"(?i)^(platz|sitz|preis|reihe|row|seat|tisch|loge|parkett)\b"#, options: .regularExpression) != nil { return false }
        return t.split(separator: " ").count <= 3 && t.filter(\.isNumber).count <= 2
    }

    /// Zeile mit Datum und Uhrzeit („09.03.26 19:45 Uhr“).
    private static func isDateLine(_ text: String) -> Bool {
        text.range(of: #"\b[0-3]?[0-9]\.\s?[01]?[0-9]\.(?:\s?(?:20)?[0-9]{2})?.*\b([01]?[0-9]|2[0-3])[:.][0-5][0-9]\b"#,
                   options: .regularExpression) != nil
    }

    /// Plätze aus einer Tabelle: Überschriften („Tisch“, „Reihe“, „Platz“, „Preis“) in eigenen Zeilen,
    /// Werte darunter. Der Preis wird erkannt und übersprungen; bei zwei Zahlen ist die erste die Reihe
    /// bzw. der Tisch, die zweite der Platz.
    private static func tableSeats(_ lines: [Line], into info: inout TicketInfo) {
        let labels = lines.map { $0.text.trimmingCharacters(in: .whitespaces).lowercased() }
        guard let seatIndex = labels.firstIndex(where: { ["platz", "sitz", "sitzplatz", "seat"].contains($0) }) else { return }
        // Überschriften sind kurze Wörter ohne Ziffern rund um „Platz“ (OCR verliert gern Anfangsbuchstaben: „sch“).
        func isHeader(_ i: Int) -> Bool {
            let l = labels[i]
            return (2...9).contains(l.count) && l.allSatisfy(\.isLetter)
        }
        var start = seatIndex, end = seatIndex
        while start > 0, isHeader(start - 1) { start -= 1 }
        while end + 1 < labels.count, isHeader(end + 1) { end += 1 }
        let headers = labels[start...end]
        let rowWords = ["reihe", "tisch", "row", "rh"]
        let hasRow = headers.contains { h in rowWords.contains { $0 == h || ($0.hasSuffix(h) && h.count >= 2) } }

        // Werte: Zahlen in den folgenden Zeilen, Preise („4.00 Eur“, „12,50 €“) ausgenommen.
        var numbers: [Int] = []
        for line in lines[(end + 1)...].prefix(4) {
            let withoutPrice = line.text.replacingOccurrences(of: #"(?i)\d+[.,]\d{2}\s*(eur|€)?"#, with: " ", options: .regularExpression)
            let tokens = withoutPrice.split(whereSeparator: { !$0.isNumber })
            guard !tokens.isEmpty || withoutPrice != line.text else { break }
            numbers += tokens.compactMap { Int($0) }.filter { $0 < 1000 }
            if numbers.count >= 2 { break }
        }
        if hasRow, numbers.count >= 2 {
            info.rowLabel = String(numbers[0])
            info.seatNumbers = [numbers[1]]
        } else if let seat = numbers.first {
            info.seatNumbers = [seat]
        }
    }

    // MARK: - Datum

    private static let months: [String: Int] = [
        "jan": 1, "januar": 1, "january": 1, "jän": 1, "feb": 2, "februar": 2, "february": 2,
        "mär": 3, "mar": 3, "märz": 3, "maerz": 3, "march": 3, "apr": 4, "april": 4,
        "mai": 5, "may": 5, "jun": 6, "juni": 6, "june": 6, "jul": 7, "juli": 7, "july": 7,
        "aug": 8, "august": 8, "sep": 9, "sept": 9, "september": 9, "okt": 10, "oct": 10, "oktober": 10, "october": 10,
        "nov": 11, "november": 11, "dez": 12, "dec": 12, "dezember": 12, "december": 12,
    ]

    /// Datum der Vorstellung: „06.12.2026“, „6.12.“, „5. Dez“, „5. Dezember 2026“, „Dec 5“ –
    /// dazu eine Uhrzeit wie „19:45“. Ohne Jahr gilt das Jahr, in dem das Datum nicht weit
    /// in der Zukunft liegt (Tickets werden meist kurz vor oder nach dem Film fotografiert).
    static func date(in text: String, now: Date = .now) -> Date? {
        var day: Int?, month: Int?, year: Int?
        var dateText = ""
        if let m = firstMatch(#"\b([0-3]?[0-9])\.\s?([01]?[0-9])\.(?:\s?((?:20)?[0-9]{2})\b)?"#, in: text),
           let d = Int(m[1]), let mo = Int(m[2]), (1...31).contains(d), (1...12).contains(mo) {
            day = d; month = mo; year = Int(m[3]); dateText = m[0]
        } else if let m = allMatches(#"(?i)\b([0-3]?[0-9])\.?[ \t]*([a-zäö]{3,9})\.?(?:[ \t]+((?:20)[0-9]{2}))?"#, in: text)
                    .first(where: { months[$0[2].lowercased()] != nil && (1...31).contains(Int($0[1]) ?? 0) }) {
            day = Int(m[1]); month = months[m[2].lowercased()]; year = Int(m[3]); dateText = m[0]
        } else if let m = allMatches(#"(?i)\b([a-zäö]{3,9})\.?[ \t]+([0-3]?[0-9])\b(?:,?[ \t]+((?:20)[0-9]{2}))?"#, in: text)
                    .first(where: { months[$0[1].lowercased()] != nil && (1...31).contains(Int($0[2]) ?? 0) }) {
            day = Int(m[2]); month = months[m[1].lowercased()]; year = Int(m[3]); dateText = m[0]
        }
        if let y = year, y < 100 { year = y + 2000 }

        var hour: Int?, minute: Int?
        let timePattern = #"\b([01]?[0-9]|2[0-3])[:.]([0-5][0-9])\s*(?:uhr|h)?\b"#
        // 1. Uhrzeit direkt hinter dem Datum („23.12.26 20:30“)
        var t: [String]?
        if !dateText.isEmpty, let range = text.range(of: dateText) {
            let after = String(text[range.upperBound...].prefix(30))
            t = firstMatch(timePattern, in: after)
        }
        // 2. Uhrzeit mit Beschriftung („Beginn 20:15“, „Uhrzeit: 19:45“)
        if t == nil, let labeled = firstMatch(#"(?i)(?:uhrzeit|beginn|einlass|start|um)[\s.:]*([01]?[0-9]|2[0-3])[:.]([0-5][0-9])"#, in: text) {
            t = labeled
        }
        // 3. Sonst die erste Uhrzeit, die nicht allein in einer Zeile steht (Statusleiste eines Screenshots)
        //    und nicht Teil des Datums ist.
        if t == nil {
            let lines = text.components(separatedBy: .newlines)
            for line in lines where line.trimmingCharacters(in: .whitespaces).range(of: #"^\d{1,2}:\d{2}$"#, options: .regularExpression) == nil {
                if let m = firstMatch(timePattern, in: line, excluding: dateText.isEmpty ? nil : dateText) { t = m; break }
            }
        }
        if let t, let h = Int(t[1]), let mi = Int(t[2]) {
            hour = h; minute = mi
        }

        let calendar = Calendar.current
        guard day != nil || hour != nil else { return nil }
        var comps = calendar.dateComponents([.year, .month, .day], from: now)
        if let day, let month {
            comps.day = day
            comps.month = month
            if let year {
                comps.year = year
            } else if let candidate = calendar.date(from: DateComponents(year: comps.year, month: month, day: day)),
                      candidate.timeIntervalSince(now) > 60 * 86_400 {
                comps.year = (comps.year ?? 2000) - 1
            }
        }
        comps.hour = hour ?? 20
        comps.minute = minute ?? 0
        return calendar.date(from: comps)
    }

    // MARK: - Hilfen

    private static func fold(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            .replacingOccurrences(of: " ", with: "")
    }

    private static func tidyTitle(_ s: String) -> String {
        let t = s.trimmingCharacters(in: .whitespaces)
        // Titel in Großbuchstaben lesbarer machen.
        if t == t.uppercased(), t.count > 3 { return t.capitalized(with: Locale(identifier: "de_DE")) }
        // Erster Buchstabe groß („ruffaut“ → „Ruffaut“).
        if let first = t.first, first.isLowercase { return first.uppercased() + t.dropFirst() }
        return t
    }

    private static func seatList(_ s: String) -> [Int] {
        let numbers = s.components(separatedBy: CharacterSet.decimalDigits.inverted).compactMap(Int.init)
        if numbers.count == 2, s.range(of: #"-|bis"#, options: .regularExpression) != nil,
           numbers[1] > numbers[0], numbers[1] - numbers[0] < 10 {
            return Array(numbers[0]...numbers[1])
        }
        return numbers
    }

    private static func allMatches(_ pattern: String, in text: String) -> [[String]] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let ns = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).map { match in
            (0..<match.numberOfRanges).map { i in
                let r = match.range(at: i)
                return r.location == NSNotFound ? "" : ns.substring(with: r)
            }
        }
    }

    private static func firstMatch(_ pattern: String, in text: String, excluding: String? = nil) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let ns = text as NSString
        for match in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            let groups = (0..<match.numberOfRanges).map { i -> String in
                let r = match.range(at: i)
                return r.location == NSNotFound ? "" : ns.substring(with: r)
            }
            if let excluding, excluding.contains(groups[0]) { continue }
            return groups
        }
        return nil
    }
}
