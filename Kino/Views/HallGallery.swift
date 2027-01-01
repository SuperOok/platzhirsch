import SwiftUI
import SwiftData
import PhotosUI

// MARK: - Fotogalerie eines Saals

/// Saalfoto, weitere Fotos und die Saalplan-Vorlage an einem Ort.
struct HallGalleryView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Bindable var hall: Hall

    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var showingCamera = false
    @State private var viewing: PhotoItem?
    @State private var deleting: Entry?

    private enum Kind { case cover, buddy, extra(HallPhoto), plan }

    private struct Entry: Identifiable {
        let id: String
        let data: Data
        let caption: String?
        let kind: Kind
    }

    private var entries: [Entry] {
        var result: [Entry] = []
        if let data = hall.photoData { result.append(Entry(id: "cover", data: data, caption: "Titelbild", kind: .cover)) }
        if hall.coverIsFromBuddy, let data = hall.buddyPhotoData { result.append(Entry(id: "buddy", data: data, caption: nil, kind: .buddy)) }
        for photo in hall.photos.sorted(by: { $0.date > $1.date }) {
            if let data = photo.data {
                result.append(Entry(id: "\(photo.persistentModelID.hashValue)", data: data, caption: nil, kind: .extra(photo)))
            }
        }
        if let data = hall.planImageData { result.append(Entry(id: "plan", data: data, caption: "Saalplan-Vorlage", kind: .plan)) }
        return result
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    let all = entries
                    ForEach(Array(all.enumerated()), id: \.element.id) { index, entry in
                        Button { viewing = PhotoItem(photos: all.map(\.data), index: index,
                                                     locked: Set(all.indices.filter { all[$0].id == "buddy" })) } label: {
                            tile(entry)
                        }
                        .buttonStyle(.plain)
                        .contextMenu { menu(for: entry) }
                        .overlay(alignment: .topTrailing) {
                            Menu { menu(for: entry) } label: {
                                Image(systemName: "ellipsis")
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(.white)
                                    .frame(width: 30, height: 30)
                                    .background(Circle().fill(.black.opacity(0.6)))
                                    .frame(width: 44, height: 44)
                                    .contentShape(Rectangle())
                            }
                            .accessibilityLabel("Foto-Optionen")
                        }
                    }
                }
                .padding()
            }
            .overlay {
                if entries.isEmpty {
                    ContentUnavailableView("Noch keine Fotos", systemImage: "camera",
                                           description: Text("Fotos von Leinwand, Bestuhlung oder Eingang hinzufügen."))
                }
            }
            .background(VelvetBackdrop())
            .navigationTitle("Fotos · \(hall.standaloneName)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fertig") { dismiss() }
                }
                ToolbarItemGroup(placement: .primaryAction) {
                    if UIImagePickerController.isSourceTypeAvailable(.camera) {
                        Button("Foto aufnehmen", systemImage: "camera") { showingCamera = true }
                    }
                    PhotosPicker(selection: $pickerItems, maxSelectionCount: 10, matching: .images) {
                        Label("Aus Fotos wählen", systemImage: "photo.badge.plus")
                    }
                }
            }
            .onChange(of: pickerItems) { _, items in
                guard !items.isEmpty else { return }
                Task {
                    for item in items {
                        if let data = try? await item.loadTransferable(type: Data.self),
                           let image = UIImage(data: data) {
                            add(image)
                        }
                    }
                    pickerItems = []
                }
            }
            .fullScreenCover(isPresented: $showingCamera) {
                CameraPicker { add($0) }.ignoresSafeArea()
            }
            .fullScreenCover(item: $viewing) { item in
                PhotoViewer(item: item) { index in
                    let all = entries
                    if all.indices.contains(index) { delete(all[index]) }
                }
            }
            .alert("Foto löschen?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                   presenting: deleting) { entry in
                Button("Löschen", role: .destructive) { delete(entry) }
                Button("Abbrechen", role: .cancel) {}
            } message: { _ in
                Text("Das Foto wird aus der App entfernt.")
            }
        }
    }

    private func tile(_ entry: Entry) -> some View {
        Color.clear
            .aspectRatio(4 / 3, contentMode: .fit)
            .overlay {
                if let image = UIImage(data: entry.data) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .allowsHitTesting(false)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(alignment: .bottomLeading) {
                if let caption = entry.caption {
                    Text(caption.uppercased())
                        .font(.caption2.weight(.semibold))
                        .tracking(1)
                        .foregroundStyle(Theme.gold)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(.black.opacity(0.6)))
                        .padding(8)
                } else if case .buddy = entry.kind {
                    BuddyPhotoBadge().padding(8)
                }
            }
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Theme.gold.opacity(0.3), lineWidth: 1)
            )
    }

    @ViewBuilder
    private func menu(for entry: Entry) -> some View {
        switch entry.kind {
        case .cover:
            Button("Titelbild löschen", systemImage: "trash", role: .destructive) { deleting = entry }
        case .buddy:
            Button("Als eigenes Titelbild übernehmen", systemImage: "photo.artframe") { hall.photoData = hall.buddyPhotoData }
        case .extra(let photo):
            Button("Als Titelbild verwenden", systemImage: "photo.artframe") {
                let previous = hall.photoData
                hall.photoData = photo.data
                if let previous { photo.data = previous } else { remove(photo) }
            }
            Button("Foto löschen", systemImage: "trash", role: .destructive) { deleting = entry }
        case .plan:
            Button("Vorlage löschen", systemImage: "trash", role: .destructive) { deleting = entry }
        }
    }

    private func delete(_ entry: Entry) {
        switch entry.kind {
        case .cover: hall.photoData = nil
        // Gehört dem Buddy und käme beim nächsten Abgleich wieder.
        case .buddy: return
        case .extra(let photo): remove(photo)
        case .plan: hall.planImageData = nil
        }
        try? context.save()
    }

    /// Erst aus dem Saal lösen, damit Galerie und Fotozähler sofort stimmen.
    private func remove(_ photo: HallPhoto) {
        hall.photos.removeAll { $0 === photo }
        context.delete(photo)
    }

    private func add(_ image: UIImage) {
        guard let data = ImageProcessing.jpegData(from: image) else { return }
        if hall.photoData == nil {
            hall.photoData = data
        } else {
            let photo = HallPhoto(data: data)
            context.insert(photo)
            photo.hall = hall
        }
    }
}

// MARK: - Bausteine der Saalansicht

/// Kennzeichnet ein Saalfoto, das vom Buddy stammt.
struct BuddyPhotoBadge: View {
    var body: some View {
        HStack(spacing: 5) {
            BuddyIcon(size: 16)
            Text("von \(BuddySettings.name)").font(.caption2.weight(.semibold)).foregroundStyle(.white)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Capsule().fill(.black.opacity(0.6)))
        .accessibilityElement(children: .combine)
    }
}

/// Auswahl des Heatmap-Kriteriums als Chips (nil = Gesamt).
struct CriterionChips: View {
    @Binding var criterion: Criterion?

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 6) {
                chip(nil, title: "Gesamt", symbol: "star.fill")
                ForEach(Criterion.allCases) { c in
                    chip(c, title: c.title, symbol: c.symbol)
                }
            }
            .padding(.horizontal, 12)
        }
        .scrollIndicators(.hidden)
    }

    private func chip(_ value: Criterion?, title: String, symbol: String) -> some View {
        let selected = criterion == value
        return Button {
            withAnimation(.snappy) { criterion = value }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                Text(title)
            }
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .background(Capsule().fill(selected ? Theme.gold : Color.white.opacity(0.08)))
                .overlay(Capsule().strokeBorder(Theme.gold.opacity(selected ? 0 : 0.35), lineWidth: 1))
                .foregroundStyle(selected ? Theme.velvetDark : Color.white.opacity(0.85))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Kleine Platzkarte (Reihe | Platz) im Ticket-Stil.
struct SeatTicketMini: View {
    let layout: HallLayout
    let position: SeatPosition
    var score: Double? = nil
    /// Optionale Zeile ganz oben, z. B. der Saalname.
    var caption: String? = nil
    private let stub: CGFloat = 58

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 1) {
                if let caption {
                    Text(caption.uppercased())
                        .font(.system(size: 10, weight: .heavy))
                        .tracking(1)
                        .foregroundStyle(Theme.gold)
                        .lineLimit(1)
                        .padding(.bottom, 2)
                }
                HStack(spacing: 4) {
                    Image(systemName: "bookmark.fill").font(.system(size: 9))
                    Text("REIHE").font(.system(size: 9, weight: .bold)).tracking(1.5)
                }
                .foregroundStyle(.white.opacity(0.65))
                Text(layout.rowLabel(position.row))
                    .font(.system(size: 26, weight: .bold, design: .serif))
                    .foregroundStyle(.white)
                if let score {
                    Text("★ \(score.scoreText)")
                        .font(.caption2.bold())
                        .foregroundStyle(Theme.gold)
                }
            }
            .padding(.leading, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(spacing: 1) {
                Text("PLATZ").font(.system(size: 9, weight: .bold)).tracking(1.5)
                    .foregroundStyle(.white.opacity(0.65))
                Text("\(layout.seatNumber(position))")
                    .font(.system(size: 24, weight: .bold, design: .serif))
                    .foregroundStyle(Theme.gold)
            }
            .frame(width: stub)
        }
        .frame(width: 150, height: caption == nil ? 84 : 100)
        .ticket(stub: stub) {
            LinearGradient(colors: Theme.midnight, startPoint: .topLeading, endPoint: .bottomTrailing)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Rangplatz als Medaille: Gold, Silber, Bronze, danach schlicht.
struct RankMedal: View {
    let rank: Int

    private var color: Color {
        switch rank {
        case 1: Theme.gold
        case 2: Color(white: 0.78)
        case 3: Color(red: 0.8, green: 0.52, blue: 0.3)
        default: Color.white.opacity(0.25)
        }
    }

    var body: some View {
        Text("\(rank)")
            .font(.system(size: 15, weight: .bold, design: .serif))
            .foregroundStyle(rank <= 3 ? Theme.velvetDark : .white)
            .frame(width: 28, height: 28)
            .background(Circle().fill(color))
            .shadow(color: rank == 1 ? Theme.gold.opacity(0.6) : .clear, radius: 5)
    }
}

/// Platz als Kinosessel: Note im Sitz, Beschriftung darunter, optional Geweih oder Lesezeichen.
struct SeatIcon: View {
    enum Mark { case none, antlers, bookmark }
    let score: Double?
    var mark: Mark = .none
    let lines: [String]
    var highlight = false
    var accessibilityText = ""
    var width: CGFloat = 54

    var body: some View {
        VStack(spacing: 6) {
            Armchair()
                .frame(width: width)
                .overlay {
                    if let score {
                        Text(score.scoreText)
                            .font(.system(size: 16, weight: .bold, design: .serif))
                            .foregroundStyle(Theme.gold)
                            .shadow(color: .black.opacity(0.5), radius: 1.5)
                            .offset(y: -width * 0.08)
                    }
                }
                .overlay(alignment: .top) {
                    switch mark {
                    case .antlers:
                        AntlerShape()
                            .fill(Theme.gold)
                            .frame(width: width * 1.05, height: width * 0.5)
                            .shadow(color: .black.opacity(0.5), radius: 1)
                            .offset(y: -width * 0.42)
                    case .bookmark:
                        Image(systemName: "bookmark.fill")
                            .font(.system(size: width * 0.34))
                            .foregroundStyle(Theme.bookmark)
                            .shadow(color: .black.opacity(0.5), radius: 1)
                            .offset(y: -width * 0.3)
                    case .none:
                        EmptyView()
                    }
                }
                .padding(.top, width * 0.42)
            VStack(spacing: 0) {
                ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
                    Text(line)
                        .font(index == 0 && lines.count > 2 ? .caption2.weight(.bold) : .caption.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
            }
            .foregroundStyle(highlight ? Theme.gold : .white.opacity(0.85))
        }
        .frame(width: width + 10)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText.isEmpty ? lines.joined(separator: ", ") : accessibilityText)
    }
}
