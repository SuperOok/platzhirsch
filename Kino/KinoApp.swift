import SwiftUI
import SwiftData
import UserNotifications

@main
struct KinoApp: App {
    init() {
        UNUserNotificationCenter.current().delegate = ReminderRouter.shared
    }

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
    @State private var router = ReminderRouter.shared
    @State private var reminderVisit: Visit?

    var body: some View {
        CinemaListView()
            .preferredColorScheme(appearance.colorScheme)
            .task { RatingConsolidation.run(context) }
            .onChange(of: router.pendingVisitID, initial: true) { _, id in
                guard let id else { return }
                reminderVisit = try? context.fetch(FetchDescriptor<Visit>(predicate: #Predicate { $0.reminderID == id })).first
                router.pendingVisitID = nil
            }
            .sheet(item: $reminderVisit) { visit in
                NavigationStack {
                    VisitRatePrompt(visit: visit) { reminderVisit = nil }
                        .navigationTitle("Kinobesuch bewerten")
                        .navigationBarTitleDisplayMode(.inline)
                }
            }
        #if DEBUG
        .task { SampleData.seedIfRequested(context) }
        .task { SampleData.importBuddyPackageIfRequested(context) }
        .task { SampleData.seedPlannedVisitsIfRequested(context) }
        #endif
    }
}
