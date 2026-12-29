import Foundation
import Security

/// A local retry delay, not a claim of tamper-proof or cloud-wide rate limiting.
struct AttemptLimiter {
    private struct State: Codable { var failures = 0; var nextAttempt = Date.distantPast }
    private let service = "app.latch.attempts"

    func check(_ vaultID: UUID, now: Date = Date()) throws {
        let state = try load(vaultID)
        let delay = state.nextAttempt.timeIntervalSince(now)
        if delay > 0 { throw LatchError.message("Try again in \(Int(ceil(delay))) seconds.") }
    }

    func failed(_ vaultID: UUID, now: Date = Date()) throws {
        var state = try load(vaultID)
        state.failures = min(state.failures + 1, 20)
        if state.failures >= 5 {
            state.nextAttempt = now.addingTimeInterval(min(900, 30 * pow(2, Double(state.failures - 5))))
        }
        try save(state, vaultID)
    }

    func reset(_ vaultID: UUID) throws { try save(State(), vaultID) }

    private func query(_ id: UUID) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
         kSecAttrAccount as String: id.uuidString]
    }

    private func load(_ id: UUID) throws -> State {
        var query = query(id)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return State() }
        guard status == errSecSuccess, let data = result as? Data,
              let state = try? JSONDecoder().decode(State.self, from: data) else {
            throw LatchError.message("Unlock the iPhone before trying again. The retry counter couldn't be read.")
        }
        return state
    }

    private func save(_ state: State, _ id: UUID) throws {
        let data = try JSONEncoder().encode(state)
        let attributes: [String: Any] = [kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
        let query = query(id)
        var status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(query.merging(attributes, uniquingKeysWith: { _, new in new }) as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw LatchError.message("Couldn't save the retry counter. Please try again.") }
    }
}
