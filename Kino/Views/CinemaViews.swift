import SwiftUI
import SwiftData

/// „140 Plätze · 6 bewertet · 2 vorgemerkt“
func hallSubtitle(_ hall: Hall, short: Bool = false) -> String {
    guard hall.hasPlan else { return "Ohne Saalplan" }
    var parts = ["\(hall.layout.seatCount) Plätze"]
    if short { return parts[0] }
    let rated = hall.ratingsByPosition.count
    if rated > 0 { parts.append("\(rated) bewertet") }
    let marked = hall.bookmarks.count
    if marked > 0 { parts.append("\(marked) vorgemerkt") }
    return parts.joined(separator: " · ")
}

struct CinemaDetailView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismissDetail
    @Bindable var cinema: Cinema
    @State private var showingEdit = false
    @State private var showingAddHall = false
    @State private var showingRating = false
    @State private var showingDetails = false
    @State private var viewingPhoto: PhotoItem?
    @State private var deletingHall: Hall?

    var body: some View {
        List {
            if let data = cinema.photoData, let image = UIImage(data: data) {
                Section {
                    Button { viewingPhoto = PhotoItem(data: data) } label: {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                            .frame(height: 190)
                            .frame(maxWidth: .infinity)
                            .clipped()
                    }
                    .buttonStyle(.plain)
                    .listRowInsets(EdgeInsets())
                }
            }

            if cinema.isSingleHall {
                singleHallSections
            } else {
                Section {
                    ScrollView(.horizontal) {
                        HStack(alignment: .top, spacing: 6) {
                            ForEach(cinema.sortedHalls) { hall in
                                NavigationLink(value: hall) { HallDoor(hall: hall) }
                                    .buttonStyle(.plain)
                                    .contextMenu {
                                        Button("Saal löschen", systemImage: "trash", role: .destructive) { deletingHall = hall }
                                    }
                            }
                            Button { showingAddHall = true } label: { AddHallDoor() }
                                .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                    }
                    .scrollIndicators(.hidden)
                    .cardRow()
                } header: {
                    Text("Säle")
                }

                Section {
                    let rating = cinema.rating
                    RatingCard(
                        hasRating: rating != nil,
                        overall: rating?.overall,
                        items: CinemaCriterion.allCases.map {
                            RatingCardItem(id: $0.rawValue, title: $0.title, symbol: $0.symbol,
                                           value: rating?[keyPath: $0.keyPath] ?? 0)
                        },
                        features: CinemaFeature.allCases.compactMap { f in
                            let answer = cinema.latestAnswer(for: f)
                            guard answer != .unknown else { return nil }
                            return RatingFeatureItem(id: f.rawValue, title: f.title, symbol: f.symbol, answer: answer)
                        },
                        comment: rating?.text ?? "",
                        date: rating?.date,
                        emptyHint: "Filmangebot, Snacks, Sauberkeit, Atmosphäre und Service bewerten.",
                        isExpanded: $showingDetails,
                        rateTitle: "Kino bewerten"
                    ) { showingRating = true }
                    .cardRow()
                    if let buddy = cinema.buddyRating {
                        BuddyRatingRow(
                            overall: buddy.overall,
                            items: CinemaCriterion.allCases.map { .init(id: $0.rawValue, symbol: $0.symbol, title: $0.title, value: buddy[keyPath: $0.keyPath]) },
                            comment: buddy.text
                        )
                    }
                } header: {
                    Text("Das Kino")
                }
            }

            CinemaVisitsSection(cinema: cinema)

            if !cinema.snackTip.isEmpty {
                Section("Snack-Empfehlung") {
                    Label {
                        Text(cinema.snackTip)
                    } icon: {
                        Image(systemName: "popcorn.fill").foregroundStyle(Theme.gold)
                    }
                }
            }

            if !cinema.city.isEmpty || !cinema.notes.isEmpty || cinema.websiteURL != nil {
                Section {
                    if let url = cinema.websiteURL {
                        Link(destination: url) {
                            HStack {
                                Label {
                                    Text(url.host() ?? url.absoluteString)
                                } icon: {
                                    Image(systemName: "globe").foregroundStyle(Theme.gold)
                                }
                                Spacer()
                                Image(systemName: "arrow.up.right")
                                    .font(.footnote.bold())
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .tint(.primary)
                    }
                    if !cinema.city.isEmpty {
                        LabeledContent("Ort", value: cinema.city)
                    }
                    if !cinema.notes.isEmpty {
                        Text(cinema.notes)
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(VelvetBackdrop())
        .navigationTitle(cinema.name)
        .fullScreenCover(item: $viewingPhoto) { PhotoViewer(item: $0) }
        .toolbar {
            Button("Bearbeiten", systemImage: "pencil") { showingEdit = true }
        }
        .sheet(isPresented: $showingEdit) {
            CinemaEditView(cinema: cinema) {
                // Erst zurück zur Liste, dann löschen – die Ansicht greift sonst auf das gelöschte Kino zu.
                let cinema = cinema
                dismissDetail()
                Task {
                    try? await Task.sleep(for: .milliseconds(500))
                    cinema.delete(from: context)
                }
            }
        }
        .sheet(isPresented: $showingAddHall) { HallEditView(cinema: cinema, hall: cinema.onlyHall) }
        .sheet(isPresented: $showingRating) {
            if cinema.isSingleHall {
                CombinedRatingEditView(cinema: cinema)
            } else {
                CinemaRatingEditView(cinema: cinema, rating: cinema.rating)
            }
        }
        .confirmationDialog("„\(deletingHall?.name ?? "")“ löschen?",
                            isPresented: Binding { deletingHall != nil } set: { if !$0 { deletingHall = nil } },
                            titleVisibility: .visible, presenting: deletingHall) { hall in
            Button("Löschen", role: .destructive) { hall.delete(from: context) }
        } message: { hall in
            Text(HallEditView.deleteMessage(for: hall))
        }
    }

    /// Ein-Saal-Kino: der Saal selbst statt der Türen, darunter eine gemeinsame Bewertung.
    @ViewBuilder
    private var singleHallSections: some View {
        Section {
            if let hall = cinema.onlyHall, hall.hasPlan {
                NavigationLink(value: hall) { SingleHallCard(hall: hall) }
                    .navigationLinkIndicatorVisibility(.hidden)
                    .buttonStyle(.plain)
                    .cardRow()
            } else {
                Button { showingAddHall = true } label: { AddPlanCard() }
                    .buttonStyle(.plain)
                    .cardRow()
            }
        } header: {
            Text("Ein-Saal-Kino")
        }
        Section {
            CombinedRatingRows(cinema: cinema, isExpanded: $showingDetails) { showingRating = true }
        } header: {
            Text("Kino & Saal")
        }
    }
}

struct CinemaRatingEditView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let cinema: Cinema
    var rating: CinemaRating? = nil

    @State private var values: [CinemaCriterion: Int] = [:]
    @State private var answers: [CinemaFeature: YesNo] = [:]
    @State private var text = ""
    @State private var confirmingDelete = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(CinemaCriterion.allCases) { c in
                        StarCriterionRow(title: c.title, symbol: c.symbol, hint: c.hint,
                                         value: Binding { values[c] ?? 0 } set: { values[c] = $0 })
                    }
                } header: {
                    Text("Bewertung")
                } footer: {
                    Text("Nicht bewertete Kriterien zählen nicht in den Schnitt.")
                }
                Section("Ausstattung") {
                    ForEach(CinemaFeature.allCases) { f in
                        YesNoRow(title: f.title, symbol: f.symbol, hint: f.hint,
                                 answer: Binding { answers[f] ?? .unknown } set: { answers[f] = $0 })
                    }
                }
                Section("Kommentar") {
                    TextField("Was macht das Kino aus?", text: $text, axis: .vertical)
                        .lineLimit(3...10)
                }
                if rating != nil {
                    DeleteRatingButton(confirming: $confirmingDelete) {
                        if let rating { context.delete(rating) }
                        dismiss()
                    }
                }
            }
            .navigationTitle(rating == nil ? "Kino bewerten" : "Bewertung anpassen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Sichern", role: .confirm) { save() }
                        .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                  && values.values.allSatisfy { $0 == 0 }
                                  && answers.values.allSatisfy { $0 == .unknown })
                }
            }
            .onAppear {
                if let rating {
                    for c in CinemaCriterion.allCases { values[c] = rating[keyPath: c.keyPath] }
                    for f in CinemaFeature.allCases { answers[f] = rating.answer(for: f) }
                    text = rating.text
                }
                answers[.cinfinity] = cinema.latestAnswer(for: .cinfinity)
            }
        }
    }

    private func save() {
        let target = rating ?? {
            let r = CinemaRating()
            context.insert(r)
            r.cinema = cinema
            return r
        }()
        for c in CinemaCriterion.allCases { target[keyPath: c.keyPath] = values[c] ?? 0 }
        for f in CinemaFeature.allCases { target[keyPath: f.keyPath] = (answers[f] ?? .unknown).rawValue }
        cinema.cinfinity = (answers[.cinfinity] ?? .unknown).rawValue
        target.text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        target.date = .now
        dismiss()
    }
}

struct CinemaEditView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let cinema: Cinema?
    /// Wird nach bestätigtem Löschen aufgerufen; ohne Angabe gibt es keinen Löschen-Knopf.
    var onDelete: (() -> Void)? = nil
    @State private var confirmingDelete = false

    @State private var name = ""
    @State private var city = ""
    @State private var notes = ""
    @State private var snackTip = ""
    @State private var website = ""
    @State private var address = ""
    @State private var photoData: Data?
    @State private var cinfinity: YesNo = .unknown
    @State private var singleHall = false
    @State private var latitude: Double?
    @State private var longitude: Double?
    @State private var suggestions: [CinemaSuggestion] = []
    @State private var appliedName: String?
    @State private var cinfinityState: CinfinityState = .idle

    enum CinfinityState: Equatable { case idle, checking, found(YesNo), failed }

    var body: some View {
        NavigationStack {
            Form {
                TextField("Name, z. B. Metro Kino Kiel", text: $name)
                    .autocorrectionDisabled()
                if !suggestions.isEmpty {
                    Section {
                        ForEach(suggestions) { suggestion in
                            Button { apply(suggestion) } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: "film")
                                        .foregroundStyle(Theme.gold)
                                        .frame(width: 24)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(suggestion.name).foregroundStyle(.primary)
                                        Text([suggestion.address, suggestion.city].filter { !$0.isEmpty }.joined(separator: " · "))
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Image(systemName: "arrow.down.doc")
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .tint(.primary)
                        }
                    } header: {
                        Text("Gefunden in Apple Karten")
                    } footer: {
                        Text("Antippen übernimmt Name, Ort, Adresse, Website und Kartenposition – danach lässt sich alles ändern.")
                    }
                }
                TextField("Ort", text: $city)
                TextField("Adresse (für die Karte, optional)", text: $address)
                    .textContentType(.fullStreetAddress)
                TextField("Website, z. B. schauburg.de", text: $website)
                    .keyboardType(.URL)
                    .textContentType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Section {
                    YesNoRow(title: CinemaFeature.cinfinity.title, symbol: CinemaFeature.cinfinity.symbol,
                             hint: CinemaFeature.cinfinity.hint, answer: $cinfinity)
                } footer: {
                    switch cinfinityState {
                    case .idle: EmptyView()
                    case .checking: Text("Teilnehmende Kinos auf cinfinity.de werden geprüft …")
                    case .found(.yes): Text("Laut cinfinity.de nimmt dieses Kino teil.")
                    case .found: Text("Auf cinfinity.de nicht als teilnehmendes Kino gefunden.")
                    case .failed: Text("cinfinity.de war nicht erreichbar.")
                    }
                }
                Section {
                    Toggle(isOn: $singleHall) {
                        Label("Nur ein Saal", systemImage: "1.square")
                    }
                    .disabled(hasSeveralHalls)
                } footer: {
                    Text(hasSeveralHalls
                         ? "Dieses Kino hat \(cinema?.halls.count ?? 0) Säle. Zum Einschalten darf höchstens einer angelegt sein."
                         : "Der Saalplan steht dann direkt auf der Kinoseite, Kino und Saal werden zusammen bewertet.")
                }
                Section {
                    TextField("z. B. Karamell-Popcorn, halb/halb", text: $snackTip, axis: .vertical)
                        .lineLimit(1...4)
                } header: {
                    Label("Snack-Empfehlung", systemImage: "popcorn")
                }
                SeatPhotoSection(photoData: $photoData,
                                 footer: "Foto vom Kino, z. B. Fassade oder Foyer – erscheint auf dem Ticket der Startseite.")
                Section("Notizen") {
                    TextField("Parken, Bar, Besonderheiten …", text: $notes, axis: .vertical)
                        .lineLimit(3...8)
                }
                if let cinema, onDelete != nil {
                    Section {
                        Button("Kino löschen", systemImage: "trash", role: .destructive) { confirmingDelete = true }
                    } footer: {
                        Text(Self.deleteMessage(for: cinema))
                    }
                }
            }
            .confirmationDialog("„\(cinema?.name ?? "")“ löschen?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                Button("Kino löschen", role: .destructive) {
                    dismiss()
                    onDelete?()
                }
            } message: {
                if let cinema { Text(Self.deleteMessage(for: cinema)) }
            }
            .task(id: name) { await searchSuggestions() }
            .navigationTitle(cinema == nil ? "Neues Kino" : "Kino bearbeiten")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Sichern", role: .confirm) { save() }
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear {
                if let cinema {
                    name = cinema.name
                    city = cinema.city
                    notes = cinema.notes
                    snackTip = cinema.snackTip
                    website = cinema.website
                    address = cinema.address
                    cinfinity = cinema.latestAnswer(for: .cinfinity)
                    singleHall = cinema.isSingleHall
                    latitude = cinema.latitude
                    longitude = cinema.longitude
                    appliedName = cinema.name
                    photoData = cinema.photoData
                }
            }
        }
    }

    private var hasSeveralHalls: Bool { (cinema?.halls.count ?? 0) > 1 }

    /// Vorschläge erst nach kurzer Tipp-Pause suchen; nicht nach Übernahme eines Vorschlags.
    private func searchSuggestions() async {
        let query = name.trimmingCharacters(in: .whitespaces)
        guard query != appliedName, query.count >= 3 else { suggestions = []; return }
        try? await Task.sleep(for: .milliseconds(450))
        guard !Task.isCancelled else { return }
        let found = await CinemaLookup.search(query)
        guard !Task.isCancelled else { return }
        withAnimation { suggestions = found }
    }

    private func apply(_ suggestion: CinemaSuggestion) {
        name = suggestion.name
        appliedName = suggestion.name
        if !suggestion.city.isEmpty { city = suggestion.city }
        if !suggestion.address.isEmpty { address = suggestion.address }
        if !suggestion.website.isEmpty { website = suggestion.website }
        latitude = suggestion.latitude
        longitude = suggestion.longitude
        withAnimation { suggestions = [] }
        cinfinityState = .checking
        Task {
            if let answer = await CinemaLookup.cinfinity(name: suggestion.name, city: suggestion.city, address: suggestion.address) {
                cinfinity = answer
                cinfinityState = .found(answer)
            } else {
                cinfinityState = .failed
            }
        }
    }

    private func save() {
        let target = cinema ?? {
            let c = Cinema(name: name)
            context.insert(c)
            return c
        }()
        target.name = name.trimmingCharacters(in: .whitespaces)
        let newAddress = address.trimmingCharacters(in: .whitespacesAndNewlines)
        if let latitude, let longitude, latitude != target.latitude || longitude != target.longitude {
            // Position aus der Kartensuche übernehmen.
            target.latitude = latitude
            target.longitude = longitude
        } else if newAddress != target.address || city != target.city {
            // Ort oder Adresse geändert: Kartenposition neu suchen.
            target.latitude = nil
            target.longitude = nil
        }
        target.address = newAddress
        target.cinfinity = cinfinity.rawValue
        if singleHall != target.singleHall, !hasSeveralHalls {
            target.singleHall = singleHall
            target.singleHallDate = .now
        }
        target.city = city
        target.notes = notes
        target.snackTip = snackTip.trimmingCharacters(in: .whitespacesAndNewlines)
        target.website = website.trimmingCharacters(in: .whitespacesAndNewlines)

        if target.photoData != photoData { target.photoData = photoData }
        dismiss()
    }
}

extension CinemaEditView {
    static func deleteMessage(for cinema: Cinema) -> String {
        let visits = cinema.visits.count
        let halls = cinema.halls.count
        var parts: [String] = []
        if halls > 0 { parts.append("\(halls) \(halls == 1 ? "Saal" : "Säle") mit Saalplan und Platzbewertungen") }
        if visits > 0 { parts.append("\(visits) \(visits == 1 ? "Kinobesuch" : "Kinobesuche")") }
        parts.append("die Kinobewertung")
        let list = parts.count > 1 ? parts.dropLast().joined(separator: ", ") + " und " + parts.last! : parts[0]
        return "Gelöscht werden auch \(list). Das lässt sich nicht rückgängig machen."
    }
}

struct ScoreBadge: View {
    let score: Double

    var body: some View {
        Text(score.scoreText)
            .font(.caption.bold().monospacedDigit())
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(ScoreColor.color(for: score), in: Capsule())
            .foregroundStyle(.white)
    }
}
