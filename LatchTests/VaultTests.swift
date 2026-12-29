import XCTest
import CryptoKit
@testable import Latch

final class VaultTests: XCTestCase {
    private var folder: URL!
    private var disk: DiskVault!
    private let pin = "724916"

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("LatchTests-\(UUID())", isDirectory: true)
        disk = try DiskVault(root: folder.appendingPathComponent("vault"))
    }

    override func tearDownWithError() throws {
        disk = nil
        if FileManager.default.fileExists(atPath: folder.path) { try FileManager.default.removeItem(at: folder) }
    }

    func testTagWireFormatFitsSmallTagsAndRoundTrips() throws {
        let tag = try TagKey.generate()
        XCTAssertEqual(tag.encoded.count, 74)
        XCTAssertEqual(try TagKey(encoded: tag.encoded), tag)
        XCTAssertThrowsError(try TagKey(encoded: Data(repeating: 0, count: 74)))
        XCTAssertThrowsError(try TagKey(encoded: tag.encoded + Data([0])))
    }

    func testPINRequiresASCIIAndAtLeastSixDigits() throws {
        XCTAssertNoThrow(try VaultCrypto.validatePIN(pin))
        for invalid in ["12345", "１２３４５６", "abcdef", "123 456", "", String(repeating: "1", count: 65)] {
            XCTAssertThrowsError(try VaultCrypto.validatePIN(invalid))
        }
    }

    func testPBKDF2MatchesIndependentPythonReference() throws {
        // Generated with Python hashlib.pbkdf2_hmac, including the binary factor and separator.
        let tag = TagKey(id: UUID(), secret: Data((0..<32).map(UInt8.init)))
        let key = try VaultCrypto.pinKey(tag: tag, pin: pin, salt: Data((32..<64).map(UInt8.init)), rounds: 600_000)
        XCTAssertEqual(key.withUnsafeBytes { Data($0) }, hex("1964a243529b89022afa38cff3c58a9a378f3bf7d8e612eb40460ff815a32338"))
    }

    func testGCMOpensIndependentCombinedFormatFixture() throws {
        // Python cryptography AESGCM: nonce || ciphertext || tag, with authenticated context.
        let combined = hex("000102030405060708090a0b3770bf6da491a73bef38e3eec2c6e2f48d0fa7f3541567a5baaa6e1459")
        let key = SymmetricKey(data: Data((0..<32).map(UInt8.init)))
        XCTAssertEqual(try VaultCrypto.open(combined, key: key, context: "latch.test.v1"), Data("private bytes".utf8))
    }

    func testAttemptLimiterRoundTripsCounterAndResets() throws {
        let storage = MemoryAttemptCounterStorage()
        let limiter = AttemptLimiter(storage: storage)
        let id = UUID()
        let now = Date()
        for _ in 0..<5 { try limiter.failed(id, now: now) }
        // A recreated limiter must observe the previously persisted counter.
        let recreated = AttemptLimiter(storage: storage)
        XCTAssertThrowsError(try recreated.check(id, now: now))
        XCTAssertNoThrow(try recreated.check(id, now: now.addingTimeInterval(31)))
        try recreated.reset(id)
        XCTAssertNoThrow(try limiter.check(id, now: now))
    }

    func testAttemptLimiterFailsClosedWhenStorageIsUnavailable() {
        let limiter = AttemptLimiter(storage: UnavailableAttemptCounterStorage())
        let id = UUID()
        XCTAssertThrowsError(try limiter.check(id))
        XCTAssertThrowsError(try limiter.failed(id))
        XCTAssertThrowsError(try limiter.reset(id))
    }

    private func hex(_ value: String) -> Data {
        let chars = Array(value)
        return Data(stride(from: 0, to: chars.count, by: 2).map { UInt8(String(chars[$0...($0 + 1)]), radix: 16)! })
    }

    func testVaultRoundTripAndMetadataAreEncryptedOnDisk() throws {
        let tag = try TagKey.generate()
        let code = try VaultCrypto.recoveryCode()
        let key = try disk.create(tag: tag, pin: pin, recoveryCode: code)
        let secretName = "PRIVATE-TEST-NAME-8D131"
        let secretText = Data("PRIVATE-TEST-CONTENT-F008B".utf8)
        let item = try disk.add(data: secretText, name: secretName, kind: .note, contentType: "public.plain-text", key: key)
        XCTAssertEqual(try disk.read(item, key: key), secretText)
        let reopened = try DiskVault(root: disk.root)
        let newKey = try VaultCrypto.unlock(header: reopened.header(), tag: tag, pin: pin)
        XCTAssertEqual(try reopened.loadCatalog(key: newKey).items.first?.name, secretName)
        let snapshot = try JSONEncoder().encode(disk.snapshot())
        XCTAssertNil(snapshot.range(of: Data(secretName.utf8)))
        XCTAssertNil(snapshot.range(of: secretText))
        for url in FileManager.default.enumerator(at: disk.root, includingPropertiesForKeys: [.isRegularFileKey])!.allObjects as! [URL] {
            if (try url.resourceValues(forKeys: [.isRegularFileKey])).isRegularFile == true {
                let bytes = try Data(contentsOf: url)
                XCTAssertNil(bytes.range(of: Data(secretName.utf8)))
                XCTAssertNil(bytes.range(of: secretText))
            }
        }
    }

    func testWrongPINAndWrongTagCannotOpenVaultKey() throws {
        let tag = try TagKey.generate()
        _ = try disk.create(tag: tag, pin: pin, recoveryCode: VaultCrypto.recoveryCode())
        let header = try disk.header()
        XCTAssertThrowsError(try VaultCrypto.unlock(header: header, tag: tag, pin: "000000"))
        XCTAssertThrowsError(try VaultCrypto.unlock(header: header, tag: TagKey.generate(), pin: pin))
    }

    func testRecoveryRoundTripAndCaseSensitivity() throws {
        let code = try VaultCrypto.recoveryCode()
        let key = try disk.create(tag: TagKey.generate(), pin: pin, recoveryCode: code)
        let recovered = try VaultCrypto.recover(header: disk.header(), code: "\n" + code + "\n")
        XCTAssertEqual(key.withUnsafeBytes { Data($0) }, recovered.withUnsafeBytes { Data($0) })
        let chars = Array(code)
        let index = try XCTUnwrap(chars.firstIndex(where: { $0.isLetter }))
        var changed = chars
        let letter = String(chars[index])
        changed[index] = Character(letter == letter.uppercased() ? letter.lowercased() : letter.uppercased())
        XCTAssertThrowsError(try VaultCrypto.recover(header: disk.header(), code: String(changed)))
    }

    func testAuthenticatedEncryptionRejectsTamperingAndWrongContext() throws {
        let key = SymmetricKey(size: .bits256)
        let original = try VaultCrypto.seal(Data("test".utf8), key: key, context: "item-A")
        var altered = original
        altered[altered.count - 1] ^= 1
        XCTAssertThrowsError(try VaultCrypto.open(altered, key: key, context: "item-A"))
        XCTAssertThrowsError(try VaultCrypto.open(original, key: key, context: "item-B"))
    }

    func testIndependentBackupKeyAndSnapshotRestore() throws {
        let primary = try TagKey.generate()
        let key = try disk.create(tag: primary, pin: pin, recoveryCode: VaultCrypto.recoveryCode())
        let item = try disk.add(data: Data("keep this".utf8), name: "Note", kind: .note, contentType: "public.plain-text", key: key)
        let secondary = try TagKey.generate()
        try disk.addKey(secondary, pin: pin, master: key)
        let archive = try disk.snapshot()
        let restored = try DiskVault(root: folder.appendingPathComponent("restored"))
        try restored.restore(archive)
        let recovered = try VaultCrypto.unlock(header: restored.header(), tag: secondary, pin: pin)
        XCTAssertEqual(try restored.read(item, key: recovered), Data("keep this".utf8))
        XCTAssertThrowsError(try restored.restore(archive))
        XCTAssertEqual(try restored.read(item, key: recovered), Data("keep this".utf8))
    }

    func testReplacementRotatesEncryptionAndKeepsRecoveryWorking() throws {
        let oldTag = try TagKey.generate()
        let code = try VaultCrypto.recoveryCode()
        let oldKey = try disk.create(tag: oldTag, pin: pin, recoveryCode: code)
        let item = try disk.add(data: Data("keep".utf8), name: "Note", kind: .note, contentType: "public.plain-text", key: oldKey)
        let oldSnapshot = try disk.snapshot()
        let newTag = try TagKey.generate()
        let key = try disk.replaceLostKey(code: code, newTag: newTag, pin: "917462")
        XCTAssertEqual(try disk.read(item, key: key), Data("keep".utf8))
        XCTAssertThrowsError(try disk.read(item, key: oldKey))
        XCTAssertThrowsError(try VaultCrypto.unlock(header: disk.header(), tag: oldTag, pin: pin))
        XCTAssertNoThrow(try VaultCrypto.unlock(header: disk.header(), tag: newTag, pin: "917462"))
        XCTAssertNoThrow(try disk.loadCatalog(key: VaultCrypto.recover(header: disk.header(), code: code)))
        XCTAssertNotEqual(oldSnapshot.catalog, try disk.snapshot().catalog)
    }

    func testSnapshotRejectsPathTraversalAndUnsupportedFormats() throws {
        _ = try disk.create(tag: TagKey.generate(), pin: pin, recoveryCode: VaultCrypto.recoveryCode())
        let original = try disk.snapshot()
        let archive = VaultSnapshot(version: 1, createdAt: Date(), header: original.header, catalog: original.catalog,
                                    objects: ["../outside": Data(repeating: 0, count: 40)])
        let target = try DiskVault(root: folder.appendingPathComponent("untrusted"))
        XCTAssertThrowsError(try target.restore(archive))
        XCTAssertFalse(target.exists)
        let invalidHeader = VaultHeader(version: 999, id: UUID(), keys: original.header.keys,
                                        recoverySalt: original.header.recoverySalt, recoveryEnvelope: original.header.recoveryEnvelope)
        XCTAssertThrowsError(try invalidHeader.validate())
    }

    func testDeleteRemovesCatalogEntryAndNewBackupDoesNotContainItem() throws {
        let key = try disk.create(tag: TagKey.generate(), pin: pin, recoveryCode: VaultCrypto.recoveryCode())
        let item = try disk.add(data: Data("text".utf8), name: "Note", kind: .note, contentType: "public.plain-text", key: key)
        try disk.delete(item, key: key)
        XCTAssertTrue(try disk.loadCatalog(key: key).items.isEmpty)
        XCTAssertNil(try disk.snapshot().objects[item.id.uuidString])
        XCTAssertThrowsError(try disk.read(item, key: key))
    }

    func testGracePeriodAtBoundariesAndClockDiscontinuity() {
        XCTAssertTrue(LockPolicy.needsLock(elapsed: 0, grace: 0))
        XCTAssertFalse(LockPolicy.needsLock(elapsed: 4.999, grace: 5))
        XCTAssertTrue(LockPolicy.needsLock(elapsed: 5, grace: 5))
        XCTAssertTrue(LockPolicy.needsLock(elapsed: -1, grace: 5))
        XCTAssertTrue(LockPolicy.needsLock(elapsed: .nan, grace: 5))
        XCTAssertTrue(LockPolicy.needsLock(elapsed: 1, grace: .infinity))
    }

    func testInvalidPreferencesFallBackToSafeDurations() throws {
        let suite = "LatchTests-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        var preferences = VaultPreferences()
        preferences.lockDelay = -50
        preferences.idleDelay = 0
        preferences.save(to: defaults)
        let loaded = VaultPreferences.load(from: defaults)
        XCTAssertEqual(loaded.lockDelay, 0)
        XCTAssertEqual(loaded.idleDelay, 60)
    }
}
