#if LATCH_UI_PREVIEW && targetEnvironment(simulator)
import UIKit
import CryptoKit

/// Compiled only into the separate unsigned Simulator Preview configuration.
/// Never present in Debug/Release device builds or their vault directories.
enum UIPreviewSupport {
    static let pin = "123456"
    static let recoveryCode = "AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8"
    static var scannedKey = TagKey(id: UUID(uuidString: "11111111-1111-4111-8111-111111111111")!,
                                  secret: Data(repeating: 0xA7, count: 32))

    static func makeVault() throws -> (disk: DiskVault, key: SymmetricKey) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("LatchUIPreview-\(UUID())", isDirectory: true)
        let disk = try DiskVault(root: root)
        let key = try disk.create(tag: scannedKey, pin: pin, recoveryCode: recoveryCode)
        let personal = try disk.createFolder(name: "Personal", parentID: nil, key: key)
        let documents = try disk.createFolder(name: "Documents", parentID: nil, key: key)
        let travel = try disk.createFolder(name: "Travel", parentID: documents.id, key: key)
        _ = try disk.createFolder(name: "Ideas", parentID: nil, key: key)
        _ = try disk.add(data: Data("A quiet place for the things you want to keep.\n\nThis is sample content for testing the native SwiftUI interface.".utf8),
                         name: "A thought worth keeping", kind: .note, contentType: "public.plain-text", key: key)
        _ = try disk.add(data: Data("Weekend checklist\n\nA notebook\nA good book\nTime outside".utf8),
                         name: "Weekend plans", kind: .note, contentType: "public.plain-text", key: key, folderID: personal.id)
        let image = UIGraphicsImageRenderer(size: CGSize(width: 800, height: 1_000)).jpegData(withCompressionQuality: 0.9) { context in
            UIColor(white: 0.9, alpha: 1).setFill()
            context.fill(CGRect(x: 0, y: 0, width: 800, height: 1_000))
            UIColor(white: 0.98, alpha: 1).setFill()
            context.cgContext.fillEllipse(in: CGRect(x: 500, y: 160, width: 130, height: 130))
            UIColor(white: 0.6, alpha: 1).setFill()
            context.cgContext.fillEllipse(in: CGRect(x: -400, y: 480, width: 1_800, height: 1_000))
            UIColor(white: 0.3, alpha: 1).setFill()
            context.cgContext.fillEllipse(in: CGRect(x: -600, y: 740, width: 1_700, height: 800))
        }
        _ = try disk.add(data: image, name: "A slower afternoon", kind: .photo, contentType: "public.jpeg", key: key, folderID: personal.id)
        _ = try disk.add(data: Data("Sample travel document\n\nName: Demo Person\nDestination: Somewhere quiet\n\nNo real personal data is included.".utf8),
                         name: "Travel notes.txt", kind: .file, contentType: "public.plain-text", key: key, folderID: travel.id)
        return (disk, key)
    }
}
#endif
