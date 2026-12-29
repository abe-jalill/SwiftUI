import SwiftUI
import CryptoKit
import Combine
import UniformTypeIdentifiers

@MainActor
final class VaultStore: ObservableObject {
    @Published private(set) var header: VaultHeader?
    @Published private(set) var items: [VaultItem] = []
    @Published private(set) var folders: [VaultFolder] = []
    @Published private(set) var sessionID: UUID?
    @Published private(set) var isBusy = false
    @Published private(set) var isBackingUp = false
    @Published private(set) var isImporting = false
    @Published private(set) var obscured = false
    @Published private(set) var startupError: String?
    @Published var errorMessage: String?
    @Published var backupMessage: String?
    @Published var preferences: VaultPreferences {
        didSet { preferences.save() }
    }

    private var disk: DiskVault?
    private let reader = NFCKeyReader()
    let cloud = CloudBackup()
    private let limiter = AttemptLimiter()
    private var master: SymmetricKey?
    private var backgroundedAt: TimeInterval?
    private var lastActivity = ProcessInfo.processInfo.systemUptime
    private var lastAuthorization: TimeInterval?
    private var pendingSetupTag: TagKey?
    private var operationEpoch = UUID()
    private var lockTask: Task<Void, Never>?
    private var backupTask: Task<Void, Never>?

    var isUnlocked: Bool { master != nil }
    var hasVault: Bool { header != nil }
    var usedBytes: Int { items.reduce(0) { $0 + $1.byteCount } }
    var keyCount: Int { header?.keys.count ?? 0 }
    var colorScheme: ColorScheme? {
        switch preferences.appearance { case "dark": return .dark; case "light": return .light; default: return nil }
    }

    init() {
        preferences = VaultPreferences.load()
        #if LATCH_UI_PREVIEW && targetEnvironment(simulator)
        preferences.cloudBackup = false
        preferences.lockDelay = 0
        preferences.idleDelay = 900
        do {
            let preview = try UIPreviewSupport.makeVault()
            disk = preview.disk
            try setUnlocked(preview.key)
        } catch {
            startupError = "The sample vault couldn't be prepared: \(error.localizedDescription)"
        }
        #else
        do {
            let disk = try DiskVault()
            self.disk = disk
            if disk.exists { header = try disk.header() }
        } catch {
            disk = nil
            startupError = "Your vault couldn't be read. No files have been overwritten. \(error.localizedDescription)"
        }
        #endif
    }

    private func repository() throws -> DiskVault {
        guard let disk = disk, startupError == nil else { throw LatchError.message("The local vault isn't available.") }
        return disk
    }

    func createVault(pin: String, code: String) async throws {
        guard !isBusy else { throw LatchError.message("Wait for the current operation to finish.") }
        isBusy = true
        defer { isBusy = false }
        try VaultCrypto.validatePIN(pin)
        let disk = try repository()
        guard !disk.exists else { throw LatchError.message("A vault already exists here.") }
        let tag: TagKey
        if let pending = pendingSetupTag { tag = pending } else {
            tag = try TagKey.generate()
            pendingSetupTag = tag
        }
        let epoch = operationEpoch
        try await reader.write(tag)
        guard epoch == operationEpoch, backgroundedAt == nil else { throw LatchError.locked }
        let key = try disk.create(tag: tag, pin: pin, recoveryCode: code)
        pendingSetupTag = nil
        try setUnlocked(key)
        changed()
    }

    func unlock(pin: String) async throws {
        guard !isBusy else { throw LatchError.message("Wait for the current operation to finish.") }
        isBusy = true
        defer { isBusy = false }
        let epoch = operationEpoch
        let key = try await credentials(pin: pin)
        guard epoch == operationEpoch, backgroundedAt == nil else { throw LatchError.locked }
        try setUnlocked(key)
    }

    /// Fresh authentication for adding keys or exporting. Does not persist the PIN or tag secret.
    func authorize(pin: String) async throws {
        guard !isBusy else { throw LatchError.message("Wait for the current operation to finish.") }
        isBusy = true
        defer { isBusy = false }
        let expectedSession = sessionID
        let epoch = operationEpoch
        _ = try await credentials(pin: pin)
        guard let expectedSession = expectedSession, expectedSession == sessionID, isUnlocked,
              epoch == operationEpoch, backgroundedAt == nil else { throw LatchError.locked }
        lastAuthorization = ProcessInfo.processInfo.systemUptime
        activity()
    }

    private func credentials(pin: String) async throws -> SymmetricKey {
        try VaultCrypto.validatePIN(pin)
        let header = try repository().header()
        #if !LATCH_UI_PREVIEW || !targetEnvironment(simulator)
        try limiter.check(header.id)
        #endif
        let tag = try await reader.read()
        guard header.keys.contains(where: { $0.id == tag.id }) else { throw LatchError.invalidCredentials }
        do {
            let key = try await Task.detached(priority: .userInitiated) {
                try VaultCrypto.unlock(header: header, tag: tag, pin: pin)
            }.value
            #if !LATCH_UI_PREVIEW || !targetEnvironment(simulator)
            try limiter.reset(header.id)
            #endif
            return key
        } catch {
            #if !LATCH_UI_PREVIEW || !targetEnvironment(simulator)
            try limiter.failed(header.id)
            #endif
            throw error
        }
    }

    private func setUnlocked(_ key: SymmetricKey) throws {
        let disk = try repository()
        // Validate the authenticated catalog before exposing an unlocked UI.
        let catalog = try disk.loadCatalog(key: key)
        header = try disk.header()
        master = key
        items = catalog.items
        folders = catalog.folders
        sessionID = UUID()
        backgroundedAt = nil
        lastAuthorization = nil
        activity()
    }

    func lock() {
        operationEpoch = UUID()
        master = nil
        isImporting = false
        items.removeAll()
        folders.removeAll()
        sessionID = nil
        lastAuthorization = nil
        lockTask?.cancel()
        reader.cancel()
    }

    func activity() { lastActivity = ProcessInfo.processInfo.systemUptime }

    func checkIdle() {
        guard isUnlocked, !isBusy, !isImporting, backgroundedAt == nil else { return }
        if LockPolicy.needsLock(elapsed: ProcessInfo.processInfo.systemUptime - lastActivity, grace: preferences.idleDelay) { lock() }
    }

    func sceneChanged(_ phase: ScenePhase) {
        switch phase {
        case .inactive: obscured = true
        case .background:
            obscured = true
            operationEpoch = UUID()
            reader.cancel()
            let now = ProcessInfo.processInfo.systemUptime
            if backgroundedAt == nil { backgroundedAt = now }
            if preferences.lockDelay == 0 { lock(); return }
            lockTask?.cancel()
            lockTask = Task { [weak self] in
                guard let self = self else { return }
                try? await Task.sleep(nanoseconds: UInt64(self.preferences.lockDelay * 1_000_000_000))
                guard !Task.isCancelled, self.backgroundedAt != nil else { return }
                self.lock()
            }
        case .active:
            lockTask?.cancel()
            if let left = backgroundedAt,
               LockPolicy.needsLock(elapsed: ProcessInfo.processInfo.systemUptime - left, grace: preferences.lockDelay) { lock() }
            backgroundedAt = nil
            obscured = false
            activity()
        @unknown default: lock(); obscured = true
        }
    }

    func addNote(title: String, text: String, folderID: UUID? = nil) throws {
        guard let master = master else { throw LatchError.locked }
        _ = try repository().add(data: Data(text.utf8), name: title.isEmpty ? "Untitled note" : title,
                                 kind: .note, contentType: UTType.plainText.identifier, key: master, folderID: folderID)
        try reload()
        changed()
    }

    @discardableResult
    func addData(_ data: Data, name: String, kind: ItemKind, contentType: String, expectedSession: UUID?, folderID: UUID? = nil) throws -> VaultItem {
        guard let master = master, let expectedSession = expectedSession, sessionID == expectedSession else { throw LatchError.locked }
        let item = try repository().add(data: data, name: name, kind: kind, contentType: contentType, key: master, folderID: folderID)
        try reload()
        changed()
        return item
    }

    func importFile(_ url: URL, expectedSession: UUID?, folderID: UUID? = nil) throws {
        let payload = try VaultImport.readFile(url)
        try addData(payload.data, name: payload.name, kind: payload.kind, contentType: payload.contentType,
                    expectedSession: expectedSession, folderID: folderID)
    }

    func contents(_ item: VaultItem) throws -> Data {
        guard let master = master else { throw LatchError.locked }
        activity()
        return try repository().read(item, key: master)
    }

    func delete(_ item: VaultItem) throws {
        try trash([item.id])
    }

    @discardableResult
    func createFolder(name: String, parentID: UUID?) throws -> VaultFolder {
        guard let master = master else { throw LatchError.locked }
        let folder = try repository().createFolder(name: name, parentID: parentID, key: master)
        try reload(); changed()
        return folder
    }

    func rename(_ id: UUID, to name: String) throws { try mutate { try $0.rename(id, to: name, key: $1) } }
    func move(_ ids: Set<UUID>, to destination: UUID?) throws { try mutate { try $0.move(ids, to: destination, key: $1) } }
    func setStarred(_ ids: Set<UUID>, value: Bool) throws { try mutate { try $0.setStarred(ids, value: value, key: $1) } }
    func duplicate(_ id: UUID) throws { try mutate { _ = try $0.duplicate(id, key: $1) } }
    func trash(_ ids: Set<UUID>) throws { try mutate { try $0.trash(ids, key: $1) } }
    func restoreFromTrash(_ ids: Set<UUID>) throws { try mutate { try $0.restoreFromTrash(ids, key: $1) } }
    func permanentlyDelete(_ ids: Set<UUID>) throws { try mutate { try $0.permanentlyDelete(ids, key: $1) } }

    func updateNote(_ id: UUID, title: String, text: String, expectedSession: UUID?) throws {
        guard let expectedSession = expectedSession, expectedSession == sessionID else { throw LatchError.locked }
        try mutate { try $0.updateNote(id, title: title, text: text, key: $1) }
    }

    func beginImport(expectedSession: UUID?) throws {
        guard let expectedSession = expectedSession, expectedSession == sessionID, isUnlocked, !isImporting else { throw LatchError.locked }
        isImporting = true
        activity()
    }

    func endImport(expectedSession: UUID?) {
        if let expectedSession = expectedSession, expectedSession == sessionID { isImporting = false; activity() }
    }

    private func mutate(_ action: (DiskVault, SymmetricKey) throws -> Void) throws {
        guard let master = master else { throw LatchError.locked }
        try action(repository(), master)
        try reload(); changed()
    }

    func folderPath(_ id: UUID?) -> String {
        var names = [String]()
        var next = id
        var seen = Set<UUID>()
        while let current = next, seen.insert(current).inserted, let folder = folders.first(where: { $0.id == current }) {
            names.insert(folder.name, at: 0); next = folder.parentID
        }
        return (["Vault"] + names).joined(separator: " / ")
    }

    func descendantFolderIDs(_ id: UUID) -> Set<UUID> {
        VaultCatalog(version: 2, vaultID: header?.id ?? UUID(), items: items, folders: folders).folderIDs(below: id)
    }

    func addBackupTag(pin: String) async throws {
        guard !isBusy else { throw LatchError.message("Wait for the current operation to finish.") }
        guard keyCount < 16 else { throw LatchError.message("This vault already has the maximum of 16 keys.") }
        try requireRecentAuthorization()
        guard let master = master else { throw LatchError.locked }
        let expected = sessionID
        let epoch = operationEpoch
        isBusy = true
        defer { isBusy = false; lastAuthorization = nil }
        let tag = try TagKey.generate()
        try await reader.write(tag)
        guard expected == sessionID, isUnlocked, epoch == operationEpoch, backgroundedAt == nil else { throw LatchError.locked }
        try repository().addKey(tag, pin: pin, master: master)
        header = try repository().header()
        changed()
    }

    func recoverAndReplace(code: String, pin: String) async throws {
        guard !isBusy else { throw LatchError.message("Wait for the current operation to finish.") }
        isBusy = true
        defer { isBusy = false }
        try VaultCrypto.validatePIN(pin)
        let disk = try repository()
        let header = try disk.header()
        #if !LATCH_UI_PREVIEW || !targetEnvironment(simulator)
        try limiter.check(header.id)
        #endif
        do { _ = try disk.loadCatalog(key: VaultCrypto.recover(header: header, code: code)) }
        catch {
            #if !LATCH_UI_PREVIEW || !targetEnvironment(simulator)
            try limiter.failed(header.id)
            #endif
            throw error
        }
        let tag = try TagKey.generate()
        let epoch = operationEpoch
        try await reader.write(tag)
        guard epoch == operationEpoch, backgroundedAt == nil else { throw LatchError.locked }
        let key = try disk.replaceLostKey(code: code, newTag: tag, pin: pin)
        try setUnlocked(key)
        changed()
    }

    func requireRecentAuthorization() throws {
        guard isUnlocked, let last = lastAuthorization,
              ProcessInfo.processInfo.systemUptime - last < 60 else {
            throw LatchError.message("Verify your PIN and tag again before continuing.")
        }
    }

    private func reload() throws {
        guard let master = master else { throw LatchError.locked }
        let catalog = try repository().loadCatalog(key: master)
        items = catalog.items
        folders = catalog.folders
        activity()
    }

    func setCloudBackup(_ enabled: Bool) {
        preferences.cloudBackup = enabled
        backupTask?.cancel()
        if enabled { scheduleBackup() }
        else { backupMessage = nil }
    }

    private func changed() {
        backupMessage = preferences.cloudBackup ? "Changes are waiting for backup." : nil
        scheduleBackup()
    }

    private func scheduleBackup() {
        guard preferences.cloudBackup else { return }
        backupTask?.cancel()
        backupTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            guard !Task.isCancelled, let self = self else { return }
            await self.backupNow()
        }
    }

    func backupNow() async {
        guard preferences.cloudBackup, hasVault, !isBackingUp else { return }
        isBackingUp = true
        defer { isBackingUp = false }
        do {
            let disk = try repository()
            let fingerprint = try disk.fingerprint()
            if fingerprint == preferences.backupFingerprint {
                backupMessage = "Your latest changes are backed up."
                return
            }
            let snapshot = try disk.snapshot()
            try Task.checkCancellation()
            try await cloud.upload(snapshot)
            preferences.lastBackup = Date()
            preferences.backupFingerprint = fingerprint
            backupMessage = "Your latest changes are backed up."
            if try disk.fingerprint() != fingerprint { scheduleBackup() }
        } catch is CancellationError {
            backupMessage = "Backup paused. Your files are safe on this iPhone."
        } catch {
            backupMessage = "Backup hasn't completed: \(error.localizedDescription)"
        }
    }

    func restore(_ snapshot: CloudSnapshot) async throws {
        guard !isBusy else { throw LatchError.message("Wait for the current operation to finish.") }
        isBusy = true
        defer { isBusy = false }
        let disk = try repository()
        guard !disk.exists else { throw LatchError.message("Restore is available before creating a local vault.") }
        let archive = try await cloud.download(snapshot.id)
        try disk.restore(archive)
        header = try disk.header()
        preferences.lastBackup = snapshot.createdAt
        preferences.backupFingerprint = try disk.fingerprint()
        // Restoring doesn't silently opt the user into new uploads.
        lock()
    }
}
