import SwiftUI
import SwiftData

struct NightListView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \MovieNight.date) private var nights: [MovieNight]
    @State private var showingAdd = false

    var body: some View {
        let startOfToday = Calendar.current.startOfDay(for: .now)
        let upcoming = nights.filter { $0.date >= startOfToday }
        let past = nights.filter { $0.date < startOfToday }.reversed()

        NavigationStack {
            List {
                if !upcoming.isEmpty {
                    Section("Geplant") {
                        ForEach(upcoming) { n in NavigationLink(value: n) { NightRow(night: n) } }
                            .onDelete { $0.map { upcoming[$0] }.forEach(context.delete) }
                    }
                }
                if !past.isEmpty {
                    let pastList = Array(past)
                    Section("Vergangen") {
                        ForEach(pastList) { n in NavigationLink(value: n) { NightRow(night: n) } }
                            .onDelete { $0.map { pastList[$0] }.forEach(context.delete) }
                    }
                }
            }
            .overlay {
                if nights.isEmpty {
                    ContentUnavailableView {
                        Label("Kein Kinoabend geplant", systemImage: "popcorn")
                    } description: {
                        Text("Film, Kino und den besten Platz auswählen.")
                    } actions: {
                        Button("Kinoabend planen") { showingAdd = true }
                            .buttonStyle(.borderedProminent)
                    }
                }
            }
            .navigationTitle("Kinoabende")
            .navigationDestination(for: MovieNight.self) { NightDetailView(night: $0) }
            .navigationDestination(for: Hall.self) { HallDetailView(hall: $0) }
            .toolbar {
                Button("Kinoabend planen", systemImage: "plus") { showingAdd = true }
            }
            .sheet(isPresented: $showingAdd) { NightEditView(night: nil) }
        }
    }
}

struct NightRow: View {
    let night: MovieNight

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(night.displayTitle).font(.headline)
            Text(details)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }

    private var details: String {
        var parts = [night.date.formatted(date: .abbreviated, time: .shortened)]
        if let cinema = night.cinema { parts.append(cinema.name) }
        if let hall = night.hall, let seat = night.seat { parts.append(hall.layout.shortLabel(seat)) }
        return parts.joined(separator: " · ")
    }
}

struct NightDetailView: View {
    @Bindable var night: MovieNight
    @State private var showingEdit = false
    @State private var ratingSeat: SeatPosition?

    var body: some View {
        List {
            Section {
                LabeledContent("Wann", value: night.date.formatted(date: .complete, time: .shortened))
                if let cinema = night.cinema {
                    LabeledContent("Kino", value: cinema.name)
                }
                if let hall = night.hall {
                    NavigationLink(value: hall) {
                        LabeledContent("Saal", value: hall.name)
                    }
                }
                if !night.companions.isEmpty {
                    LabeledContent("Mit", value: night.companions)
                }
            }

            if let hall = night.hall {
                Section("Platz") {
                    if let seat = night.seat {
                        HStack {
                            Text(hall.layout.label(seat)).font(.headline)
                            Spacer()
                            if let avg = hall.ratingsByPosition[seat]?.average(for: nil) {
                                ScoreBadge(score: avg)
                            }
                        }
                    }
                    SeatMapView(layout: hall.layout, ratings: hall.ratingsByPosition,
                                selected: night.seat) { ratingSeat = $0 }
                        .frame(maxWidth: .infinity)
                        .listRowInsets(EdgeInsets(top: 8, leading: 4, bottom: 8, trailing: 4))
                    if let seat = night.seat {
                        Button("Diesen Platz bewerten", systemImage: "star.bubble") { ratingSeat = seat }
                    }
                }
            }

            if !night.ratings.isEmpty {
                Section("Bewertungen von diesem Abend") {
                    ForEach(night.ratings) { rating in
                        VStack(alignment: .leading) {
                            if let hall = rating.hall {
                                Text(hall.layout.label(rating.position)).font(.caption).foregroundStyle(.secondary)
                            }
                            RatingRow(rating: rating)
                        }
                    }
                }
            }

            if !night.notes.isEmpty {
                Section("Notizen") { Text(night.notes) }
            }
        }
        .navigationTitle(night.displayTitle)
        .toolbar {
            Button("Bearbeiten") { showingEdit = true }
        }
        .sheet(isPresented: $showingEdit) { NightEditView(night: night) }
        .sheet(item: $ratingSeat) { seat in
            if let hall = night.hall {
                SeatRatingEditView(hall: hall, position: seat, night: night)
            }
        }
    }
}

struct NightEditView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Cinema.name) private var cinemas: [Cinema]
    let night: MovieNight?

    @State private var movieTitle = ""
    @State private var date = Self.defaultDate
    @State private var cinema: Cinema?
    @State private var hall: Hall?
    @State private var seat: SeatPosition?
    @State private var companions = ""
    @State private var notes = ""
    @State private var loaded = false

    private static var defaultDate: Date {
        let cal = Calendar.current
        let evening = cal.date(bySettingHour: 20, minute: 0, second: 0, of: .now) ?? .now
        return evening > .now ? evening : cal.date(byAdding: .day, value: 1, to: evening) ?? evening
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Film", text: $movieTitle)
                    DatePicker("Beginn", selection: $date)
                    TextField("Mit wem?", text: $companions)
                }

                Section("Kino") {
                    Picker("Kino", selection: $cinema) {
                        Text("Noch offen").tag(Cinema?.none)
                        ForEach(cinemas) { Text($0.name).tag(Optional($0)) }
                    }
                    if let cinema {
                        Picker("Saal", selection: $hall) {
                            Text("Noch offen").tag(Hall?.none)
                            ForEach(cinema.sortedHalls) { Text($0.name).tag(Optional($0)) }
                        }
                    }
                }

                if let hall {
                    seatSection(hall)
                }

                Section("Notizen") {
                    TextField("Tickets, Treffpunkt, Snacks …", text: $notes, axis: .vertical)
                        .lineLimit(2...6)
                }
            }
            .navigationTitle(night == nil ? "Kinoabend planen" : "Kinoabend bearbeiten")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Sichern", role: .confirm) { save() }
                }
            }
            .onAppear(perform: load)
            .onChange(of: cinema) { _, newValue in
                guard loaded else { return }
                if hall?.cinema != newValue { hall = nil }
                if hall == nil, let only = newValue?.halls, only.count == 1 { hall = only.first }
            }
            .onChange(of: hall) { _, _ in
                guard loaded else { return }
                seat = nil
            }
        }
    }

    @ViewBuilder
    private func seatSection(_ hall: Hall) -> some View {
        let ratings = hall.ratingsByPosition
        let best = hall.rankedSeats(by: nil).first
        Section {
            SeatMapView(layout: hall.layout, ratings: ratings, selected: seat) { tapped in
                seat = (seat == tapped) ? nil : tapped
            }
            .frame(maxWidth: .infinity)
            .listRowInsets(EdgeInsets(top: 8, leading: 4, bottom: 8, trailing: 4))
            ScoreLegend().frame(maxWidth: .infinity)

            if let seat {
                HStack {
                    Text(hall.layout.label(seat))
                    Spacer()
                    if let avg = ratings[seat]?.average(for: nil) {
                        ScoreBadge(score: avg)
                    } else {
                        Text("unbewertet").font(.caption).foregroundStyle(.secondary)
                    }
                }
                if let comment = ratings[seat]?.sorted(by: { $0.date > $1.date }).first(where: { !$0.comment.isEmpty })?.comment {
                    Text("„\(comment)“").font(.callout).foregroundStyle(.secondary)
                }
            }
            if let best, best.position != seat {
                Button {
                    seat = best.position
                } label: {
                    Label("Besten Platz wählen: \(hall.layout.shortLabel(best.position)) (\(best.average.scoreText))",
                          systemImage: "sparkles")
                }
            }
        } header: {
            Text("Platz")
        } footer: {
            Text("Farben zeigen bisherige Bewertungen. Platz antippen, um ihn auszuwählen.")
        }
    }

    private func load() {
        guard !loaded else { return }
        if let night {
            movieTitle = night.movieTitle
            date = night.date
            cinema = night.cinema
            hall = night.hall
            seat = night.seat
            companions = night.companions
            notes = night.notes
        }
        // onChange-Handler erst nach dem initialen Befüllen scharf schalten.
        Task { loaded = true }
    }

    private func save() {
        let target = night ?? {
            let n = MovieNight()
            context.insert(n)
            return n
        }()
        target.movieTitle = movieTitle.trimmingCharacters(in: .whitespaces)
        target.date = date
        target.cinema = cinema
        target.hall = hall
        target.seat = hall == nil ? nil : seat
        target.companions = companions
        target.notes = notes
        dismiss()
    }
}
