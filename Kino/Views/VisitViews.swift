import SwiftUI
import SwiftData
import PhotosUI
import Charts

// MARK: - Kinobesuch erfassen

/// „Kinobesuch bewerten“: Ticket fotografieren, Kino, Saal, Platz, Film und Datum werden erkannt
/// und lassen sich korrigieren. Fehlende Kinos und Säle werden angelegt (Saal notfalls ohne Saalplan).
/// Danach geht es direkt zur Bewertung von Platz, Saal und Kino.
struct VisitCaptureView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Cinema.name) private var cinemas: [Cinema]

    /// Vorauswahl, z. B. wenn der Besuch aus einer Kinoseite erfasst wird.
    var presetCinema: Cinema? = nil

    @State private var photoData: Data?
    @State private var pickerItem: PhotosPickerItem?
    @State private var showingCamera = false
    @State private var reading = false
    @State private var info: TicketInfo?

    @State private var movieTitle = ""
    @State private var movieRating = 0.0
    @State private var date = Date.now
    /// Geplanter Besuch: Datum liegt in der Zukunft (Reservierung, vorab gekauftes Ticket).
    @State private var planned = false
    @State private var plannedTouched = false
    @State private var withBuddy = false
    @State private var reminderEnabled = true
    @State private var cinema: Cinema?
    @State private var newCinemaName = ""
    @State private var newCinemaCity = ""
    /// Treffer aus Apple Karten für ein neues Kino (Adresse, Website, Position) und Cinfinity-Abgleich.
    @State private var newAddress = ""
    @State private var newWebsite = ""
    @State private var newLatitude: Double?
    @State private var newLongitude: Double?
    @State private var newCinfinity: YesNo = .unknown
    @State private var cinfinityNote: String?
    @State private var suggestions: [CinemaSuggestion] = []
    @State private var appliedName: String?
    @State private var hall: Hall?
    @State private var newHallName = ""
    @State private var rowLabel = ""
    @State private var seatsText = ""
    @State private var notes = ""

    @State private var saved: Visit?

    var body: some View {
        NavigationStack {
            Group {
                if let saved, saved.planned {
                    PlannedConfirmation(visit: saved) { dismiss() }
                } else if let saved {
                    VisitRatePrompt(visit: saved) { dismiss() }
                } else {
                    form
                }
            }
            .navigationTitle(saved == nil ? "Ticket erfassen" : saved!.planned ? "Besuch geplant" : "Besuch gespeichert")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if saved == nil {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Abbrechen", role: .cancel) { dismiss() }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Sichern", role: .confirm) { save() }
                            .disabled(!canSave)
                    }
                }
            }
        }
        .onAppear { if cinema == nil { cinema = presetCinema } }
    }

    /// Wohin der Besuch einsortiert wird – abhängig vom Datum der Vorstellung.
    private var classificationText: String {
        let noDate = info != nil && info?.date == nil && !plannedTouched
        let base = planned
            ? "Einsortiert unter „Geplante Kinobesuche“, weil die Vorstellung noch bevorsteht."
                + (reminderEnabled ? " Nach dem Film erinnert eine Mitteilung ans Bewerten." : "")
            : "Einsortiert unter „Kinobesuche“, weil die Vorstellung schon stattgefunden hat."
        return noDate ? "Auf dem Ticket wurde kein Datum erkannt – bitte Vorstellung prüfen, davon hängt die Einordnung ab. " + base : base
    }

    private var canSave: Bool {
        cinema != nil || !newCinemaName.trimmingCharacters(in: .whitespaces).isEmpty
    }

    // MARK: Formular

    private var form: some View {
        Form {
            Section {
                if let photoData, let image = UIImage(data: photoData) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(maxHeight: 220)
                        .frame(maxWidth: .infinity)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                }
                if UIImagePickerController.isSourceTypeAvailable(.camera) {
                    Button("Ticket fotografieren", systemImage: "camera") { showingCamera = true }
                }
                PhotosPicker(selection: $pickerItem, matching: .images) {
                    Label(photoData == nil ? "Ticket aus Fotos wählen" : "Anderes Foto wählen", systemImage: "photo")
                }
                if reading {
                    HStack {
                        ProgressView()
                        Text("Ticket wird gelesen …").foregroundStyle(.secondary)
                    }
                } else if let info {
                    Label(summary(of: info), systemImage: info.lines.isEmpty ? "exclamationmark.triangle" : "text.viewfinder")
                        .foregroundStyle(info.lines.isEmpty ? .orange : .green)
                    if !info.lines.isEmpty {
                        DisclosureGroup("Erkannter Text") {
                            Text(info.lines.joined(separator: "\n"))
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                        }
                    }
                }
            } header: {
                Text("Ticket")
            } footer: {
                Text("Ticket oder Reservierungsbestätigung (auch als Screenshot): Kino, Saal, Reihe, Platz, Film und Datum werden gelesen – alles lässt sich unten korrigieren.")
            }

            Section {
                TextField("Filmtitel", text: $movieTitle)
                DatePicker("Vorstellung", selection: $date)
                Toggle(isOn: Binding { planned } set: { planned = $0; plannedTouched = true }) {
                    Label("Geplanter Besuch", systemImage: "calendar.badge.clock")
                }
                if planned {
                    Toggle(isOn: $reminderEnabled) {
                        Label("Erinnerung zum Bewerten", systemImage: "bell.badge")
                    }
                }
                BuddyCompanionToggle(isOn: $withBuddy, planned: planned)
            } header: {
                Text("Film")
            } footer: {
                Text(classificationText)
            }

            if !planned {
                Section {
                    MovieRatingInput(value: $movieRating)
                } header: {
                    Text("Wie war der Film?")
                } footer: {
                    Text("Über die Sterne wischen oder tippen, mit − und + in Zehntelschritten anpassen. Optional.")
                }
            }

            Section {
                Picker("Kino", selection: $cinema) {
                    Text("Neues Kino …").tag(Cinema?.none)
                    ForEach(cinemas) { Text($0.name).tag(Optional($0)) }
                }
                if cinema == nil {
                    TextField("Name des Kinos", text: $newCinemaName)
                        .autocorrectionDisabled()
                    ForEach(suggestions) { suggestion in
                        Button { apply(suggestion) } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "mappin.and.ellipse")
                                    .foregroundStyle(Theme.gold)
                                    .frame(width: 24)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(suggestion.name)
                                    Text([suggestion.address, suggestion.city].filter { !$0.isEmpty }.joined(separator: " · "))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: "arrow.down.doc").foregroundStyle(.secondary)
                            }
                        }
                        .tint(.primary)
                    }
                    TextField("Ort", text: $newCinemaCity)
                    TextField("Adresse", text: $newAddress)
                    TextField("Website", text: $newWebsite)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    YesNoRow(title: CinemaFeature.cinfinity.title, symbol: CinemaFeature.cinfinity.symbol,
                             hint: cinfinityNote ?? CinemaFeature.cinfinity.hint, answer: $newCinfinity)
                }
            } header: {
                Text("Kino")
            } footer: {
                if cinema == nil {
                    Text(suggestions.isEmpty
                         ? "Neues Kino wird angelegt. Name eintippen, um Vorschläge aus Apple Karten zu sehen."
                         : "Vorschlag antippen übernimmt Name, Ort, Adresse, Website und Kartenposition – alles bleibt änderbar.")
                }
            }

            Section {
                if cinema?.isSingleHall != true {
                    Picker("Saal", selection: $hall) {
                        Text(cinema?.halls.isEmpty == false ? "Neuer Saal …" : "Neuer Saal").tag(Hall?.none)
                        ForEach(cinema?.sortedHalls ?? []) { Text($0.name).tag(Optional($0)) }
                    }
                    if hall == nil {
                        TextField("Name, z. B. Saal 3", text: $newHallName)
                    }
                }
                HStack {
                    TextField("Reihe", text: $rowLabel)
                        .textInputAutocapitalization(.characters)
                    Divider()
                    TextField("Platz, z. B. 5, 6", text: $seatsText)
                        .keyboardType(.numbersAndPunctuation)
                }
            } header: {
                Text(cinema?.isSingleHall == true ? "Platz" : "Saal und Platz")
            } footer: {
                Text(seatFooter)
            }

            Section("Notiz") {
                TextField("Mit wem, Eindruck …", text: $notes, axis: .vertical)
                    .lineLimit(2...5)
            }
        }
        .onChange(of: cinema) { _, newValue in
            if let hall, hall.cinema != newValue { self.hall = nil }
            if self.hall == nil, let newValue { self.hall = matchHall(newHallName, in: newValue) }
        }
        .task(id: newCinemaName) { await searchSuggestions() }
        .onChange(of: date, initial: true) { _, newDate in
            // Vorstellung in der Zukunft: als geplant vormerken, solange nicht von Hand umgestellt.
            if !plannedTouched { planned = newDate > Date.now.addingTimeInterval(30 * 60) }
        }
        .onChange(of: pickerItem) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                    await use(image)
                }
                pickerItem = nil
            }
        }
        .fullScreenCover(isPresented: $showingCamera) {
            CameraPicker { image in Task { await use(image) } }.ignoresSafeArea()
        }
    }

    private var seatFooter: String {
        let seats = parsedSeats
        guard !rowLabel.isEmpty, !seats.isEmpty else {
            return "Ohne Reihe und Platz wird nur der Besuch gespeichert."
        }
        if let hall = hall ?? cinema?.onlyHall, hall.hasPlan {
            let missing = seats.filter { hall.layout.position(rowLabel: rowLabel, seatNumber: $0) == nil }
            if missing.isEmpty { return "Im Saalplan gefunden: \(hall.layout.seatsText(resolved(in: hall.layout)))." }
            return "Reihe \(rowLabel), Platz \(missing.map(String.init).joined(separator: ", ")) gibt es im Saalplan nicht – der Besuch wird ohne diese Plätze gespeichert."
        }
        if cinema?.isSingleHall == true {
            return "Für dieses Kino entsteht ein einfaches Raster, der Saalplan lässt sich später einlesen."
        }
        return "Der Saal wird neu angelegt – zunächst mit einfachem Raster, der Saalplan lässt sich später einlesen."
    }

    private var parsedSeats: [Int] {
        seatsText.components(separatedBy: CharacterSet.decimalDigits.inverted).compactMap(Int.init).filter { $0 > 0 }
    }

    private func resolved(in layout: HallLayout) -> [SeatPosition] {
        parsedSeats.compactMap { layout.position(rowLabel: rowLabel, seatNumber: $0) }
    }

    private func summary(of info: TicketInfo) -> String {
        if info.lines.isEmpty { return "Kein Text erkannt – Angaben bitte von Hand eintragen." }
        var found: [String] = []
        if info.cinemaName != nil { found.append("Kino") }
        if info.hallName != nil { found.append("Saal") }
        if info.rowLabel != nil { found.append("Reihe") }
        if !info.seatNumbers.isEmpty { found.append("Platz") }
        if info.movieTitle != nil { found.append("Film") }
        if info.date != nil { found.append("Datum") }
        if info.suggestedCinemaName != nil, info.cinemaName == nil { found.insert("Kino", at: 0) }
        let text = found.isEmpty ? "Text gelesen, aber keine Angaben sicher erkannt." : "Erkannt: " + found.joined(separator: ", ")
        return info.usedAssistant ? text + " (ergänzt mit Apple Intelligence)" : text
    }

    // MARK: Ticket lesen

    private func use(_ image: UIImage) async {
        photoData = ImageProcessing.jpegData(from: image)
        guard let cgImage = image.normalizedCGImage() else { return }
        reading = true
        var result = await TicketReader.read(cgImage, knownCinemas: cinemas.map(\.name))
        result = await TicketAssistant.complete(result)
        reading = false
        info = result
        apply(result)
    }

    private func apply(_ info: TicketInfo) {
        if let title = info.movieTitle { movieTitle = title }
        if let d = info.date { date = d }
        if let name = info.cinemaName, let match = cinemas.first(where: { $0.name == name }) {
            cinema = match
        } else if let suggested = info.suggestedCinemaName,
                  let match = cinemas.first(where: { $0.name.localizedCaseInsensitiveContains(suggested) || suggested.localizedCaseInsensitiveContains($0.name) }) {
            cinema = match
        } else if cinema == nil {
            newCinemaName = info.suggestedCinemaName ?? info.lines.first ?? ""
            if let city = info.suggestedCity { newCinemaCity = city }
        }
        if let hallName = info.hallName {
            newHallName = hallName
            if let cinema { hall = matchHall(hallName, in: cinema) }
        }
        if let row = info.rowLabel { rowLabel = row }
        if cinema == nil, !newCinemaName.isEmpty {
            Task { await lookUpNewCinema() }
        }
        if !info.seatNumbers.isEmpty { seatsText = info.seatNumbers.map(String.init).joined(separator: ", ") }
    }

    /// Neues Kino in Apple Karten suchen: Name und Ort vereinheitlichen, Adresse, Website,
    /// Position und Cinfinity-Teilnahme beim Sichern übernehmen.
    private func lookUpNewCinema() async {
        let found = await CinemaLookup.search("\(newCinemaName) \(newCinemaCity)")
        guard let first = found.first, cinema == nil else { return }
        apply(first)
        suggestions = Array(found.dropFirst().prefix(3))
    }

    /// Vorschläge beim Tippen des Kinonamens; nicht direkt nach Übernahme eines Vorschlags.
    private func searchSuggestions() async {
        let query = newCinemaName.trimmingCharacters(in: .whitespaces)
        guard cinema == nil, query != appliedName, query.count >= 3 else { return }
        try? await Task.sleep(for: .milliseconds(450))
        guard !Task.isCancelled else { return }
        let found = await CinemaLookup.search(query)
        guard !Task.isCancelled else { return }
        withAnimation { suggestions = found }
    }

    private func apply(_ suggestion: CinemaSuggestion) {
        newCinemaName = suggestion.name
        appliedName = suggestion.name
        if !suggestion.city.isEmpty { newCinemaCity = suggestion.city }
        newAddress = suggestion.address
        newWebsite = suggestion.website
        newLatitude = suggestion.latitude
        newLongitude = suggestion.longitude
        withAnimation { suggestions = [] }
        cinfinityNote = "Wird auf cinfinity.de geprüft …"
        Task {
            if let answer = await CinemaLookup.cinfinity(name: suggestion.name, city: suggestion.city, address: suggestion.address) {
                newCinfinity = answer
                cinfinityNote = answer == .yes ? "Laut cinfinity.de nimmt dieses Kino teil." : "Auf cinfinity.de nicht als teilnehmendes Kino gefunden."
            } else {
                cinfinityNote = "cinfinity.de war nicht erreichbar."
            }
        }
    }

    /// Saal mit gleicher Nummer bzw. gleichem Kennbuchstaben („Saal 3“ ↔ „Kino 3“).
    private func matchHall(_ name: String, in cinema: Cinema) -> Hall? {
        if let only = cinema.onlyHall { return only }
        let key = name.split(separator: " ").last.map(String.init)?.uppercased()
        guard let key, !key.isEmpty else { return nil }
        return cinema.halls.first { $0.name.uppercased() == name.uppercased() }
            ?? cinema.halls.first { $0.name.split(separator: " ").last.map { String($0).uppercased() } == key }
            ?? fuzzyHall(name, in: cinema)
    }

    /// Saalnamen wie „Truffaut“ trotz Lesefehler finden („Ruffaut“): höchstens ein Buchstabe Unterschied.
    private func fuzzyHall(_ name: String, in cinema: Cinema) -> Hall? {
        func fold(_ s: String) -> [Character] {
            Array(s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current).filter(\.isLetter))
        }
        let target = fold(name)
        guard target.count >= 4 else { return nil }
        return cinema.halls.first { hall in
            let candidate = fold(hall.name)
            return candidate.count >= 4 && Self.editDistance(candidate, target) <= 1
        }
    }

    private static func editDistance(_ a: [Character], _ b: [Character]) -> Int {
        var previous = Array(0...b.count)
        for (i, ca) in a.enumerated() {
            var current = [i + 1]
            for (j, cb) in b.enumerated() {
                current.append(min(previous[j + 1] + 1, current[j] + 1, previous[j] + (ca == cb ? 0 : 1)))
            }
            previous = current
        }
        return previous[b.count]
    }

    // MARK: Sichern

    private func save() {
        let targetCinema: Cinema
        if let cinema {
            targetCinema = cinema
        } else {
            targetCinema = Cinema(name: newCinemaName.trimmingCharacters(in: .whitespaces),
                                  city: newCinemaCity.trimmingCharacters(in: .whitespaces))
            targetCinema.address = newAddress.trimmingCharacters(in: .whitespaces)
            targetCinema.website = newWebsite.trimmingCharacters(in: .whitespaces)
            targetCinema.latitude = newLatitude
            targetCinema.longitude = newLongitude
            targetCinema.cinfinity = newCinfinity.rawValue
            context.insert(targetCinema)
        }

        // Im Ein-Saal-Kino steht der Saal fest, auch ohne Auswahl.
        var targetHall = hall ?? targetCinema.onlyHall
        let isSingleHall = targetCinema.isSingleHall
        let trimmedHallName = newHallName.trimmingCharacters(in: .whitespaces)
        if let targetHall, !targetHall.hasPlan, !rowLabel.isEmpty {
            targetHall.layout = ticketLayout()
            targetHall.hasPlan = true
        } else if targetHall == nil, isSingleHall ? !rowLabel.isEmpty : !trimmedHallName.isEmpty || !rowLabel.isEmpty {
            let name = isSingleHall || trimmedHallName.isEmpty ? Hall.onlyHallName : trimmedHallName
            targetHall = makeHall(named: name, in: targetCinema)
        }

        let visit = Visit(date: date, movieTitle: movieTitle.trimmingCharacters(in: .whitespaces))
        visit.ticketPhoto = photoData
        visit.movieRating = planned ? 0 : movieRating
        visit.planned = planned
        visit.withBuddy = withBuddy
        visit.reminderEnabled = reminderEnabled
        var note = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        if let targetHall {
            let positions = resolved(in: targetHall.layout)
            visit.seatKeys = positions.map(\.key)
            if positions.count < parsedSeats.count, !rowLabel.isEmpty {
                let missing = "Laut Ticket: Reihe \(rowLabel), Platz \(seatsText)"
                note = note.isEmpty ? missing : note + "\n" + missing
            }
        }
        visit.notes = note
        context.insert(visit)
        visit.cinema = targetCinema
        visit.hall = targetHall
        try? context.save()
        // Hat der Buddy dieselbe Vorstellung schon erfasst, wird daraus ein Besuch.
        VisitMerge.run(context, keeping: visit)
        if visit.planned { Task { await VisitReminder.schedule(visit) } }
        withAnimation { saved = visit }
    }

    /// Neuer Saal mit einfachem Raster.
    private func makeHall(named name: String, in cinema: Cinema) -> Hall {
        let newHall = Hall(name: name, layout: ticketLayout())
        context.insert(newHall)
        newHall.cinema = cinema
        return newHall
    }

    /// Einfaches Raster, groß genug für die Plätze vom Ticket.
    private func ticketLayout() -> HallLayout {
        let letters = !rowLabel.isEmpty && rowLabel.allSatisfy(\.isLetter)
        let rowIndex: Int = {
            if letters {
                return rowLabel.uppercased().unicodeScalars.reduce(0) { $0 * 26 + Int($1.value) - 64 } - 1
            }
            return (Int(rowLabel) ?? 1) - 1
        }()
        var layout = HallLayout.standard
        layout.rowLetters = letters
        layout.rows = max(layout.rows, rowIndex + 1)
        layout.columns = max(layout.columns, parsedSeats.max() ?? 0)
        return layout
    }
}

/// Nach dem Speichern: direkt Platz, Saal und Kino bewerten.
struct VisitRatePrompt: View {
    @Environment(\.modelContext) private var context
    @Bindable var visit: Visit
    let onDone: () -> Void
    /// Eigener Ablauf zum Löschen (z. B. Detailansicht schließen); sonst schließt der Dialog und löscht danach.
    var onDelete: (() -> Void)? = nil
    @State private var confirmingDelete = false

    @State private var ratingSeat: SeatPosition?
    @State private var ratingHall = false
    @State private var ratingCinema = false

    var body: some View {
        List {
            Section {
                VisitTicket(visit: visit)
                    .cardRow()
            }
            if visit.planned {
                Section {
                    MovieRatingInput(value: $visit.movieRating)
                } header: {
                    Text("Wie war der Film?")
                }
            }
            Section {
                if let hall = visit.hall {
                    ForEach(visit.seats) { seat in
                        rateButton("Platz \(hall.layout.shortLabel(seat)) bewerten", symbol: "chair",
                                   done: hall.rating(at: seat) != nil) { ratingSeat = seat }
                    }
                    if !hall.isOnlyHall {
                        rateButton("\(hall.name) bewerten", symbol: "theatermasks", done: hall.comment != nil) { ratingHall = true }
                    }
                }
                if let cinema = visit.cinema {
                    rateButton("\(cinema.name) bewerten", symbol: "building.columns",
                               done: cinema.isSingleHall ? cinema.combinedRating != nil : cinema.rating != nil) { ratingCinema = true }
                }
            } header: {
                Text("Bewerten")
            } footer: {
                Text("Vorhandene Bewertungen werden angepasst, nicht verdoppelt.")
            }
            if visit.planned {
                Section {
                    Button("Nicht hingegangen – Besuch löschen", systemImage: "trash", role: .destructive) {
                        confirmingDelete = true
                    }
                }
            }
            Section {
                Button("Fertig") {
                    // Ein geplanter Besuch, dessen Vorstellung begonnen hat, gilt als besucht.
                    if visit.planned, visit.date <= .now {
                        visit.planned = false
                        VisitReminder.cancel(visit)
                    }
                    onDone()
                }
                .frame(maxWidth: .infinity)
                .bold()
            }
        }
        .scrollContentBackground(.hidden)
        .background(VelvetBackdrop())
        .confirmationDialog("„\(visit.movieTitle.isEmpty ? "Kinobesuch" : visit.movieTitle)“ löschen?",
                            isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Löschen", role: .destructive) {
                if let onDelete {
                    onDelete()
                } else {
                    // Erst den Dialog schließen; die Ansicht greift sonst auf den gelöschten Besuch zu.
                    onDone()
                    let visit = visit
                    Task {
                        try? await Task.sleep(for: .milliseconds(500))
                        visit.delete(from: context)
                    }
                }
            }
        } message: {
            Text(visit.deleteMessage)
        }
        .sheet(item: $ratingSeat) { seat in
            if let hall = visit.hall {
                SeatRatingEditView(hall: hall, position: seat, rating: hall.rating(at: seat))
            }
        }
        .sheet(isPresented: $ratingHall) {
            if let hall = visit.hall { HallCommentEditView(hall: hall, comment: hall.comment) }
        }
        .sheet(isPresented: $ratingCinema) {
            if let cinema = visit.cinema {
                if cinema.isSingleHall {
                    CombinedRatingEditView(cinema: cinema)
                } else {
                    CinemaRatingEditView(cinema: cinema, rating: cinema.rating)
                }
            }
        }
    }

    private func rateButton(_ title: String, symbol: String, done: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Label(title, systemImage: symbol)
                Spacer()
                if done {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                } else {
                    Image(systemName: "chevron.right").foregroundStyle(.secondary)
                }
            }
        }
        .tint(.primary)
    }
}

/// Nach dem Speichern eines geplanten Besuchs: Bestätigung mit Erinnerungszeit.
struct PlannedConfirmation: View {
    let visit: Visit
    let onDone: () -> Void

    var body: some View {
        List {
            Section {
                VisitTicket(visit: visit).cardRow()
            }
            Section {
                if visit.reminderEnabled {
                    Label {
                        Text("Erinnerung zum Bewerten am \(VisitReminder.reminderDate(for: visit).formatted(.dateTime.weekday(.wide).day().month(.wide).hour().minute()))")
                    } icon: {
                        Image(systemName: "bell.badge").foregroundStyle(Theme.gold)
                    }
                } else {
                    Label("Keine Erinnerung – Bewertung über „Geplante Kinobesuche“", systemImage: "bell.slash")
                        .foregroundStyle(.secondary)
                }
                if let hall = visit.hall, !visit.seats.isEmpty {
                    SeatCardShareButton(hall: hall, seats: visit.seats, movieTitle: visit.movieTitle, date: visit.date)
                }
            } footer: {
                Text("Der Besuch steht auf der Startseite unter „Geplante Kinobesuche“.")
            }
            Section {
                Button("Fertig", action: onDone)
                    .frame(maxWidth: .infinity)
                    .bold()
            }
        }
        .scrollContentBackground(.hidden)
        .background(VelvetBackdrop())
    }
}

struct PlannedVisitsRoute: Hashable {}

/// Geplante Kinobesuche: anstehende zuerst; vorbei, aber noch unbewertet, oben mit Hinweis.
struct PlannedVisitsView: View {
    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<Visit> { $0.planned }, sort: \Visit.date) private var visits: [Visit]
    @State private var capturing = false
    @State private var rating: Visit?
    @State private var deleting: Visit?

    var body: some View {
        let due = visits.filter { VisitReminder.isDue($0) }
        let upcoming = visits.filter { !VisitReminder.isDue($0) }
        List {
            if !due.isEmpty {
                Section {
                    ForEach(due) { visit in
                        Button { rating = visit } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                VisitTicket(visit: visit)
                                Label("Jetzt bewerten", systemImage: "star.bubble")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(Theme.gold)
                                    .padding(.leading, 6)
                            }
                        }
                        .buttonStyle(.plain)
                        .cardRow()
                        .swipeActions { deleteAction(visit) }
                        .contextMenu { deleteMenu(visit) }
                    }
                } header: {
                    Text("Bewertung offen")
                } footer: {
                    Text("Zum Löschen nach links wischen oder lange drücken.")
                }
            }
            if !upcoming.isEmpty {
                Section {
                    ForEach(upcoming) { visit in
                        NavigationLink(value: visit) {
                            VStack(alignment: .leading, spacing: 4) {
                                VisitTicket(visit: visit)
                                Text(visit.date.formatted(.relative(presentation: .named)).capitalized)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                    .padding(.leading, 6)
                            }
                        }
                        .buttonStyle(.plain)
                        .cardRow()
                        .swipeActions { deleteAction(visit) }
                        .contextMenu { deleteMenu(visit) }
                    }
                } header: {
                    Text("Demnächst")
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(VelvetBackdrop())
        .overlay {
            if visits.isEmpty {
                ContentUnavailableView {
                    Label("Nichts geplant", systemImage: "calendar.badge.clock")
                } description: {
                    Text("Reservierungsbestätigung oder vorab gekauftes Ticket fotografieren – der Besuch erscheint hier.")
                } actions: {
                    Button("Ticket erfassen") { capturing = true }
                        .buttonStyle(.borderedProminent)
                }
            }
        }
        .navigationTitle("Geplante Kinobesuche")
        .confirmationDialog("„\(deleting?.movieTitle.isEmpty == false ? deleting!.movieTitle : "Kinobesuch")“ löschen?",
                            isPresented: Binding { deleting != nil } set: { if !$0 { deleting = nil } },
                            titleVisibility: .visible, presenting: deleting) { visit in
            Button("Löschen", role: .destructive) { visit.delete(from: context) }
        } message: { visit in
            Text(visit.deleteMessage)
        }
        .toolbar {
            Button("Ticket erfassen", systemImage: "ticket") { capturing = true }
        }
        .sheet(isPresented: $capturing) { VisitCaptureView() }
        .sheet(item: $rating) { visit in
            NavigationStack {
                VisitRatePrompt(visit: visit) { rating = nil }
                    .navigationTitle("Kinobesuch bewerten")
                    .navigationBarTitleDisplayMode(.inline)
            }
        }
    }
}

extension PlannedVisitsView {
    private func deleteAction(_ visit: Visit) -> some View {
        Button("Löschen", systemImage: "trash", role: .destructive) { deleting = visit }
    }

    private func deleteMenu(_ visit: Visit) -> some View {
        Button("Besuch löschen", systemImage: "trash", role: .destructive) { deleting = visit }
    }
}

// MARK: - Darstellung eines Besuchs

/// Besuch als Eintrittskarte: Film, Kino und Saal links, Datum im Abschnitt.
struct VisitTicket: View {
    let visit: Visit
    private let stub: CGFloat = 86

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text([visit.cinema?.name, visit.hall?.shownName].compactMap { $0 }.joined(separator: " · ").uppercased())
                    .font(.caption2.weight(.semibold))
                    .tracking(1.5)
                    .foregroundStyle(Theme.gold)
                    .lineLimit(1)
                Text(visit.movieTitle.isEmpty ? "Ohne Titel" : visit.movieTitle)
                    .font(.system(.title3, design: .serif).bold())
                    .foregroundStyle(.white)
                    .lineLimit(2)
                if visit.movieRating > 0 {
                    HStack(spacing: 6) {
                        PreciseStars(value: visit.movieRating, size: 11)
                        Text(visit.movieRating.scoreText)
                            .font(.caption.bold())
                            .foregroundStyle(Theme.gold)
                    }
                }
                if let hall = visit.hall, !visit.seats.isEmpty {
                    Text(hall.layout.seatsText(visit.seats))
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.75))
                }
                if visit.byBuddy || visit.withBuddy {
                    HStack(spacing: 4) {
                        AntlerShape().fill(Theme.gold).frame(width: 18, height: 10)
                        Text(visit.byBuddy ? BuddySettings.name : "mit \(BuddySettings.name)").font(.caption2)
                        if !visit.byBuddy, visit.buddyMovieRating > 0 {
                            Text("★ \(visit.buddyMovieRating.scoreText)")
                                .font(.caption.bold())
                                .foregroundStyle(Theme.gold)
                                .accessibilityLabel("Bewertung von \(BuddySettings.name): \(visit.buddyMovieRating.scoreText)")
                        }
                    }
                    .foregroundStyle(.white.opacity(0.7))
                }
            }
            .padding(.leading, 16)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(spacing: 0) {
                Text(visit.date.formatted(.dateTime.day()))
                    .font(.system(size: 28, weight: .bold, design: .serif))
                    .foregroundStyle(Theme.gold)
                Text(visit.date.formatted(.dateTime.month(.abbreviated)).uppercased())
                    .font(.caption2.weight(.semibold)).tracking(1.5)
                    .foregroundStyle(.white.opacity(0.7))
                Text(visit.date.formatted(.dateTime.year()))
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.5))
            }
            .frame(width: stub)
        }
        .frame(minHeight: 84)
        .ticket(stub: stub) {
            LinearGradient(colors: [Theme.velvet, Theme.velvetDark], startPoint: .topLeading, endPoint: .bottomTrailing)
        }
        .accessibilityElement(children: .combine)
    }
}

struct VisitDetailView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Bindable var visit: Visit

    @State private var viewing: PhotoItem?
    @State private var confirmingDelete = false
    @State private var rating = false

    var body: some View {
        List {
            Section {
                VisitTicket(visit: visit).cardRow()
            }
            Section {
                TextField("Filmtitel", text: $visit.movieTitle)
                DatePicker("Vorstellung", selection: $visit.date)
                TextField("Notiz", text: $visit.notes, axis: .vertical)
                if !visit.byBuddy {
                    Toggle(isOn: $visit.planned) {
                        Label("Geplanter Besuch", systemImage: "calendar.badge.clock")
                    }
                    if visit.planned {
                        Toggle(isOn: $visit.reminderEnabled) {
                            Label("Erinnerung zum Bewerten", systemImage: "bell.badge")
                        }
                    }
                    BuddyCompanionToggle(isOn: $visit.withBuddy, planned: visit.planned)
                }
            } header: {
                Text("Film")
            } footer: {
                if visit.planned, visit.reminderEnabled, VisitReminder.reminderDate(for: visit) > .now {
                    Text("Erinnerung zum Bewerten am \(VisitReminder.reminderDate(for: visit).formatted(date: .abbreviated, time: .shortened)).")
                }
            }
            if !visit.planned || VisitReminder.isDue(visit) {
            Section("Bewertung des Films") {
                if !visit.byBuddy {
                    MovieRatingInput(value: $visit.movieRating)
                }
                if visit.byBuddy || visit.withBuddy {
                    HStack(spacing: 10) {
                        BuddyIcon(size: 22)
                        Text(BuddySettings.name)
                        Spacer()
                        if visit.ratingByBuddy > 0 {
                            PreciseStars(value: visit.ratingByBuddy, size: 16)
                            Text(visit.ratingByBuddy.scoreText)
                                .font(.headline).foregroundStyle(Theme.gold)
                        } else {
                            Text("noch nicht bewertet").font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            }
            if let hall = visit.hall, !visit.seats.isEmpty {
                Section {
                    SeatMapView(layout: hall.layout, ratings: hall.ratingsByPosition,
                                highlighted: Set(visit.seats)) { _ in }
                        .allowsHitTesting(false)
                        .frame(maxWidth: .infinity)
                        .listRowInsets(EdgeInsets(top: 8, leading: 4, bottom: 8, trailing: 4))
                        .listRowBackground(
                            LinearGradient(colors: [Theme.velvet, Theme.velvetDark], startPoint: .top, endPoint: .bottom)
                        )
                        .environment(\.colorScheme, .dark)
                    SeatCardShareButton(hall: hall, seats: visit.seats, movieTitle: visit.movieTitle, date: visit.date)
                } header: {
                    Text("Plätze")
                }
            }
            if !visit.byBuddy, !visit.planned || VisitReminder.isDue(visit) {
                Section {
                    Button("Platz, Saal und Kino bewerten", systemImage: "star.bubble") { rating = true }
                }
            }
            if let data = visit.ticketPhoto, let image = UIImage(data: data) {
                Section("Ticket") {
                    Button { viewing = PhotoItem(data: data) } label: {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFit()
                            .frame(maxHeight: 260)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.plain)
                }
            }
            Section {
                Button("Besuch löschen", systemImage: "trash", role: .destructive) { confirmingDelete = true }
            }
        }
        .scrollContentBackground(.hidden)
        .background(VelvetBackdrop())
        .navigationTitle(visit.movieTitle.isEmpty ? "Kinobesuch" : visit.movieTitle)
        .navigationBarTitleDisplayMode(.inline)
        .fullScreenCover(item: $viewing) { PhotoViewer(item: $0) }
        .sheet(isPresented: $rating) {
            NavigationStack {
                VisitRatePrompt(visit: visit, onDone: { rating = false }, onDelete: {
                    // Erst Bewertung und Detailansicht schließen, dann löschen.
                    rating = false
                    dismiss()
                    Task {
                        try? await Task.sleep(for: .milliseconds(500))
                        visit.delete(from: context)
                    }
                })
                    .navigationTitle("Bewerten")
                    .navigationBarTitleDisplayMode(.inline)
            }
        }
        .onChange(of: visit.date) { Task { await VisitReminder.schedule(visit) } }
        .onChange(of: visit.planned) { Task { await VisitReminder.schedule(visit) } }
        .onChange(of: visit.reminderEnabled) { Task { await VisitReminder.schedule(visit) } }
        .confirmationDialog("Besuch löschen?", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Löschen", role: .destructive) {
                dismiss()
                let visit = visit
                Task {
                    try? await Task.sleep(for: .milliseconds(500))
                    visit.delete(from: context)
                }
            }
        } message: {
            Text(visit.deleteMessage)
        }
    }
}

// MARK: - Alle Besuche und Statistik

struct VisitsView: View {
    @Query(sort: \Visit.date, order: .reverse) private var visits: [Visit]
    @State private var capturing = false
    @AppStorage("perspective") private var perspective: Perspective = .me

    @State private var playing: StoryRequest?

    private var shown: [Visit] { visits.seen(from: perspective) }

    var body: some View {
        List {
            if visits.contains(where: { $0.byBuddy || $0.buddyMovieRating > 0 }) {
                Section {
                    PerspectivePicker(perspective: $perspective)
                }
            }
            let storyYears = YearStory.availableYears(in: shown)
            if let year = storyYears.first {
                Section {
                    Button {
                        playing = StoryRequest(year: year, visits: visits, perspective: perspective)
                    } label: {
                        YearStoryTicket(year: year, perspective: perspective)
                    }
                    .buttonStyle(.plain)
                    .cardRow()
                    if storyYears.count > 1 {
                        StoryYearPicker(years: storyYears) {
                            playing = StoryRequest(year: $0, visits: visits, perspective: perspective)
                        }
                        .cardRow()
                    }
                }
            }
            if !shown.isEmpty {
                Section {
                    VisitStatistics(visits: shown, perspective: perspective).cardRow()
                    NavigationLink(value: StatisticsRoute()) {
                        Label("Vergleich, Rückblick, Rangliste", systemImage: "chart.bar.xaxis")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.gold)
                            .padding(.vertical, 8)
                            .padding(.leading, 6)
                    }
                    .cardRow()
                } header: {
                    Text("Statistik")
                }
            }
            ForEach(years, id: \.self) { year in
                Section {
                    ForEach(shown.filter { Calendar.current.component(.year, from: $0.date) == year }) { visit in
                        NavigationLink(value: visit) { VisitTicket(visit: visit) }
                            .buttonStyle(.plain)
                            .cardRow()
                    }
                } header: {
                    Text(String(year))
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(VelvetBackdrop())
        .overlay {
            if shown.isEmpty {
                ContentUnavailableView {
                    Label("Noch keine Kinobesuche", systemImage: "ticket")
                } description: {
                    Text("Ticket oder Reservierung fotografieren – Kino, Saal, Platz, Film und Datum werden erkannt, Besuche in der Zukunft landen unter „Geplante Kinobesuche“.")
                } actions: {
                    Button("Ticket erfassen") { capturing = true }
                        .buttonStyle(.borderedProminent)
                }
            }
        }
        .navigationTitle("Kinobesuche")
        .fullScreenCover(item: $playing) { YearStoryView(story: $0.story) }
        .toolbar {
            Button("Ticket erfassen", systemImage: "ticket") { capturing = true }
        }
        .sheet(isPresented: $capturing) { VisitCaptureView() }
    }

    private var years: [Int] {
        Array(Set(shown.map { Calendar.current.component(.year, from: $0.date) })).sorted(by: >)
    }
}

/// Kennzahlen und Verlauf der Kinobesuche.
struct VisitStatistics: View {
    let visits: [Visit]
    /// Wessen Filmbewertungen zählen.
    var perspective: Perspective = .me

    private struct MonthCount: Identifiable {
        let month: Date
        let count: Int
        var id: Date { month }
    }

    var body: some View {
        let calendar = Calendar.current
        let thisYear = visits.filter { calendar.isDate($0.date, equalTo: .now, toGranularity: .year) }.count
        let byCinema = Dictionary(grouping: visits.compactMap(\.cinema), by: \.persistentModelID)
        let topCinema = byCinema.values.max { $0.count < $1.count }
        let byHall = Dictionary(grouping: visits.compactMap(\.hall), by: \.persistentModelID)
        let topHall = byHall.values.max { $0.count < $1.count }
        let seatVisits = visits.flatMap { v in v.seats.map { (v.hall, $0) } }
        let topSeat = Dictionary(grouping: seatVisits.filter { $0.0 != nil }) { "\($0.0!.persistentModelID.hashValue)|\($0.1.key)" }
            .values.max { $0.count < $1.count }

        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 0) {
                stat("\(visits.count)", visits.count == 1 ? "Film" : "Filme")
                stat("\(thisYear)", "dieses Jahr")
                stat("\(byCinema.count)", byCinema.count == 1 ? "Kino" : "Kinos")
            }

            Chart(months) { item in
                BarMark(x: .value("Monat", item.month, unit: .month), y: .value("Filme", item.count))
                    .foregroundStyle(Theme.gold.gradient)
                    .cornerRadius(3)
            }
            .chartXAxis {
                AxisMarks(values: .stride(by: .month, count: 2)) { _ in
                    AxisValueLabel(format: .dateTime.month(.narrow))
                }
            }
            .chartYAxis {
                AxisMarks(values: .automatic(desiredCount: 3)) { _ in
                    AxisGridLine().foregroundStyle(.white.opacity(0.1))
                    AxisValueLabel()
                }
            }
            .frame(height: 110)
            .accessibilityLabel("Filme pro Monat, letzte zwölf Monate")

            VStack(alignment: .leading, spacing: 8) {
                if let cinema = topCinema?.first {
                    fact("building.columns", "Stammkino", "\(cinema.name) · \(topCinema!.count)×")
                }
                if let hall = topHall?.first, !hall.isOnlyHall {
                    fact("door.left.hand.open", "Häufigster Saal", "\(hall.cinema?.name ?? "") \(hall.name) · \(topHall!.count)×")
                }
                if let best = visits.filter({ $0.movieRating(for: perspective) > 0 })
                    .max(by: { ($0.movieRating(for: perspective), $0.date) < ($1.movieRating(for: perspective), $1.date) }) {
                    fact("star.fill", "Bester Film", "\(best.movieTitle.isEmpty ? "Ohne Titel" : best.movieTitle) · \(best.movieRating(for: perspective).scoreText)")
                }
                let ratedFilms = visits.map { $0.movieRating(for: perspective) }.filter { $0 > 0 }
                if ratedFilms.count > 1 {
                    fact("chart.bar", "Ø Filmbewertung", (ratedFilms.reduce(0, +) / Double(ratedFilms.count)).scoreText)
                }
                if let group = topSeat, let hall = group.first?.0, let seat = group.first?.1 {
                    fact("chair", "Stammplatz", "\(hall.standaloneName), \(hall.layout.label(seat)) · \(group.count)×")
                }
            }
        }
        .padding(16)
        .foregroundStyle(.white)
        .background(
            LinearGradient(colors: Theme.bronze, startPoint: .topLeading, endPoint: .bottomTrailing),
            in: RoundedRectangle(cornerRadius: 22, style: .continuous)
        )
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Theme.gold.opacity(0.3), lineWidth: 1))
        .environment(\.colorScheme, .dark)
    }

    private var months: [MonthCount] {
        let calendar = Calendar.current
        let start = calendar.date(from: calendar.dateComponents([.year, .month], from: .now))!
        return (0..<12).reversed().map { offset in
            let month = calendar.date(byAdding: .month, value: -offset, to: start)!
            let count = visits.filter { calendar.isDate($0.date, equalTo: month, toGranularity: .month) }.count
            return MonthCount(month: month, count: count)
        }
    }

    private func stat(_ value: String, _ caption: String) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.system(size: 30, weight: .bold, design: .serif))
                .foregroundStyle(Theme.gold)
            Text(caption.uppercased())
                .font(.caption2.weight(.semibold))
                .tracking(1)
                .foregroundStyle(.white.opacity(0.65))
        }
        .frame(maxWidth: .infinity)
    }

    private func fact(_ symbol: String, _ title: String, _ value: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .foregroundStyle(Theme.gold)
                .frame(width: 22)
            Text(title).foregroundStyle(.white.opacity(0.65))
            Spacer()
            Text(value).fontWeight(.semibold).lineLimit(1).minimumScaleFactor(0.8)
        }
        .font(.subheadline)
    }
}

/// Filme, die in einem Kino gesehen wurden – für die Kinoseite.
struct CinemaVisitsSection: View {
    let cinema: Cinema
    @State private var capturing = false

    var body: some View {
        Section {
            ForEach(cinema.sortedVisits.filter { !$0.planned }) { visit in
                NavigationLink(value: visit) {
                    HStack(spacing: 12) {
                        Group {
                            if visit.byBuddy {
                                BuddyIcon(size: 24)
                            } else {
                                Image(systemName: "film").foregroundStyle(Theme.gold)
                            }
                        }
                        .frame(width: 26)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                Text(visit.movieTitle.isEmpty ? "Ohne Titel" : visit.movieTitle)
                                    .font(.body.weight(.semibold))
                                Spacer(minLength: 0)
                                if !visit.byBuddy, visit.buddyMovieRating > 0 {
                                    BuddyIcon(size: 16)
                                    Text("★ \(visit.buddyMovieRating.scoreText)")
                                        .font(.caption.bold())
                                        .foregroundStyle(Theme.gold)
                                        .accessibilityLabel("Bewertung von \(BuddySettings.name): \(visit.buddyMovieRating.scoreText)")
                                }
                            }
                            Text(([visit.movieRating > 0 ? "★ \(visit.movieRating.scoreText)" : nil,
                                   visit.date.formatted(date: .abbreviated, time: .omitted), visit.hall?.shownName]
                                  + [visit.hall.flatMap { h in visit.seats.isEmpty ? nil : h.layout.seatsText(visit.seats) }])
                                .compactMap { $0 }.joined(separator: " · "))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            Button("Ticket erfassen", systemImage: "ticket") { capturing = true }
                // Am Knopf statt am Abschnitt: Dort gilt es je Zeile und schließt sich gleich wieder.
                .sheet(isPresented: $capturing) { VisitCaptureView(presetCinema: cinema) }
        } header: {
            let seen = cinema.visits.filter { !$0.planned }.count
            Text(seen == 0 ? "Gesehene Filme" : "Gesehene Filme · \(seen)")
        }
    }
}

/// Schalter „Mit Buddy“ – mit Geweih; bei geplanten Besuchen geht der Besuch ins Kino-Paket.
struct BuddyCompanionToggle: View {
    @Binding var isOn: Bool
    var planned: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Toggle(isOn: $isOn) {
                Label {
                    Text("Mit \(BuddySettings.name)")
                } icon: {
                    BuddyIcon(size: 24)
                }
            }
            if isOn {
                Text(planned
                     ? "Kommt mit dem nächsten Kino-Paket auch bei \(BuddySettings.name) als geplanter Besuch an."
                     : "Kommt mit dem nächsten Kino-Paket auch bei \(BuddySettings.name) unter „Gesehene Filme“ an.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

/// Umschalter „Ich / Buddy / Beide“.
struct PerspectivePicker: View {
    @Binding var perspective: Perspective

    var body: some View {
        PerspectiveChips(perspective: $perspective)
    }
}

/// Name des Kino-Buddys (frei wählbar).
enum BuddySettings {
    static var name: String {
        let stored = UserDefaults.standard.string(forKey: "buddyName") ?? ""
        return stored.isEmpty ? "Buddy" : stored
    }
}

/// Jahre zum Abspielen des Rückblicks; ein Tipp startet das jeweilige Jahr.
private struct StoryYearPicker: View {
    let years: [Int]
    let play: (Int) -> Void

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(years, id: \.self) { year in
                    Button { play(year) } label: {
                        Label(String(year), systemImage: "play.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.gold)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(Capsule().fill(Theme.gold.opacity(0.12)))
                            .overlay(Capsule().strokeBorder(Theme.gold.opacity(0.5), lineWidth: 1))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Rückblick \(String(year)) abspielen")
                }
            }
        }
        .scrollIndicators(.hidden)
    }
}
