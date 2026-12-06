import SwiftUI
import SwiftData
import UniformTypeIdentifiers

/// Geweih als Symbol für den Kino-Buddy.
struct BuddyIcon: View {
    var size: CGFloat = 22

    var body: some View {
        AntlerShape()
            .fill(Theme.gold)
            .frame(width: size, height: size * 0.56)
            .accessibilityHidden(true)
    }
}

/// Austausch mit dem Kino-Buddy per Datei: eigenes Kino-Paket teilen, Paket des Buddys einlesen.
struct BuddyView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Cinema.name) private var cinemas: [Cinema]
    @Query(filter: #Predicate<SeatRating> { $0.byBuddy }) private var buddySeats: [SeatRating]
    @Query(filter: #Predicate<Visit> { $0.byBuddy }) private var buddyVisits: [Visit]

    @AppStorage("myName") private var myName = ""
    @AppStorage("buddyName") private var buddyName = ""
    @AppStorage("buddyImportDate") private var importDate: Double = 0

    @State private var packageURL: URL?
    @State private var importing = false
    @State private var message: String?
    @State private var confirmingRemove = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(spacing: 10) {
                        BuddyIcon(size: 64)
                        Text("Gemeinsam bewerten")
                            .font(.system(.title3, design: .serif).bold())
                        Text("Beide teilen ihr Kino-Paket, z. B. per AirDrop oder Nachricht. Die Bewertungen des Buddys erscheinen getrennt mit dem Geweih – die eigenen bleiben unverändert.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                }

                Section("Namen") {
                    TextField("Mein Name", text: $myName)
                    TextField("Name des Buddys", text: $buddyName)
                }

                Section {
                    if let packageURL {
                        ShareLink(item: packageURL) {
                            Label("Mein Kino-Paket teilen", systemImage: "square.and.arrow.up")
                        }
                    } else {
                        Label("Kino-Paket wird erstellt …", systemImage: "square.and.arrow.up")
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Teilen")
                } footer: {
                    Text("Enthält Kinos, Säle mit Saalplan, eigene Bewertungen, Kinobesuche – keine Fotos. Besuche mit dem Buddy als Begleitung erscheinen bei ihm als eigene Besuche.")
                }

                Section {
                    Button("Paket des Buddys öffnen", systemImage: "square.and.arrow.down") { importing = true }
                    if let message {
                        Text(message).font(.footnote).foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Einlesen")
                } footer: {
                    Text("Das Paket zuerst in „Dateien“ sichern. Ein neues Paket ersetzt das vorherige; fehlende Kinos und Säle werden angelegt.")
                }

                if !buddySeats.isEmpty || !buddyVisits.isEmpty || importDate > 0 {
                    Section {
                        LabeledContent("Platzbewertungen", value: "\(buddySeats.count)")
                        LabeledContent("Kinobesuche", value: "\(buddyVisits.count)")
                        if importDate > 0 {
                            LabeledContent("Eingelesen", value: Date(timeIntervalSince1970: importDate)
                                .formatted(date: .abbreviated, time: .shortened))
                        }
                        Button("Daten des Buddys entfernen", systemImage: "trash", role: .destructive) { confirmingRemove = true }
                    } header: {
                        HStack(spacing: 6) {
                            BuddyIcon(size: 16)
                            Text(BuddySettings.name)
                        }
                    }
                }
            }
            .navigationTitle("Kino-Buddy")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fertig") { dismiss() }
                }
            }
            .task(id: myName) { packageURL = try? BuddyExchange.writeFile(BuddyExchange.makePackage(from: cinemas, sender: myName)) }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
                switch result {
                case .success(let url): read(url)
                case .failure: message = "Datei konnte nicht geöffnet werden."
                }
            }
            .confirmationDialog("Daten des Buddys entfernen?", isPresented: $confirmingRemove, titleVisibility: .visible) {
                Button("Entfernen", role: .destructive) {
                    try? BuddyExchange.removeBuddyData(from: context)
                    importDate = 0
                    message = nil
                }
            } message: {
                Text("Bewertungen und Besuche des Buddys werden gelöscht. Kinos und Säle bleiben.")
            }
        }
    }

    private func read(_ url: URL) {
        do {
            let package = try BuddyExchange.readFile(url)
            let summary = try BuddyExchange.importPackage(package, into: context)
            if !summary.sender.isEmpty { buddyName = summary.sender }
            importDate = Date.now.timeIntervalSince1970
            var parts = ["\(summary.cinemas) Kinos", "\(summary.seatRatings) Platzbewertungen", "\(summary.visits) Besuche"]
            if summary.plannedTogether > 0 { parts.append("\(summary.plannedTogether) gemeinsam geplant") }
            if summary.visitedTogether > 0 { parts.append("\(summary.visitedTogether) gemeinsame Besuche zum Bewerten") }
            if summary.newCinemas > 0 { parts.append("\(summary.newCinemas) Kinos neu angelegt") }
            message = "Eingelesen: " + parts.joined(separator: ", ") + "."
        } catch {
            message = "Kein gültiges Kino-Paket."
        }
    }
}

/// Kompakte Anzeige einer Bewertung des Buddys: Geweih, Name, Note, Kriterien und Kommentar.
struct BuddyRatingRow: View {
    struct Item: Identifiable {
        let id: String
        let symbol: String
        let title: String
        let value: Int
    }

    let overall: Double?
    let items: [Item]
    let comment: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                BuddyIcon(size: 26)
                Text(BuddySettings.name)
                    .font(.headline)
                Spacer()
                if let overall {
                    Text("★ \(overall.scoreText)")
                        .font(.headline)
                        .foregroundStyle(Theme.gold)
                }
            }
            let rated = items.filter { $0.value > 0 }
            if !rated.isEmpty {
                FlowLayout(spacing: 6) {
                    ForEach(rated) { item in
                        ValueChip(symbol: item.symbol, text: "\(item.title) \(item.value)")
                    }
                }
            }
            if !comment.isEmpty {
                Text(comment)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}

/// Umschalter „Ich / Buddy / Beide“ als Chips, der Buddy mit Geweih.
struct PerspectiveChips: View {
    @Binding var perspective: Perspective

    var body: some View {
        HStack(spacing: 6) {
            chip(.me) { Text("Ich") }
            chip(.buddy) {
                HStack(spacing: 4) {
                    AntlerShape().fill(perspective == .buddy ? Theme.velvetDark : Theme.gold).frame(width: 16, height: 9)
                    Text(BuddySettings.name)
                }
            }
            chip(.both) { Text("Beide") }
        }
    }

    private func chip<Label: View>(_ value: Perspective, @ViewBuilder label: () -> Label) -> some View {
        let selected = perspective == value
        return Button {
            withAnimation(.snappy) { perspective = value }
        } label: {
            label()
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
