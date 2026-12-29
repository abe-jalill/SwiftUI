import Foundation

enum LatchError: LocalizedError {
    case message(String)
    case invalidCredentials
    case invalidArchive
    case locked

    var errorDescription: String? {
        switch self {
        case .message(let text): return text
        case .invalidCredentials: return "The key or PIN didn't match. Please try again."
        case .invalidArchive: return "This backup is incomplete or isn't a supported Latch backup. Your existing vault hasn't been changed."
        case .locked: return "Unlock your vault to continue."
        }
    }
}

struct KeyEnvelope: Codable, Identifiable {
    let id: UUID
    let name: String
    let salt: Data
    let rounds: UInt32
    let sealedKey: Data
}

struct VaultHeader: Codable {
    let version: Int
    let id: UUID
    var keys: [KeyEnvelope]
    let recoverySalt: Data
    let recoveryEnvelope: Data

    func validate() throws {
        guard version == 1, !keys.isEmpty, keys.count <= 16,
              Set(keys.map(\.id)).count == keys.count,
              recoverySalt.count == 32, recoveryEnvelope.count == 60,
              keys.allSatisfy({ $0.salt.count == 32 && $0.sealedKey.count == 60 &&
                  $0.rounds == VaultCrypto.pinRounds && $0.name.count <= 80 }) else {
            throw LatchError.invalidArchive
        }
    }
}

enum ItemKind: String, Codable, CaseIterable, Hashable, Sendable {
    case photo, note, file
    var title: String { switch self { case .photo: return "Photos"; case .note: return "Notes"; case .file: return "Files" } }
    var symbol: String { switch self { case .photo: return "photo"; case .note: return "text.alignleft"; case .file: return "doc" } }
}

struct VaultItem: Codable, Identifiable {
    let id: UUID
    let kind: ItemKind
    var name: String
    let contentType: String
    let createdAt: Date
    var modifiedAt: Date
    var byteCount: Int
    var folderID: UUID? = nil
    var isStarred = false
    var trashedAt: Date? = nil
    var trashRootID: UUID? = nil
    // New blobs let note edits commit atomically without changing the item's identity.
    var blobID: UUID? = nil
}

struct VaultCatalog: Codable {
    var version: Int
    let vaultID: UUID
    var items: [VaultItem]
    var folders: [VaultFolder] = []
}

struct VaultFolder: Codable, Identifiable, Hashable {
    let id: UUID
    var name: String
    var parentID: UUID?
    let createdAt: Date
    var modifiedAt: Date
    var isStarred = false
    var trashedAt: Date? = nil
    var trashRootID: UUID? = nil
}

// Version-one vaults predate folders, stars, Trash, and copy-on-write note edits.
extension VaultItem {
    private enum CodingKeys: String, CodingKey {
        case id, kind, name, contentType, createdAt, modifiedAt, byteCount
        case folderID, isStarred, trashedAt, trashRootID, blobID
    }
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(id: try values.decode(UUID.self, forKey: .id), kind: try values.decode(ItemKind.self, forKey: .kind),
            name: try values.decode(String.self, forKey: .name), contentType: try values.decode(String.self, forKey: .contentType),
            createdAt: try values.decode(Date.self, forKey: .createdAt), modifiedAt: try values.decode(Date.self, forKey: .modifiedAt),
            byteCount: try values.decode(Int.self, forKey: .byteCount), folderID: try values.decodeIfPresent(UUID.self, forKey: .folderID),
            isStarred: try values.decodeIfPresent(Bool.self, forKey: .isStarred) ?? false,
            trashedAt: try values.decodeIfPresent(Date.self, forKey: .trashedAt), trashRootID: try values.decodeIfPresent(UUID.self, forKey: .trashRootID),
            blobID: try values.decodeIfPresent(UUID.self, forKey: .blobID))
    }
}

extension VaultCatalog {
    private enum CodingKeys: String, CodingKey { case version, vaultID, items, folders }
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(version: try values.decode(Int.self, forKey: .version), vaultID: try values.decode(UUID.self, forKey: .vaultID),
            items: try values.decode([VaultItem].self, forKey: .items),
            folders: try values.decodeIfPresent([VaultFolder].self, forKey: .folders) ?? [])
    }
}

/// Only ciphertext and wrapped keys are included. Item names live in the sealed catalog.
struct VaultSnapshot: Codable {
    let version: Int
    let createdAt: Date
    let header: VaultHeader
    let catalog: Data
    let objects: [String: Data]

    func validate() throws {
        try header.validate()
        guard version == 1, catalog.count >= 28, catalog.count <= 2_000_000,
              objects.count <= 1_000,
              objects.allSatisfy({ UUID(uuidString: $0.key) != nil && $0.value.count >= 28 &&
                  $0.value.count <= DiskVault.maximumItemBytes + 28 }),
              objects.values.reduce(0, { $0 + $1.count }) <= DiskVault.maximumVaultBytes + 28_000 else {
            throw LatchError.invalidArchive
        }
    }
}

struct TagKey: Equatable {
    let id: UUID
    let secret: Data
    static let mimeType = "application/x-latch-key"

    static func generate() throws -> TagKey { TagKey(id: UUID(), secret: try VaultCrypto.randomBytes(32)) }

    var encoded: Data { Data(("LATCH1" + id.uuidString).utf8) + secret }

    init(id: UUID, secret: Data) { self.id = id; self.secret = secret }

    init(encoded: Data) throws {
        guard encoded.count == 74, encoded.prefix(6) == Data("LATCH1".utf8),
              let text = String(data: encoded.dropFirst(6).prefix(36), encoding: .utf8),
              let id = UUID(uuidString: text) else {
            throw LatchError.message("This isn't a Latch key. Scan a key paired with your vault.")
        }
        self.id = id
        self.secret = Data(encoded.suffix(32))
    }
}

enum AppAppearance: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }
    var label: String { switch self { case .system: return "System"; case .light: return "White"; case .dark: return "Black" } }
}

struct VaultPreferences: Codable {
    var appearance = "system"
    var lockDelay: Double = 0
    var idleDelay: Double = 60
    var cloudBackup = false
    var lastBackup: Date?
    var backupFingerprint: String?

    static func load(from defaults: UserDefaults = .standard) -> VaultPreferences {
        guard let data = defaults.data(forKey: "latch.preferences"),
              var value = try? JSONDecoder().decode(Self.self, from: data) else { return Self() }
        if !value.lockDelay.isFinite || !(0...3_600).contains(value.lockDelay) { value.lockDelay = 0 }
        if !value.idleDelay.isFinite || !(15...3_600).contains(value.idleDelay) { value.idleDelay = 60 }
        return value
    }

    func save(to defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) { defaults.set(data, forKey: "latch.preferences") }
    }
}

enum LockPolicy {
    static func needsLock(elapsed: TimeInterval, grace: TimeInterval) -> Bool {
        !elapsed.isFinite || !grace.isFinite || elapsed < 0 || grace < 0 || elapsed >= grace
    }
}
