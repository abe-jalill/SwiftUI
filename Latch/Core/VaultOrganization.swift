import Foundation

enum VaultNames {
    static func cleaned(_ name: String, folder: Bool = false) throws -> String {
        let value = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, value.count <= (folder ? 80 : 240),
              value.rangeOfCharacter(from: .controlCharacters) == nil,
              !value.contains("/"), !value.contains("\\") else {
            throw LatchError.message(folder ? "Use a folder name of 1–80 characters without slashes or control characters." :
                "Use a name of 1–240 characters without slashes or control characters.")
        }
        return value
    }

    static func available(_ name: String, among names: [String], file: Bool = true, limit: Int = 240) -> String {
        let taken = Set(names.map { $0.lowercased() })
        let proposed = String(name.prefix(limit))
        guard taken.contains(proposed.lowercased()) else { return proposed }
        let candidateExtension = (proposed as NSString).pathExtension
        let ext = file && candidateExtension.count <= 32 ? candidateExtension : ""
        let suffix = ext.isEmpty ? "" : "." + ext
        let stem = suffix.isEmpty ? proposed : String(proposed.dropLast(suffix.count))
        var index = 2
        while true {
            let ending = " (\(index))" + suffix
            let candidate = String(stem.prefix(max(1, limit - ending.count))) + ending
            if !taken.contains(candidate.lowercased()) { return candidate }
            index += 1
        }
    }
}

extension VaultCatalog {
    func folderIDs(below root: UUID) -> Set<UUID> {
        var result: Set<UUID> = [root]
        var pending = [root]
        while let next = pending.popLast() {
            for folder in folders where folder.parentID == next && !result.contains(folder.id) {
                result.insert(folder.id)
                pending.append(folder.id)
            }
        }
        return result
    }

    func requireDestination(_ id: UUID?) throws {
        if let id = id, !folders.contains(where: { $0.id == id && $0.trashedAt == nil }) {
            throw LatchError.message("That folder is no longer available. Choose another destination.")
        }
    }

    func folderDepth(_ id: UUID?) -> Int {
        var depth = 0
        var next = id
        var seen = Set<UUID>()
        while let current = next, seen.insert(current).inserted, let folder = folders.first(where: { $0.id == current }) {
            depth += 1; next = folder.parentID
        }
        return depth
    }

    func selectedRoots(_ ids: Set<UUID>) -> Set<UUID> {
        let parents = Dictionary(uniqueKeysWithValues: folders.map { ($0.id, $0.parentID) })
        var result = ids
        for id in ids {
            var parent: UUID? = folders.first(where: { $0.id == id })?.parentID ?? items.first(where: { $0.id == id })?.folderID
            var seen = Set<UUID>()
            while let next = parent, seen.insert(next).inserted {
                if ids.contains(next) { result.remove(id); break }
                parent = parents[next] ?? nil
            }
        }
        return result
    }

    func validateOrganization() throws {
        guard (1...2).contains(version), items.count <= 1_000, folders.count <= 500,
              Set(items.map(\.id)).count == items.count, Set(folders.map(\.id)).count == folders.count,
              Set(items.map(\.id)).isDisjoint(with: Set(folders.map(\.id))),
              Set(items.map { $0.blobID ?? $0.id }).count == items.count,
              items.allSatisfy({ (0...DiskVault.maximumItemBytes).contains($0.byteCount) &&
                  $0.name.count <= 240 && $0.contentType.count <= 160 }),
              folders.allSatisfy({ (try? VaultNames.cleaned($0.name, folder: true)) != nil }),
              items.reduce(0, { $0 + $1.byteCount }) <= DiskVault.maximumVaultBytes else { throw LatchError.invalidArchive }
        let byID = Dictionary(uniqueKeysWithValues: folders.map { ($0.id, $0) })
        for folder in folders {
            var next = folder.parentID
            var seen: Set<UUID> = [folder.id]
            while let id = next {
                guard seen.insert(id).inserted, seen.count <= 32, let parent = byID[id] else { throw LatchError.invalidArchive }
                if folder.trashedAt == nil && parent.trashedAt != nil { throw LatchError.invalidArchive }
                next = parent.parentID
            }
            if folder.trashedAt == nil && folder.trashRootID != nil { throw LatchError.invalidArchive }
        }
        for item in items {
            if let id = item.folderID {
                guard let folder = byID[id], item.trashedAt != nil || folder.trashedAt == nil else { throw LatchError.invalidArchive }
            }
            if item.trashedAt == nil && item.trashRootID != nil { throw LatchError.invalidArchive }
        }
        let trashIDs = Set(items.filter { $0.trashedAt != nil }.map(\.id) + folders.filter { $0.trashedAt != nil }.map(\.id))
        guard items.allSatisfy({ $0.trashRootID == nil || trashIDs.contains($0.trashRootID!) }),
              folders.allSatisfy({ $0.trashRootID == nil || trashIDs.contains($0.trashRootID!) }) else { throw LatchError.invalidArchive }
    }
}
