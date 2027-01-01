import SwiftUI
import SwiftData
import UserNotifications

@main
struct KinoApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    init() {
        UNUserNotificationCenter.current().delegate = ReminderRouter.shared
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        .modelContainer(Self.container)
    }

    /// Lokaler Speicher ohne SwiftData-eigene iCloud-Synchronisierung: Die App hat zwar die
    /// iCloud-Berechtigung (für das Teilen mit dem Buddy), die Daten selbst bleiben aber auf dem Gerät.
    /// Ohne `.none` würde SwiftData automatisch CloudKit-Mirroring einschalten.
    static let container: ModelContainer = {
        let schema = Schema([Cinema.self, Hall.self, SeatRating.self, HallComment.self, CinemaRating.self, HallPhoto.self, Visit.self])
        let configuration = ModelConfiguration(schema: schema, cloudKitDatabase: .none)
        do {
            return try ModelContainer(for: schema, configurations: [configuration])
        } catch {
            fatalError("Datenspeicher konnte nicht geöffnet werden: \(error)")
        }
    }()

}

struct ContentView: View {
    @Environment(\.modelContext) private var context
    @AppStorage("appearance") private var appearance: Appearance = .dark
    @State private var router = ReminderRouter.shared
    @State private var reminderVisit: Visit?
    @State private var cloud = BuddyCloud.shared
    @Environment(\.scenePhase) private var scenePhase
    @State private var showsIntro = true

    var body: some View {
        CinemaListView()
            .overlay {
                if showsIntro {
                    LaunchIntroView { showsIntro = false }
                }
            }
            .preferredColorScheme(appearance.colorScheme)
            .task {
                RatingConsolidation.run(context)
                VisitMerge.run(context)
            }
            .onChange(of: router.pendingVisitID, initial: true) { _, id in
                guard let id else { return }
                reminderVisit = try? context.fetch(FetchDescriptor<Visit>(predicate: #Predicate { $0.reminderID == id })).first
                router.pendingVisitID = nil
            }
            // Abgleich mit dem Buddy beim Öffnen und beim Verlassen der App sowie nach dem Annehmen einer Einladung.
            .onChange(of: scenePhase, initial: true) { _, phase in
                if phase == .active || phase == .background { Task { await cloud.sync(context: context) } }
            }
            .onChange(of: cloud.needsSync) { _, needed in
                guard needed else { return }
                cloud.needsSync = false
                Task { await cloud.sync(context: context) }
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
        .task { SampleData.importVisitsIfRequested(context) }
        #endif
    }
}
