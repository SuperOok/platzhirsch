import Foundation
import MapKit

/// Ein Kino aus der Suche in Apple Karten – zum Vorausfüllen von „Neues Kino“.
struct CinemaSuggestion: Identifiable, Hashable {
    let id = UUID()
    var name: String
    var city: String
    var address: String
    var website: String
    var latitude: Double?
    var longitude: Double?
}

/// Sucht Kinos über Apple Karten und gleicht mit der Liste der Cinfinity-Kinos ab.
enum CinemaLookup {

    /// Kinos zum Suchbegriff (Name, gern mit Ort). Zuerst nur Kinos, sonst allgemeine Orte.
    static func search(_ query: String) async -> [CinemaSuggestion] {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        guard trimmed.count >= 3 else { return [] }

        func run(cinemasOnly: Bool) async -> [MKMapItem] {
            let request = MKLocalSearch.Request()
            request.naturalLanguageQuery = cinemasOnly ? trimmed : "Kino \(trimmed)"
            request.resultTypes = .pointOfInterest
            if cinemasOnly { request.pointOfInterestFilter = MKPointOfInterestFilter(including: [.movieTheater]) }
            return (try? await MKLocalSearch(request: request).start())?.mapItems ?? []
        }

        var items = await run(cinemasOnly: true)
        if items.isEmpty { items = await run(cinemasOnly: false) }
        var seen = Set<String>()
        return items.prefix(8).compactMap { item -> CinemaSuggestion? in
            let name = item.name ?? trimmed
            let city = item.addressRepresentations?.cityName ?? ""
            let key = (name + city).lowercased()
            guard seen.insert(key).inserted else { return nil }
            var address = item.address?.shortAddress ?? item.address?.fullAddress ?? ""
            // „Holtenauer Straße 162, Kiel“ → „Holtenauer Straße 162“ (Ort steht in eigenem Feld).
            if !city.isEmpty, address.hasSuffix(", \(city)") { address.removeLast(city.count + 2) }
            return CinemaSuggestion(
                name: name,
                city: city,
                address: address,
                website: item.url.map(displayWebsite) ?? "",
                latitude: item.location.coordinate.latitude,
                longitude: item.location.coordinate.longitude
            )
        }
    }

    /// „https://www.metrokino-kiel.de/“ → „metrokino-kiel.de“
    private static func displayWebsite(_ url: URL) -> String {
        var s = url.absoluteString
        for prefix in ["https://", "http://", "www."] where s.hasPrefix(prefix) { s.removeFirst(prefix.count) }
        if s.hasSuffix("/") { s.removeLast() }
        return s
    }

    // MARK: - Cinfinity

    struct CinfinityCinema {
        let name: String
        let city: String
        let street: String
    }

    private static let listURL = URL(string: "https://cinfinity.de/teilnehmende-kinos/")!
    @MainActor private static var cachedList: [CinfinityCinema]?

    /// Nimmt das Kino bei Cinfinity teil? `nil`, wenn die Liste nicht geladen werden konnte.
    @MainActor
    static func cinfinity(name: String, city: String, address: String) async -> YesNo? {
        guard let list = await cinfinityList(), !list.isEmpty else { return nil }
        let n = fold(name), c = fold(city), street = streetKey(address.components(separatedBy: ",").first ?? "")
        let inCity = list.filter { c.isEmpty || fold($0.city) == c || fold($0.city).contains(c) || c.contains(fold($0.city)) }
        let match = inCity.contains { entry in
            let en = fold(entry.name)
            if let street, street == streetKey(entry.street) { return true }
            return en == n || en.contains(n) || n.contains(en) || sharesDistinctiveWord(en, n)
        }
        return match ? .yes : .no
    }

    @MainActor
    private static func cinfinityList() async -> [CinfinityCinema]? {
        if let cachedList { return cachedList }
        var request = URLRequest(url: listURL, timeoutInterval: 15)
        request.setValue("Mozilla/5.0 (iPhone; Platzhirsch)", forHTTPHeaderField: "User-Agent")
        guard let (data, _) = try? await URLSession.shared.data(for: request),
              let html = String(data: data, encoding: .utf8) else { return nil }
        let list = await Task.detached { parseCinfinity(html) }.value
        if !list.isEmpty { cachedList = list }
        return list
    }

    /// Jeder Eintrag beginnt mit einem Bild `alt="Name" class="kino-image"`, darauf folgen
    /// Straße, Postleitzahl und Ort als Text.
    nonisolated static func parseCinfinity(_ html: String) -> [CinfinityCinema] {
        let parts = html.components(separatedBy: "class=\"kino-image\"")
        guard parts.count > 1 else { return [] }
        var result: [CinfinityCinema] = []
        for i in 1..<parts.count {
            guard let altRange = parts[i - 1].range(of: #"alt="([^"]*)"\s*$"#, options: .regularExpression) else { continue }
            let name = decode(String(parts[i - 1][altRange]).replacingOccurrences(of: #"^alt=""#, with: "", options: .regularExpression)
                .replacingOccurrences(of: #""\s*$"#, with: "", options: .regularExpression))
            let text = parts[i].prefix(6000)
                .replacingOccurrences(of: #"<[^>]+>"#, with: "\n", options: .regularExpression)
            let lines = text.components(separatedBy: .newlines)
                .map { decode($0.trimmingCharacters(in: .whitespaces)) }
                .filter { !$0.isEmpty }
            guard let zipIndex = lines.firstIndex(where: { $0.range(of: #"^\d{5}$"#, options: .regularExpression) != nil }),
                  zipIndex + 1 < lines.count else { continue }
            let street = zipIndex > 0 ? lines[zipIndex - 1].trimmingCharacters(in: CharacterSet(charactersIn: ", ")) : ""
            result.append(CinfinityCinema(name: name, city: lines[zipIndex + 1], street: street))
        }
        return result
    }

    nonisolated private static func decode(_ s: String) -> String {
        s.replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&#8211;", with: "–")
            .replacingOccurrences(of: "&#038;", with: "&")
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&#039;", with: "'")
    }

    nonisolated private static func fold(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "de_DE"))
            .replacingOccurrences(of: "ß", with: "ss")
            .replacingOccurrences(of: "str.", with: "strasse")
            .trimmingCharacters(in: .whitespaces)
    }

    /// Straße und Hausnummer vergleichbar machen: „Holtenauer Straße 162-170“ und
    /// „Holtenauerstraße 162“ ergeben beide „holtenauerstrasse162“.
    nonisolated private static func streetKey(_ s: String) -> String? {
        let compact = fold(s).filter { $0.isLetter || $0.isNumber || $0 == "-" }
        guard let range = compact.range(of: #"^[a-z]+\d+"#, options: .regularExpression) else { return nil }
        return String(compact[range])
    }

    /// Gemeinsames Wort außer allgemeinen wie „Kino“ oder „Cinema“.
    nonisolated private static func sharesDistinctiveWord(_ a: String, _ b: String) -> Bool {
        let common: Set<String> = ["kino", "kinos", "cinema", "cinemas", "filmtheater", "theater", "lichtspiele",
                                   "center", "centre", "das", "der", "die", "im", "am", "und", "&", "-", "the"]
        let wa = Set(a.split { !$0.isLetter && !$0.isNumber }.map(String.init)).subtracting(common).filter { $0.count >= 4 }
        let wb = Set(b.split { !$0.isLetter && !$0.isNumber }.map(String.init)).subtracting(common).filter { $0.count >= 4 }
        return !wa.isDisjoint(with: wb)
    }
}
