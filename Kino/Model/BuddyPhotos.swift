import Foundation
import CloudKit
import CryptoKit
import SwiftData

/// Titelbilder der Säle in der geteilten iCloud-Zone: je Foto ein eigener Eintrag, damit nur
/// geänderte Fotos übertragen werden. Ein Foto des Buddys füllt nur die Lücke, solange hier kein
/// eigenes vorhanden ist.
enum BuddyPhotos {
    static let recordType = "SaalFoto"
    /// Alle Felder außer dem Foto selbst; das wird nur bei Bedarf geladen.
    static let listKeys = ["besitzer", "kino", "stadt", "saal", "version"]
    private static let photoKey = "foto"

    /// Lädt neue und geänderte eigene Titelbilder hoch und entfernt Einträge zu gelöschten.
    static func upload(from context: ModelContext, me: String, listed: [CKRecord], zoneID: CKRecordZone.ID, database: CKDatabase) async throws {
        let prefix = "foto-\(me)-"
        var versions: [CKRecord.ID: String] = [:]
        for record in listed where record.recordID.recordName.hasPrefix(prefix) {
            versions[record.recordID] = record["version"] as? String ?? ""
        }

        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("SaalFotos-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        var current = Set<CKRecord.ID>()
        var changed: [CKRecord] = []
        for cinema in try context.fetch(FetchDescriptor<Cinema>()) {
            for hall in cinema.halls {
                guard let data = hall.photoData else { continue }
                let key = hash(Data([cinema.name, cinema.city, hall.name].map(BuddyExchange.fold).joined(separator: "|").utf8))
                let id = CKRecord.ID(recordName: prefix + key, zoneID: zoneID)
                let version = hash(data)
                guard current.insert(id).inserted, versions[id] != version else { continue }
                let file = folder.appendingPathComponent("\(key).jpg")
                try data.write(to: file)
                let record = CKRecord(recordType: recordType, recordID: id)
                record["besitzer"] = me as CKRecordValue
                record["kino"] = cinema.name as CKRecordValue
                record["stadt"] = cinema.city as CKRecordValue
                record["saal"] = hall.name as CKRecordValue
                record["version"] = version as CKRecordValue
                record[photoKey] = CKAsset(fileURL: file)
                changed.append(record)
            }
        }
        let obsolete = versions.keys.filter { !current.contains($0) }
        guard !changed.isEmpty || !obsolete.isEmpty else { return }
        let result = try await database.modifyRecords(saving: changed, deleting: obsolete, savePolicy: .allKeys)
        for saved in result.saveResults.values { _ = try saved.get() }
    }

    /// Holt Titelbilder des Buddys für Säle ohne eigenes Foto und entfernt solche, die es dort nicht mehr gibt.
    static func download(into context: ModelContext, me: String, listed: [CKRecord], database: CKDatabase) async throws {
        let theirs = listed.filter { ($0["besitzer"] as? String).map { $0 != me } ?? false }
        var cinemas = try context.fetch(FetchDescriptor<Cinema>())
        var offered = Set<PersistentIdentifier>()
        var wanted: [CKRecord.ID] = []
        for record in theirs {
            guard let hall = hall(for: record, in: cinemas), offered.insert(hall.persistentModelID).inserted else { continue }
            if hall.photoData == nil, hall.buddyPhotoVersion != record["version"] as? String { wanted.append(record.recordID) }
        }
        for hall in cinemas.flatMap(\.halls) where hall.buddyPhotoData != nil && !offered.contains(hall.persistentModelID) {
            hall.clearBuddyPhoto()
        }
        if !wanted.isEmpty {
            let loaded = try await database.records(for: wanted)
            // Während des Ladens kann ein Saal gelöscht worden sein, daher neu zuordnen.
            cinemas = try context.fetch(FetchDescriptor<Cinema>())
            for case .success(let record) in loaded.values {
                guard let hall = hall(for: record, in: cinemas),
                      let url = (record[photoKey] as? CKAsset)?.fileURL, let data = try? Data(contentsOf: url) else { continue }
                hall.buddyPhotoData = data
                hall.buddyPhotoVersion = record["version"] as? String ?? ""
            }
        }
        try context.save()
    }

    /// Gleiche Zuordnung wie beim Einlesen des Kino-Pakets.
    private static func hall(for record: CKRecord, in cinemas: [Cinema]) -> Hall? {
        guard let cinemaName = record["kino"] as? String, let hallName = record["saal"] as? String else { return nil }
        let cinema = cinemas.first { BuddyExchange.matches($0, name: cinemaName, city: record["stadt"] as? String ?? "") }
        return cinema?.halls.first { BuddyExchange.fold($0.name) == BuddyExchange.fold(hallName) } ?? cinema?.onlyHall
    }

    private static func hash(_ data: Data) -> String {
        SHA256.hash(data: data).prefix(16).map { String(format: "%02x", $0) }.joined()
    }
}

extension Hall {
    /// Eigenes Titelbild, sonst das des Buddys.
    var coverPhoto: Data? { photoData ?? buddyPhotoData }
    var coverIsFromBuddy: Bool { photoData == nil && buddyPhotoData != nil }

    func clearBuddyPhoto() {
        buddyPhotoData = nil
        buddyPhotoVersion = ""
    }
}
