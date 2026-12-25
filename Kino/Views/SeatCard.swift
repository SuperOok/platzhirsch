import SwiftUI

/// Platzkarte zum Teilen: Kino, Saal, Plätze und ein kleiner Saalplan mit markierten Plätzen.
struct SeatCardView: View {
    let hall: Hall
    let seats: [SeatPosition]
    var movieTitle: String? = nil
    var date: Date? = nil

    private let width: CGFloat = 360

    private var cellWidth: CGFloat {
        let columns = CGFloat(max(1, hall.layout.columns))
        return min(16, max(5, (width - 40 - 44 - 8 - 4 * (columns + 1)) / columns))
    }

    var body: some View {
        let layout = hall.layout
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("PLATZKARTE")
                        .font(.caption2.weight(.heavy))
                        .tracking(2.5)
                        .foregroundStyle(Theme.gold)
                    Text(hall.cinema?.name ?? "Kino")
                        .font(.system(size: 26, weight: .bold, design: .serif))
                        .foregroundStyle(.white)
                    Text([hall.shownName, hall.cinema?.city].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.7))
                }
                Spacer()
                AntlerShape().fill(Theme.gold).frame(width: 44, height: 24)
            }

            if let movieTitle, !movieTitle.isEmpty {
                Text(movieTitle)
                    .font(.headline)
                    .foregroundStyle(.white)
            }

            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("PLÄTZE").font(.system(size: 9, weight: .bold)).tracking(1.5)
                        .foregroundStyle(.white.opacity(0.6))
                    Text(layout.seatsText(seats))
                        .font(.system(size: 20, weight: .bold, design: .serif))
                        .foregroundStyle(Theme.gold)
                        .minimumScaleFactor(0.6)
                        .lineLimit(2)
                }
                Spacer(minLength: 8)
                if let date {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))
                        Text(date.formatted(date: .omitted, time: .shortened))
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                }
            }

            SeatMapView(layout: layout, highlighted: Set(seats), fixedCellWidth: cellWidth) { _ in }
                .frame(maxWidth: .infinity)

            Text("Kino Platzhirsch")
                .font(.caption2.weight(.semibold))
                .tracking(1.5)
                .foregroundStyle(.white.opacity(0.45))
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(20)
        .frame(width: width)
        .background(
            LinearGradient(colors: [Theme.velvet, Theme.velvetDark], startPoint: .topLeading, endPoint: .bottomTrailing)
        )
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(Theme.gold.opacity(0.5), lineWidth: 1.5)
        )
        .environment(\.colorScheme, .dark)
    }

    /// Die Karte als Bild (für Nachrichten, AirDrop …).
    @MainActor
    func renderImage() -> UIImage? {
        let renderer = ImageRenderer(content: self.padding(1))
        renderer.scale = 3
        return renderer.uiImage
    }
}

/// Teilen-Knopf, der die Platzkarte als Bild weitergibt.
struct SeatCardShareButton: View {
    let hall: Hall
    let seats: [SeatPosition]
    var movieTitle: String? = nil
    var date: Date? = nil
    var title = "Platzkarte teilen"

    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                ShareLink(item: Image(uiImage: image),
                          preview: SharePreview("Platzkarte · \(hall.layout.seatsText(seats))", image: Image(uiImage: image))) {
                    Label(title, systemImage: "square.and.arrow.up")
                }
                // Ohne eigenen Stil löst in einer Listenzeile jeder Tipp auf die Zeile das Teilen aus.
                .buttonStyle(.borderless)
            } else {
                Label(title, systemImage: "square.and.arrow.up").foregroundStyle(.secondary)
            }
        }
        .task(id: seats.map(\.key).joined() + (movieTitle ?? "")) {
            image = SeatCardView(hall: hall, seats: seats, movieTitle: movieTitle, date: date).renderImage()
        }
    }
}
