import SwiftUI

/// Kurze Startanimation: eine Reihe Kinosessel von vorn. Hinter dem mittleren Sessel taucht ein
/// Hirschkopf auf und sinkt wieder ab, bis nur noch das Geweih über der Lehne zu schweben scheint –
/// das Bild des App-Symbols. Antippen überspringt sie; bei „Bewegung reduzieren“ entfällt sie.
struct LaunchIntroView: View {
    var onFinish: () -> Void

    private enum Phase: Int { case hidden, peek, settled }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var phase: Phase = .hidden
    @State private var tilt: Double = 0
    @State private var glow = false
    @State private var fading = false
    @State private var finished = false

    var body: some View {
        GeometryReader { geo in
            let seat = min(geo.size.width * 0.32, 160)
            ZStack {
                RadialGradient(colors: [Theme.velvet, Theme.velvetDark, .black],
                               center: .center, startRadius: 0, endRadius: geo.size.height * 0.6)
                VStack(spacing: seat * 0.5) {
                    seatRow(seat: seat)
                    Text("Kino Platzhirsch")
                        .font(.system(size: seat * 0.24, weight: .bold, design: .serif))
                        .foregroundStyle(Theme.gold)
                        .opacity(phase == .settled ? 1 : 0)
                }
                .offset(y: seat * 0.3)
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .ignoresSafeArea()
        .opacity(fading ? 0 : 1)
        .contentShape(Rectangle())
        .onTapGesture { finish() }
        .task { await run() }
        .accessibilityHidden(true)
    }

    private func seatRow(seat: CGFloat) -> some View {
        HStack(alignment: .bottom, spacing: seat * 0.1) {
            Armchair().frame(width: seat * 0.8).opacity(0.45)
            Armchair().frame(width: seat * 0.9).opacity(0.7)
            Armchair()
                .frame(width: seat)
                .background(alignment: .top) { deer(seat: seat) }
            Armchair().frame(width: seat * 0.9).opacity(0.7)
            Armchair().frame(width: seat * 0.8).opacity(0.45)
        }
        .fixedSize()
    }

    /// Kopf mit Geweih hinter der Lehne. Der Bereich ist unterhalb der Sitzfläche abgeschnitten,
    /// damit der versenkte Kopf nicht unter dem Sessel hervorschaut.
    private func deer(seat: CGFloat) -> some View {
        let above = seat * 1.4          // Platz über der Lehnenkante
        let below = seat * 0.55         // sichtbar bis knapp über die Sitzfläche (hinter der Lehne)
        // Endlage wie im App-Symbol: Geweih-Oberkante 0,62 Sitzbreiten über der Lehne.
        let settledTop = above - seat * 0.62
        let offset: CGFloat = switch phase {
        case .hidden: seat * 1.5
        case .peek: -seat * 0.66
        // Etwas tiefer als im Symbol, damit der Kopf auch an den runden Lehnenecken verdeckt ist.
        case .settled: seat * 0.16
        }
        return VStack(spacing: -seat * 0.22) {
            AntlerShape()
                .fill(Theme.gold)
                .frame(width: seat * 1.5, height: seat * 0.8)
                .shadow(color: Theme.gold.opacity(glow ? 0.9 : 0), radius: glow ? 12 : 0)
            DeerFace()
                .frame(width: seat * 0.52, height: seat * 0.74)
                .rotationEffect(.degrees(tilt), anchor: .bottom)
        }
        .frame(width: seat * 2.2, alignment: .top)
        .offset(y: settledTop + offset)
        .frame(width: seat * 2.2, height: above + below, alignment: .top)
        .clipped()
        .offset(y: -above)
    }

    private func run() async {
        if let debugPhase = Self.debugPhase {
            phase = debugPhase
            glow = debugPhase == .settled
            return
        }
        if reduceMotion { finish(); return }
        try? await Task.sleep(for: .seconds(0.35))
        withAnimation(.spring(response: 0.55, dampingFraction: 0.68)) { phase = .peek }
        try? await Task.sleep(for: .seconds(0.55))
        // Kurz umschauen.
        withAnimation(.easeInOut(duration: 0.22)) { tilt = -7 }
        try? await Task.sleep(for: .seconds(0.25))
        withAnimation(.easeInOut(duration: 0.3)) { tilt = 6 }
        try? await Task.sleep(for: .seconds(0.32))
        withAnimation(.easeInOut(duration: 0.2)) { tilt = 0 }
        try? await Task.sleep(for: .seconds(0.15))
        withAnimation(.easeInOut(duration: 0.65)) { phase = .settled }
        try? await Task.sleep(for: .seconds(0.55))
        withAnimation(.easeOut(duration: 0.4)) { glow = true }
        try? await Task.sleep(for: .seconds(0.75))
        withAnimation(.easeIn(duration: 0.35)) { fading = true }
        try? await Task.sleep(for: .seconds(0.35))
        finish()
    }

    /// Zum Prüfen: `-introPhase 0|1|2` zeigt eine Phase ohne Ablauf (nur DEBUG).
    private static var debugPhase: Phase? {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        if let i = args.firstIndex(of: "-introPhase"), i + 1 < args.count, let n = Int(args[i + 1]) { return Phase(rawValue: n) }
        #endif
        return nil
    }

    private func finish() {
        guard !finished else { return }
        finished = true
        onFinish()
    }
}

/// Hirschgesicht von vorn: Ohren, nach unten schmaler werdender Kopf, helle Schnauze, Augen, Nase.
private struct DeerFace: View {
    var body: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            let fur = LinearGradient(colors: [Color(red: 0.72, green: 0.46, blue: 0.24), Color(red: 0.5, green: 0.29, blue: 0.13)],
                                     startPoint: .top, endPoint: .bottom)
            let dark = Color(red: 0.12, green: 0.06, blue: 0.04)
            ZStack {
                ForEach([-1.0, 1.0], id: \.self) { side in
                    Ellipse()
                        .fill(fur)
                        .overlay(Ellipse().fill(Color(red: 0.9, green: 0.72, blue: 0.6)).padding(w * 0.06))
                        .frame(width: w * 0.5, height: w * 0.24)
                        .rotationEffect(.degrees(side * 28))
                        .position(x: w / 2 + side * w * 0.55, y: h * 0.2)
                }
                FaceShape().fill(fur)
                Ellipse()
                    .fill(Color(red: 0.9, green: 0.8, blue: 0.68))
                    .frame(width: w * 0.46, height: h * 0.26)
                    .position(x: w / 2, y: h * 0.84)
                Ellipse()
                    .fill(dark)
                    .frame(width: w * 0.28, height: h * 0.11)
                    .position(x: w / 2, y: h * 0.8)
                ForEach([-1.0, 1.0], id: \.self) { side in
                    Circle()
                        .fill(dark)
                        .overlay(Circle().fill(.white.opacity(0.8)).frame(width: w * 0.04).offset(x: -w * 0.02, y: -w * 0.02))
                        .frame(width: w * 0.13)
                        .position(x: w / 2 + side * w * 0.22, y: h * 0.38)
                }
            }
        }
    }
}

/// Kopfumriss von vorn: breite Stirn, zur Schnauze hin schmaler.
nonisolated private struct FaceShape: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width, h = rect.height
        var p = Path()
        p.move(to: CGPoint(x: w * 0.5, y: 0))
        p.addCurve(to: CGPoint(x: w * 0.98, y: h * 0.3), control1: CGPoint(x: w * 0.82, y: 0), control2: CGPoint(x: w, y: h * 0.12))
        p.addCurve(to: CGPoint(x: w * 0.74, y: h * 0.95), control1: CGPoint(x: w * 0.96, y: h * 0.55), control2: CGPoint(x: w * 0.8, y: h * 0.75))
        p.addCurve(to: CGPoint(x: w * 0.26, y: h * 0.95), control1: CGPoint(x: w * 0.66, y: h * 1.02), control2: CGPoint(x: w * 0.34, y: h * 1.02))
        p.addCurve(to: CGPoint(x: w * 0.02, y: h * 0.3), control1: CGPoint(x: w * 0.2, y: h * 0.75), control2: CGPoint(x: w * 0.04, y: h * 0.55))
        p.addCurve(to: CGPoint(x: w * 0.5, y: 0), control1: CGPoint(x: 0, y: h * 0.12), control2: CGPoint(x: w * 0.18, y: 0))
        p.closeSubpath()
        return p.offsetBy(dx: rect.minX, dy: rect.minY)
    }
}
