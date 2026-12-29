#if targetEnvironment(simulator)
import Foundation

/// Simulator-only hardware adapter. The app, storage, PIN, recovery and navigation
/// remain the normal implementation. Device binaries contain no virtual key store.
enum SimulatorHardware {
    private struct Keys: Codable { var records: [Data] = []; var selected: UUID? }

    static func directory() throws -> URL {
        let url = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
            appropriateFor: nil, create: true).appendingPathComponent("LatchSimulatorHardware", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true, attributes: [.protectionKey: FileProtectionType.complete])
        var protected = url
        var values = URLResourceValues(); values.isExcludedFromBackup = true
        try protected.setResourceValues(values)
        return url
    }

    private static func load() throws -> Keys {
        let url = try directory().appendingPathComponent("keys.json")
        guard FileManager.default.fileExists(atPath: url.path) else { return Keys() }
        return try JSONDecoder().decode(Keys.self, from: Data(contentsOf: url))
    }
    private static func save(_ keys: Keys) throws {
        try JSONEncoder().encode(keys).write(to: directory().appendingPathComponent("keys.json"), options: [.atomic, .completeFileProtection])
    }
    static func writeKey(_ key: TagKey) throws {
        var keys = try load()
        if !keys.records.contains(key.encoded) { keys.records.append(key.encoded) }
        keys.selected = key.id
        try save(keys)
    }
    static func readSelectedKey() throws -> TagKey {
        let keys = try load()
        for record in keys.records {
            let key = try TagKey(encoded: record)
            if key.id == keys.selected { return key }
        }
        throw LatchError.message("Pair a Simulator key first, or select an existing one in Settings.")
    }
    static func select(_ id: UUID) throws {
        var keys = try load()
        guard try keys.records.contains(where: { try TagKey(encoded: $0).id == id }) else { throw LatchError.invalidCredentials }
        keys.selected = id; try save(keys)
    }
    static var selectedID: UUID? { try? load().selected }
}

struct SimulatorAttemptCounterStorage: AttemptCounterStorage {
    func load(_ id: UUID) throws -> Data? {
        let url = try SimulatorHardware.directory().appendingPathComponent("attempts-\(id).json")
        return FileManager.default.fileExists(atPath: url.path) ? try Data(contentsOf: url) : nil
    }
    func save(_ data: Data, for id: UUID) throws {
        try data.write(to: SimulatorHardware.directory().appendingPathComponent("attempts-\(id).json"), options: [.atomic, .completeFileProtection])
    }
}
#endif
