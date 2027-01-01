import SwiftUI
import CloudKit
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
    @State private var cloud = BuddyCloud.shared
    @State private var share: CKShare?
    @State private var preparingShare = false
    @State private var shareError: String?
    @State private var confirmingStop = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(spacing: 10) {
                        BuddyIcon(size: 64)
                        Text("Gemeinsam bewerten")
                            .font(.system(.title3, design: .serif).bold())
                        Text("Über iCloud gleichen beide ihre Kinos, Bewertungen und Besuche automatisch ab. Die Bewertungen des Buddys erscheinen getrennt mit dem Geweih – die eigenen bleiben unverändert. Titelbilder der Säle werden mit abgeglichen und erscheinen dort, wo ein eigenes Foto fehlt.")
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

                cloudSection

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
                    Text("Alternativ per Datei")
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
            .sheet(item: $share) { share in
                CloudSharingView(share: share, container: cloud.cloudContainer) {
                    Task { await cloud.sync(context: context) }
                }
                .ignoresSafeArea()
            }
            .confirmationDialog("Teilen über iCloud beenden?", isPresented: $confirmingStop, titleVisibility: .visible) {
                Button("Beenden", role: .destructive) { Task { await cloud.stopSharing() } }
            } message: {
                Text("Der automatische Abgleich endet. Bereits eingelesene Daten des Buddys bleiben, bis sie entfernt werden.")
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
                    cinemas.flatMap(\.halls).forEach { $0.clearBuddyPhoto() }
                    try? BuddyExchange.removeBuddyData(from: context)
                    importDate = 0
                    message = nil
                }
            } message: {
                Text("Bewertungen, Besuche und Saalfotos des Buddys werden gelöscht. Kinos und Säle bleiben.")
            }
        }
    }

    @ViewBuilder
    private var cloudSection: some View {
        Section {
            if cloud.isConnected {
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Verbunden über iCloud")
                        Text(cloud.lastSync.map { "Zuletzt abgeglichen \($0.formatted(.relative(presentation: .named)))" } ?? "Noch nicht abgeglichen")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } icon: {
                    Image(systemName: "icloud.fill").foregroundStyle(Theme.gold)
                }
                Button {
                    Task { await cloud.sync(context: context) }
                } label: {
                    HStack {
                        Label("Jetzt abgleichen", systemImage: "arrow.triangle.2.circlepath")
                        Spacer()
                        if cloud.status == .syncing { ProgressView() }
                    }
                }
                .disabled(cloud.status == .syncing)
                if cloud.role == .owner {
                    Button("Teilnehmer verwalten", systemImage: "person.crop.circle.badge.checkmark") { openShare() }
                }
                Button("Teilen beenden", systemImage: "icloud.slash", role: .destructive) { confirmingStop = true }
            } else {
                Button {
                    openShare()
                } label: {
                    HStack {
                        Label("\(buddyName.isEmpty ? "Buddy" : buddyName) über iCloud einladen", systemImage: "person.crop.circle.badge.plus")
                        Spacer()
                        if preparingShare { ProgressView() }
                    }
                }
                .disabled(preparingShare)
            }
            if case .failed(let text) = cloud.status {
                Label(text, systemImage: "exclamationmark.triangle").foregroundStyle(.orange).font(.footnote)
            }
            if let shareError {
                Label(shareError, systemImage: "exclamationmark.triangle").foregroundStyle(.orange).font(.footnote)
            }
            if let summary = cloud.lastImportSummary {
                Text("Zuletzt eingelesen: \(summary)").font(.footnote).foregroundStyle(.secondary)
            }
        } header: {
            Text("iCloud")
        } footer: {
            Text(cloud.isConnected
                 ? "Der Abgleich läuft beim Öffnen und Schließen der App. Beide brauchen dafür Internet und ein iCloud-Konto."
                 : "Die Einladung kommt als Link, z. B. per Nachricht. Antippen öffnet Kino Platzhirsch und verbindet beide.")
        }
    }

    private func openShare() {
        preparingShare = true
        shareError = nil
        Task {
            do {
                share = try await cloud.prepareShare()
            } catch {
                shareError = error.localizedDescription
            }
            preparingShare = false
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
            if summary.visitedTogether > 0 { parts.append("\(summary.visitedTogether) gemeinsam gesehen") }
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
        var exact: Double? = nil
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
                        ValueChip(symbol: item.symbol, text: "\(item.title) \(RatingCardItem.text(item.value, item.exact))")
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

extension CKShare: @retroactive Identifiable {
    public var id: CKRecord.ID { recordID }
}
