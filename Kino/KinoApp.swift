import SwiftUI
import SwiftData

@main
struct KinoApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        .modelContainer(for: [Cinema.self, Hall.self, SeatRating.self, HallComment.self, CinemaRating.self, MovieNight.self])
    }
}

struct ContentView: View {
    @Environment(\.modelContext) private var context

    var body: some View {
        TabView {
            Tab("Kinoabende", systemImage: "calendar") {
                NightListView()
            }
            Tab("Kinos", systemImage: "film.stack") {
                CinemaListView()
            }
        }
        #if DEBUG
        .task { SampleData.seedIfRequested(context) }
        #endif
    }
}
