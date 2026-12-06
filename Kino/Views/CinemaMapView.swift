import SwiftUI
import SwiftData
import MapKit

struct MapRoute: Hashable {}

/// Alle Kinos auf der Karte. Pins in Ticketfarbe, getönt nach Kinobewertung.
/// Fehlende Positionen werden über die Kartensuche (Name, Adresse, Ort) ergänzt.
struct CinemaMapView: View {
    @Query(sort: \Cinema.name) private var cinemas: [Cinema]
    @State private var position: MapCameraPosition = .automatic
    @State private var selected: Cinema?
    @State private var searching = false

    var body: some View {
        Map(position: $position) {
            ForEach(cinemas.filter { $0.latitude != nil && $0.longitude != nil }) { cinema in
                Annotation(cinema.name,
                           coordinate: CLLocationCoordinate2D(latitude: cinema.latitude!, longitude: cinema.longitude!),
                           anchor: .bottom) {
                    Button {
                        withAnimation(.snappy) { selected = cinema }
                    } label: {
                        CinemaPin(cinema: cinema, isSelected: selected == cinema)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .mapStyle(.standard(pointsOfInterest: .excludingAll))
        .safeAreaInset(edge: .bottom) {
            if let selected {
                NavigationLink(value: selected) {
                    CinemaTicket(cinema: selected)
                }
                .buttonStyle(.plain)
                .padding()
                .transition(.move(edge: .bottom).combined(with: .opacity))
            } else if searching {
                Label("Kinos werden auf der Karte gesucht …", systemImage: "magnifyingglass")
                    .font(.footnote)
                    .padding(10)
                    .background(.regularMaterial, in: Capsule())
                    .padding()
            } else if unlocated > 0 {
                Text(unlocated == 1 ? "1 Kino nicht gefunden – Adresse beim Kino ergänzen."
                                    : "\(unlocated) Kinos nicht gefunden – Adresse beim Kino ergänzen.")
                    .font(.footnote)
                    .padding(10)
                    .background(.regularMaterial, in: Capsule())
                    .padding()
            }
        }
        .navigationTitle("Kinokarte")
        .navigationBarTitleDisplayMode(.inline)
        .task { await locateMissing() }
    }

    private var unlocated: Int { cinemas.filter { $0.latitude == nil }.count }

    private func locateMissing() async {
        let missing = cinemas.filter { $0.latitude == nil || $0.longitude == nil }
        guard !missing.isEmpty else { fitAll(); return }
        searching = true
        for cinema in missing {
            if let coordinate = await Self.search(cinema) {
                cinema.latitude = coordinate.latitude
                cinema.longitude = coordinate.longitude
            }
        }
        searching = false
        fitAll()
    }

    /// Ausschnitt über alle Kinos, mindestens etwa ein Stadtviertel groß.
    private func fitAll() {
        let coords = cinemas.compactMap { c -> CLLocationCoordinate2D? in
            guard let lat = c.latitude, let lon = c.longitude else { return nil }
            return CLLocationCoordinate2D(latitude: lat, longitude: lon)
        }
        guard let first = coords.first else { return }
        var minLat = first.latitude, maxLat = first.latitude, minLon = first.longitude, maxLon = first.longitude
        for c in coords {
            minLat = min(minLat, c.latitude); maxLat = max(maxLat, c.latitude)
            minLon = min(minLon, c.longitude); maxLon = max(maxLon, c.longitude)
        }
        let center = CLLocationCoordinate2D(latitude: (minLat + maxLat) / 2, longitude: (minLon + maxLon) / 2)
        let span = MKCoordinateSpan(latitudeDelta: max(0.04, (maxLat - minLat) * 1.4),
                                    longitudeDelta: max(0.04, (maxLon - minLon) * 1.4))
        position = .region(MKCoordinateRegion(center: center, span: span))
    }

    /// Sucht zuerst nach dem Kino als Ort von Interesse, dann nach der Adresse.
    static func search(_ cinema: Cinema) async -> CLLocationCoordinate2D? {
        var queries: [String] = []
        if !cinema.address.isEmpty { queries.append("\(cinema.address) \(cinema.city)") }
        queries.append("Kino \(cinema.name) \(cinema.city)")
        queries.append("\(cinema.name) \(cinema.city)")
        for query in queries {
            let request = MKLocalSearch.Request()
            request.naturalLanguageQuery = query.trimmingCharacters(in: .whitespaces)
            request.resultTypes = cinema.address.isEmpty ? [.pointOfInterest] : [.pointOfInterest, .address]
            if let response = try? await MKLocalSearch(request: request).start(),
               let item = response.mapItems.first {
                return item.location.coordinate
            }
        }
        return nil
    }
}

/// Pin als kleine Eintrittskarte mit Note.
struct CinemaPin: View {
    let cinema: Cinema
    var isSelected = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 5) {
                Image(systemName: "film")
                    .font(.system(size: 11, weight: .bold))
                Text(cinema.overall?.scoreText ?? cinema.name.prefix(14).description)
                    .font(.system(size: 13, weight: .bold, design: .serif))
                    .lineLimit(1)
            }
            .foregroundStyle(cinema.overall == nil ? .white : Theme.velvetDark)
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(
                Capsule().fill(cinema.overall.map(ScoreColor.color(for:)) ?? Theme.velvet)
            )
            .overlay(Capsule().strokeBorder(Theme.gold, lineWidth: isSelected ? 2.5 : 1))
            .shadow(color: .black.opacity(0.35), radius: 3, y: 2)
            Triangle()
                .fill(Theme.gold)
                .frame(width: 10, height: 6)
        }
        .scaleEffect(isSelected ? 1.15 : 1, anchor: .bottom)
        .accessibilityLabel(cinema.name + (cinema.overall.map { ", Note \($0.scoreText)" } ?? ""))
    }
}

private struct Triangle: Shape {
    nonisolated func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}
