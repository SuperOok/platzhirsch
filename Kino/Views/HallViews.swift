import SwiftUI
import SwiftData

struct HallDetailView: View {
    @Environment(\.modelContext) private var context
    @Bindable var hall: Hall
    @State private var editingComment: CommentEditTarget?
    @State private var criterion: Criterion?
    @State private var selectedSeat: SeatPosition?
    @State private var showingEdit = false

    var body: some View {
        let layout = hall.layout
        let ranked = hall.rankedSeats(by: criterion)

        List {
            Section {
                SeatMapView(layout: layout, ratings: hall.ratingsByPosition, criterion: criterion) {
                    selectedSeat = $0
                }
                .frame(maxWidth: .infinity)
                .listRowInsets(EdgeInsets(top: 8, leading: 4, bottom: 8, trailing: 4))
                ScoreLegend()
                    .frame(maxWidth: .infinity)
                CriterionPicker(criterion: $criterion)
            } footer: {
                Text("Platz antippen, um Bewertungen zu sehen oder hinzuzufügen.")
            }

            Section("Beste Plätze") {
                if ranked.isEmpty {
                    Text("Noch keine Bewertungen in diesem Saal.")
                        .foregroundStyle(.secondary)
                }
                ForEach(ranked.prefix(5)) { score in
                    Button { selectedSeat = score.position } label: {
                        HStack {
                            Text(layout.label(score.position))
                            Spacer()
                            Text(score.count == 1 ? "1 Bewertung" : "\(score.count) Bewertungen")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            ScoreBadge(score: score.average)
                        }
                    }
                    .tint(.primary)
                }
            }

            Section {
                let comments = hall.comments.sorted {
                    let a = HallTopic.allCases.firstIndex(of: $0.topic) ?? 0
                    let b = HallTopic.allCases.firstIndex(of: $1.topic) ?? 0
                    return a != b ? a < b : $0.date > $1.date
                }
                ForEach(comments) { comment in
                    Button { editingComment = .existing(comment) } label: {
                        HallCommentRow(comment: comment)
                    }
                    .tint(.primary)
                }
                .onDelete { offsets in
                    offsets.map { comments[$0] }.forEach(context.delete)
                }
                Button("Kommentar hinzufügen", systemImage: "plus") { editingComment = .new }
            } header: {
                Text("Über den Saal")
            } footer: {
                Text("Klimatisierung, Sound, Garderobe, Getränkeservice …")
            }

            if !hall.notes.isEmpty {
                Section("Notizen") { Text(hall.notes) }
            }
        }
        .navigationTitle(hall.name)
        .sheet(item: $editingComment) { target in
            switch target {
            case .new: HallCommentEditView(hall: hall)
            case .existing(let comment): HallCommentEditView(hall: hall, comment: comment)
            }
        }
        .toolbar {
            Button("Bearbeiten") { showingEdit = true }
        }
        .sheet(item: $selectedSeat) { position in
            SeatDetailView(hall: hall, position: position)
        }
        .sheet(isPresented: $showingEdit) {
            if let cinema = hall.cinema {
                HallEditView(cinema: cinema, hall: hall)
            }
        }
    }
}

struct HallEditView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let cinema: Cinema
    let hall: Hall?

    @State private var name = ""
    @State private var notes = ""
    @State private var layout = HallLayout.standard

    var body: some View {
        NavigationStack {
            Form {
                TextField("Name, z. B. Saal 3", text: $name)

                Section {
                    Stepper("Reihen: \(layout.rows)", value: $layout.rows, in: 1...40)
                    Stepper("Plätze je Reihe: \(layout.columns)", value: $layout.columns, in: 1...50)
                    Toggle("Reihen mit Buchstaben", isOn: $layout.rowLetters)
                } header: {
                    Text("Raster")
                } footer: {
                    Text("Reihe 1 ist vorne an der Leinwand. Das Raster so breit wählen wie die längste Reihe inklusive Gänge.")
                }

                Section {
                    SeatMapView(layout: layout, isEditing: true) { layout.toggle($0) }
                        .frame(maxWidth: .infinity)
                        .listRowInsets(EdgeInsets(top: 8, leading: 4, bottom: 8, trailing: 4))
                    LabeledContent("Sitzplätze", value: "\(layout.seatCount)")
                    if !layout.hidden.isEmpty {
                        Button("Alle Zellen wieder als Sitz") { layout.hidden.removeAll() }
                    }
                } header: {
                    Text("Saalplan")
                } footer: {
                    Text("Zellen antippen, um Gänge, Treppen oder fehlende Plätze auszublenden. Platznummern zählen nur echte Sitze.")
                }

                Section("Notizen") {
                    TextField("Leinwandgröße, Steigung, Sound …", text: $notes, axis: .vertical)
                        .lineLimit(3...8)
                }
            }
            .navigationTitle(hall == nil ? "Neuer Saal" : "Saal bearbeiten")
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
                if let hall {
                    name = hall.name
                    notes = hall.notes
                    layout = hall.layout
                }
            }
        }
    }

    private func save() {
        // Ausgeblendete Zellen außerhalb des (verkleinerten) Rasters verwerfen.
        layout.hidden = layout.hidden.filter { key in
            let parts = key.split(separator: ":").compactMap { Int($0) }
            return parts.count == 2 && layout.contains(SeatPosition(row: parts[0], column: parts[1]))
        }
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        if let hall {
            hall.name = trimmed
            hall.notes = notes
            hall.layout = layout
        } else {
            let newHall = Hall(name: trimmed, layout: layout, notes: notes)
            context.insert(newHall)
            newHall.cinema = cinema
        }
        dismiss()
    }
}

// MARK: - Saal-Kommentare

enum CommentEditTarget: Identifiable {
    case new
    case existing(HallComment)

    var id: String {
        switch self {
        case .new: "new"
        case .existing(let c): "\(c.persistentModelID.hashValue)"
        }
    }
}

struct HallCommentRow: View {
    let comment: HallComment

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Label(comment.topic.title, systemImage: comment.topic.symbol)
                    .font(.subheadline.bold())
                Spacer()
                if comment.rating > 0 {
                    StarsDisplay(value: Double(comment.rating))
                }
            }
            if !comment.text.isEmpty {
                Text(comment.text).font(.callout)
            }
            Text(comment.date.formatted(date: .abbreviated, time: .omitted))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }
}

struct HallCommentEditView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let hall: Hall
    var comment: HallComment? = nil

    @State private var topic: HallTopic = .climate
    @State private var text = ""
    @State private var rating = 0
    @State private var date = Date.now

    var body: some View {
        NavigationStack {
            Form {
                Picker("Thema", selection: $topic) {
                    ForEach(HallTopic.allCases) { t in
                        Label(t.title, systemImage: t.symbol).tag(t)
                    }
                }
                Section("Kommentar") {
                    TextField(topic.placeholder, text: $text, axis: .vertical)
                        .lineLimit(3...10)
                }
                Section {
                    HStack {
                        Text("Wertung")
                        Spacer()
                        StarRatingInput(value: $rating)
                    }
                    DatePicker("Datum", selection: $date, displayedComponents: .date)
                } footer: {
                    Text("Wertung ist optional.")
                }
            }
            .navigationTitle(comment == nil ? "Kommentar zum Saal" : "Kommentar bearbeiten")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Sichern", role: .confirm) { save() }
                        .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && rating == 0)
                }
            }
            .onAppear {
                if let comment {
                    topic = comment.topic
                    text = comment.text
                    rating = comment.rating
                    date = comment.date
                }
            }
        }
    }

    private func save() {
        let target = comment ?? {
            let c = HallComment(topic: topic)
            context.insert(c)
            c.hall = hall
            return c
        }()
        target.topic = topic
        target.text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        target.rating = rating
        target.date = date
        dismiss()
    }
}
