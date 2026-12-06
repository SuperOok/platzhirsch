import SwiftUI
import SwiftData

@main
struct KinoApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        .modelContainer(for: [Cinema.self, Hall.self, SeatRating.self, HallComment.self, CinemaRating.self, HallPhoto.self, Visit.self])
    }
}

struct ContentView: View {
    @Environment(\.modelContext) private var context
    @AppStorage("appearance") private var appearance: Appearance = .dark

    var body: some View {
        CinemaListView()
            .preferredColorScheme(appearance.colorScheme)
            .task { RatingConsolidation.run(context) }
        #if DEBUG
        .task { SampleData.seedIfRequested(context) }
        .task { SampleData.importBuddyPackageIfRequested(context) }
        #endif
    }
}
