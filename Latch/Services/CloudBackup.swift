import Foundation
import CloudKit

struct CloudSnapshot: Identifiable {
    let id: CKRecord.ID
    let createdAt: Date
    let byteCount: Int64
}

actor CloudBackup {
    private func container() throws -> CKContainer {
        guard let id = Bundle.main.object(forInfoDictionaryKey: "LatchCloudContainerIdentifier") as? String,
              id.hasPrefix("iCloud."), !id.contains("yourcompany") else {
            throw LatchError.message("iCloud backup isn't configured for this build. Your local vault still works.")
        }
        return CKContainer(identifier: id)
    }

    private func database() async throws -> CKDatabase {
        let container = try container()
        guard try await container.accountStatus() == .available else {
            throw LatchError.message("Sign into iCloud in iPhone Settings to use cloud backup.")
        }
        return container.privateCloudDatabase
    }

    func upload(_ snapshot: VaultSnapshot) async throws {
        try snapshot.validate()
        let database = try await database()
        let data = try JSONEncoder().encode(snapshot)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("latch-backup-\(UUID()).json")
        defer { try? FileManager.default.removeItem(at: url) }
        try data.write(to: url, options: [.atomic, .completeFileProtection])
        let record = CKRecord(recordType: "LatchSnapshot", recordID: CKRecord.ID(recordName: UUID().uuidString))
        record["createdAt"] = snapshot.createdAt as NSDate
        record["byteCount"] = NSNumber(value: data.count)
        record["payload"] = CKAsset(fileURL: url)
        // Append a new version. Never replace the only good backup or mirror local deletions.
        _ = try await database.save(record)
    }

    func list() async throws -> [CloudSnapshot] {
        let database = try await database()
        let query = CKQuery(recordType: "LatchSnapshot", predicate: NSPredicate(value: true))
        query.sortDescriptors = [NSSortDescriptor(key: "createdAt", ascending: false)]
        let (results, _) = try await database.records(matching: query, desiredKeys: ["createdAt", "byteCount"], resultsLimit: 20)
        return try results.map { id, result in
            let record = try result.get()
            guard let date = record["createdAt"] as? Date else { throw LatchError.invalidArchive }
            return CloudSnapshot(id: id, createdAt: date, byteCount: (record["byteCount"] as? NSNumber)?.int64Value ?? 0)
        }.sorted { $0.createdAt > $1.createdAt }
    }

    func download(_ id: CKRecord.ID) async throws -> VaultSnapshot {
        let database = try await database()
        let record = try await database.record(for: id)
        guard let asset = record["payload"] as? CKAsset, let url = asset.fileURL else { throw LatchError.invalidArchive }
        let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? Int.max
        guard size <= 80 * 1_024 * 1_024 else { throw LatchError.invalidArchive }
        let snapshot = try JSONDecoder().decode(VaultSnapshot.self, from: Data(contentsOf: url))
        try snapshot.validate()
        return snapshot
    }
}
