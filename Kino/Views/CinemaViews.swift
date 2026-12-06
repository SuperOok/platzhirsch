import SwiftUI
import SwiftData

/// „140 Plätze · 6 bewertet · 2 vorgemerkt“
func hallSubtitle(_ hall: Hall, short: Bool = false) -> String {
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
                        guard let answer = rating?.answer(for: f), answer != .unknown else { return nil }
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
        .sheet(isPresented: $showingEdit) { CinemaEditView(cinema: cinema) }
        .sheet(isPresented: $showingAddHall) { HallEditView(cinema: cinema, hall: nil) }
        .sheet(isPresented: $showingRating) {
            CinemaRatingEditView(cinema: cinema, rating: cinema.rating)
        }
        .confirmationDialog("„\(deletingHall?.name ?? "")“ löschen?",
                            isPresented: Binding { deletingHall != nil } set: { if !$0 { deletingHall = nil } },
                            titleVisibility: .visible, presenting: deletingHall) { hall in
            Button("Löschen", role: .destructive) { context.delete(hall) }
        } message: { _ in
            Text("Saalplan, Bewertungen und Vormerkungen dieses Saals werden mit gelöscht.")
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
        target.text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        target.date = .now
        dismiss()
    }
}

struct CinemaEditView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let cinema: Cinema?

    @State private var name = ""
    @State private var city = ""
    @State private var notes = ""
    @State private var snackTip = ""
    @State private var website = ""
    @State private var address = ""
    @State private var photoData: Data?

    var body: some View {
        NavigationStack {
            Form {
                TextField("Name", text: $name)
                TextField("Ort", text: $city)
                TextField("Adresse (für die Karte, optional)", text: $address)
                    .textContentType(.fullStreetAddress)
                TextField("Website, z. B. schauburg.de", text: $website)
                    .keyboardType(.URL)
                    .textContentType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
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
            }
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
                    photoData = cinema.photoData
                }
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
        // Ort oder Adresse geändert: Kartenposition neu suchen.
        if newAddress != target.address || city != target.city {
            target.latitude = nil
            target.longitude = nil
        }
        target.address = newAddress
        target.city = city
        target.notes = notes
        target.snackTip = snackTip.trimmingCharacters(in: .whitespacesAndNewlines)
        target.website = website.trimmingCharacters(in: .whitespacesAndNewlines)

        if target.photoData != photoData { target.photoData = photoData }
        dismiss()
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
