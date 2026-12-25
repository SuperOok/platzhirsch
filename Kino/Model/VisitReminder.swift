import Foundation
import UserNotifications
import Observation
import SwiftData

/// Erinnerung nach einem geplanten Kinobesuch: etwa zweieinhalb Stunden nach Beginn
/// fragt eine Mitteilung nach der Bewertung von Film, Platz, Saal und Kino.
enum VisitReminder {
    /// Abstand zwischen Vorstellungsbeginn und Erinnerung (Werbung + Film).
    static let delay: TimeInterval = 150 * 60

    static func reminderDate(for visit: Visit) -> Date {
        visit.date.addingTimeInterval(delay)
    }

    /// Ob der Film vorbei ist und die Bewertung ansteht.
    static func isDue(_ visit: Visit, now: Date = .now) -> Bool {
        visit.planned && reminderDate(for: visit) <= now
    }

    @MainActor
    static func schedule(_ visit: Visit) async {
        cancel(visit)
        guard visit.planned, visit.reminderEnabled else { return }
        let fireDate = reminderDate(for: visit)
        guard fireDate > .now else { return }

        let center = UNUserNotificationCenter.current()
        let granted = (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        guard granted else { return }

        if visit.reminderID.isEmpty { visit.reminderID = UUID().uuidString }
        let content = UNMutableNotificationContent()
        content.title = visit.movieTitle.isEmpty ? "Wie war der Kinobesuch?" : "Wie war „\(visit.movieTitle)“?"
        content.body = ["Jetzt Film, Platz und Saal bewerten", visit.cinema.map { "– \($0.name)" }]
            .compactMap { $0 }.joined(separator: " ")
        content.sound = .default
        content.userInfo = ["visit": visit.reminderID]

        let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: fireDate)
        let request = UNNotificationRequest(identifier: visit.reminderID, content: content,
                                            trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false))
        try? await center.add(request)
    }

    static func cancel(_ visit: Visit) {
        guard !visit.reminderID.isEmpty else { return }
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [visit.reminderID])
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [visit.reminderID])
    }
}

/// Merkt sich, welcher Besuch nach Antippen einer Erinnerung bewertet werden soll.
@MainActor
@Observable
final class ReminderRouter: NSObject, UNUserNotificationCenterDelegate {
    static let shared = ReminderRouter()
    var pendingVisitID: String?

    // Varianten mit Completion-Handler statt async: Die async-Varianten melden das Ende nicht auf dem
    // Hauptthread, worauf UIKit beim Öffnen aus einer Mitteilung mit einer Assertion abbricht.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping @Sendable () -> Void) {
        let id = response.notification.request.content.userInfo["visit"] as? String
        DispatchQueue.main.async {
            MainActor.assumeIsolated { self.pendingVisitID = id }
            completionHandler()
        }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping @Sendable (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }
}

extension Cinema {
    /// Löscht das Kino samt Sälen, Bewertungen und Besuchen; offene Erinnerungen werden entfernt.
    @MainActor
    func delete(from context: ModelContext) {
        for visit in visits { VisitReminder.cancel(visit) }
        context.delete(self)
        try? context.save()
    }
}

extension Hall {
    /// Löscht den Saal samt Saalplan, Platz- und Saalbewertungen und Fotos. Kinobesuche bleiben erhalten.
    @MainActor
    func delete(from context: ModelContext) {
        context.delete(self)
        try? context.save()
    }
}

extension Visit {
    /// Kennungen gemeinsamer Besuche, die hier gelöscht wurden. Sie gehen im Kino-Paket mit,
    /// damit der Besuch beim Abgleich nicht zurückkommt und beim Buddy ebenfalls verschwindet.
    nonisolated static let removedSharedKey = "removedSharedVisits"

    @MainActor static var removedSharedIDs: [String] {
        get { UserDefaults.standard.stringArray(forKey: removedSharedKey) ?? [] }
        set { UserDefaults.standard.set(Array(Set(newValue)).sorted(), forKey: removedSharedKey) }
    }

    /// Ein gemeinsamer Besuch, der beim Buddy mitgelöscht wird.
    var isShared: Bool { withBuddy && !sharedID.isEmpty && !byBuddy }

    /// Löscht den Besuch samt Erinnerung. Bewertungen von Platz, Saal und Kino bleiben.
    @MainActor
    func delete(from context: ModelContext) {
        if isShared { Visit.removedSharedIDs.append(sharedID) }
        VisitReminder.cancel(self)
        context.delete(self)
        try? context.save()
    }

    /// Hinweis für die Rückfrage vor dem Löschen.
    @MainActor var deleteMessage: String {
        var text = "Der Besuch und seine Erinnerung werden entfernt. Bewertungen von Platz, Saal und Kino bleiben erhalten."
        if isShared {
            text += planned
                ? " Bei \(BuddySettings.name) verschwindet der geplante Besuch beim nächsten Abgleich ebenfalls."
                : " Beim Abgleich kommt er von \(BuddySettings.name) nicht zurück."
        }
        return text
    }
}
