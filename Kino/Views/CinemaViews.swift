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
                        VStack(alignment: .leading, spacing: 2) {
                            Text(cinema.name).font(.headline)
                            Text(subtitle(cinema))
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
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

    var body: some View {
        List {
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
