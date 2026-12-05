import SwiftUI
import SwiftData
import PhotosUI

struct HallDetailView: View {
    @Environment(\.modelContext) private var context
    @Bindable var hall: Hall
    @State private var editingComment: CommentEditTarget?
    @State private var viewingPlan: PhotoItem?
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
                let rated = HallTopic.allCases.compactMap { t in hall.average(for: t).map { (t, $0) } }
                ForEach(rated, id: \.0) { topic, avg in
                    HStack {
                        Label(topic.title, systemImage: topic.symbol)
                        Spacer()
                        StarsDisplay(value: avg)
                    }
                }
                ForEach(HallFeature.allCases) { f in
                    let answer = hall.latestAnswer(for: f)
                    if answer != .unknown {
                        LabeledContent {
                            Text(answer.title)
                        } label: {
                            Label(f.title, systemImage: f.symbol)
                        }
                    }
                }
                Button("Saal bewerten", systemImage: "plus") { editingComment = .new }
            } header: {
                Text("Über den Saal")
            } footer: {
                if hall.comments.isEmpty {
                    Text("Klimatisierung, Sound, Bild, Garderobe, Getränkeservice und Sauberkeit bewerten.")
                }
            }

            if !hall.comments.isEmpty {
                Section("Saal-Bewertungen") {
                    let comments = hall.comments.sorted { $0.date > $1.date }
                    ForEach(comments) { comment in
                        Button { editingComment = .existing(comment) } label: {
                            HallCommentRow(comment: comment)
                        }
                        .tint(.primary)
                    }
                    .onDelete { offsets in
                        offsets.map { comments[$0] }.forEach(context.delete)
                    }
                }
            }

            if !hall.notes.isEmpty {
                Section("Notizen") { Text(hall.notes) }
            }

            if let data = hall.planImageData, let image = UIImage(data: data) {
                Section("Saalplan-Vorlage") {
                    Button { viewingPlan = PhotoItem(data: data) } label: {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFit()
                            .frame(maxWidth: .infinity)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .fullScreenCover(item: $viewingPlan) { PhotoViewer(data: $0.data) }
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
    @State private var planImageData: Data?
    @State private var screenshotItem: PhotosPickerItem?
    @State private var importState: ImportState = .idle
    @State private var viewingPlan: PhotoItem?

    enum ImportState: Equatable {
        case idle, analyzing
        case success(seats: Int, rows: Int)
        case failed(String)
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField("Name, z. B. Saal 3", text: $name)

                importSection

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
                    planImageData = hall.planImageData
                }
            }
            .onChange(of: screenshotItem) { _, item in
                guard let item else { return }
                Task { await importScreenshot(item) }
            }
            .fullScreenCover(item: $viewingPlan) { PhotoViewer(data: $0.data) }
        }
    }

    @ViewBuilder
    private var importSection: some View {
        Section {
            PhotosPicker(selection: $screenshotItem, matching: .images) {
                Label(planImageData == nil ? "Saalplan aus Screenshot erkennen" : "Anderen Screenshot verwenden",
                      systemImage: "photo.badge.magnifyingglass")
            }
            .disabled(importState == .analyzing)

            switch importState {
            case .idle:
                EmptyView()
            case .analyzing:
                HStack {
                    ProgressView()
                    Text("Sitze werden erkannt …").foregroundStyle(.secondary)
                }
            case .success(let seats, let rows):
                Label("\(seats) Plätze in \(rows) Reihen erkannt. Bitte unten prüfen und einzelne Zellen bei Bedarf antippen.",
                      systemImage: "checkmark.circle")
                    .foregroundStyle(.green)
                Button("Leinwand war unten – Reihen umdrehen", systemImage: "arrow.up.arrow.down") {
                    layout = layout.flippedVertically()
                }
            case .failed(let message):
                Label(message, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
            }

            if let planImageData, let image = UIImage(data: planImageData) {
                Button { viewingPlan = PhotoItem(data: planImageData) } label: {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(maxHeight: 180)
                        .frame(maxWidth: .infinity)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(.plain)
            }
        } header: {
            Text("Import")
        } footer: {
            if let hall, !hall.ratings.isEmpty {
                Text("Achtung: Dieser Saal hat schon Bewertungen. Ein neues Raster kann deren Platzzuordnung verschieben.")
            } else {
                Text("Screenshot des Saalplans von der Kino-Website wählen – Raster, Gänge und Lücken werden daraus übernommen.")
            }
        }
    }

    private func importScreenshot(_ item: PhotosPickerItem) async {
        importState = .analyzing
        defer { screenshotItem = nil }
        guard let data = try? await item.loadTransferable(type: Data.self),
              let image = UIImage(data: data) else {
            importState = .failed("Bild konnte nicht geladen werden.")
            return
        }
        let result = await Task.detached(priority: .userInitiated) { () -> Result<DetectedSeatPlan, SeatPlanDetector.Failure>? in
            guard let cg = image.normalizedCGImage() else { return nil }
            return SeatPlanDetector.detect(cg)
        }.value

        switch result {
        case .success(let plan):
            var newLayout = plan.layout
            newLayout.rowLetters = layout.rowLetters
            layout = newLayout
            planImageData = ImageProcessing.jpegData(from: image, maxDimension: 2000)
            importState = .success(seats: plan.seats.count, rows: plan.rows)
        case .failure(.tooLarge(let rows, let columns)):
            importState = .failed("Erkannt wurden \(rows) Reihen × \(columns) Spalten – mehr als die maximal 40 × 50. Screenshot enger zuschneiden.")
        case .failure, nil:
            importState = .failed("Kein Saalplan erkannt. Am besten nur den Sitzbereich zuschneiden.")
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
            if hall.planImageData != planImageData { hall.planImageData = planImageData }
        } else {
            let newHall = Hall(name: trimmed, layout: layout, notes: notes)
            context.insert(newHall)
            newHall.cinema = cinema
            newHall.planImageData = planImageData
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
                Text(comment.date.formatted(date: .abbreviated, time: .omitted))
                    .font(.subheadline.bold())
                Spacer()
                if let overall = comment.overall { ScoreBadge(score: overall) }
            }
            let features = HallFeature.allCases.filter { comment.answer(for: $0) != .unknown }
            if !comment.ratedTopics.isEmpty || !features.isEmpty {
                HStack(spacing: 10) {
                    ForEach(comment.ratedTopics) { t in
                        Label("\(comment.value(for: t))", systemImage: t.symbol)
                    }
                    ForEach(features) { f in
                        Label(comment.answer(for: f).title, systemImage: f.symbol)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            if !comment.text.isEmpty {
                Text(comment.text).font(.callout)
            }
        }
        .padding(.vertical, 2)
    }
}

struct HallCommentEditView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let hall: Hall
    var comment: HallComment? = nil

    @State private var values: [HallTopic: Int] = [:]
    @State private var answers: [HallFeature: YesNo] = [:]
    @State private var text = ""
    @State private var date = Date.now

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(HallTopic.allCases) { t in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Label(t.title, systemImage: t.symbol)
                                Spacer()
                                StarRatingInput(value: binding(for: t))
                            }
                            Text(t.hint)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                } header: {
                    Text("Bewertung")
                } footer: {
                    Text("Nur bewerten, was auffiel – nicht bewertete Themen zählen nicht in den Schnitt.")
                }
                Section("Ausstattung") {
                    ForEach(HallFeature.allCases) { f in
                        YesNoRow(title: f.title, symbol: f.symbol, hint: f.hint,
                                 answer: Binding { answers[f] ?? .unknown } set: { answers[f] = $0 })
                    }
                }
                Section("Kommentar") {
                    TextField("Klima, Sound, Garderobe, Service – was fiel auf?", text: $text, axis: .vertical)
                        .lineLimit(3...10)
                }
                DatePicker("Datum", selection: $date, displayedComponents: .date)
            }
            .navigationTitle(comment == nil ? "Saal bewerten" : "Bewertung bearbeiten")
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
                if let comment {
                    for t in HallTopic.allCases { values[t] = comment.value(for: t) }
                    for f in HallFeature.allCases { answers[f] = comment.answer(for: f) }
                    text = comment.text
                    date = comment.date
                }
            }
        }
    }

    private func binding(for t: HallTopic) -> Binding<Int> {
        Binding { values[t] ?? 0 } set: { values[t] = $0 }
    }

    private func save() {
        let target = comment ?? {
            let c = HallComment()
            context.insert(c)
            c.hall = hall
            return c
        }()
        for t in HallTopic.allCases { target.setValue(values[t] ?? 0, for: t) }
        for f in HallFeature.allCases { target.setAnswer(answers[f] ?? .unknown, for: f) }
        // Altformat ist jetzt in die Themenfelder übernommen.
        target.rating = 0
        target.topicRaw = "other"
        target.text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        target.date = date
        dismiss()
    }
}
