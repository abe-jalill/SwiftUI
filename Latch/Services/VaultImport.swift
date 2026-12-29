import Foundation
import UniformTypeIdentifiers

struct ImportPayload: Sendable {
    let data: Data
    let name: String
    let kind: ItemKind
    let contentType: String
}

enum VaultImport {
    /// Called off the main actor while the sheet displays real preparation progress.
    static func readFile(_ url: URL) throws -> ImportPayload {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let values = try url.resourceValues(forKeys: [.fileSizeKey, .contentTypeKey, .isRegularFileKey])
        guard values.isRegularFile == true, let size = values.fileSize, size <= DiskVault.maximumItemBytes else {
            throw LatchError.message("Choose a regular file up to 20 MB. Folders can be created inside the vault.")
        }
        let type = values.contentType ?? .data
        return ImportPayload(data: try Data(contentsOf: url), name: url.lastPathComponent,
                             kind: type.conforms(to: .image) ? .photo : .file, contentType: type.identifier)
    }
}
