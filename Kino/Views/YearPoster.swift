import SwiftUI

/// Das Kinojahr als Filmplakat: Vorhang, Scheinwerfer, Film des Jahres im Lorbeerkranz, unten die
/// Sesselreihe mit Geweih. Feste Größe, damit Anzeige und geteiltes Bild gleich aussehen.
struct YearPoster: View {
    let story: YearStory

    static let size = CGSize(width: 360, height: 606)

    private let cream = Color(red: 0.98, green: 0.93, blue: 0.84)

    /// Plakat als Bild zum Teilen.
    static func image(for story: YearStory) -> UIImage? {
        let renderer = ImageRenderer(content: YearPoster(story: story))
        renderer.scale = 3
        return renderer.uiImage
    }

    var body: some View {
        ZStack {
            stage
            VStack(spacing: 0) {
                title
                Spacer(minLength: 8)
                film
                Spacer(minLength: 8)
                highlights
                Spacer(minLength: 8)
                seats
                credits
            }
            .padding(.top, 50)
            .padding(.bottom, 16)
            .padding(.horizontal, 40)
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .clipped()
        .multilineTextAlignment(.center)
        .foregroundStyle(cream)
        .environment(\.colorScheme, .dark)
        .dynamicTypeSize(.large)
    }

    // MARK: Bühne

    private var stage: some View {
        ZStack {
            Color(red: 0.07, green: 0.01, blue: 0.03)
            RadialGradient(colors: [Color(red: 0.62, green: 0.2, blue: 0.14), Theme.velvet.opacity(0.75), .clear],
                           center: .init(x: 0.5, y: 0.38), startRadius: 10, endRadius: 300)
            // Lichtkegel von oben.
            LightCone()
                .fill(LinearGradient(colors: [Theme.gold.opacity(0.34), Theme.gold.opacity(0)], startPoint: .top, endPoint: .bottom))
                .blur(radius: 14)
            HStack {
                drape
                Spacer()
                drape.scaleEffect(x: -1)
            }
            VStack {
                Valance()
                Spacer()
            }
        }
    }

    /// Seitlich geraffter Vorhang.
    private var drape: some View {
        HStack(spacing: 0) {
            ForEach(0..<3, id: \.self) { _ in
                LinearGradient(colors: [Theme.velvetDark, Color(red: 0.66, green: 0.08, blue: 0.15), Theme.velvetDark],
                               startPoint: .leading, endPoint: .trailing)
            }
        }
        .frame(width: 58)
        .clipShape(DrapeShape())
        .shadow(color: .black.opacity(0.6), radius: 8)
    }

    // MARK: Inhalt

    private var title: some View {
        VStack(spacing: 0) {
            Text(heading.uppercased())
                .font(.system(size: 12, weight: .heavy)).tracking(4)
                .foregroundStyle(Theme.gold)
            Text(String(story.year))
                .font(.system(size: 88, weight: .black, design: .serif))
                .foregroundStyle(LinearGradient(colors: [Color(red: 1, green: 0.92, blue: 0.68), Theme.gold, Color(red: 0.76, green: 0.48, blue: 0.16)],
                                                startPoint: .top, endPoint: .bottom))
                .shadow(color: .black.opacity(0.5), radius: 4, y: 3)
                .padding(.vertical, -8)
            Text("\(story.visitCount) Mal ging der Vorhang auf")
                .font(.system(size: 15, design: .serif).italic())
            if let average = story.average {
                HStack(spacing: 4) {
                    Text("Im Schnitt")
                    Image(systemName: "star.fill").font(.system(size: 9)).foregroundStyle(Theme.gold)
                    Text(average.scoreText)
                }
                .font(.system(size: 13, design: .serif).italic())
                .foregroundStyle(cream.opacity(0.85))
                .padding(.top, 3)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
    }

    @ViewBuilder
    private var film: some View {
        if let best = story.top.first {
            VStack(spacing: 7) {
                Text("FILM DES JAHRES")
                    .font(.system(size: 9.5, weight: .heavy)).tracking(2.5)
                    .foregroundStyle(Theme.gold)
                HStack(spacing: 6) {
                    laurel("laurel.leading")
                    Text(best.title)
                        .font(.system(size: 25, weight: .bold, design: .serif))
                        .lineLimit(3)
                        .minimumScaleFactor(0.55)
                        .frame(maxWidth: 190)
                    laurel("laurel.trailing")
                }
                .frame(height: 78)
                HStack(spacing: 7) {
                    PreciseStars(value: best.rating, size: 13)
                    Text(best.rating.scoreText).font(.system(size: 16, weight: .bold, design: .serif)).foregroundStyle(Theme.gold)
                }
                if let flop = story.flop {
                    VStack(spacing: 2) {
                        Text("FLOP DES JAHRES")
                            .font(.system(size: 7.5, weight: .bold)).tracking(1.5)
                            .foregroundStyle(cream.opacity(0.6))
                        Text("\(flop.title) (\(flop.rating.scoreText))")
                            .font(.system(size: 13, weight: .semibold, design: .serif))
                            .foregroundStyle(cream.opacity(0.85))
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                            .frame(maxWidth: 230)
                    }
                    .padding(.top, 5)
                }
            }
        } else {
            Text("Film ab!").font(.system(size: 30, weight: .bold, design: .serif))
        }
    }

    private func laurel(_ name: String) -> some View {
        Image(systemName: name).font(.system(size: 54, weight: .light)).foregroundStyle(Theme.gold)
    }

    private var highlights: some View {
        HStack(alignment: .top, spacing: 0) {
            highlight("Stammkino", story.cinemaName.isEmpty ? "–" : story.cinemaName)
            divider
            highlight("Top-Monat", Calendar.current.standaloneMonthSymbols[story.bestMonth])
            divider
            if story.taste.films.isEmpty {
                highlight("Kinos", "\(story.cinemaCount)")
            } else {
                highlight("Einigkeit", "\(Int((story.taste.agreement * 100).rounded())) %")
            }
        }
    }

    private var divider: some View {
        Rectangle().fill(Theme.gold.opacity(0.45)).frame(width: 1, height: 36)
    }

    private func highlight(_ label: String, _ value: String) -> some View {
        VStack(spacing: 4) {
            Text(label.uppercased())
                .font(.system(size: 7.5, weight: .bold)).tracking(0.8)
                .foregroundStyle(Theme.gold)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(value)
                .font(.system(size: 15, weight: .bold, design: .serif))
                .lineLimit(2)
                .minimumScaleFactor(0.6)
        }
        .padding(.horizontal, 6)
        .frame(maxWidth: .infinity)
    }

    private var seats: some View {
        HStack(alignment: .bottom, spacing: 5) {
            Armchair().frame(width: 46).opacity(0.45)
            Armchair().frame(width: 52).opacity(0.7)
            SeatRowCenter()
            Armchair().frame(width: 52).opacity(0.7)
            Armchair().frame(width: 46).opacity(0.45)
        }
        .fixedSize()
        .padding(.top, 36)
        .padding(.bottom, 12)
    }

    /// Kleingedrucktes wie im Abspannblock eines Plakats.
    private var credits: some View {
        VStack(spacing: 3) {
            Text(creditLine.uppercased())
                .font(.system(size: 9.5, weight: .medium).width(.compressed)).tracking(0.9)
                .lineLimit(2)
                .minimumScaleFactor(0.7)
                .foregroundStyle(cream.opacity(0.75))
            Text("KINO PLATZHIRSCH")
                .font(.system(size: 8, weight: .heavy)).tracking(3)
                .foregroundStyle(Theme.gold.opacity(0.9))
                .padding(.top, 2)
        }
    }

    private var creditLine: String {
        var parts: [String] = []
        if story.perspective == .both { parts.append("Dein Kinobuddy: \(story.buddyName)") }
        if story.together > 0 { parts.append("\(story.together) Mal gemeinsam") }
        parts.append(story.cinemaCount == 1 ? "Ein Kino" : "\(story.cinemaCount) Kinos")
        return parts.joined(separator: " · ")
    }

    private var heading: String {
        switch story.perspective {
        case .me: "Mein Kinojahr"
        case .both: "Unser Kinojahr"
        case .buddy: "Kinojahr von \(story.buddyName)"
        }
    }
}

/// Mittlerer Sessel mit Geweih über der Lehne, wie im App-Symbol.
private struct SeatRowCenter: View {
    var body: some View {
        Armchair()
            .frame(width: 60)
            .background(alignment: .top) {
                AntlerShape().fill(Theme.gold)
                    .frame(width: 88, height: 47)
                    .shadow(color: Theme.gold.opacity(0.7), radius: 9)
                    .offset(y: -36)
            }
    }
}

nonisolated private struct LightCone: Shape {
    func path(in rect: CGRect) -> Path {
        Path { p in
            p.move(to: CGPoint(x: rect.midX - 24, y: 0))
            p.addLine(to: CGPoint(x: rect.midX + 24, y: 0))
            p.addLine(to: CGPoint(x: rect.maxX - 10, y: rect.maxY * 0.85))
            p.addLine(to: CGPoint(x: rect.minX + 10, y: rect.maxY * 0.85))
            p.closeSubpath()
        }
    }
}

/// Oben breit, auf halber Höhe zusammengebunden, unten wieder etwas weiter.
nonisolated private struct DrapeShape: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width, h = rect.height
        return Path { p in
            p.move(to: .zero)
            p.addLine(to: CGPoint(x: w, y: 0))
            p.addCurve(to: CGPoint(x: w * 0.3, y: h * 0.58), control1: CGPoint(x: w, y: h * 0.28), control2: CGPoint(x: w * 0.62, y: h * 0.48))
            p.addCurve(to: CGPoint(x: w * 0.5, y: h), control1: CGPoint(x: w * 0.42, y: h * 0.7), control2: CGPoint(x: w * 0.5, y: h * 0.85))
            p.addLine(to: CGPoint(x: 0, y: h))
            p.closeSubpath()
        }
    }
}

/// Querbehang mit Bögen und goldener Borte.
private struct Valance: View {
    var body: some View {
        ZStack(alignment: .top) {
            ScallopShape().fill(Theme.gold).frame(height: 38)
            ScallopShape()
                .fill(LinearGradient(colors: [Theme.velvetDark, Color(red: 0.64, green: 0.08, blue: 0.15)], startPoint: .top, endPoint: .bottom))
                .frame(height: 35)
        }
        .shadow(color: .black.opacity(0.6), radius: 6, y: 3)
    }
}

nonisolated private struct ScallopShape: Shape {
    func path(in rect: CGRect) -> Path {
        let count = 6, width = rect.width / CGFloat(count), edge = rect.height * 0.5
        return Path { p in
            p.move(to: .zero)
            p.addLine(to: CGPoint(x: rect.maxX, y: 0))
            p.addLine(to: CGPoint(x: rect.maxX, y: edge))
            for i in (0..<count).reversed() {
                p.addQuadCurve(to: CGPoint(x: CGFloat(i) * width, y: edge),
                               control: CGPoint(x: (CGFloat(i) + 0.5) * width, y: rect.height * 1.5))
            }
            p.closeSubpath()
        }
    }
}
