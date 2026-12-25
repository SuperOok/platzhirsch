import SwiftUI
import SwiftData
import PhotosUI

struct HallDetailView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismissDetail
    @Bindable var hall: Hall
    @State private var showingHallRating = false
    @State private var showingHallDetails = false
    @State private var showingGallery = false
    @State private var criterion: Criterion?
    @State private var selectedSeat: SeatPosition?
    @State private var showingEdit = false
    @AppStorage("perspective") private var storedPerspective: Perspective = .me

    private var hasBuddy: Bool { hall.ratings.contains(where: \.byBuddy) || hall.comments.contains(where: \.byBuddy) }
    private var perspective: Perspective { hasBuddy ? storedPerspective : .me }

    var body: some View {
        let layout = hall.layout
        let ranked = hall.rankedSeats(by: criterion, perspective: perspective)
        let favorite = perspective == .me ? hall.favoriteSeat : hall.rankedSeats(by: nil, perspective: perspective).first?.position

        List {
            Section {
                VStack(spacing: 12) {
                    SeatMapView(layout: layout, ratings: hall.ratingsByPosition(perspective), bookmarks: Set(hall.bookmarks),
                                favorite: favorite, criterion: criterion, hatchesBuddyOnly: perspective == .both) {
                        selectedSeat = $0
                    }
                    .frame(maxWidth: .infinity)
                    ScoreLegend(kinds: layout.usedKinds, showsBuddyOnly: perspective == .both)
                        .frame(maxWidth: .infinity)
                    if hasBuddy {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("BEWERTUNGEN VON")
                                .font(.caption2.weight(.semibold))
                                .tracking(1.5)
                                .foregroundStyle(.white.opacity(0.55))
                            PerspectiveChips(perspective: $storedPerspective)
                        }
                        .padding(.horizontal, 12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        Text("EINFÄRBEN NACH")
                            .font(.caption2.weight(.semibold))
                            .tracking(1.5)
                            .foregroundStyle(.white.opacity(0.55))
                            .padding(.horizontal, 12)
                        CriterionChips(criterion: $criterion)
                    }
                }
                .padding(.vertical, 8)
                .listRowInsets(EdgeInsets(top: 8, leading: 4, bottom: 12, trailing: 4))
                .listRowBackground(
                    LinearGradient(colors: [Theme.velvet, Theme.velvetDark], startPoint: .top, endPoint: .bottom)
                )
                .environment(\.colorScheme, .dark)
            } footer: {
                Text("Platz antippen, um ihn zu bewerten oder zum Ausprobieren vorzumerken.")
            }

            if !hall.bookmarks.isEmpty {
                Section {
                    ScrollView(.horizontal) {
                        HStack(spacing: 12) {
                            ForEach(hall.bookmarks) { position in
                                Button { selectedSeat = position } label: {
                                    SeatTicketMini(layout: layout, position: position,
                                                   score: hall.rating(at: position)?.overall)
                                }
                                .buttonStyle(.plain)
                                .contextMenu {
                                    Button("Vormerkung entfernen", systemImage: "bookmark.slash", role: .destructive) {
                                        hall.setBookmarked(false, position)
                                    }
                                }
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                    }
                    .scrollIndicators(.hidden)
                    .cardRow()
                } header: {
                    Text("Vorgemerkt")
                } footer: {
                    Text("Bei der nächsten Buchung ausprobieren.")
                }
            }

            Section {
                Group {
                    if ranked.isEmpty {
                        Text("Noch keine Bewertungen in diesem Saal.")
                            .foregroundStyle(.white.opacity(0.6))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 12)
                    } else {
                        HStack(alignment: .bottom, spacing: 0) {
                            ForEach(ranked.prefix(5)) { score in
                                Button { selectedSeat = score.position } label: {
                                    SeatIcon(score: score.average,
                                             mark: score.position == favorite ? .antlers : .none,
                                             lines: ["Reihe \(layout.rowLabel(score.position.row))",
                                                     "Platz \(layout.seatNumber(score.position))"],
                                             highlight: score.position == favorite,
                                             accessibilityText: layout.label(score.position)
                                                + ", Note \(score.average.scoreText)"
                                                + (score.position == favorite ? ", Lieblingsplatz" : ""))
                                }
                                .buttonStyle(.plain)
                                .frame(maxWidth: .infinity)
                            }
                        }
                        .padding(.vertical, 6)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 6)
                .background(
                    LinearGradient(colors: [Theme.velvet, Theme.velvetDark], startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: RoundedRectangle(cornerRadius: 22, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .strokeBorder(Theme.gold.opacity(0.3), lineWidth: 1)
                )
                .environment(\.colorScheme, .dark)
                .cardRow()
            } header: {
                Text(criterion.map { "Beste Plätze · \($0.title)" } ?? "Beste Plätze")
            }

            Section {
                GroupRecommendationCard(hall: hall, perspective: perspective)
                    .cardRow()
            } header: {
                Text("Plätze für die Gruppe")
            } footer: {
                Text("Nebeneinander in einer Reihe, ohne Gang dazwischen. Unbewertete Plätze werden aus Nachbarplätzen und Lage geschätzt.")
            }

            // Im Ein-Saal-Kino steht die gemeinsame Bewertung auf der Kinoseite.
            if !hall.isOnlyHall {
                Section {
                    let comment = hall.comment
                    RatingCard(
                        hasRating: comment != nil,
                        overall: comment?.overall,
                        items: HallTopic.allCases.map {
                            RatingCardItem(id: $0.rawValue, title: $0.title, symbol: $0.symbol,
                                           value: comment?.value(for: $0) ?? 0)
                        },
                        features: HallFeature.allCases.compactMap { f in
                            guard let answer = comment?.answer(for: f), answer != .unknown else { return nil }
                            return RatingFeatureItem(id: f.rawValue, title: f.title, symbol: f.symbol, answer: answer)
                        },
                        comment: comment?.text ?? "",
                        date: comment?.date,
                        emptyHint: "Klimatisierung, Sound, Bild, Sauberkeit, Ambiente, Garderobe und Getränkeservice bewerten.",
                        isExpanded: $showingHallDetails,
                        rateTitle: "Saal bewerten"
                    ) { showingHallRating = true }
                    .cardRow()
                    if let buddy = hall.buddyComment {
                        BuddyRatingRow(
                            overall: buddy.overall,
                            items: HallTopic.allCases.map { .init(id: $0.rawValue, symbol: $0.symbol, title: $0.title, value: buddy.value(for: $0)) },
                            comment: buddy.text
                        )
                    }
                } header: {
                    Text("Über den Saal")
                }
            }

            if !hall.notes.isEmpty {
                Section("Notizen") { Text(hall.notes) }
            }

            if let data = hall.photoData, let image = UIImage(data: data) {
                Section {
                    Button { showingGallery = true } label: {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                            .frame(height: 180)
                            .frame(maxWidth: .infinity)
                            .clipped()
                    }
                    .buttonStyle(.plain)
                    .listRowInsets(EdgeInsets())
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(VelvetBackdrop())
        .navigationTitle(hall.isOnlyHall ? "Saalplan" : hall.name)
        .sheet(isPresented: $showingHallRating) {
            HallCommentEditView(hall: hall, comment: hall.comment)
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { showingGallery = true } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "camera")
                        if photoCount > 0 {
                            Text("\(photoCount)")
                                .font(.footnote.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .accessibilityLabel("Fotos, \(photoCount)")
            }
            ToolbarSpacer(.fixed, placement: .primaryAction)
            ToolbarItem(placement: .primaryAction) {
                Button("Bearbeiten", systemImage: "pencil") { showingEdit = true }
            }
        }
        .sheet(isPresented: $showingGallery) { HallGalleryView(hall: hall) }
        .sheet(item: $selectedSeat) { position in
            SeatDetailView(hall: hall, position: position)
        }
        .sheet(isPresented: $showingEdit) {
            if let cinema = hall.cinema {
                HallEditView(cinema: cinema, hall: hall) {
                    // Erst zurück zum Kino, dann löschen – die Ansicht greift sonst auf den gelöschten Saal zu.
                    let hall = hall
                    dismissDetail()
                    Task {
                        try? await Task.sleep(for: .milliseconds(500))
                        hall.delete(from: context)
                    }
                }
            }
        }
    }

    private var photoCount: Int {
        (hall.photoData == nil ? 0 : 1) + hall.photos.count + (hall.planImageData == nil ? 0 : 1)
    }
}

struct HallEditView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let cinema: Cinema
    let hall: Hall?
    /// Wird nach bestätigtem Löschen aufgerufen; ohne Angabe gibt es keinen Löschen-Knopf.
    var onDelete: (() -> Void)? = nil
    @State private var confirmingDelete = false

    @State private var name = ""
    @State private var notes = ""
    @State private var layout = HallLayout.standard
    @State private var planImageData: Data?
    @State private var photoData: Data?
    @State private var screenshotItem: PhotosPickerItem?
    @State private var importState: ImportState = .idle
    @State private var viewingPlan: PhotoItem?
    /// Was ein Tipp im Saalplan bewirkt: Sitz/Lücke umschalten oder eine Platzart markieren.
    @State private var paint: SeatKind?
    @State private var showingWebImport = false

    enum ImportState: Equatable {
        case idle, analyzing
        case success(seats: Int, rows: Int)
        case failed(String)
    }

    var body: some View {
        NavigationStack {
            Form {
                if !cinema.isSingleHall {
                    TextField("Name, z. B. Saal 3", text: $name)
                }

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
                    Picker("Platznummern", selection: $layout.numbersFromRight) {
                        Text("Links → rechts").tag(false)
                        Text("Rechts → links").tag(true)
                    }
                    .pickerStyle(.segmented)
                } header: {
                    Text("Platznummern")
                } footer: {
                    Text(numberingHint)
                }

                Section {
                    Picker("Antippen markiert", selection: $paint) {
                        Text("Sitz/Lücke").tag(SeatKind?.none)
                        ForEach(SeatKind.allCases) { kind in
                            Label(kind.title, systemImage: kind.symbol).tag(Optional(kind))
                        }
                    }
                    SeatMapView(layout: layout, isEditing: true) { p in
                        if let paint {
                            if layout.isSeat(p) { layout.toggle(paint, at: p) }
                        } else {
                            layout.toggle(p)
                        }
                    }
                        .frame(maxWidth: .infinity)
                        .listRowInsets(EdgeInsets(top: 8, leading: 4, bottom: 8, trailing: 4))
                    LabeledContent("Sitzplätze", value: "\(layout.seatCount)")
                    if !layout.hidden.isEmpty {
                        Button("Alle Zellen wieder als Sitz") { layout.hidden.removeAll() }
                    }
                } header: {
                    Text("Saalplan")
                } footer: {
                    Text(paint == nil
                         ? "Zellen antippen, um Gänge, Treppen oder fehlende Plätze auszublenden. Platznummern zählen nur echte Sitze."
                         : "Sitze antippen, um sie als \(paint!.title) zu markieren oder die Markierung zu entfernen.")
                }

                SeatPhotoSection(photoData: $photoData,
                                 footer: "Foto vom Saal – erscheint unten in der Saalansicht. Platzfotos gehören zum jeweiligen Platz.")

                Section("Notizen") {
                    TextField("Leinwandgröße, Steigung, Sound …", text: $notes, axis: .vertical)
                        .lineLimit(3...8)
                }
                if let hall, onDelete != nil {
                    Section {
                        Button("Saal löschen", systemImage: "trash", role: .destructive) { confirmingDelete = true }
                    } footer: {
                        Text(Self.deleteMessage(for: hall))
                    }
                }
            }
            .confirmationDialog("„\(hall?.name ?? "")“ löschen?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                Button("Saal löschen", role: .destructive) {
                    dismiss()
                    onDelete?()
                }
            } message: {
                if let hall { Text(Self.deleteMessage(for: hall)) }
            }
            .navigationTitle(title)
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
                if cinema.isSingleHall { name = Hall.onlyHallName }
                if let hall {
                    name = hall.name
                    notes = hall.notes
                    layout = hall.layout
                    planImageData = hall.planImageData
                    photoData = hall.photoData
                }
            }
            .onChange(of: screenshotItem) { _, item in
                guard let item else { return }
                Task { await importScreenshot(item) }
            }
            .fullScreenCover(item: $viewingPlan) { PhotoViewer(item: $0) }
            .sheet(isPresented: $showingWebImport) {
                WebPlanImportView(startURL: cinema.websiteURL) { image in
                    Task { await importPlan(image) }
                }
            }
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

            Button("Saalplan von der Kino-Website", systemImage: "globe") { showingWebImport = true }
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

    private var title: String {
        if cinema.isSingleHall { return hall?.hasPlan == true ? "Saal bearbeiten" : "Saalplan anlegen" }
        return hall == nil ? "Neuer Saal" : "Saal bearbeiten"
    }

    private var numberingHint: String {
        var text = "Mit Blick zur Leinwand ist Platz 1 ganz \(layout.numbersFromRight ? "rechts" : "links"). Die Nummern stehen unten im Saalplan."
        if let hall, hall.seatNumbersFromRight != layout.numbersFromRight, !hall.ratings.isEmpty || !hall.visits.isEmpty {
            text += " Bewertungen und Besuche bleiben an ihrer Stelle im Saalplan, ihre Platznummern ändern sich."
        }
        return text
    }

    private func importScreenshot(_ item: PhotosPickerItem) async {
        importState = .analyzing
        defer { screenshotItem = nil }
        guard let data = try? await item.loadTransferable(type: Data.self),
              let image = UIImage(data: data) else {
            importState = .failed("Bild konnte nicht geladen werden.")
            return
        }
        await importPlan(image)
    }

    private func importPlan(_ image: UIImage) async {
        importState = .analyzing
        let result = await Task.detached(priority: .userInitiated) { () -> Result<DetectedSeatPlan, SeatPlanDetector.Failure>? in
            guard let cg = image.normalizedCGImage() else { return nil }
            return SeatPlanDetector.detect(cg)
        }.value

        switch result {
        case .success(let plan):
            var newLayout = plan.layout
            newLayout.rowLetters = layout.rowLetters
            newLayout.numbersFromRight = layout.numbersFromRight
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
            hall.hasPlan = true
            if hall.planImageData != planImageData { hall.planImageData = planImageData }
            if hall.photoData != photoData { hall.photoData = photoData }
        } else {
            let newHall = Hall(name: trimmed, layout: layout, notes: notes)
            context.insert(newHall)
            newHall.cinema = cinema
            newHall.planImageData = planImageData
            newHall.photoData = photoData
        }
        dismiss()
    }
}

// MARK: - Saal-Kommentare

extension HallEditView {
    static func deleteMessage(for hall: Hall) -> String {
        let visits = hall.visits.count
        var text = "Gelöscht werden auch Saalplan, Platz- und Saalbewertungen, Vormerkungen und Fotos. Das lässt sich nicht rückgängig machen."
        if visits > 0 {
            text += " \(visits) \(visits == 1 ? "Kinobesuch bleibt" : "Kinobesuche bleiben") erhalten, nur ohne Saal."
        }
        return text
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
    @State private var confirmingDelete = false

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
                if comment != nil {
                    DeleteRatingButton(confirming: $confirmingDelete) {
                        if let comment { context.delete(comment) }
                        dismiss()
                    }
                }
            }
            .navigationTitle(comment == nil ? "Saal bewerten" : "Bewertung anpassen")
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
        target.date = .now
        dismiss()
    }
}
