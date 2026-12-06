import SwiftUI
import SwiftData

@main
struct KinoApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        .modelContainer(for: [Cinema.self, Hall.self, SeatRating.self, HallComment.self, CinemaRating.self])
    }
}

struct ContentView: View {
    @Environment(\.modelContext) private var context

    var body: some View {
        CinemaListView()
            .task { RatingConsolidation.run(context) }
        #if DEBUG
        .task { SampleData.seedIfRequested(context) }
        #endif
    }
}
