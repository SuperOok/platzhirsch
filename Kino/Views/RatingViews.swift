import SwiftUI
import SwiftData

struct SeatDetailView: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var hall: Hall
    let position: SeatPosition
    /// Zeigt oben einen kleinen Saalplan mit der Lage des Platzes (z. B. aus den Übersichten).
    var showsLocation = false

    @State private var editing = false
    @State private var viewing: PhotoItem?
    @State private var showingDetails = true

    var body: some View {
        let rating = hall.rating(at: position)
        let bookmarked = hall.isBookmarked(position)

        NavigationStack {
            List {
                if showsLocation {
                    Section {
                        SeatMapView(layout: hall.layout, ratings: hall.ratingsByPosition,
                                    bookmarks: Set(hall.bookmarks), favorite: hall.favoriteSeat,
                                    selected: position) { _ in }
                            .allowsHitTesting(false)
                            .frame(maxWidth: .infinity)
                            .listRowInsets(EdgeInsets(top: 8, leading: 4, bottom: 8, trailing: 4))
                            .listRowBackground(
                                LinearGradient(colors: [Theme.velvet, Theme.velvetDark], startPoint: .top, endPoint: .bottom)
                            )
                            .environment(\.colorScheme, .dark)
                            .accessibilityLabel("Lage im Saal: \(hall.layout.label(position))")
                    } header: {
                        Text("Lage im Saal")
                    }
                }

                if let data = rating?.photoData, let image = UIImage(data: data) {
                    Section {
                        Button { viewing = PhotoItem(data: data) } label: {
                            Image(uiImage: image)
                                .resizable()
                                .scaledToFill()
                                .frame(height: 220)
                                .frame(maxWidth: .infinity)
                                .clipped()
                        }
                        .buttonStyle(.plain)
                        .listRowInsets(EdgeInsets())
                    } footer: {
                        Text("Blick von diesem Platz")
                    }
                }

                if !hall.layout.kinds(at: position).isEmpty {
                    Section {
                        ForEach(hall.layout.kinds(at: position)) { kind in
                            Label(kind.title, systemImage: kind.symbol)
                                .foregroundStyle(Theme.gold)
                        }
                    }
                }

                if hall.favoriteSeat == position {
                    Section {
                        HStack(spacing: 12) {
                            AntlerShape().fill(Theme.gold).frame(width: 32, height: 18)
                            VStack(alignment: .leading, spacing: 1) {
                                Text("Lieblingsplatz").font(.headline).foregroundStyle(Theme.gold)
                                Text("Der bestbewertete Platz in diesem Saal").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }

                Section {
                    Button {
                        withAnimation { hall.setBookmarked(!bookmarked, position) }
                    } label: {
                        Label(bookmarked ? "Vorgemerkt – beim nächsten Mal ausprobieren" : "Zum Ausprobieren vormerken",
                              systemImage: bookmarked ? "bookmark.fill" : "bookmark")
                    }
                    .foregroundStyle(bookmarked ? Theme.bookmark : Color.accentColor)
                }

                Section {
                    RatingCard(
                        hasRating: rating != nil,
                        overall: rating?.overall,
                        items: Criterion.allCases.map {
                            RatingCardItem(id: $0.rawValue, title: $0.title, symbol: $0.symbol,
                                           value: rating?.value(for: $0) ?? 0)
                        },
                        comment: rating?.comment ?? "",
                        date: rating?.date,
                        emptyHint: "Sicht, Komfort, Beinfreiheit, Jacken- und Snackablage, Abstand bewerten.",
                        isExpanded: $showingDetails,
                        rateTitle: "Platz bewerten"
                    ) { editing = true }
                    .cardRow()
                } header: {
                    Text(hall.cinema.map { "\($0.name) · \(hall.name)" } ?? hall.name)
                }

                if let buddy = hall.buddyRating(at: position) {
                    Section {
                        BuddyRatingRow(
                            overall: buddy.overall,
                            items: Criterion.allCases.map { .init(id: $0.rawValue, symbol: $0.symbol, title: $0.title, value: buddy.value(for: $0)) },
                            comment: buddy.comment
                        )
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(VelvetBackdrop())
            .navigationTitle(hall.layout.label(position))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fertig") { dismiss() }
                }
                ToolbarItem(placement: .topBarLeading) {
                    SeatCardShareButton(hall: hall, seats: [position])
                        .labelStyle(.iconOnly)
                }
            }
            .fullScreenCover(item: $viewing) { PhotoViewer(item: $0) }
            .sheet(isPresented: $editing) {
                SeatRatingEditView(hall: hall, position: position, rating: rating)
            }
        }
    }
}

/// Löschen-Knopf mit Rückfrage für die eine Bewertung von Kino, Saal oder Platz.
struct DeleteRatingButton: View {
    @Binding var confirming: Bool
    let onDelete: () -> Void

    var body: some View {
        Section {
            Button("Bewertung löschen", systemImage: "trash", role: .destructive) { confirming = true }
                .confirmationDialog("Bewertung löschen?", isPresented: $confirming, titleVisibility: .visible) {
                    Button("Löschen", role: .destructive, action: onDelete)
                }
        }
    }
}

struct SeatRatingEditView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let hall: Hall
    let position: SeatPosition
    var rating: SeatRating? = nil

    @State private var values: [Criterion: Int] = [:]
    @State private var comment = ""
    @State private var photoData: Data?
    @State private var confirmingDelete = false

    var body: some View {
        NavigationStack {
            Form {
                SeatPhotoSection(photoData: $photoData)

                Section {
                    ForEach(Criterion.allCases) { c in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Label(c.title, systemImage: c.symbol)
                                Spacer()
                                StarRatingInput(value: binding(for: c))
                            }
                            Text(c.hint)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                } header: {
                    Text("Kriterien")
                } footer: {
                    Text("Stern erneut antippen, um die Wertung zu entfernen. Nicht bewertete Kriterien zählen nicht in den Schnitt.")
                }

                Section("Kommentar") {
                    TextField("Was fiel auf?", text: $comment, axis: .vertical)
                        .lineLimit(3...10)
                }

                if rating != nil {
                    DeleteRatingButton(confirming: $confirmingDelete) {
                        if let rating { context.delete(rating) }
                        dismiss()
                    }
                }
            }
            .navigationTitle(hall.layout.label(position))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Sichern", role: .confirm) { save() }
                        .disabled(values.values.allSatisfy { $0 == 0 } && comment.isEmpty && photoData == nil)
                }
            }
            .onAppear(perform: load)
        }
    }

    private func binding(for c: Criterion) -> Binding<Int> {
        Binding { values[c] ?? 0 } set: { values[c] = $0 }
    }

    private func load() {
        if let rating {
            for c in Criterion.allCases { values[c] = rating.value(for: c) }
            comment = rating.comment
            photoData = rating.photoData
        }
    }

    private func save() {
        let target = rating ?? {
            let r = SeatRating(position: position)
            context.insert(r)
            r.hall = hall
            // Ausprobiert – die Vormerkung hat sich damit erledigt.
            hall.setBookmarked(false, position)
            return r
        }()
        for c in Criterion.allCases { target[keyPath: c.keyPath] = values[c] ?? 0 }
        target.comment = comment
        target.date = .now
        if target.photoData != photoData { target.photoData = photoData }
        dismiss()
    }
}

struct StarRatingInput: View {
    @Binding var value: Int

    var body: some View {
        HStack(spacing: 4) {
            ForEach(1...5, id: \.self) { star in
                Button {
                    value = (value == star) ? 0 : star
                } label: {
                    Image(systemName: star <= value ? "star.fill" : "star")
                        .foregroundStyle(star <= value ? Color.orange : Color.secondary)
                        .font(.title3)
                }
                .buttonStyle(.plain)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Wertung")
        .accessibilityValue(value == 0 ? "keine" : "\(value) von 5")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: value = min(5, value + 1)
            case .decrement: value = max(0, value - 1)
            @unknown default: break
            }
        }
    }
}

struct StarsDisplay: View {
    let value: Double

    var body: some View {
        HStack(spacing: 2) {
            ForEach(1...5, id: \.self) { star in
                let fill = value - Double(star - 1)
                Image(systemName: fill >= 0.75 ? "star.fill" : fill >= 0.25 ? "star.leadinghalf.filled" : "star")
                    .foregroundStyle(.orange)
                    .font(.caption)
            }
            Text(value.scoreText)
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .padding(.leading, 2)
        }
    }
}

/// Zeile mit Ja/Nein-Auswahl (offen, Ja, Nein).
struct YesNoRow: View {
    let title: String
    let symbol: String
    let hint: String
    @Binding var answer: YesNo

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label(title, systemImage: symbol)
                Spacer()
                Picker(title, selection: $answer) {
                    ForEach([YesNo.yes, .no, .unknown]) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .fixedSize()
            }
            Text(hint)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

/// Sterne-Eingabe mit Titel, Symbol und Erläuterung – für Saal- und Kino-Bewertungen.
struct StarCriterionRow: View {
    let title: String
    let symbol: String
    let hint: String
    @Binding var value: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label(title, systemImage: symbol)
                Spacer()
                StarRatingInput(value: $value)
            }
            Text(hint)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

/// Kompaktes Symbol mit Wert, z. B. Sicht „4" oder Bar „Ja".
struct ValueChip: View {
    let symbol: String
    let text: String

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: symbol)
            Text(text).monospacedDigit()
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .fixedSize()
    }
}

/// Ordnet Elemente nebeneinander an und bricht in die nächste Zeile um, wenn der Platz nicht reicht.
struct FlowLayout: Layout {
    var spacing: CGFloat = 10
    var lineSpacing: CGFloat = 4

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        let width = rows.map(\.width).max() ?? 0
        let height = rows.map(\.height).reduce(0, +) + lineSpacing * CGFloat(max(0, rows.count - 1))
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(width: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y + (row.height - size.height) / 2),
                                      proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + lineSpacing
        }
    }

    private struct Row { var indices: [Int] = []; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func arrange(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = []
        var current = Row()
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let needed = current.indices.isEmpty ? size.width : current.width + spacing + size.width
            if needed > width && !current.indices.isEmpty {
                rows.append(current)
                current = Row()
            }
            current.width = current.indices.isEmpty ? size.width : current.width + spacing + size.width
            current.height = max(current.height, size.height)
            current.indices.append(index)
        }
        if !current.indices.isEmpty { rows.append(current) }
        return rows
    }
}
