import Foundation
import CryptoKit
import Security
import CommonCrypto

/// Uses Apple's cryptographic implementations. This is not a custom cipher.
enum VaultCrypto {
    static let pinRounds: UInt32 = 600_000

    static func randomBytes(_ count: Int) throws -> Data {
        var data = Data(count: count)
        let result = data.withUnsafeMutableBytes { bytes in
            SecRandomCopyBytes(kSecRandomDefault, count, bytes.baseAddress!)
        }
        guard result == errSecSuccess else { throw LatchError.message("Couldn't generate a secure key. Please try again.") }
        return data
    }

    static func validatePIN(_ pin: String) throws {
        guard (6...64).contains(pin.utf8.count), pin.utf8.allSatisfy({ (48...57).contains($0) }) else {
            throw LatchError.message("Choose a PIN with 6–64 digits.")
        }
    }

    static func seal(_ data: Data, key: SymmetricKey, context: String) throws -> Data {
        guard let combined = try AES.GCM.seal(data, using: key, authenticating: Data(context.utf8)).combined else {
            throw LatchError.message("Couldn't encrypt this item.")
        }
        return combined
    }

    static func open(_ data: Data, key: SymmetricKey, context: String) throws -> Data {
        try AES.GCM.open(AES.GCM.SealedBox(combined: data), using: key, authenticating: Data(context.utf8))
    }

    static func pinKey(tag: TagKey, pin: String, salt: Data, rounds: UInt32) throws -> SymmetricKey {
        try validatePIN(pin)
        guard salt.count == 32, tag.secret.count == 32, rounds == pinRounds else { throw LatchError.invalidArchive }
        // Both factors are required. This derived key only wraps the random vault key.
        var password = tag.secret + Data([0]) + Data(pin.utf8)
        defer { password.resetBytes(in: 0..<password.count) }
        var output = Data(count: 32)
        let status = password.withUnsafeBytes { passwordBytes in
            salt.withUnsafeBytes { saltBytes in
                output.withUnsafeMutableBytes { outputBytes in
                    CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2),
                        passwordBytes.baseAddress!.assumingMemoryBound(to: Int8.self), password.count,
                        saltBytes.baseAddress!.assumingMemoryBound(to: UInt8.self), salt.count,
                        CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), rounds,
                        outputBytes.baseAddress!.assumingMemoryBound(to: UInt8.self), 32)
                }
            }
        }
        guard status == kCCSuccess else { throw LatchError.message("Couldn't prepare the vault key.") }
        defer { output.resetBytes(in: 0..<output.count) }
        return SymmetricKey(data: output)
    }

    static func wrap(master: SymmetricKey, tag: TagKey, pin: String, vaultID: UUID, name: String) throws -> KeyEnvelope {
        let salt = try randomBytes(32)
        let wrappingKey = try pinKey(tag: tag, pin: pin, salt: salt, rounds: pinRounds)
        let sealed = try seal(master.withUnsafeBytes { Data($0) }, key: wrappingKey,
                              context: "latch.key.v1.\(vaultID).\(tag.id)")
        return KeyEnvelope(id: tag.id, name: String(name.prefix(80)), salt: salt, rounds: pinRounds, sealedKey: sealed)
    }

    static func unlock(header: VaultHeader, tag: TagKey, pin: String) throws -> SymmetricKey {
        try header.validate()
        guard let envelope = header.keys.first(where: { $0.id == tag.id }) else { throw LatchError.invalidCredentials }
        let key = try pinKey(tag: tag, pin: pin, salt: envelope.salt, rounds: envelope.rounds)
        do {
            let bytes = try open(envelope.sealedKey, key: key, context: "latch.key.v1.\(header.id).\(tag.id)")
            guard bytes.count == 32 else { throw LatchError.invalidCredentials }
            return SymmetricKey(data: bytes)
        } catch { throw LatchError.invalidCredentials }
    }

    static func recoveryCode() throws -> String {
        let text = try randomBytes(32).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        return stride(from: 0, to: text.count, by: 5).map { offset in
            String(text.dropFirst(offset).prefix(5))
        }.joined(separator: " ")
    }

    static func recoveryKey(code: String, salt: Data) throws -> SymmetricKey {
        let compact = code.filter { !$0.isWhitespace }
        guard compact.count == 43, salt.count == 32,
              compact.utf8.allSatisfy({ (65...90).contains($0) || (97...122).contains($0) ||
                  (48...57).contains($0) || $0 == 45 || $0 == 95 }),
              let raw = Data(base64Encoded: compact.replacingOccurrences(of: "-", with: "+")
                .replacingOccurrences(of: "_", with: "/") + "="), raw.count == 32 else {
            throw LatchError.message("Check the recovery key, including uppercase and lowercase letters.")
        }
        return HKDF<SHA256>.deriveKey(inputKeyMaterial: SymmetricKey(data: raw), salt: salt,
                                      info: Data("latch.recovery.v1".utf8), outputByteCount: 32)
    }

    static func recover(header: VaultHeader, code: String) throws -> SymmetricKey {
        try header.validate()
        do {
            let bytes = try open(header.recoveryEnvelope, key: recoveryKey(code: code, salt: header.recoverySalt),
                                 context: "latch.recovery.v1.\(header.id)")
            guard bytes.count == 32 else { throw LatchError.invalidCredentials }
            return SymmetricKey(data: bytes)
        } catch { throw LatchError.invalidCredentials }
    }
}
