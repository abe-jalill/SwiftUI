import Foundation
@testable import Latch

/// Test-only storage. Never compiled into the app target.
final class MemoryAttemptCounterStorage: AttemptCounterStorage {
    private var counters: [UUID: Data] = [:]
    func load(_ id: UUID) throws -> Data? { counters[id] }
    func save(_ data: Data, for id: UUID) throws { counters[id] = data }
}

struct UnavailableAttemptCounterStorage: AttemptCounterStorage {
    func load(_ id: UUID) throws -> Data? { throw CocoaError(.fileReadNoPermission) }
    func save(_ data: Data, for id: UUID) throws { throw CocoaError(.fileWriteNoPermission) }
}
