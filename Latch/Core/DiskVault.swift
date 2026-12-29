import Foundation
import CryptoKit

/// The repository stores ciphertext only, outside Documents and outside automatic device backups.
/// Calls are serialized by VaultStore on the main actor.
final class DiskVault {
    static let maximumItemBytes = 20 * 1_024 * 1_024
    static let maximumVaultBytes = 50 * 1_024 * 1_024
    let root: URL
    private let files: FileManager
    private let encoder: JSONEncoder = {
        let value = JSONEncoder()
        value.outputFormatting = [.sortedKeys]
        return value
    }()

    init(root: URL? = nil, files: FileManager = .default) throws {
        self.files = files
        if let root = root { self.root = root } else {
            self.root = try files.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                      appropriateFor: nil, create: true).appendingPathComponent("LatchVault", isDirectory: true)
        }
    }

    var exists: Bool { files.fileExists(atPath: root.path) }
    private var headerURL: URL { root.appendingPathComponent("header.json") }
    private var catalogURL: URL { root.appendingPathComponent("catalog.sealed") }
    private func objectURL(_ id: UUID) -> URL {
        root.appendingPathComponent("objects", isDirectory: true).appendingPathComponent(id.uuidString + ".sealed")
    }

    func header() throws -> VaultHeader {
        let data = try Data(contentsOf: headerURL)
        guard data.count <= 100_000 else { throw LatchError.invalidArchive }
        let header = try JSONDecoder().decode(VaultHeader.self, from: data)
        try header.validate()
        return header
    }

    func create(tag: TagKey, pin: String, recoveryCode: String) throws -> SymmetricKey {
        guard !exists else { throw LatchError.message("A vault already exists on this iPhone.") }
        try VaultCrypto.validatePIN(pin)
        let master = SymmetricKey(size: .bits256)
        let id = UUID()
        let salt = try VaultCrypto.randomBytes(32)
        let envelope = try VaultCrypto.wrap(master: master, tag: tag, pin: pin, vaultID: id, name: "Primary key")
        let recovery = try VaultCrypto.seal(master.withUnsafeBytes { Data($0) },
            key: VaultCrypto.recoveryKey(code: recoveryCode, salt: salt), context: "latch.recovery.v1.\(id)")
        let header = VaultHeader(version: 1, id: id, keys: [envelope], recoverySalt: salt, recoveryEnvelope: recovery)
        let catalog = VaultCatalog(version: 1, vaultID: id, items: [])
        let snapshot = VaultSnapshot(version: 1, createdAt: Date(), header: header,
            catalog: try VaultCrypto.seal(encoder.encode(catalog), key: master, context: "latch.catalog.v1.\(id)"), objects: [:])
        try restore(snapshot)
        return master
    }

    func loadCatalog(key: SymmetricKey) throws -> VaultCatalog {
        let header = try self.header()
        let clear = try VaultCrypto.open(Data(contentsOf: catalogURL), key: key, context: "latch.catalog.v1.\(header.id)")
        let catalog = try JSONDecoder().decode(VaultCatalog.self, from: clear)
        guard catalog.version == 1, catalog.vaultID == header.id, catalog.items.count <= 1_000,
              Set(catalog.items.map(\.id)).count == catalog.items.count,
              catalog.items.allSatisfy({ (0...Self.maximumItemBytes).contains($0.byteCount) &&
                  $0.name.count <= 240 && $0.contentType.count <= 160 && files.fileExists(atPath: objectURL($0.id).path) }),
              catalog.items.reduce(0, { $0 + $1.byteCount }) <= Self.maximumVaultBytes else {
            throw LatchError.invalidArchive
        }
        return catalog
    }

    private func saveCatalog(_ catalog: VaultCatalog, key: SymmetricKey) throws {
        let sealed = try VaultCrypto.seal(encoder.encode(catalog), key: key, context: "latch.catalog.v1.\(catalog.vaultID)")
        try write(sealed, to: catalogURL)
    }

    func add(data: Data, name: String, kind: ItemKind, contentType: String, key: SymmetricKey) throws -> VaultItem {
        guard data.count <= Self.maximumItemBytes else { throw LatchError.message("For this first build, each item can be up to 20 MB.") }
        var catalog = try loadCatalog(key: key)
        guard catalog.items.count < 1_000,
              catalog.items.reduce(0, { $0 + $1.byteCount }) + data.count <= Self.maximumVaultBytes else {
            throw LatchError.message("This first build supports up to 50 MB and 1,000 items per vault.")
        }
        let now = Date()
        let item = VaultItem(id: UUID(), kind: kind, name: String(name.prefix(240)), contentType: String(contentType.prefix(160)),
                             createdAt: now, modifiedAt: now, byteCount: data.count)
        let sealed = try VaultCrypto.seal(data, key: key, context: "latch.item.v1.\(catalog.vaultID).\(item.id)")
        try write(sealed, to: objectURL(item.id))
        do {
            catalog.items.insert(item, at: 0)
            try saveCatalog(catalog, key: key)
        } catch {
            try? files.removeItem(at: objectURL(item.id))
            throw error
        }
        return item
    }

    func read(_ item: VaultItem, key: SymmetricKey) throws -> Data {
        let catalog = try loadCatalog(key: key)
        guard catalog.items.contains(where: { $0.id == item.id }) else { throw LatchError.message("This item is no longer in your vault.") }
        return try VaultCrypto.open(Data(contentsOf: objectURL(item.id)), key: key,
                                    context: "latch.item.v1.\(catalog.vaultID).\(item.id)")
    }

    func delete(_ item: VaultItem, key: SymmetricKey) throws {
        var catalog = try loadCatalog(key: key)
        catalog.items.removeAll { $0.id == item.id }
        try saveCatalog(catalog, key: key)
        // A crash here leaves an encrypted orphan, never a broken catalog.
        try? files.removeItem(at: objectURL(item.id))
    }

    func addKey(_ tag: TagKey, pin: String, master: SymmetricKey) throws {
        var header = try self.header()
        guard !header.keys.contains(where: { $0.id == tag.id }) else { throw LatchError.message("This key is already paired.") }
        let envelope = try VaultCrypto.wrap(master: master, tag: tag, pin: pin, vaultID: header.id,
                                           name: "Backup key \(header.keys.count)")
        header.keys.append(envelope)
        try header.validate()
        try write(encoder.encode(header), to: headerURL)
    }

    /// Re-encrypts the current vault with a new random key. Old backups remain old backups;
    /// an old tag cannot be used with the new header to access new data.
    func replaceLostKey(code: String, newTag: TagKey, pin: String) throws -> SymmetricKey {
        let oldHeader = try header()
        let oldMaster = try VaultCrypto.recover(header: oldHeader, code: code)
        let oldCatalog = try loadCatalog(key: oldMaster)
        let master = SymmetricKey(size: .bits256)
        let id = UUID()
        let salt = try VaultCrypto.randomBytes(32)
        let envelope = try VaultCrypto.wrap(master: master, tag: newTag, pin: pin, vaultID: id, name: "Replacement key")
        let recovery = try VaultCrypto.seal(master.withUnsafeBytes { Data($0) },
            key: VaultCrypto.recoveryKey(code: code, salt: salt), context: "latch.recovery.v1.\(id)")
        let newHeader = VaultHeader(version: 1, id: id, keys: [envelope], recoverySalt: salt, recoveryEnvelope: recovery)
        var objects: [String: Data] = [:]
        for item in oldCatalog.items {
            let clear = try VaultCrypto.open(Data(contentsOf: objectURL(item.id)), key: oldMaster,
                                            context: "latch.item.v1.\(oldHeader.id).\(item.id)")
            objects[item.id.uuidString] = try VaultCrypto.seal(clear, key: master, context: "latch.item.v1.\(id).\(item.id)")
        }
        let catalog = VaultCatalog(version: 1, vaultID: id, items: oldCatalog.items)
        let snapshot = VaultSnapshot(version: 1, createdAt: Date(), header: newHeader,
            catalog: try VaultCrypto.seal(encoder.encode(catalog), key: master, context: "latch.catalog.v1.\(id)"), objects: objects)
        let staging = root.deletingLastPathComponent().appendingPathComponent("LatchReplacement-\(UUID())", isDirectory: true)
        defer { try? files.removeItem(at: staging) }
        try DiskVault(root: staging, files: files).restore(snapshot)
        _ = try files.replaceItemAt(root, withItemAt: staging, backupItemName: nil, options: [])
        return master
    }

    func snapshot() throws -> VaultSnapshot {
        var objects: [String: Data] = [:]
        for url in try files.contentsOfDirectory(at: root.appendingPathComponent("objects"), includingPropertiesForKeys: nil) {
            let name = url.deletingPathExtension().lastPathComponent
            guard url.pathExtension == "sealed", let id = UUID(uuidString: name), id.uuidString == name else { continue }
            objects[name] = try Data(contentsOf: url)
        }
        let snapshot = VaultSnapshot(version: 1, createdAt: Date(), header: try header(),
                                     catalog: try Data(contentsOf: catalogURL), objects: objects)
        try snapshot.validate()
        return snapshot
    }

    /// Restores only to an empty location. The staging directory is atomically installed last.
    func restore(_ snapshot: VaultSnapshot) throws {
        guard !exists else { throw LatchError.message("A vault already exists here. Restore on a new installation to keep it safe.") }
        try snapshot.validate()
        let staging = root.deletingLastPathComponent().appendingPathComponent("LatchRestore-\(UUID())", isDirectory: true)
        defer { try? files.removeItem(at: staging) }
        try makeDirectory(staging)
        try makeDirectory(staging.appendingPathComponent("objects", isDirectory: true))
        try write(encoder.encode(snapshot.header), to: staging.appendingPathComponent("header.json"))
        try write(snapshot.catalog, to: staging.appendingPathComponent("catalog.sealed"))
        for (name, data) in snapshot.objects {
            guard let id = UUID(uuidString: name), id.uuidString == name else { throw LatchError.invalidArchive }
            try write(data, to: staging.appendingPathComponent("objects").appendingPathComponent(id.uuidString + ".sealed"))
        }
        try files.moveItem(at: staging, to: root)
        try excludeFromBackup(root)
    }

    func fingerprint() throws -> String {
        let bytes = try Data(contentsOf: headerURL) + Data(contentsOf: catalogURL)
        return SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
    }

    private func makeDirectory(_ url: URL) throws {
        try files.createDirectory(at: url, withIntermediateDirectories: true,
                                  attributes: [.protectionKey: FileProtectionType.complete])
        try excludeFromBackup(url)
    }

    private func write(_ data: Data, to url: URL) throws {
        try data.write(to: url, options: [.atomic, .completeFileProtection])
        try excludeFromBackup(url)
    }

    private func excludeFromBackup(_ url: URL) throws {
        var url = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try url.setResourceValues(values)
    }
}
