import SwiftUI
import SwiftData

struct SeatDetailView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let hall: Hall
    let position: SeatPosition

    @State private var editing: RatingEditTarget?
    @State private var viewing: PhotoItem?

    var body: some View {
        let ratings = (hall.ratingsByPosition[position] ?? []).sorted { $0.date > $1.date }
        let photos = ratings.compactMap(\.photoData)

        NavigationStack {
            List {
                if !photos.isEmpty {
                    Section {
                        TabView {
                            ForEach(Array(photos.enumerated()), id: \.offset) { _, data in
                                Button { viewing = PhotoItem(data: data) } label: {
                                    if let image = UIImage(data: data) {
                                        Image(uiImage: image)
                                            .resizable()
                                            .scaledToFill()
                                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                                            .clipped()
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .tabViewStyle(.page(indexDisplayMode: photos.count > 1 ? .always : .never))
                        .frame(height: 220)
                        .listRowInsets(EdgeInsets())
                    } footer: {
                        Text(photos.count == 1 ? "Blick von diesem Platz" : "Blick von diesem Platz · \(photos.count) Fotos, neuestes zuerst")
                    }
                }

                Section {
                    if let overall = ratings.average(for: nil) {
                        HStack {
                            Text("Gesamt").font(.headline)
                            Spacer()
                            ScoreBadge(score: overall)
                        }
                        ForEach(Criterion.allCases) { c in
                            HStack {
                                Label(c.title, systemImage: c.symbol)
                                Spacer()
                                if let avg = ratings.average(for: c) {
                                    StarsDisplay(value: avg)
                                } else {
                                    Text("–").foregroundStyle(.secondary)
                                }
                            }
                        }
                    } else {
                        Text("Dieser Platz wurde noch nicht bewertet.")
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text(hall.cinema.map { "\($0.name) · \(hall.name)" } ?? hall.name)
                }

                if !ratings.isEmpty {
                    Section("Bewertungen") {
                        ForEach(ratings) { rating in
                            Button { editing = .existing(rating) } label: {
                                RatingRow(rating: rating)
                            }
                            .tint(.primary)
                        }
                        .onDelete { offsets in
                            offsets.map { ratings[$0] }.forEach(context.delete)
                        }
                    }
                }
            }
            .navigationTitle(hall.layout.label(position))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fertig") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button("Bewerten", systemImage: "plus") { editing = .new }
                }
            }
            .fullScreenCover(item: $viewing) { PhotoViewer(data: $0.data) }
            .sheet(item: $editing) { target in
                switch target {
                case .new:
                    SeatRatingEditView(hall: hall, position: position)
                case .existing(let rating):
                    SeatRatingEditView(hall: hall, position: position, rating: rating)
                }
            }
        }
    }
}

enum RatingEditTarget: Identifiable {
    case new
    case existing(SeatRating)

    var id: String {
        switch self {
        case .new: "new"
        case .existing(let r): "\(r.persistentModelID.hashValue)"
        }
    }
}

struct RatingRow: View {
    let rating: SeatRating

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(rating.date.formatted(date: .abbreviated, time: .omitted))
                    .font(.subheadline.bold())
                if let night = rating.night, !night.movieTitle.isEmpty {
                    Text(night.movieTitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                if let overall = rating.overall { ScoreBadge(score: overall) }
            }
            FlowLayout {
                ForEach(Criterion.allCases.filter { rating.value(for: $0) > 0 }) { c in
                    ValueChip(symbol: c.symbol, text: "\(rating.value(for: c))")
                }
            }
            if !rating.comment.isEmpty || rating.photoData != nil {
                HStack(alignment: .top) {
                    Text(rating.comment)
                        .font(.callout)
                    Spacer(minLength: 0)
                    if let data = rating.photoData { PhotoThumbnail(data: data) }
                }
            }
        }
        .padding(.vertical, 2)
    }
}

struct SeatRatingEditView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let hall: Hall
    let position: SeatPosition
    var rating: SeatRating? = nil
    var night: MovieNight? = nil

    @State private var values: [Criterion: Int] = [:]
    @State private var comment = ""
    @State private var date = Date.now
    @State private var photoData: Data?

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

                DatePicker("Datum", selection: $date, displayedComponents: .date)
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
            date = rating.date
            photoData = rating.photoData
        } else if let night {
            date = night.date
        }
    }

    private func save() {
        let target = rating ?? {
            let r = SeatRating(position: position)
            context.insert(r)
            r.hall = hall
            r.night = night
            return r
        }()
        for c in Criterion.allCases { target[keyPath: c.keyPath] = values[c] ?? 0 }
        target.comment = comment
        target.date = date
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
