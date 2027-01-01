import SwiftUI
import SwiftData

/// Animierter Jahresrückblick zum Durchtippen: rechts weiter, links zurück, Halten pausiert,
/// nach unten wischen schließt.
struct YearStoryView: View {
    let story: YearStory
    /// Abschlussbild zum Teilen.
    let image: UIImage?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @State private var index = 0
    @State private var progress = 0.0
    @State private var paused = false
    @State private var touchStart: Date?

    init(story: YearStory) {
        self.story = story
        image = YearPoster.image(for: story)
    }

    private var page: YearStory.Page { story.pages[index] }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .gesture(touch(width: geo.size.width))
                    .animation(.easeInOut(duration: 0.5), value: index)

                StoryPageView(story: story, page: page, image: image, reduceMotion: reduceMotion)
                    .id(index)
                    .transition(.opacity)
                    .padding(.horizontal, 28)
                    .frame(width: geo.size.width, height: geo.size.height)
                    .allowsHitTesting(page == .finale)
            }
            .overlay(alignment: .top) { header }
        }
        .environment(\.colorScheme, .dark)
        .foregroundStyle(.white)
        .statusBarHidden()
        .task(id: index) { await play() }
        .accessibilityAction(named: "Weiter") { move(1) }
        .accessibilityAction(named: "Zurück") { move(-1) }
        .accessibilityAction(.escape) { dismiss() }
    }

    private var header: some View {
        VStack(spacing: 10) {
            HStack(spacing: 4) {
                ForEach(story.pages.indices, id: \.self) { i in
                    Capsule().fill(.white.opacity(0.25))
                        .overlay(alignment: .leading) {
                            GeometryReader { geo in
                                Capsule().fill(Theme.gold)
                                    .frame(width: geo.size.width * (i < index ? 1 : i == index ? progress : 0))
                            }
                        }
                        .frame(height: 3)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Seite \(index + 1) von \(story.pages.count)")
            HStack {
                AntlerShape().fill(Theme.gold).frame(width: 30, height: 17)
                Text("\(story.headline) \(String(story.year))").font(.caption.weight(.semibold))
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 15, weight: .bold))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Schließen")
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }

    private var colors: [Color] {
        switch page {
        case .intro, .seat: [Theme.velvet, Theme.velvetDark]
        case .count, .duel: Theme.midnight
        case .month: Theme.bronze
        case .finale: [Color(red: 0.13, green: 0.03, blue: 0.06), .black]
        case .cinema: [Color(red: 0.1, green: 0.33, blue: 0.28), Color(red: 0.02, green: 0.08, blue: 0.08)]
        case .top: [Color(red: 0.34, green: 0.12, blue: 0.42), Color(red: 0.09, green: 0.02, blue: 0.14)]
        case .flop: [Color(white: 0.24), Color(white: 0.05)]
        }
    }

    private func play() async {
        progress = 0
        // Die letzte Seite bleibt stehen; mit VoiceOver wird nur von Hand geblättert.
        guard page != .finale, !voiceOver, !Self.isHeld else { progress = 1; return }
        let duration = [.seat, .top, .duel].contains(page) ? 8.0 : 5.5
        while progress < 1 {
            try? await Task.sleep(for: .milliseconds(40))
            if Task.isCancelled { return }
            if !paused { progress = min(1, progress + 0.04 / duration) }
        }
        move(1)
    }

    private func move(_ step: Int) {
        let target = index + step
        guard story.pages.indices.contains(target) else { return }
        withAnimation(.easeInOut(duration: reduceMotion ? 0 : 0.3)) { index = target }
    }

    private func touch(width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { _ in
                if touchStart == nil { touchStart = .now }
                paused = true
            }
            .onEnded { value in
                let held = Date.now.timeIntervalSince(touchStart ?? .now)
                touchStart = nil
                paused = false
                if value.translation.height > 110 {
                    dismiss()
                } else if abs(value.translation.width) > 50 {
                    move(value.translation.width < 0 ? 1 : -1)
                } else if held < 0.35 {
                    move(value.startLocation.x < width * 0.33 ? -1 : 1)
                }
            }
    }

    /// Zum Prüfen: `-storyHold YES` hält jede Seite an (nur DEBUG).
    private static var isHeld: Bool {
        #if DEBUG
        UserDefaults.standard.bool(forKey: "storyHold")
        #else
        false
        #endif
    }
}

// MARK: - Seiten

private struct StoryPageView: View {
    let story: YearStory
    let page: YearStory.Page
    let image: UIImage?
    let reduceMotion: Bool

    /// Wie viele Elemente schon eingeblendet sind.
    @State private var step = 0
    @State private var counted = 0.0
    @State private var curtainOpen = false

    var body: some View {
        content
            .multilineTextAlignment(.center)
            .task { await animate() }
    }

    @ViewBuilder
    private var content: some View {
        switch page {
        case .intro: intro
        case .count: count
        case .month: month
        case .cinema: cinema
        case .seat: seat
        case .top: top
        case .flop: flop
        case .duel: duel
        case .finale: finale
        }
    }

    private func animate() async {
        if reduceMotion {
            step = 9; counted = 1; curtainOpen = true
            return
        }
        try? await Task.sleep(for: .milliseconds(200))
        withAnimation(.easeInOut(duration: 1.5)) { curtainOpen = true }
        withAnimation(.easeOut(duration: 1.6)) { counted = 1 }
        // Die Top 3 werden langsamer enthüllt.
        let pause = page == .top ? 1100 : 550
        for next in 1...5 {
            withAnimation(.spring(response: 0.55, dampingFraction: 0.72)) { step = next }
            try? await Task.sleep(for: .milliseconds(pause))
            if Task.isCancelled { return }
        }
    }

    // MARK: Einzelne Seiten

    private var intro: some View {
        ZStack {
            VStack(spacing: 18) {
                AntlerShape().fill(Theme.gold).frame(width: 150, height: 84)
                    .shadow(color: Theme.gold.opacity(0.6), radius: 14)
                Text(story.headline).font(.system(size: 34, weight: .bold, design: .serif))
                Text(String(story.year))
                    .font(.system(size: 92, weight: .bold, design: .serif))
                    .foregroundStyle(Theme.gold)
            }
            .scaleEffect(curtainOpen ? 1 : 0.8)
            GeometryReader { geo in
                HStack(spacing: 0) {
                    Curtain().frame(width: geo.size.width / 2 + 30)
                        .offset(x: curtainOpen ? -geo.size.width * 0.75 : 0)
                    Curtain().frame(width: geo.size.width / 2 + 30)
                        .offset(x: curtainOpen ? geo.size.width * 0.75 : 0)
                }
                .frame(width: geo.size.width)
            }
            .padding(.horizontal, -60)
            .ignoresSafeArea()
            .accessibilityHidden(true)
        }
    }

    private var count: some View {
        VStack(spacing: 14) {
            lead("So oft ging der Vorhang auf")
            CountUpText(value: counted * Double(story.visitCount))
                .font(.system(size: 130, weight: .bold, design: .serif))
                .foregroundStyle(Theme.gold)
                .accessibilityLabel("\(story.visitCount)")
            Text("Kinobesuche").font(.system(.title, design: .serif).bold()).reveal(step >= 2)
            if let comparison = story.comparison {
                Text(comparison).font(.title3).foregroundStyle(.white.opacity(0.75)).reveal(step >= 3)
            }
            SeatBlock(count: story.visitCount, filled: counted > 0, animated: !reduceMotion)
                .padding(.top, 22)
        }
    }

    private var month: some View {
        let names = Calendar.current.standaloneMonthSymbols
        return VStack(spacing: 24) {
            lead("Der stärkste Monat")
            CalendarSheet(year: story.year, month: story.bestMonth, days: story.bestMonthDays, stamped: counted > 0, animated: !reduceMotion)
                .rotationEffect(.degrees(step >= 1 ? -2 : -9))
                .reveal(step >= 1)
            Text("\(story.months[story.bestMonth]) Besuche" + (story.tiedMonth.map { ", genauso viele im \(names[$0])" } ?? ""))
                .font(.system(.title2, design: .serif).bold())
                .reveal(step >= 3)
            TicketStacks(months: story.months, highlighted: [story.bestMonth, story.tiedMonth].compactMap { $0 })
                .reveal(step >= 4)
        }
    }

    private var cinema: some View {
        VStack(spacing: 22) {
            lead("Das zweite Wohnzimmer")
            if story.doors.isEmpty { seats } else { doors }
            Text(story.cinemaName)
                .font(.system(size: 42, weight: .bold, design: .serif))
                .foregroundStyle(Theme.gold)
                .minimumScaleFactor(0.6)
                .reveal(step >= 2)
            Text("\(story.cinemaVisits) von \(story.visitCount) Besuchen").font(.title3).reveal(step >= 3)
            if let tied = story.tiedCinema {
                Text("gleichauf mit \(tied)").foregroundStyle(.white.opacity(0.75)).reveal(step >= 4)
            } else if story.cinemaCount > 1 {
                Text("\(story.cinemaCount) Kinos insgesamt").foregroundStyle(.white.opacity(0.75)).reveal(step >= 4)
            }
        }
    }

    @ViewBuilder
    private var seat: some View {
        if let seat = story.regularSeat {
            let buddy = story.perspective == .buddy
            let year = String(story.year)
            VStack(spacing: 20) {
                lead(buddy ? "Stammplatz von \(story.buddyName)" : "Dein Stammplatz")
                Text(buddy ? "Hier war \(story.buddyName) Platzhirsch" : "Hier warst du Platzhirsch")
                    .font(.system(size: 32, weight: .bold, design: .serif))
                    .foregroundStyle(Theme.gold)
                    .minimumScaleFactor(0.7)
                    .reveal(step >= 1)
                HStack(spacing: 20) {
                    StoryDoor(door: seat.door, width: 104, isOpen: step >= 3)
                    VStack(alignment: .leading, spacing: 6) {
                        Text([seat.cinema, seat.hall].compactMap { $0 }.joined(separator: "\n"))
                            .font(.subheadline).foregroundStyle(.white.opacity(0.75))
                        Text("Reihe \(seat.layout.rowLabel(seat.position.row))\nPlatz \(seat.layout.seatNumber(seat.position))")
                            .font(.system(.title, design: .serif).bold())
                    }
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                }
                .reveal(step >= 2)
                RegularSeatPlan(layout: seat.layout, position: seat.position, marked: step >= 4)
                    .reveal(step >= 3)
                Text(seatSentence(seat, buddy: buddy, year: year))
                    .font(.body).foregroundStyle(.white.opacity(0.8))
                    .fixedSize(horizontal: false, vertical: true)
                    .reveal(step >= 4)
            }
        }
    }

    private func seatSentence(_ seat: YearStory.RegularSeat, buddy: Bool, year: String) -> String {
        if seat.count > 1 {
            return (buddy ? "Diesen Platz hat \(story.buddyName) \(year) am öftesten reserviert" : "Diesen Platz hast du \(year) am öftesten reserviert")
                + ": \(seat.count) Mal."
        }
        return buddy ? "\(year) war jeder Platz nur einmal dran. Dieser hier bekam von \(story.buddyName) die beste Note."
            : "\(year) war jeder Platz nur einmal dran. Dieser hier bekam von dir die beste Note."
    }

    private var seats: some View {
        HStack(alignment: .bottom, spacing: 8) {
            Armchair().frame(width: 62).opacity(0.6)
            Armchair().frame(width: 96)
                .overlay(alignment: .top) {
                    AntlerShape().fill(Theme.gold).frame(width: 104, height: 54).offset(y: -44)
                        .opacity(step >= 2 ? 1 : 0)
                }
            Armchair().frame(width: 62).opacity(0.6)
        }
        .fixedSize()
        .padding(.top, 50)
        .accessibilityHidden(true)
    }

    /// Säle des Stammkinos als Foyertüren, die nacheinander aufschwingen; der meistbesuchte steht in der Mitte.
    private var doors: some View {
        let doors = story.doors
        let order = doors.count == 3 ? [doors[1], doors[0], doors[2]] : doors
        return HStack(alignment: .bottom, spacing: 12) {
            ForEach(order) { door in
                let width: CGFloat = doors.count == 1 ? 180 : doors.count == 2 ? 140 : door.id == 0 ? 136 : 88
                StoryDoor(door: door, width: width, isOpen: step >= 2 + door.id)
                    .background(alignment: .top) {
                        if door.id == 0 {
                            AntlerShape().fill(Theme.gold)
                                .frame(width: width * 0.8, height: width * 0.42)
                                .shadow(color: Theme.gold.opacity(0.6), radius: 10)
                                .offset(y: -width * 0.33)
                        }
                    }
            }
        }
        .padding(.top, 46)
    }

    private var top: some View {
        VStack(spacing: 18) {
            lead(story.top.count == 1 ? "Der Film des Jahres" : "Die besten Filme")
            ForEach(story.top) { film in
                // Von hinten nach vorn: zuletzt erscheint Platz 1.
                let visible = step >= story.top.count - film.id + 2
                FilmTicket(film: film)
                    .rotationEffect(.degrees(visible ? [-1.5, 1.2, -0.8][(film.id - 1) % 3] : 8))
                    .reveal(visible)
            }
        }
    }

    @ViewBuilder
    private var flop: some View {
        if let film = story.flop {
            VStack(spacing: 20) {
                lead("Und dann war da noch …")
                Image(systemName: "popcorn.fill")
                    .font(.system(size: 84))
                    .foregroundStyle(.white.opacity(0.85))
                    .rotationEffect(.degrees(step >= 2 ? 112 : 0))
                    .accessibilityHidden(true)
                // Das Ticket fällt schief neben die umgekippte Tüte.
                FilmTicket(film: film, flop: true)
                    .rotationEffect(.degrees(step >= 3 ? 3 : -14))
                    .reveal(step >= 3)
                    .padding(.vertical, 6)
                PreciseStars(value: film.rating, size: 26).reveal(step >= 4)
            }
        }
    }

    private var duel: some View {
        VStack(spacing: 14) {
            lead("Einer Meinung?")
            CountUpText(value: counted * story.taste.agreement * 100, suffix: " %")
                .font(.system(size: 80, weight: .bold, design: .serif))
                .foregroundStyle(Theme.gold)
                .accessibilityLabel("\(Int((story.taste.agreement * 100).rounded())) Prozent")
            Text("Übereinstimmung bei \(story.taste.films.count == 1 ? "einem Film" : "\(story.taste.films.count) Filmen")")
                .font(.title3).reveal(step >= 2)
            VStack(spacing: 14) {
                if let closest = story.taste.closest {
                    duelCard("Höchste Übereinstimmung", closest, between: "&").reveal(step >= 3)
                }
                if let dispute = story.taste.disputes.first {
                    duelCard("Größter Streitfall", dispute, between: "vs.").reveal(step >= 5)
                }
            }
        }
        .padding(.top, 40)
    }

    private func duelCard(_ label: String, _ film: TasteComparison.Film, between: String) -> some View {
        VStack(spacing: 8) {
            Text(label.uppercased()).font(.caption.weight(.heavy)).tracking(2).foregroundStyle(Theme.gold)
            Text(film.title)
                .font(.system(.title2, design: .serif).bold())
                .lineLimit(2)
                .minimumScaleFactor(0.7)
            HStack(spacing: 34) {
                verdict("Ich", film.own, buddy: false)
                Text(between).font(.system(.title3, design: .serif).italic()).foregroundStyle(.white.opacity(0.6))
                verdict(story.buddyName, film.buddy, buddy: true)
            }
        }
        .padding(.vertical, 16)
        .padding(.horizontal, 18)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(.white.opacity(0.09)))
    }

    private func verdict(_ name: String, _ rating: Double, buddy: Bool) -> some View {
        VStack(spacing: 3) {
            Text(rating.scoreText).font(.system(size: 38, weight: .bold, design: .serif))
            HStack(spacing: 4) {
                if buddy { BuddyIcon(size: 16) }
                Text(name).font(.subheadline)
            }
            .foregroundStyle(.white.opacity(0.75))
        }
        .accessibilityElement(children: .combine)
    }

    private var finale: some View {
        VStack(spacing: 22) {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.gold.opacity(0.55), lineWidth: 1))
                    .shadow(color: Theme.gold.opacity(0.22), radius: 26)
                    .accessibilityLabel("Plakat zum Kinojahr \(String(story.year))")
                    .scaleEffect(step >= 1 ? 1 : 0.7)
                    .rotationEffect(.degrees(step >= 1 ? 0 : -7))
                    .opacity(step >= 1 ? 1 : 0)
                ShareLink(item: Image(uiImage: image),
                          preview: SharePreview("Kinojahr \(String(story.year))", image: Image(uiImage: image))) {
                    Label("Plakat teilen", systemImage: "square.and.arrow.up")
                        .font(.headline)
                        .foregroundStyle(Theme.velvetDark)
                        .padding(.horizontal, 26)
                        .padding(.vertical, 14)
                        .background(Capsule().fill(Theme.gold))
                }
                .buttonStyle(.plain)
                .reveal(step >= 2)
            }
        }
        // Platz für Fortschrittsbalken und Kopfzeile.
        .padding(.top, 68)
        .padding(.bottom, 8)
        .padding(.horizontal, -12)
    }

    private func lead(_ text: String) -> some View {
        Text(text.uppercased())
            .font(.subheadline.weight(.heavy))
            .tracking(2.5)
            .foregroundStyle(.white.opacity(0.8))
            .reveal(step >= 1)
    }
}

private extension View {
    /// Blendet ein Element von unten ein.
    func reveal(_ visible: Bool) -> some View {
        opacity(visible ? 1 : 0).offset(y: visible ? 0 : 26)
    }
}

/// Foyertür, deren Flügel aufschwingt und das Saalfoto dahinter zeigt. Ohne Foto bleibt sie zu.
private struct StoryDoor: View {
    let door: YearStory.Door
    let width: CGFloat
    let isOpen: Bool

    private var height: CGFloat { width * 1.46 }

    var body: some View {
        VStack(spacing: 8) {
            ZStack {
                if let data = door.photo, let image = UIImage(data: data) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: width, height: height)
                        // Etwas größer, damit schwarze Ränder aus Bildschirmfotos wegfallen.
                        .scaleEffect(1.14)
                        .clipShape(DoorShape())
                    leaf
                        .rotation3DEffect(.degrees(isOpen ? -100 : 0), axis: (x: 0, y: 1, z: 0), anchor: .leading, perspective: 0.4)
                        .opacity(isOpen ? 0 : 1)
                        .animation(.easeInOut(duration: 1.1), value: isOpen)
                } else {
                    leaf
                }
            }
            .frame(width: width, height: height)
            .overlay(DoorShape().stroke(Theme.gold.opacity(0.75), lineWidth: 2))
            .shadow(color: .black.opacity(0.5), radius: 10, y: 5)
            if !door.name.isEmpty {
                Text(door.name)
                    .font(.system(.subheadline, design: .serif).bold())
                    .foregroundStyle(.white.opacity(0.85))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(width: width)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var leaf: some View {
        ZStack {
            DoorShape().fill(LinearGradient(colors: [Theme.velvet, Theme.velvetDark], startPoint: .top, endPoint: .bottom))
            VStack(spacing: width * 0.08) {
                DoorShape().stroke(.white.opacity(0.14), lineWidth: 1).frame(width: width * 0.72, height: height * 0.48)
                RoundedRectangle(cornerRadius: 4).stroke(.white.opacity(0.14), lineWidth: 1).frame(width: width * 0.72, height: height * 0.3)
            }
            .padding(.top, width * 0.08)
            if !door.plate.isEmpty {
                Text(door.plate)
                    .font(.system(size: width * 0.18, weight: .bold, design: .serif))
                    .foregroundStyle(Theme.velvetDark)
                    .frame(width: width * 0.34, height: width * 0.34)
                    .background(Circle().fill(Theme.gold))
                    .offset(y: -height * 0.2)
            }
            Capsule().fill(Theme.gold)
                .frame(width: width * 0.04, height: width * 0.18)
                .offset(x: width * 0.38, y: height * 0.1)
        }
        .frame(width: width, height: height)
    }
}

/// Zahl, die beim Animieren hochzählt.
private struct CountUpText: View, Animatable {
    var value: Double
    var suffix = ""

    var animatableData: Double {
        get { value }
        set { value = newValue }
    }

    var body: some View {
        Text("\(Int(value.rounded()))\(suffix)").monospacedDigit()
    }
}

/// Eine Hälfte des Kinovorhangs mit Falten.
private struct Curtain: View {
    var body: some View {
        HStack(spacing: 0) {
            ForEach(0..<7, id: \.self) { _ in
                LinearGradient(colors: [Theme.velvetDark, Color(red: 0.62, green: 0.08, blue: 0.15), Theme.velvet, Theme.velvetDark],
                               startPoint: .leading, endPoint: .trailing)
            }
        }
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.gold.opacity(0.7)).frame(height: 6) }
    }
}

// MARK: - Einstieg

/// Aufruf des Rückblicks für `fullScreenCover(item:)`.
struct StoryRequest: Identifiable {
    let id = UUID()
    let story: YearStory

    init?(year: Int, visits: [Visit], perspective: Perspective) {
        guard let story = YearStory(year: year, all: visits, perspective: perspective, buddyName: BuddySettings.name) else { return nil }
        self.story = story
    }
}

/// Karte zum Starten des Rückblicks: ganzjährig unter „Gesehene Filme“, um den Jahreswechsel auch
/// auf der Startseite.
struct YearStoryTicket: View {
    let year: Int
    let perspective: Perspective
    private let stub: CGFloat = 92

    private var title: String {
        switch perspective {
        case .me: "Dein Kinojahr"
        case .both: "Euer Kinojahr"
        case .buddy: "Kinojahr von \(BuddySettings.name)"
        }
    }

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: 14) {
                Image(systemName: "play.circle.fill")
                    .font(.system(size: 44))
                    .foregroundStyle(Theme.gold)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.system(.headline, design: .serif))
                    Text("Der Rückblick zum Durchtippen").font(.caption).foregroundStyle(.white.opacity(0.7))
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            VStack(spacing: 2) {
                Text(String(year)).font(.system(size: 26, weight: .bold, design: .serif)).foregroundStyle(Theme.gold)
                Text("JAHR").font(.caption2.weight(.semibold)).tracking(1.5).foregroundStyle(.white.opacity(0.65))
            }
            .frame(width: stub)
        }
        .foregroundStyle(.white)
        .frame(height: 84)
        .ticket(stub: stub) {
            LinearGradient(colors: [Color(red: 0.62, green: 0.1, blue: 0.2), Color(red: 0.24, green: 0.04, blue: 0.2)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// Kinosaal mit einem Sessel je Besuch; die Sessel erscheinen nacheinander, während die Zahl hochzählt.
private struct SeatBlock: View {
    let count: Int
    let filled: Bool
    let animated: Bool

    private var columns: Int { min(14, max(5, Int((Double(count) * 1.6).squareRoot().rounded(.up)))) }

    /// Sessel je Reihe als fortlaufende Nummern; die angebrochene Reihe steht hinten.
    private var rows: [Range<Int>] {
        let first = count % columns
        var result: [Range<Int>] = first > 0 ? [0..<first] : []
        for start in stride(from: first, to: count, by: columns) { result.append(start..<start + columns) }
        return result
    }

    var body: some View {
        let width = min(50, 330 / CGFloat(columns) - 5)
        VStack(spacing: 7) {
            ForEach(rows, id: \.lowerBound) { row in
                HStack(spacing: 5) {
                    ForEach(row, id: \.self) { seat in
                        Armchair().frame(width: width)
                            .scaleEffect(filled ? 1 : 0.3, anchor: .bottom)
                            .opacity(filled ? 1 : 0)
                            .animation(animation(seat), value: filled)
                    }
                }
            }
        }
        .accessibilityHidden(true)
    }

    private func animation(_ seat: Int) -> Animation? {
        guard animated else { return nil }
        return .spring(response: 0.35, dampingFraction: 0.6).delay(1.4 * Double(seat) / Double(max(1, count)))
    }
}

/// Saalplan, in dem nur der Stammplatz hervorgehoben ist.
private struct RegularSeatPlan: View {
    let layout: HallLayout
    let position: SeatPosition
    let marked: Bool

    /// Rastermaß, das auch große Säle in Breite und Höhe unterbringt.
    private var pitch: CGFloat { min(28, 320 / CGFloat(max(1, layout.columns)), 190 / CGFloat(max(1, layout.rows))) }

    var body: some View {
        let pitch = pitch, cell = pitch * 0.82
        let width = pitch * CGFloat(layout.columns), height = pitch * CGFloat(layout.rows)
        VStack(spacing: 24) {
            Capsule().fill(Theme.gold)
                .frame(width: width * 0.8, height: 4)
                .shadow(color: Theme.gold.opacity(0.9), radius: 6)
            Canvas { context, _ in
                for row in 0..<layout.rows {
                    for column in 0..<layout.columns where layout.isSeat(SeatPosition(row: row, column: column)) {
                        let rect = CGRect(x: CGFloat(column) * pitch, y: CGFloat(row) * pitch, width: cell, height: cell * 0.92)
                        context.fill(seatPath(rect), with: .color(.white.opacity(0.2)))
                    }
                }
            }
            .frame(width: width, height: height)
            .overlay(alignment: .topLeading) {
                SeatShape().fill(Theme.gold)
                    .frame(width: cell, height: cell * 0.92)
                    .overlay(alignment: .top) {
                        AntlerShape().fill(Theme.gold)
                            .frame(width: 30, height: 16)
                            .shadow(color: .black.opacity(0.7), radius: 2)
                            .offset(y: -15)
                    }
                    .shadow(color: Theme.gold, radius: 7)
                    .scaleEffect(marked ? 1.15 : 3)
                    .opacity(marked ? 1 : 0)
                    .offset(x: CGFloat(position.column) * pitch, y: CGFloat(position.row) * pitch)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Saalplan: \(layout.label(position))")
    }

    private func seatPath(_ rect: CGRect) -> Path { Path(roundedRect: rect, cornerRadius: rect.width * 0.28) }
}

/// Kalenderblatt des stärksten Monats; Tage mit Kinobesuch sind rot gestempelt.
private struct CalendarSheet: View {
    let year: Int
    let month: Int
    let days: Set<Int>
    let stamped: Bool
    let animated: Bool

    private static let paper = Color(red: 0.98, green: 0.94, blue: 0.85)

    /// Kalendertage mit führenden Leerfeldern bis zum ersten Wochentag.
    private var cells: [Int?] {
        let calendar = Calendar.current
        guard let first = calendar.date(from: DateComponents(year: year, month: month + 1, day: 1)),
              let range = calendar.range(of: .day, in: .month, for: first) else { return [] }
        let offset = (calendar.component(.weekday, from: first) - calendar.firstWeekday + 7) % 7
        return Array(repeating: nil, count: offset) + range.map { $0 }
    }

    private var weekdays: [String] {
        let calendar = Calendar.current
        let names = calendar.veryShortStandaloneWeekdaySymbols
        return (0..<7).map { names[($0 + calendar.firstWeekday - 1) % 7] }
    }

    var body: some View {
        VStack(spacing: 0) {
            Text(Calendar.current.standaloneMonthSymbols[month])
                .font(.system(size: 38, weight: .bold, design: .serif))
                .foregroundStyle(Theme.gold)
                .minimumScaleFactor(0.6).lineLimit(1)
                .frame(maxWidth: .infinity)
                .padding(.top, 20)
                .padding(.bottom, 10)
                .background(LinearGradient(colors: [Theme.velvet, Theme.velvetDark], startPoint: .top, endPoint: .bottom))
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 7), spacing: 4) {
                ForEach(0..<7, id: \.self) { i in
                    Text(weekdays[i]).font(.caption2.weight(.bold)).foregroundStyle(Theme.velvet.opacity(0.7))
                }
                ForEach(Array(cells.enumerated()), id: \.offset) { _, day in
                    if let day { cell(day) } else { Color.clear.frame(height: 32) }
                }
            }
            .padding(12)
        }
        .background(Self.paper)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(alignment: .top) {
            // Ringbindung
            HStack(spacing: 44) {
                ForEach(0..<5, id: \.self) { _ in
                    Capsule().fill(LinearGradient(colors: [.white, .gray], startPoint: .top, endPoint: .bottom))
                        .frame(width: 7, height: 24)
                }
            }
            .offset(y: -11)
        }
        .shadow(color: .black.opacity(0.45), radius: 14, y: 8)
        .frame(maxWidth: 310)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Calendar.current.standaloneMonthSymbols[month])
    }

    private func cell(_ day: Int) -> some View {
        let stamped = stamped && days.contains(day)
        // Die Stempel folgen einander in der Reihenfolge der Tage.
        let delay = 0.5 + 0.2 * Double(days.filter { $0 < day }.count)
        return Text("\(day)")
            .font(.system(size: 15, weight: stamped ? .bold : .regular, design: .serif))
            .foregroundStyle(stamped ? Theme.gold : Theme.velvetDark.opacity(0.55))
            .frame(maxWidth: .infinity)
            .frame(height: 32)
            .background {
                Circle().fill(Theme.velvet)
                    .scaleEffect(stamped ? 1 : 1.8)
                    .opacity(stamped ? 1 : 0)
            }
            .animation(animated ? .spring(response: 0.35, dampingFraction: 0.6).delay(delay) : nil, value: stamped)
    }
}

/// Jahresverlauf: je Besuch eine kleine Karte auf dem Stapel des Monats.
private struct TicketStacks: View {
    let months: [Int]
    let highlighted: [Int]

    var body: some View {
        let most = max(1, months.max() ?? 1)
        let pitch = min(11, 72 / CGFloat(most))
        HStack(alignment: .bottom, spacing: 5) {
            ForEach(months.indices, id: \.self) { i in
                let strong = highlighted.contains(i)
                VStack(spacing: 5) {
                    VStack(spacing: pitch * 0.2) {
                        ForEach(0..<months[i], id: \.self) { n in
                            RoundedRectangle(cornerRadius: 2)
                                .fill(strong ? Theme.gold : .white.opacity(0.4))
                                .frame(height: pitch * 0.8)
                                .rotationEffect(.degrees(pitch > 6 ? [-4, 3, -1, 5][(n + i) % 4] : 0))
                        }
                    }
                    Text(Calendar.current.standaloneMonthSymbols[i].prefix(1))
                        .font(.caption2.weight(strong ? .bold : .regular))
                        .foregroundStyle(strong ? Theme.gold : .white.opacity(0.6))
                }
                .frame(maxWidth: .infinity)
            }
        }
        .accessibilityHidden(true)
    }
}

/// Film als Eintrittskarte: Bestenliste in Gold, Silber oder Bronze, der Flop vergilbt; die Note steht auf dem Abriss.
private struct FilmTicket: View {
    let film: YearStory.RankedFilm
    /// Schlusslicht des Jahres: vergilbtes Papier statt Medaillenfarbe.
    var flop = false

    private var large: Bool { flop || film.id == 1 }

    private var paper: [Color] {
        if flop { return [Color(red: 0.86, green: 0.83, blue: 0.75), Color(red: 0.62, green: 0.58, blue: 0.5)] }
        return switch film.id {
        case 1: [Color(red: 1, green: 0.87, blue: 0.56), Color(red: 0.93, green: 0.68, blue: 0.27)]
        case 2: [Color(white: 0.93), Color(white: 0.72)]
        default: [Color(red: 0.93, green: 0.7, blue: 0.5), Color(red: 0.78, green: 0.49, blue: 0.28)]
        }
    }

    var body: some View {
        let stub: CGFloat = large ? 92 : 80
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 5) {
                Text(flop ? "FLOP DES JAHRES" : "PLATZ \(film.id)")
                    .font(.caption2.weight(.heavy)).tracking(2)
                    .opacity(0.7)
                Text(film.title)
                    .font(.system(size: large ? 25 : 19, weight: .bold, design: .serif))
                    .multilineTextAlignment(.leading)
                    .lineLimit(3)
                    .minimumScaleFactor(0.7)
                Text([film.cinema, film.date.formatted(.dateTime.day().month(.abbreviated))]
                    .filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.caption.weight(.medium))
                    .multilineTextAlignment(.leading)
                    .opacity(0.75)
            }
            .padding(.leading, 18)
            .padding(.trailing, 14)
            .padding(.vertical, large ? 20 : 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(spacing: 2) {
                Image(systemName: "star.fill").font(.system(size: large ? 15 : 12))
                Text(film.rating.scoreText)
                    .font(.system(size: large ? 34 : 26, weight: .bold, design: .serif))
            }
            .frame(width: stub)
        }
        .foregroundStyle(Theme.velvetDark)
        .ticket(stub: stub) {
            LinearGradient(colors: paper, startPoint: .topLeading, endPoint: .bottomTrailing)
                .overlay(alignment: .leading) {
                    AntlerShape().fill(Theme.velvetDark.opacity(0.08))
                        .frame(width: 150, height: 84)
                        .offset(x: 60)
                }
        }
        .accessibilityElement(children: .combine)
    }
}
