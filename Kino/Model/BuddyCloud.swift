import Foundation
import CloudKit
import SwiftData
import Observation

/// Abgleich mit dem Kino-Buddy über eine geteilte iCloud-Zone (CloudKit Zone Sharing).
///
/// Wer einlädt, legt in der eigenen privaten Datenbank die Zone „PlatzhirschBuddy“ an und teilt
/// sie. Der Buddy nimmt die Einladung an und sieht die Zone in seiner geteilten Datenbank.
/// In der Zone liegt pro Person genau ein Eintrag: ihr Kino-Paket als Datei. Beim Abgleich wird
/// das eigene Paket hochgeladen und das des Buddys mit der vorhandenen Logik eingelesen.
/// Dazu kommt je Titelbild eines Saals ein Eintrag, siehe `BuddyPhotos`.
@MainActor
@Observable
final class BuddyCloud {
    static let shared = BuddyCloud()

    static let containerID = "iCloud.de.superook.Kino"
    private static let zoneName = "PlatzhirschBuddy"
    private static let recordType = "KinoPaket"

    enum Role: String { case owner, participant }

    enum Status: Equatable {
        case idle
        case syncing
        case failed(String)
    }

    private(set) var status: Status = .idle
    private(set) var lastSync: Date? = UserDefaults.standard.object(forKey: "buddyCloudLastSync") as? Date
    /// Ergebnis des letzten Einlesens, z. B. „12 Platzbewertungen, 3 Besuche“.
    private(set) var lastImportSummary: String?

    private let container = CKContainer(identifier: BuddyCloud.containerID)
    private let defaults = UserDefaults.standard

    // MARK: Zustand

    var role: Role? { defaults.string(forKey: "buddyCloudRole").flatMap(Role.init(rawValue:)) }
    var isConnected: Bool { role != nil && zoneID != nil }

    private var zoneID: CKRecordZone.ID? {
        get {
            guard let name = defaults.string(forKey: "buddyCloudZoneName"),
                  let owner = defaults.string(forKey: "buddyCloudZoneOwner") else { return nil }
            return CKRecordZone.ID(zoneName: name, ownerName: owner)
        }
        set {
            defaults.set(newValue?.zoneName, forKey: "buddyCloudZoneName")
            defaults.set(newValue?.ownerName, forKey: "buddyCloudZoneOwner")
        }
    }

    private func setRole(_ role: Role?) {
        defaults.set(role?.rawValue, forKey: "buddyCloudRole")
    }

    private var database: CKDatabase {
        role == .participant ? container.sharedCloudDatabase : container.privateCloudDatabase
    }

    // MARK: Einladen

    /// Legt (falls nötig) die Zone an und liefert die Freigabe für die Einladung.
    func prepareShare() async throws -> CKShare {
        try await requireAccount()
        let zone = CKRecordZone(zoneName: Self.zoneName)
        _ = try await container.privateCloudDatabase.modifyRecordZones(saving: [zone], deleting: [])
        let shareID = CKRecord.ID(recordName: CKRecordNameZoneWideShare, zoneID: zone.zoneID)
        let share: CKShare
        if let existing = try? await container.privateCloudDatabase.record(for: shareID) as? CKShare {
            share = existing
        } else {
            let new = CKShare(recordZoneID: zone.zoneID)
            new[CKShare.SystemFieldKey.title] = "Kino Platzhirsch" as CKRecordValue
            new.publicPermission = .none
            let result = try await container.privateCloudDatabase.modifyRecords(saving: [new], deleting: [])
            guard case .success(let saved)? = result.saveResults[shareID], let savedShare = saved as? CKShare else {
                throw CloudError.message("Die Freigabe konnte nicht angelegt werden.")
            }
            share = savedShare
        }
        zoneID = zone.zoneID
        setRole(.owner)
        return share
    }

    var cloudContainer: CKContainer { container }

    // MARK: Einladung annehmen

    func accept(_ metadata: CKShare.Metadata) async {
        do {
            try await requireAccount()
            _ = try await container.accept(metadata)
            zoneID = metadata.share.recordID.zoneID
            setRole(.participant)
            status = .idle
            needsSync = true
        } catch {
            status = .failed(Self.describe(error))
        }
    }

    // MARK: Abgleich

    /// Eigenes Paket hochladen, Paket des Buddys holen und einlesen.
    func sync(context: ModelContext) async {
        guard isConnected, let zoneID, status != .syncing else { return }
        status = .syncing
        do {
            try await requireAccount()
            let me = try await container.userRecordID().recordName
            let listed = try await fetchRecords(in: zoneID)
            let records = listed.filter { $0.recordType == Self.recordType }
            let photos = listed.filter { $0.recordType == BuddyPhotos.recordType }

            // 1. Eigenes Paket hochladen.
            let cinemas = try context.fetch(FetchDescriptor<Cinema>())
            let name = defaults.string(forKey: "myName") ?? ""
            let package = BuddyExchange.makePackage(from: cinemas, sender: name)
            let fileURL = try BuddyExchange.writeFile(package)
            let myID = CKRecord.ID(recordName: "paket-\(me)", zoneID: zoneID)
            let myRecord = records.first { $0.recordID == myID } ?? CKRecord(recordType: Self.recordType, recordID: myID)
            myRecord["sender"] = name as CKRecordValue
            myRecord["created"] = package.created as CKRecordValue
            myRecord["paket"] = CKAsset(fileURL: fileURL)
            _ = try await database.modifyRecords(saving: [myRecord], deleting: [], savePolicy: .allKeys)

            // 2. Paket des Buddys einlesen, wenn es neuer ist als das zuletzt eingelesene.
            if let buddy = records.first(where: { $0.recordID != myID && $0.recordType == Self.recordType }),
               let asset = buddy["paket"] as? CKAsset, let url = asset.fileURL {
                let created = buddy["created"] as? Date ?? .distantPast
                let lastImported = defaults.object(forKey: "buddyCloudImported") as? Date ?? .distantPast
                if created > lastImported {
                    let buddyPackage = try BuddyExchange.readFile(url)
                    let summary = try BuddyExchange.importPackage(buddyPackage, into: context)
                    if !summary.sender.isEmpty { defaults.set(summary.sender, forKey: "buddyName") }
                    defaults.set(created, forKey: "buddyCloudImported")
                    defaults.set(Date.now.timeIntervalSince1970, forKey: "buddyImportDate")
                    lastImportSummary = "\(summary.seatRatings) Platzbewertungen, \(summary.visits + summary.visitedTogether) Besuche"
                }
            }

            // 3. Titelbilder der Säle; nach dem Einlesen, damit neue Säle schon angelegt sind.
            try await BuddyPhotos.upload(from: context, me: me, listed: photos, zoneID: zoneID, database: database)
            try await BuddyPhotos.download(into: context, me: me, listed: photos, database: database)
            lastSync = .now
            defaults.set(lastSync, forKey: "buddyCloudLastSync")
            status = .idle
        } catch {
            if let ck = error as? CKError, [.zoneNotFound, .userDeletedZone, .unknownItem].contains(ck.code) {
                // Der andere hat das Teilen beendet.
                reset()
            }
            status = .failed(Self.describe(error))
        }
    }

    /// Wird nach dem Annehmen einer Einladung gesetzt, damit die Oberfläche gleich abgleicht.
    var needsSync = false

    /// Alle Einträge der Zone; die Saalfotos selbst werden dabei nicht mitgeladen.
    private func fetchRecords(in zoneID: CKRecordZone.ID) async throws -> [CKRecord] {
        var records: [CKRecord] = []
        var token: CKServerChangeToken?
        var more = true
        while more {
            let changes = try await database.recordZoneChanges(inZoneWith: zoneID, since: token,
                                                                 desiredKeys: ["sender", "created", "paket"] + BuddyPhotos.listKeys)
            for (_, result) in changes.modificationResultsByID {
                if case .success(let modification) = result { records.append(modification.record) }
            }
            token = changes.changeToken
            more = changes.moreComing
        }
        return records
    }

    // MARK: Beenden

    /// Teilen beenden: Wer eingeladen hat, löscht die Zone samt Freigabe; der Buddy verlässt sie.
    func stopSharing() async {
        guard let zoneID else { reset(); return }
        do {
            _ = try await database.modifyRecordZones(saving: [], deleting: [zoneID])
        } catch {
            // Zone schon weg oder Freigabe bereits beendet – lokal trotzdem zurücksetzen.
        }
        reset()
    }

    private func reset() {
        zoneID = nil
        setRole(nil)
        defaults.removeObject(forKey: "buddyCloudImported")
        status = .idle
    }

    // MARK: Hilfen

    enum CloudError: LocalizedError {
        case message(String)
        var errorDescription: String? {
            if case .message(let text) = self { return text }
            return nil
        }
    }

    private func requireAccount() async throws {
        let accountStatus = try await container.accountStatus()
        guard accountStatus == .available else {
            throw CloudError.message("Kein iCloud-Konto verfügbar. In den Einstellungen bei iCloud anmelden.")
        }
    }

    private static func describe(_ error: Error) -> String {
        if let ck = error as? CKError {
            switch ck.code {
            case .networkUnavailable, .networkFailure: return "Keine Internetverbindung."
            case .notAuthenticated: return "Kein iCloud-Konto verfügbar. In den Einstellungen bei iCloud anmelden."
            case .zoneNotFound, .userDeletedZone: return "Die geteilte Zone gibt es nicht mehr – das Teilen wurde beendet."
            case .quotaExceeded: return "Der iCloud-Speicher ist voll."
            default: return ck.localizedDescription
            }
        }
        return error.localizedDescription
    }
}
