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
        let catalog = VaultCatalog(version: 2, vaultID: id, items: [])
        let snapshot = VaultSnapshot(version: 1, createdAt: Date(), header: header,
            catalog: try VaultCrypto.seal(encoder.encode(catalog), key: master, context: "latch.catalog.v1.\(id)"), objects: [:])
        try restore(snapshot)
        return master
    }

    func loadCatalog(key: SymmetricKey) throws -> VaultCatalog {
        let header = try self.header()
        let clear = try VaultCrypto.open(Data(contentsOf: catalogURL), key: key, context: "latch.catalog.v1.\(header.id)")
        let catalog = try JSONDecoder().decode(VaultCatalog.self, from: clear)
        try catalog.validateOrganization()
        guard catalog.vaultID == header.id,
              catalog.items.allSatisfy({ files.fileExists(atPath: objectURL($0.blobID ?? $0.id).path) }) else {
            throw LatchError.invalidArchive
        }
        return catalog
    }

    private func saveCatalog(_ catalog: VaultCatalog, key: SymmetricKey) throws {
        var catalog = catalog
        catalog.version = 2
        try catalog.validateOrganization()
        let sealed = try VaultCrypto.seal(encoder.encode(catalog), key: key, context: "latch.catalog.v1.\(catalog.vaultID)")
        try write(sealed, to: catalogURL)
    }

    func add(data: Data, name: String, kind: ItemKind, contentType: String, key: SymmetricKey, folderID: UUID? = nil) throws -> VaultItem {
        guard data.count <= Self.maximumItemBytes else { throw LatchError.message("For this first build, each item can be up to 20 MB.") }
        var catalog = try loadCatalog(key: key)
        try catalog.requireDestination(folderID)
        guard catalog.items.count < 1_000,
              catalog.items.reduce(0, { $0 + $1.byteCount }) + data.count <= Self.maximumVaultBytes else {
            throw LatchError.message("This first build supports up to 50 MB and 1,000 items per vault.")
        }
        let now = Date()
        let cleanName = try VaultNames.cleaned(String(name.prefix(240)))
        let available = VaultNames.available(cleanName, among: catalog.items.filter { $0.folderID == folderID && $0.trashedAt == nil }.map(\.name), file: kind != .note)
        let item = VaultItem(id: UUID(), kind: kind, name: available, contentType: String(contentType.prefix(160)),
                             createdAt: now, modifiedAt: now, byteCount: data.count, folderID: folderID)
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
        guard let stored = catalog.items.first(where: { $0.id == item.id }) else { throw LatchError.message("This item is no longer in your vault.") }
        return try VaultCrypto.open(Data(contentsOf: objectURL(stored.blobID ?? stored.id)), key: key,
                                    context: "latch.item.v1.\(catalog.vaultID).\(item.id)")
    }

    func delete(_ item: VaultItem, key: SymmetricKey) throws {
        var catalog = try loadCatalog(key: key)
        let stored = catalog.items.first { $0.id == item.id }
        catalog.items.removeAll { $0.id == item.id }
        try saveCatalog(catalog, key: key)
        // A crash here leaves an encrypted orphan, never a broken catalog.
        if let stored = stored { try? files.removeItem(at: objectURL(stored.blobID ?? stored.id)) }
    }

    @discardableResult
    func createFolder(name: String, parentID: UUID?, key: SymmetricKey) throws -> VaultFolder {
        var catalog = try loadCatalog(key: key)
        try catalog.requireDestination(parentID)
        guard catalog.folderDepth(parentID) < 32 else { throw LatchError.message("Folders can be nested up to 32 levels deep.") }
        guard catalog.folders.count < 500 else { throw LatchError.message("This vault supports up to 500 folders, including Trash.") }
        let name = try VaultNames.cleaned(name, folder: true)
        guard !catalog.folders.contains(where: { $0.parentID == parentID && $0.trashedAt == nil && $0.name.lowercased() == name.lowercased() }) else {
            throw LatchError.message("A folder with that name already exists here.")
        }
        let now = Date()
        let folder = VaultFolder(id: UUID(), name: name, parentID: parentID, createdAt: now, modifiedAt: now)
        catalog.folders.append(folder)
        try saveCatalog(catalog, key: key)
        return folder
    }

    func rename(_ id: UUID, to name: String, key: SymmetricKey) throws {
        var catalog = try loadCatalog(key: key)
        if let index = catalog.items.firstIndex(where: { $0.id == id && $0.trashedAt == nil }) {
            let clean = try VaultNames.cleaned(name)
            let siblings = catalog.items.filter { $0.id != id && $0.folderID == catalog.items[index].folderID && $0.trashedAt == nil }.map(\.name)
            guard !siblings.contains(where: { $0.lowercased() == clean.lowercased() }) else { throw LatchError.message("An item with that name already exists here.") }
            catalog.items[index].name = clean
            catalog.items[index].modifiedAt = Date()
        } else if let index = catalog.folders.firstIndex(where: { $0.id == id && $0.trashedAt == nil }) {
            let clean = try VaultNames.cleaned(name, folder: true)
            let siblings = catalog.folders.filter { $0.id != id && $0.parentID == catalog.folders[index].parentID && $0.trashedAt == nil }.map(\.name)
            guard !siblings.contains(where: { $0.lowercased() == clean.lowercased() }) else { throw LatchError.message("A folder with that name already exists here.") }
            catalog.folders[index].name = clean
            catalog.folders[index].modifiedAt = Date()
        } else { throw LatchError.message("This item is no longer available.") }
        try saveCatalog(catalog, key: key)
    }

    func move(_ ids: Set<UUID>, to destination: UUID?, key: SymmetricKey) throws {
        var catalog = try loadCatalog(key: key)
        try catalog.requireDestination(destination)
        try requireSelection(ids, in: catalog, trashed: false)
        let roots = catalog.selectedRoots(ids)
        for folder in catalog.folders where roots.contains(folder.id) {
            if let destination = destination, catalog.folderIDs(below: folder.id).contains(destination) {
                throw LatchError.message("A folder can't be moved into itself or one of its subfolders.")
            }
            let branch = catalog.folderIDs(below: folder.id)
            let branchDepth = branch.map { catalog.folderDepth($0) - catalog.folderDepth(folder.parentID) }.max() ?? 1
            guard catalog.folderDepth(destination) + branchDepth <= 32 else { throw LatchError.message("This move would exceed 32 folder levels.") }
        }
        var folderNames = catalog.folders.filter { $0.parentID == destination && $0.trashedAt == nil && !roots.contains($0.id) }.map(\.name)
        var itemNames = catalog.items.filter { $0.folderID == destination && $0.trashedAt == nil && !roots.contains($0.id) }.map(\.name)
        for index in catalog.folders.indices where roots.contains(catalog.folders[index].id) {
            let name = VaultNames.available(catalog.folders[index].name, among: folderNames, file: false, limit: 80)
            catalog.folders[index].name = name; folderNames.append(name)
            catalog.folders[index].parentID = destination; catalog.folders[index].modifiedAt = Date()
        }
        for index in catalog.items.indices where roots.contains(catalog.items[index].id) {
            let name = VaultNames.available(catalog.items[index].name, among: itemNames, file: catalog.items[index].kind != .note)
            catalog.items[index].name = name; itemNames.append(name)
            catalog.items[index].folderID = destination; catalog.items[index].modifiedAt = Date()
        }
        try saveCatalog(catalog, key: key)
    }

    func setStarred(_ ids: Set<UUID>, value: Bool, key: SymmetricKey) throws {
        var catalog = try loadCatalog(key: key)
        try requireSelection(ids, in: catalog, trashed: false)
        for index in catalog.items.indices where ids.contains(catalog.items[index].id) { catalog.items[index].isStarred = value }
        for index in catalog.folders.indices where ids.contains(catalog.folders[index].id) { catalog.folders[index].isStarred = value }
        try saveCatalog(catalog, key: key)
    }

    @discardableResult
    func duplicate(_ id: UUID, key: SymmetricKey) throws -> VaultItem {
        let catalog = try loadCatalog(key: key)
        guard let source = catalog.items.first(where: { $0.id == id && $0.trashedAt == nil }) else { throw LatchError.message("Choose an available file to duplicate.") }
        return try add(data: read(source, key: key), name: source.name, kind: source.kind,
                       contentType: source.contentType, key: key, folderID: source.folderID)
    }

    /// The new encrypted blob is installed before the catalog atomically points at it.
    func updateNote(_ id: UUID, title: String, text: String, key: SymmetricKey) throws {
        var catalog = try loadCatalog(key: key)
        guard let index = catalog.items.firstIndex(where: { $0.id == id && $0.kind == .note && $0.trashedAt == nil }) else { throw LatchError.message("This note is no longer available.") }
        let data = Data(text.utf8)
        let original = catalog.items[index]
        guard data.count <= Self.maximumItemBytes,
              catalog.items.reduce(0, { $0 + $1.byteCount }) - original.byteCount + data.count <= Self.maximumVaultBytes else {
            throw LatchError.message("The edited note exceeds the item or vault storage limit.")
        }
        let clean = try VaultNames.cleaned(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Untitled note" : title)
        let name = VaultNames.available(clean, among: catalog.items.filter { $0.id != id && $0.folderID == original.folderID && $0.trashedAt == nil }.map(\.name), file: false)
        let blobID = UUID()
        try write(VaultCrypto.seal(data, key: key, context: "latch.item.v1.\(catalog.vaultID).\(id)"), to: objectURL(blobID))
        do {
            catalog.items[index].blobID = blobID
            catalog.items[index].name = name; catalog.items[index].byteCount = data.count
            catalog.items[index].modifiedAt = Date()
            try saveCatalog(catalog, key: key)
        } catch { try? files.removeItem(at: objectURL(blobID)); throw error }
        try? files.removeItem(at: objectURL(original.blobID ?? original.id))
    }

    func trash(_ ids: Set<UUID>, key: SymmetricKey) throws {
        var catalog = try loadCatalog(key: key)
        try requireSelection(ids, in: catalog, trashed: false)
        let roots = catalog.selectedRoots(ids)
        let now = Date()
        for root in roots {
            let descendants = catalog.folders.contains(where: { $0.id == root }) ? catalog.folderIDs(below: root) : []
            for index in catalog.folders.indices where descendants.contains(catalog.folders[index].id) && catalog.folders[index].trashedAt == nil {
                catalog.folders[index].trashedAt = now; catalog.folders[index].trashRootID = root
            }
            for index in catalog.items.indices where catalog.items[index].trashedAt == nil &&
                (catalog.items[index].id == root || catalog.items[index].folderID.map({ descendants.contains($0) }) == true) {
                catalog.items[index].trashedAt = now; catalog.items[index].trashRootID = root
            }
        }
        try saveCatalog(catalog, key: key)
    }

    func restoreFromTrash(_ ids: Set<UUID>, key: SymmetricKey) throws {
        var catalog = try loadCatalog(key: key)
        try requireSelection(ids, in: catalog, trashed: true)
        let restoredFolders = Set(catalog.folders.filter { ids.contains($0.id) || $0.trashRootID.map({ ids.contains($0) }) == true }.map(\.id))
        let restoredItems = Set(catalog.items.filter { ids.contains($0.id) || $0.trashRootID.map({ ids.contains($0) }) == true }.map(\.id))
        for index in catalog.folders.indices where restoredFolders.contains(catalog.folders[index].id) {
            catalog.folders[index].trashedAt = nil; catalog.folders[index].trashRootID = nil
        }
        let activeFolderIDs = Set(catalog.folders.filter { $0.trashedAt == nil }.map(\.id))
        for index in catalog.folders.indices where restoredFolders.contains(catalog.folders[index].id) {
            if let parent = catalog.folders[index].parentID, !activeFolderIDs.contains(parent) { catalog.folders[index].parentID = nil }
            let folder = catalog.folders[index]
            let names = catalog.folders.filter { $0.id != folder.id && $0.parentID == folder.parentID && $0.trashedAt == nil }.map(\.name)
            catalog.folders[index].name = VaultNames.available(folder.name, among: names, file: false, limit: 80)
        }
        for index in catalog.items.indices where restoredItems.contains(catalog.items[index].id) {
            catalog.items[index].trashedAt = nil; catalog.items[index].trashRootID = nil
            if let parent = catalog.items[index].folderID, !activeFolderIDs.contains(parent) { catalog.items[index].folderID = nil }
            let item = catalog.items[index]
            let names = catalog.items.filter { $0.id != item.id && $0.folderID == item.folderID && $0.trashedAt == nil }.map(\.name)
            catalog.items[index].name = VaultNames.available(item.name, among: names, file: item.kind != .note)
        }
        try saveCatalog(catalog, key: key)
    }

    func permanentlyDelete(_ ids: Set<UUID>, key: SymmetricKey) throws {
        var catalog = try loadCatalog(key: key)
        try requireSelection(ids, in: catalog, trashed: true)
        var folderIDs = Set<UUID>()
        for folder in catalog.folders where ids.contains(folder.id) { folderIDs.formUnion(catalog.folderIDs(below: folder.id)) }
        let removed = catalog.items.filter { ids.contains($0.id) || $0.folderID.map({ folderIDs.contains($0) }) == true }
        guard removed.allSatisfy({ $0.trashedAt != nil }), catalog.folders.filter({ folderIDs.contains($0.id) }).allSatisfy({ $0.trashedAt != nil }) else { throw LatchError.invalidArchive }
        let removedIDs = Set(removed.map(\.id))
        catalog.items.removeAll { removedIDs.contains($0.id) }
        catalog.folders.removeAll { folderIDs.contains($0.id) }
        try saveCatalog(catalog, key: key)
        for item in removed { try? files.removeItem(at: objectURL(item.blobID ?? item.id)) }
    }

    private func requireSelection(_ ids: Set<UUID>, in catalog: VaultCatalog, trashed: Bool) throws {
        let available = Set(catalog.items.filter { ($0.trashedAt != nil) == trashed }.map(\.id) + catalog.folders.filter { ($0.trashedAt != nil) == trashed }.map(\.id))
        guard !ids.isEmpty, ids.isSubset(of: available) else { throw LatchError.message("The selection changed. Refresh the folder and try again.") }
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
            let clear = try VaultCrypto.open(Data(contentsOf: objectURL(item.blobID ?? item.id)), key: oldMaster,
                                            context: "latch.item.v1.\(oldHeader.id).\(item.id)")
            objects[(item.blobID ?? item.id).uuidString] = try VaultCrypto.seal(clear, key: master, context: "latch.item.v1.\(id).\(item.id)")
        }
        let catalog = VaultCatalog(version: 2, vaultID: id, items: oldCatalog.items, folders: oldCatalog.folders)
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
        // Apply fallible metadata before committing. Throwing after a catalog commit
        // could make a caller remove a blob that the catalog already references.
        let pending = url.deletingLastPathComponent().appendingPathComponent(".\(UUID()).pending")
        defer { try? files.removeItem(at: pending) }
        try data.write(to: pending, options: [.completeFileProtection])
        try excludeFromBackup(pending)
        if files.fileExists(atPath: url.path) {
            _ = try files.replaceItemAt(url, withItemAt: pending, backupItemName: nil, options: [.usingNewMetadataOnly])
        } else { try files.moveItem(at: pending, to: url) }
    }

    private func excludeFromBackup(_ url: URL) throws {
        var url = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try url.setResourceValues(values)
    }
}
