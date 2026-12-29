import XCTest
import CryptoKit
@testable import Latch

final class OrganizationTests: XCTestCase {
    private var root: URL!
    private var disk: DiskVault!
    private var key: SymmetricKey!
    private var tag: TagKey!
    private var recovery: String!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("LatchOrganization-\(UUID())")
        disk = try DiskVault(root: root.appendingPathComponent("vault"))
        tag = try TagKey.generate(); recovery = try VaultCrypto.recoveryCode()
        key = try disk.create(tag: tag, pin: "724916", recoveryCode: recovery)
    }
    override func tearDownWithError() throws {
        if let root = root, FileManager.default.fileExists(atPath: root.path) { try FileManager.default.removeItem(at: root) }
    }
    private func folder(_ name: String, parent: UUID? = nil) throws -> VaultFolder {
        try disk.createFolder(name: name, parentID: parent, key: key)
    }
    private func item(_ name: String = "document.txt", parent: UUID? = nil, text: String = "Private content", kind: ItemKind = .file) throws -> VaultItem {
        try disk.add(data: Data(text.utf8), name: name, kind: kind, contentType: "public.plain-text", key: key, folderID: parent)
    }

    func testVersionOneCatalogMigratesWithoutLosingLegacyNamesOrBytes() throws {
        let original = try item()
        let header = try disk.header()
        let encoded = try JSONEncoder().encode(original)
        var legacy = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        for field in ["folderID", "isStarred", "trashedAt", "trashRootID", "blobID"] { legacy.removeValue(forKey: field) }
        legacy["name"] = "Trip / ideas"
        let clear = try JSONSerialization.data(withJSONObject: ["version": 1, "vaultID": header.id.uuidString, "items": [legacy]])
        let sealed = try VaultCrypto.seal(clear, key: key, context: "latch.catalog.v1.\(header.id)")
        try sealed.write(to: disk.root.appendingPathComponent("catalog.sealed"))
        let old = try disk.loadCatalog(key: key)
        XCTAssertTrue(old.folders.isEmpty); XCTAssertNil(old.items[0].folderID); XCTAssertFalse(old.items[0].isStarred)
        _ = try folder("New folder")
        let updated = try disk.loadCatalog(key: key)
        XCTAssertEqual(updated.version, 2); XCTAssertEqual(updated.items[0].name, "Trip / ideas")
        XCTAssertEqual(try disk.read(original, key: key), Data("Private content".utf8))
    }

    func testNestedFolderRenameAndFileMovePreserveContents() throws {
        let work = try folder("Work")
        let drafts = try folder("Drafts", parent: work.id)
        let personal = try folder("Personal")
        let document = try item(parent: drafts.id)
        try disk.rename(work.id, to: "Projects", key: key)
        try disk.move([document.id], to: personal.id, key: key)
        try disk.rename(document.id, to: "Renamed.txt", key: key)
        let catalog = try disk.loadCatalog(key: key)
        XCTAssertEqual(catalog.folders.first { $0.id == work.id }?.name, "Projects")
        XCTAssertEqual(catalog.items.first?.folderID, personal.id)
        XCTAssertEqual(catalog.items.first?.name, "Renamed.txt")
        XCTAssertEqual(try disk.read(document, key: key), Data("Private content".utf8))
    }

    func testMoveRejectsSelfAndDescendantsWithoutChangingCatalog() throws {
        let parent = try folder("Parent")
        let child = try folder("Child", parent: parent.id)
        let before = try disk.snapshot().catalog
        XCTAssertThrowsError(try disk.move([parent.id], to: parent.id, key: key))
        XCTAssertThrowsError(try disk.move([parent.id], to: child.id, key: key))
        XCTAssertEqual(try disk.snapshot().catalog, before)
    }

    func testBulkMoveOfParentAndChildKeepsTreeTogether() throws {
        let parent = try folder("Parent")
        let child = try folder("Child", parent: parent.id)
        let destination = try folder("Destination")
        let document = try item(parent: child.id)
        try disk.move([parent.id, child.id, document.id], to: destination.id, key: key)
        let catalog = try disk.loadCatalog(key: key)
        XCTAssertEqual(catalog.folders.first { $0.id == parent.id }?.parentID, destination.id)
        XCTAssertEqual(catalog.folders.first { $0.id == child.id }?.parentID, parent.id)
        XCTAssertEqual(catalog.items.first?.folderID, child.id)
    }

    func testDuplicateNamesNeverOverwriteExistingData() throws {
        let first = try item(text: "First")
        let second = try item(text: "Second")
        XCTAssertEqual(second.name, "document (2).txt")
        XCTAssertEqual(try disk.read(first, key: key), Data("First".utf8))
        XCTAssertEqual(try disk.read(second, key: key), Data("Second".utf8))
        let copy = try disk.duplicate(first.id, key: key)
        XCTAssertEqual(copy.name, "document (3).txt"); XCTAssertNotEqual(copy.id, first.id)
        XCTAssertEqual(try disk.read(copy, key: key), Data("First".utf8))
    }

    func testFolderNamesAndDestinationsAreValidated() throws {
        let first = try folder("Personal")
        XCTAssertThrowsError(try folder("personal"))
        for invalid in ["", "  ", "a/b", "a\\b", String(repeating: "a", count: 81)] { XCTAssertThrowsError(try folder(invalid)) }
        XCTAssertThrowsError(try item(parent: UUID()))
        try disk.trash([first.id], key: key)
        XCTAssertThrowsError(try item(parent: first.id))
        XCTAssertThrowsError(try folder("Nested", parent: first.id))
    }

    func testMovingWithNameCollisionAddsSuffix() throws {
        let destination = try folder("Destination")
        let source = try item()
        _ = try item(parent: destination.id, text: "Existing")
        try disk.move([source.id], to: destination.id, key: key)
        XCTAssertEqual(try disk.loadCatalog(key: key).items.first { $0.id == source.id }?.name, "document (2).txt")
    }

    func testFolderTrashAndRestoreLeaveEarlierDeletedItemsInTrash() throws {
        let parent = try folder("Parent")
        let child = try folder("Child", parent: parent.id)
        let earlier = try item("Earlier.txt", parent: child.id)
        let current = try item("Current.txt", parent: child.id)
        try disk.trash([earlier.id], key: key)
        try disk.trash([parent.id, child.id, current.id], key: key)
        var catalog = try disk.loadCatalog(key: key)
        XCTAssertTrue(catalog.folders.allSatisfy { $0.trashedAt != nil })
        XCTAssertEqual(catalog.items.first { $0.id == current.id }?.trashRootID, parent.id)
        XCTAssertEqual(catalog.items.first { $0.id == earlier.id }?.trashRootID, earlier.id)
        try disk.restoreFromTrash([parent.id], key: key)
        catalog = try disk.loadCatalog(key: key)
        XCTAssertTrue(catalog.folders.allSatisfy { $0.trashedAt == nil })
        XCTAssertNil(catalog.items.first { $0.id == current.id }?.trashedAt)
        XCTAssertNotNil(catalog.items.first { $0.id == earlier.id }?.trashedAt)
    }

    func testRestoreFallsBackToRootWhenOriginalFolderIsStillTrashed() throws {
        let parent = try folder("Parent")
        let document = try item(parent: parent.id)
        try disk.trash([document.id], key: key)
        try disk.trash([parent.id], key: key)
        try disk.restoreFromTrash([document.id], key: key)
        let restored = try XCTUnwrap(disk.loadCatalog(key: key).items.first)
        XCTAssertNil(restored.folderID); XCTAssertNil(restored.trashedAt)
    }

    func testPermanentDeletionRequiresTrashAndRemovesFolderBlobs() throws {
        let parent = try folder("Parent")
        let document = try item(parent: parent.id)
        XCTAssertThrowsError(try disk.permanentlyDelete([parent.id], key: key))
        try disk.trash([parent.id], key: key)
        try disk.permanentlyDelete([parent.id], key: key)
        let catalog = try disk.loadCatalog(key: key)
        XCTAssertTrue(catalog.items.isEmpty); XCTAssertTrue(catalog.folders.isEmpty)
        XCTAssertTrue(try disk.snapshot().objects.isEmpty)
        XCTAssertThrowsError(try disk.read(document, key: key))
    }

    func testEditingNoteKeepsIdentityAndCommitsNewBlob() throws {
        let original = try item("Thought", text: "Old", kind: .note)
        try disk.updateNote(original.id, title: "Updated", text: "New content", key: key)
        let edited = try XCTUnwrap(disk.loadCatalog(key: key).items.first)
        XCTAssertEqual(edited.id, original.id); XCTAssertEqual(edited.createdAt, original.createdAt)
        XCTAssertEqual(edited.name, "Updated"); XCTAssertEqual(edited.byteCount, 11)
        XCTAssertNotNil(edited.blobID)
        XCTAssertEqual(try disk.read(original, key: key), Data("New content".utf8))
        XCTAssertEqual(try disk.snapshot().objects.count, 1)
        XCTAssertThrowsError(try disk.updateNote(original.id, title: "Too big", text: String(repeating: "x", count: DiskVault.maximumItemBytes + 1), key: key))
        XCTAssertEqual(try disk.read(original, key: key), Data("New content".utf8))
    }

    func testFoldersStarsTrashAndEditedBlobsSurviveBackupAndKeyReplacement() throws {
        let parent = try folder("Personal")
        let note = try item("Thought", parent: parent.id, kind: .note)
        let removed = try item("Removed.txt", parent: parent.id)
        try disk.updateNote(note.id, title: "Thought", text: "Edited", key: key)
        try disk.setStarred([parent.id, note.id], value: true, key: key)
        try disk.trash([removed.id], key: key)
        let snapshot = try disk.snapshot()
        let restored = try DiskVault(root: root.appendingPathComponent("restored"))
        try restored.restore(snapshot)
        let restoredKey = try VaultCrypto.unlock(header: restored.header(), tag: tag, pin: "724916")
        XCTAssertEqual(try restored.loadCatalog(key: restoredKey).folders.first?.name, "Personal")
        XCTAssertEqual(try restored.read(note, key: restoredKey), Data("Edited".utf8))
        let replacement = try TagKey.generate()
        let newKey = try disk.replaceLostKey(code: recovery, newTag: replacement, pin: "913724")
        let catalog = try disk.loadCatalog(key: newKey)
        XCTAssertTrue(try XCTUnwrap(catalog.folders.first).isStarred)
        XCTAssertTrue(try XCTUnwrap(catalog.items.first { $0.id == note.id }).isStarred)
        XCTAssertNotNil(catalog.items.first { $0.id == removed.id }?.trashedAt)
        XCTAssertEqual(try disk.read(note, key: newKey), Data("Edited".utf8))
    }

    func testMalformedFolderGraphIsRejected() throws {
        let parent = try folder("Parent")
        let child = try folder("Child", parent: parent.id)
        var catalog = try disk.loadCatalog(key: key)
        catalog.folders[0].parentID = child.id
        XCTAssertThrowsError(try catalog.validateOrganization())
        catalog.folders[0].parentID = UUID()
        XCTAssertThrowsError(try catalog.validateOrganization())
    }

    func testLongFilenameCollisionStaysWithinLimit() {
        let original = String(repeating: "x", count: 236) + ".txt"
        let name = VaultNames.available(original, among: [original])
        XCTAssertLessThanOrEqual(name.count, 240); XCTAssertTrue(name.hasSuffix(" (2).txt"))
        let longExtension = "a." + String(repeating: "x", count: 238)
        XCTAssertLessThanOrEqual(VaultNames.available(longExtension, among: [longExtension]).count, 240)
    }

    func testFolderDepthLimitRejectsCreationWithoutChangingTree() throws {
        var parent: UUID?
        for index in 0..<32 { parent = try folder("Level \(index + 1)", parent: parent).id }
        XCTAssertThrowsError(try folder("Too deep", parent: parent))
        XCTAssertEqual(try disk.loadCatalog(key: key).folders.count, 32)
    }

    func testFolderRestoreUsesAvailableNameWhenOriginalWasReused() throws {
        let original = try folder("Personal")
        try disk.trash([original.id], key: key)
        _ = try folder("Personal")
        try disk.restoreFromTrash([original.id], key: key)
        XCTAssertEqual(try disk.loadCatalog(key: key).folders.first { $0.id == original.id }?.name, "Personal (2)")
    }

    func testFailedCatalogCommitKeepsOriginalNoteAndRemovesStagedBlob() throws {
        let original = try item("Original", text: "Keep this", kind: .note)
        // Objects remain writable, but a catalog staging file cannot be created.
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: disk.root.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: disk.root.path) }
        XCTAssertThrowsError(try disk.updateNote(original.id, title: "Changed", text: "Replacement", key: key))
        XCTAssertEqual(try disk.read(original, key: key), Data("Keep this".utf8))
        XCTAssertEqual(try disk.loadCatalog(key: key).items.first?.name, "Original")
        XCTAssertEqual(try disk.snapshot().objects.count, 1)
    }
}
