import SwiftUI
import SwiftData

struct CinemaListView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Cinema.name) private var cinemas: [Cinema]
    @State private var showingAdd = false

    var body: some View {
        NavigationStack {
            List {
                ForEach(cinemas) { cinema in
                    NavigationLink(value: cinema) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(cinema.name).font(.headline)
                                Text(subtitle(cinema))
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if let overall = cinema.overall { ScoreBadge(score: overall) }
                        }
                    }
                }
                .onDelete { offsets in
                    offsets.map { cinemas[$0] }.forEach(context.delete)
                }
            }
            .overlay {
                if cinemas.isEmpty {
                    ContentUnavailableView {
                        Label("Noch keine Kinos", systemImage: "film.stack")
                    } description: {
                        Text("Lieblingskinos anlegen und ihre Säle dokumentieren.")
                    } actions: {
                        Button("Kino hinzufügen") { showingAdd = true }
                            .buttonStyle(.borderedProminent)
                    }
                }
            }
            .navigationTitle("Kinos")
            .navigationDestination(for: Cinema.self) { CinemaDetailView(cinema: $0) }
            .navigationDestination(for: Hall.self) { HallDetailView(hall: $0) }
            .toolbar {
                Button("Kino hinzufügen", systemImage: "plus") { showingAdd = true }
            }
            .sheet(isPresented: $showingAdd) { CinemaEditView(cinema: nil) }
        }
    }

    private func subtitle(_ cinema: Cinema) -> String {
        let halls = cinema.halls.count == 1 ? "1 Saal" : "\(cinema.halls.count) Säle"
        return [cinema.city, halls].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

struct CinemaDetailView: View {
    @Environment(\.modelContext) private var context
    @Bindable var cinema: Cinema
    @State private var showingEdit = false
    @State private var showingAddHall = false
    @State private var editingRating: CinemaRatingTarget?
    @State private var showingRatings = false
    @State private var showingCriteria = false

    var body: some View {
        List {
            Section("Säle") {
                ForEach(cinema.sortedHalls) { hall in
                    NavigationLink(value: hall) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(hall.name)
                                Text("\(hall.layout.seatCount) Plätze · \(hall.ratings.count) Bewertungen")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if let best = hall.rankedSeats(by: nil).first {
                                ScoreBadge(score: best.average)
                            }
                        }
                    }
                }
                .onDelete { offsets in
                    let halls = cinema.sortedHalls
                    offsets.map { halls[$0] }.forEach(context.delete)
                }
                Button("Saal hinzufügen", systemImage: "plus") { showingAddHall = true }
            }

            Section {
                if let overall = cinema.overall {
                    DisclosureGroup(isExpanded: $showingCriteria) {
                        ForEach(CinemaCriterion.allCases) { c in
                            if let avg = cinema.average(for: c) {
                                HStack {
                                    Label(c.title, systemImage: c.symbol)
                                    Spacer()
                                    StarsDisplay(value: avg)
                                }
                            }
                        }
                        ForEach(CinemaFeature.allCases) { f in
                            let answer = cinema.latestAnswer(for: f)
                            if answer != .unknown {
                                LabeledContent {
                                    Text(answer.title)
                                } label: {
                                    Label(f.title, systemImage: f.symbol)
                                }
                            }
                        }
                    } label: {
                        HStack {
                            Label("Gesamt", systemImage: "star")
                            Spacer()
                            StarsDisplay(value: overall)
                        }
                    }
                }
                if !cinema.ratings.isEmpty {
                    let ratings = cinema.ratings.sorted { $0.date > $1.date }
                    DisclosureGroup(isExpanded: $showingRatings) {
                        ForEach(ratings) { rating in
                            Button { editingRating = .existing(rating) } label: {
                                CinemaRatingRow(rating: rating)
                            }
                            .tint(.primary)
                        }
                        .onDelete { offsets in
                            offsets.map { ratings[$0] }.forEach(context.delete)
                        }
                    } label: {
                        Label(ratings.count == 1 ? "1 Einzelbewertung" : "\(ratings.count) Einzelbewertungen",
                              systemImage: "list.bullet")
                    }
                }
                Button("Kino bewerten", systemImage: "plus") { editingRating = .new }
            } header: {
                Text("Das Kino")
            } footer: {
                if cinema.ratings.isEmpty {
                    Text("Filmangebot, Snacks, Sauberkeit, Atmosphäre, Preis-Leistung, Service und Werbung bewerten.")
                }
            }

            if !cinema.city.isEmpty || !cinema.notes.isEmpty {
                Section {
                    if !cinema.city.isEmpty {
                        LabeledContent("Ort", value: cinema.city)
                    }
                    if !cinema.notes.isEmpty {
                        Text(cinema.notes)
                    }
                }
            }

            let nights = cinema.nights.sorted { $0.date > $1.date }
            if !nights.isEmpty {
                Section("Kinoabende hier") {
                    ForEach(nights) { night in
                        LabeledContent(night.displayTitle,
                                       value: night.date.formatted(date: .abbreviated, time: .omitted))
                    }
                }
            }
        }
        .navigationTitle(cinema.name)
        .toolbar {
            Button("Bearbeiten") { showingEdit = true }
        }
        .sheet(isPresented: $showingEdit) { CinemaEditView(cinema: cinema) }
        .sheet(isPresented: $showingAddHall) { HallEditView(cinema: cinema, hall: nil) }
        .sheet(item: $editingRating) { target in
            switch target {
            case .new: CinemaRatingEditView(cinema: cinema)
            case .existing(let r): CinemaRatingEditView(cinema: cinema, rating: r)
            }
        }
    }
}

enum CinemaRatingTarget: Identifiable {
    case new
    case existing(CinemaRating)

    var id: String {
        switch self {
        case .new: "new"
        case .existing(let r): "\(r.persistentModelID.hashValue)"
        }
    }
}

struct CinemaRatingRow: View {
    let rating: CinemaRating

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(rating.date.formatted(date: .abbreviated, time: .omitted))
                    .font(.subheadline.bold())
                Spacer()
                if let overall = rating.overall { ScoreBadge(score: overall) }
            }
            let features = CinemaFeature.allCases.filter { rating.answer(for: $0) != .unknown }
            if !rating.ratedCriteria.isEmpty || !features.isEmpty {
                FlowLayout {
                    ForEach(rating.ratedCriteria) { c in
                        ValueChip(symbol: c.symbol, text: "\(rating[keyPath: c.keyPath])")
                    }
                    ForEach(features) { f in
                        ValueChip(symbol: f.symbol, text: rating.answer(for: f).title)
                    }
                }
            }
            if !rating.text.isEmpty {
                Text(rating.text).font(.callout)
            }
        }
        .padding(.vertical, 2)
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
    @State private var date = Date.now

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
                DatePicker("Datum", selection: $date, displayedComponents: .date)
            }
            .navigationTitle(rating == nil ? "Kino bewerten" : "Bewertung bearbeiten")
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
                    date = rating.date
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
        target.date = date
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

    var body: some View {
        NavigationStack {
            Form {
                TextField("Name", text: $name)
                TextField("Ort", text: $city)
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
        target.city = city
        target.notes = notes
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
