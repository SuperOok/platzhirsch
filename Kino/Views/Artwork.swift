import SwiftUI

/// Hirschgeweih wie im App-Icon, als füllbare Form.
nonisolated struct AntlerShape: Shape {
    /// Geometrie der linken Hälfte im Icon-Koordinatensystem (1024 × 1024), Strichbreite je Segment.
    private static let box = CGRect(x: 127, y: 81, width: 770, height: 415)

    private static func segments() -> [(Path, CGFloat)] {
        var main1 = Path(); main1.move(to: CGPoint(x: 430, y: 470))
        main1.addCurve(to: CGPoint(x: 270, y: 300), control1: CGPoint(x: 380, y: 420), control2: CGPoint(x: 290, y: 380))
        var main2 = Path(); main2.move(to: CGPoint(x: 270, y: 300))
        main2.addCurve(to: CGPoint(x: 205, y: 120), control1: CGPoint(x: 250, y: 230), control2: CGPoint(x: 215, y: 180))
        var brow = Path(); brow.move(to: CGPoint(x: 365, y: 405))
        brow.addQuadCurve(to: CGPoint(x: 400, y: 300), control: CGPoint(x: 400, y: 360))
        var mid = Path(); mid.move(to: CGPoint(x: 268, y: 305))
        mid.addQuadCurve(to: CGPoint(x: 330, y: 180), control: CGPoint(x: 320, y: 250))
        var crown = Path(); crown.move(to: CGPoint(x: 226, y: 185))
        crown.addQuadCurve(to: CGPoint(x: 290, y: 95), control: CGPoint(x: 270, y: 140))
        var back = Path(); back.move(to: CGPoint(x: 240, y: 255))
        back.addQuadCurve(to: CGPoint(x: 140, y: 190), control: CGPoint(x: 170, y: 245))
        return [(main1, 52), (main2, 44), (brow, 36), (mid, 32), (crown, 28), (back, 26)]
    }

    func path(in rect: CGRect) -> Path {
        let box = Self.box
        let scale = min(rect.width / box.width, rect.height / box.height)
        let dx = rect.midX - box.midX * scale
        let dy = rect.midY - box.midY * scale
        let mirror = CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: 1024, ty: 0)
        let place = CGAffineTransform(a: scale, b: 0, c: 0, d: scale, tx: dx, ty: dy)

        var result = Path()
        for (segment, width) in Self.segments() {
            let left = segment.strokedPath(StrokeStyle(lineWidth: width, lineCap: .round))
            result = result.union(left).union(left.applying(mirror))
        }
        return result.applying(place)
    }
}

/// Roter Kinosessel wie im App-Icon.
struct Armchair: View {
    var body: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            let fabric = LinearGradient(colors: [Color(red: 0.9, green: 0.22, blue: 0.26), Color(red: 0.55, green: 0.05, blue: 0.1)],
                                        startPoint: .top, endPoint: .bottom)
            let arm = LinearGradient(colors: [Color(red: 0.5, green: 0.07, blue: 0.11), Color(red: 0.28, green: 0.03, blue: 0.06)],
                                     startPoint: .top, endPoint: .bottom)
            ZStack {
                ForEach([0.07, 0.93], id: \.self) { x in
                    RoundedRectangle(cornerRadius: w * 0.07)
                        .fill(arm)
                        .frame(width: w * 0.14, height: h * 0.54)
                        .position(x: w * x, y: h * 0.73)
                }
                RoundedRectangle(cornerRadius: w * 0.17)
                    .fill(fabric)
                    .frame(width: w * 0.76, height: h * 0.8)
                    .position(x: w / 2, y: h * 0.4)
                RoundedRectangle(cornerRadius: h * 0.14)
                    .fill(fabric)
                    .frame(width: w * 0.84, height: h * 0.28)
                    .position(x: w / 2, y: h * 0.86)
                    .shadow(color: .black.opacity(0.35), radius: 1.5, y: -1)
            }
        }
        .aspectRatio(524.0 / 460.0, contentMode: .fit)
    }
}

/// Drei Kinosessel nebeneinander; der mittlere trägt Popcorn oder ein Geweih.
struct SeatRowIllustration: View {
    enum Accent { case popcorn, antlers }
    let accent: Accent
    var seatWidth: CGFloat = 30

    var body: some View {
        HStack(alignment: .bottom, spacing: seatWidth * 0.12) {
            Armchair().frame(width: seatWidth * 0.9).opacity(0.75)
            Armchair()
                .frame(width: seatWidth)
                .overlay(alignment: .top) {
                    switch accent {
                    case .popcorn:
                        Image(systemName: "popcorn.fill")
                            .font(.system(size: seatWidth * 0.75))
                            .foregroundStyle(Theme.gold)
                            .shadow(color: .black.opacity(0.5), radius: 1.5)
                            .offset(y: -seatWidth * 0.45)
                    case .antlers:
                        AntlerShape()
                            .fill(Theme.gold)
                            .frame(width: seatWidth * 1.5, height: seatWidth * 0.8)
                            .shadow(color: .black.opacity(0.4), radius: 1)
                            .offset(y: -seatWidth * 0.62)
                    }
                }
            Armchair().frame(width: seatWidth * 0.9).opacity(0.75)
        }
        .padding(.top, seatWidth * (accent == .antlers ? 0.62 : 0.45))
    }
}

// MARK: - Ticket

extension View {
    /// Rahmt den Inhalt als Eintrittskarte mit Abrisskante vor dem rechten Abschnitt.
    func ticket<Background: View>(stub: CGFloat, @ViewBuilder background: () -> Background) -> some View {
        self
            .background {
                ZStack {
                    background()
                    HStack(spacing: 0) {
                        Spacer()
                        Color.black.opacity(0.3).frame(width: stub)
                    }
                }
            }
            .clipShape(TicketShape(stubWidth: stub))
            .overlay {
                ZStack {
                    TicketShape(stubWidth: stub)
                        .stroke(Theme.gold.opacity(0.35), lineWidth: 1)
                    GeometryReader { geo in
                        Path { p in
                            let x = geo.size.width - stub
                            p.move(to: CGPoint(x: x, y: 14))
                            p.addLine(to: CGPoint(x: x, y: geo.size.height - 14))
                        }
                        .stroke(.white.opacity(0.35), style: StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
                    }
                }
            }
            .shadow(color: .black.opacity(0.35), radius: 8, y: 4)
            .contentShape(TicketShape(stubWidth: stub))
    }
}

/// Abschnitt rechts auf dem Ticket: große Zahl in Gold und Beschriftung.
struct TicketStub: View {
    let value: String?
    let caption: String
    var placeholderSymbol = "star"

    var body: some View {
        VStack(spacing: 2) {
            if let value {
                Text(value)
                    .font(.system(size: 30, weight: .bold, design: .serif))
                    .foregroundStyle(Theme.gold)
            } else {
                Image(systemName: placeholderSymbol)
                    .font(.title2)
                    .foregroundStyle(Theme.gold.opacity(0.7))
            }
            Text(caption)
                .font(.caption2.weight(.semibold))
                .tracking(2)
                .foregroundStyle(.white.opacity(0.6))
        }
    }
}

/// Hintergrund mit rotem Schimmer von oben – wie auf der Startseite.
struct VelvetBackdrop: View {
    var body: some View {
        ZStack {
            Color(.systemGroupedBackground)
            LinearGradient(colors: [Theme.velvet.opacity(0.45), .clear],
                           startPoint: .top, endPoint: .init(x: 0.5, y: 0.45))
        }
        .ignoresSafeArea()
    }
}

/// Filmrolle, von der unten ein Filmstreifen nach rechts abrollt; oben rechts bleibt Platz.
nonisolated struct UnrollingReelShape: Shape {
    func path(in rect: CGRect) -> Path {
        let k = min(rect.width, rect.height) / 24
        let ox = rect.midX - 12 * k, oy = rect.midY - 12 * k
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: ox + x * k, y: oy + y * k) }
        func circle(_ cx: CGFloat, _ cy: CGFloat, _ r: CGFloat) -> Path {
            Path(ellipseIn: CGRect(x: ox + (cx - r) * k, y: oy + (cy - r) * k, width: 2 * r * k, height: 2 * r * k))
        }

        // Spule
        let cx: CGFloat = 8.5, cy: CGFloat = 9, r: CGFloat = 7.5
        var solid = circle(cx, cy, r)

        // Filmstreifen: wickelt sich unten von der Spule ab und läuft leicht abfallend nach rechts.
        var strip = Path()
        strip.move(to: pt(8.5, 16.5))
        strip.addLine(to: pt(20.0, 17.3))
        strip.addQuadCurve(to: pt(23.4, 21.0), control: pt(23.2, 17.8))
        strip.addLine(to: pt(22.6, 22.6))
        strip.addQuadCurve(to: pt(19.6, 21.2), control: pt(21.6, 21.3))
        strip.addLine(to: pt(8.5, 20.4))
        strip.addQuadCurve(to: pt(1.4, 12.5), control: pt(2.2, 19.6))
        strip.addLine(to: pt(4.0, 12.0))
        strip.closeSubpath()
        solid = solid.union(strip)

        var holes = Path()
        holes.addPath(circle(cx, cy, 1.1))                      // Nabe
        for i in 0..<5 {                                         // Aussparungen
            let a = Double(i) * 2 * .pi / 5 - .pi / 2
            holes.addPath(circle(cx + 4.3 * cos(a), cy + 4.3 * sin(a), 1.75))
        }
        for i in 0..<4 {                                         // Perforation des Streifens
            let x = 10.6 + CGFloat(i) * 2.5
            let t = (x - 8.5) / 11.5
            let top = 16.5 + 0.8 * t
            holes.addPath(Path(roundedRect: CGRect(x: ox + x * k, y: oy + (top + 1.4) * k, width: 1.2 * k, height: 1.1 * k),
                               cornerRadius: 0.25 * k))
        }
        return solid.subtracting(holes)
    }
}

/// Abrollende Filmrolle mit Plus oben rechts – Symbol für „Kino hinzufügen“.
struct ReelPlusIcon: View {
    var size: CGFloat = 28

    var body: some View {
        UnrollingReelShape()
            .frame(width: size, height: size)
            .overlay(alignment: .topTrailing) {
                Image(systemName: "plus")
                    .font(.system(size: size * 0.4, weight: .heavy))
                    .offset(x: size * 0.04, y: size * 0.02)
            }
            .foregroundStyle(Theme.gold)
    }
}

/// Klassische Filmspule: Scheibe mit fünf Aussparungen und Nabe.
nonisolated struct FilmReelShape: Shape {
    func path(in rect: CGRect) -> Path {
        let r = min(rect.width, rect.height) / 2
        let c = CGPoint(x: rect.midX, y: rect.midY)
        func circle(_ x: CGFloat, _ y: CGFloat, _ radius: CGFloat) -> Path {
            Path(ellipseIn: CGRect(x: x - radius, y: y - radius, width: 2 * radius, height: 2 * radius))
        }
        var holes = circle(c.x, c.y, r * 0.14)
        for i in 0..<5 {
            let a = Double(i) * 2 * .pi / 5 - .pi / 2
            holes.addPath(circle(c.x + r * 0.56 * cos(a), c.y + r * 0.56 * sin(a), r * 0.23))
        }
        return circle(c.x, c.y, r).subtracting(holes)
    }
}

/// Symbol für „Gesehene Filme“: Filmspule, davor schräg eine goldene Eintrittskarte.
struct SeenFilmsIllustration: View {
    var size: CGFloat = 64

    var body: some View {
        ZStack {
            FilmReelShape()
                .fill(.white.opacity(0.85))
                .frame(width: size * 0.72, height: size * 0.72)
                .offset(x: size * 0.16, y: -size * 0.12)
            ZStack {
                TicketShape(stubWidth: size * 0.2, notch: size * 0.06, corner: size * 0.08)
                    .fill(Theme.gold)
                Path { p in
                    let x = size * 0.78 - size * 0.2
                    p.move(to: CGPoint(x: x, y: size * 0.07))
                    p.addLine(to: CGPoint(x: x, y: size * 0.45 - size * 0.07))
                }
                .stroke(Theme.velvetDark.opacity(0.6), style: StrokeStyle(lineWidth: 1.2, dash: [2.5, 2.5]))
                Image(systemName: "star.fill")
                    .font(.system(size: size * 0.16, weight: .bold))
                    .foregroundStyle(Theme.velvetDark.opacity(0.75))
                    .offset(x: -size * 0.1)
            }
            .frame(width: size * 0.78, height: size * 0.45)
            .shadow(color: .black.opacity(0.45), radius: 3, y: 2)
            .rotationEffect(.degrees(-14))
            .offset(x: -size * 0.12, y: size * 0.2)
        }
        .frame(width: size * 1.2, height: size)
        .accessibilityHidden(true)
    }
}
