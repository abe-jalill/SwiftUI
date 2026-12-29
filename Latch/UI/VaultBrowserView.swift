import SwiftUI

struct VaultBrowserView: View {
    let location: VaultLocation
    let navigate: (VaultLocation) -> Void
    @EnvironmentObject private var store: VaultStore
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.dismiss) private var dismiss
    @ScaledMetric(relativeTo: .body) private var minimumCardWidth: CGFloat = 152
    @AppStorage("latch.browser.layout") private var layout = "grid"
    @State private var search = ""
    @State private var kind: ItemKind?
    @State private var sort = Sort.modified
    @State private var sheet: BrowserSheet?
    @State private var selecting = false
    @State private var selection = Set<UUID>()
    @State private var deleteIDs = Set<UUID>()
    @State private var confirmDelete = false
    @State private var message: String?

    private enum Sort: String, CaseIterable { case modified = "Last modified", newest = "Newest first", name = "Name A–Z", size = "Largest first" }
    private enum BrowserSheet: Identifiable {
        case add(UUID?), newFolder(UUID?), renameItem(VaultItem), renameFolder(VaultFolder), move(Set<UUID>), export(VaultItem), share(VaultItem), folderInfo(VaultFolder)
        var id: String {
            switch self {
            case .add: return "add"; case .newFolder: return "folder"; case .renameItem(let item): return "rename-\(item.id)"
            case .renameFolder(let folder): return "rename-\(folder.id)"; case .move: return "move"; case .export(let item): return "export-\(item.id)"
            case .folderInfo(let folder): return "info-\(folder.id)"
            case .share(let item): return "share-\(item.id)"
            }
        }
    }
    private var title: String {
        switch location {
        case .root: return "Your vault"; case .recent: return "Recents"; case .starred: return "Starred"; case .trash: return "Trash"
        case .folder(let id): return store.folders.first { $0.id == id }?.name ?? "Folder"
        }
    }
    private var available: Bool {
        guard let id = location.folderID else { return true }
        return store.folders.contains { $0.id == id && $0.trashedAt == nil }
    }
    private var visibleFolders: [VaultFolder] {
        guard kind == nil, location != .recent else { return [] }
        let descendants = location.folderID.map { store.descendantFolderIDs($0) } ?? []
        return store.folders.filter { folder in
            let scope: Bool
            switch location {
            case .trash: scope = folder.trashedAt != nil && (folder.trashRootID == folder.id || folder.trashRootID == nil)
            case .starred: scope = folder.trashedAt == nil && folder.isStarred
            case .folder(let id): scope = folder.trashedAt == nil && (search.isEmpty ? folder.parentID == id : descendants.contains(folder.id) && folder.id != id)
            default: scope = folder.trashedAt == nil && (search.isEmpty ? folder.parentID == nil : true)
            }
            return scope && (search.isEmpty || folder.name.localizedCaseInsensitiveContains(search))
        }.sorted { sort == .name ? $0.name.localizedStandardCompare($1.name) == .orderedAscending : $0.modifiedAt > $1.modifiedAt }
    }
    private var visibleItems: [VaultItem] {
        let descendants = location.folderID.map { store.descendantFolderIDs($0) } ?? []
        return store.items.filter { item in
            let scope: Bool
            switch location {
            case .trash: scope = item.trashedAt != nil && (item.trashRootID == item.id || item.trashRootID == nil)
            case .starred: scope = item.trashedAt == nil && item.isStarred
            case .recent: scope = item.trashedAt == nil
            case .folder(let id): scope = item.trashedAt == nil && (search.isEmpty ? item.folderID == id : item.folderID.map { descendants.contains($0) } == true)
            case .root: scope = item.trashedAt == nil && (search.isEmpty && kind == nil ? item.folderID == nil : true)
            }
            return scope && (kind == nil || item.kind == kind) && (search.isEmpty || item.name.localizedCaseInsensitiveContains(search))
        }.sorted {
            switch sort {
            case .name: return $0.name.localizedStandardCompare($1.name) == .orderedAscending
            case .newest: return $0.createdAt > $1.createdAt
            case .modified: return $0.modifiedAt > $1.modifiedAt
            case .size: return $0.byteCount > $1.byteCount
            }
        }
    }
    private var visibleIDs: Set<UUID> { Set(visibleFolders.map(\.id) + visibleItems.map(\.id)) }
    private var allTrashIDs: Set<UUID> {
        Set(store.items.filter { $0.trashedAt != nil && ($0.trashRootID == $0.id || $0.trashRootID == nil) }.map(\.id) +
            store.folders.filter { $0.trashedAt != nil && ($0.trashRootID == $0.id || $0.trashRootID == nil) }.map(\.id))
    }
    private var columns: [GridItem] { dynamicTypeSize.isAccessibilitySize ? [GridItem(.flexible())] : [GridItem(.adaptive(minimum: minimumCardWidth), spacing: 14)] }
    private var useList: Bool { layout == "list" || selecting || location.isTrash || dynamicTypeSize.isAccessibilitySize }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if location == .root && search.isEmpty && !selecting { introduction; quickLinks }
                if let id = location.folderID {
                    Label(store.folderPath(id), systemImage: "folder").font(.caption).foregroundStyle(LatchStyle.muted).fixedSize(horizontal: false, vertical: true)
                }
                if location.isTrash {
                    Text("Restore items or delete them permanently. Trash stays encrypted, counts toward storage, and is kept until you empty it.")
                        .font(.subheadline).foregroundStyle(LatchStyle.muted)
                }
                filters
                if !available { ContentUnavailableView("This folder is no longer available", systemImage: "folder.badge.questionmark") }
                else if visibleIDs.isEmpty { emptyState }
                else { if !visibleFolders.isEmpty { folderSection }; if !visibleItems.isEmpty { itemSection } }
                if let message = message { Label(message, systemImage: "checkmark.circle").font(.caption).foregroundStyle(LatchStyle.accent) }
                if location == .root { storageSummary }
            }.padding(20).frame(maxWidth: 1100).frame(maxWidth: .infinity)
        }
        .background(LatchStyle.background)
        .navigationTitle(selecting ? "\(selection.count) selected" : title).navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .searchable(text: $search, prompt: location == .root ? "Search your vault" : "Search \(title)")
        .onChange(of: search) { _, _ in store.activity(); selection.removeAll() }
        .toolbar { toolbar }
        .safeAreaInset(edge: .bottom) { bottomBar }
        .sheet(item: $sheet) { sheetView($0) }
        .confirmationDialog(location.isTrash ? "Delete permanently?" : "Move to Trash?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button(location.isTrash ? "Delete permanently" : "Move to Trash", role: .destructive) {
                perform(location.isTrash ? "Deleted permanently." : "Moved to Trash.") {
                    if location.isTrash { try store.permanentlyDelete(deleteIDs) } else { try store.trash(deleteIDs) }
                    selection.removeAll(); selecting = false
                }
            }
        } message: {
            Text(location.isTrash ? "This removes the selection and folder contents from this iPhone. Earlier iCloud snapshots may still contain them." :
                "You can restore them from Trash. Moving a folder includes its contents.")
        }
        .onChange(of: store.items.map(\.id)) { _, _ in selection.formIntersection(visibleIDs) }
        .onChange(of: store.folders) { _, _ in if !available { dismiss() }; selection.formIntersection(visibleIDs) }
    }

    private var introduction: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Vault unlocked", systemImage: "lock.open").font(.caption.weight(.medium)).foregroundStyle(LatchStyle.accent)
                .padding(.horizontal, 12).padding(.vertical, 8).background(LatchStyle.accentSoft, in: Capsule())
            Text("Your private space.").font(.system(.largeTitle, design: .serif)).accessibilityAddTraits(.isHeader)
            Text("\(store.items.filter { $0.trashedAt == nil }.count) items · \(store.folders.filter { $0.trashedAt == nil }.count) folders")
                .font(.subheadline).foregroundStyle(LatchStyle.muted)
        }
    }
    private var quickLinks: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                quickLink("Recents", symbol: "clock", location: .recent)
                quickLink("Starred", symbol: "star", location: .starred)
                quickLink("Trash", symbol: "trash", location: .trash)
            }
        }
    }
    private func quickLink(_ title: String, symbol: String, location: VaultLocation) -> some View {
        Button { navigate(location) } label: {
            Label(title, systemImage: symbol).font(.subheadline.weight(.medium)).padding(.horizontal, 16).padding(.vertical, 13)
                .background(LatchStyle.accentSoft, in: RoundedRectangle(cornerRadius: 16))
        }.buttonStyle(.plain).foregroundStyle(LatchStyle.accent)
    }
    private var filters: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) { filter("All", value: nil); ForEach(ItemKind.allCases, id: \.self) { filter($0.title, value: $0) } }
        }
    }
    private func filter(_ title: String, value: ItemKind?) -> some View {
        Button { kind = value; selection.removeAll() } label: {
            Text(title).font(.subheadline.weight(.medium)).padding(.horizontal, 18).padding(.vertical, 12)
                .foregroundStyle(kind == value ? Color.white : LatchStyle.muted)
                .background(kind == value ? LatchStyle.button : LatchStyle.canvas, in: Capsule())
        }.accessibilityAddTraits(kind == value ? .isSelected : [])
    }
    private var folderSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            Eyebrow(text: "Folders · \(visibleFolders.count)")
            if useList { ForEach(visibleFolders) { folderRow($0) } }
            else {
                LazyVGrid(columns: columns, alignment: .leading, spacing: 20) {
                    ForEach(visibleFolders) { folder in
                        GlassFolderCard(title: folder.name, count: entryCount(folder.id),
                            items: store.items.filter { $0.folderID == folder.id && $0.trashedAt == nil }, isStarred: folder.isStarred,
                            onBrowse: { navigate(.folder(folder.id)) }, onAdd: { sheet = .add(folder.id) },
                            onRename: { sheet = .renameFolder(folder) }, onMove: { sheet = .move([folder.id]) },
                            onStar: { perform("Updated Starred.") { try store.setStarred([folder.id], value: !folder.isStarred) } },
                            onTrash: { requestDelete([folder.id]) }, onInfo: { sheet = .folderInfo(folder) }).contextMenu { folderActions(folder) }
                    }
                }
            }
        }
    }
    private var itemSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack { Eyebrow(text: "Items · \(visibleItems.count)"); Spacer(); Text(sort.rawValue).font(.caption).foregroundStyle(LatchStyle.muted) }
            if useList { ForEach(visibleItems) { itemRow($0) } }
            else {
                LazyVGrid(columns: columns, spacing: 14) {
                    ForEach(visibleItems) { item in
                        ZStack(alignment: .topTrailing) {
                            NavigationLink { ItemDetailView(item: item) } label: { ItemCard(item: item, folderPath: resultPath(item)) }.buttonStyle(.plain)
                            Menu { itemActions(item) } label: { Image(systemName: "ellipsis").frame(width: 44, height: 44) }
                                .padding(8).accessibilityLabel("Actions for \(item.name)")
                        }.contextMenu { itemActions(item) }
                    }
                }
            }
        }
    }
    private func folderRow(_ folder: VaultFolder) -> some View {
        HStack(spacing: 12) {
            Button {
                if selecting { toggle(folder.id) }
                else if location.isTrash { selecting = true; selection = [folder.id] }
                else { navigate(.folder(folder.id)) }
            } label: {
                entryLabel(folder.name, subtitle: "\(entryCount(folder.id)) items", symbol: "folder", starred: folder.isStarred,
                           selected: selecting ? selection.contains(folder.id) : nil)
            }.buttonStyle(.plain)
            if !selecting { Menu { folderActions(folder) } label: { Image(systemName: "ellipsis").frame(width: 44, height: 44) }.accessibilityLabel("Actions for \(folder.name)") }
        }.padding(14).background(LatchStyle.card, in: RoundedRectangle(cornerRadius: 18))
            .overlay(RoundedRectangle(cornerRadius: 18).stroke(LatchStyle.line, lineWidth: 1)).contextMenu { folderActions(folder) }
    }
    private func itemRow(_ item: VaultItem) -> some View {
        HStack(spacing: 12) {
            Group {
                if selecting || location.isTrash {
                    Button { if !selecting { selecting = true }; toggle(item.id) } label: {
                        entryLabel(item.name, subtitle: itemSubtitle(item), symbol: item.kind.symbol, starred: item.isStarred, selected: selection.contains(item.id))
                    }
                } else {
                    NavigationLink { ItemDetailView(item: item) } label: {
                        entryLabel(item.name, subtitle: itemSubtitle(item), symbol: item.kind.symbol, starred: item.isStarred, selected: nil)
                    }
                }
            }.buttonStyle(.plain)
            if !selecting { Menu { itemActions(item) } label: { Image(systemName: "ellipsis").frame(width: 44, height: 44) }.accessibilityLabel("Actions for \(item.name)") }
        }.padding(14).background(LatchStyle.card, in: RoundedRectangle(cornerRadius: 18))
            .overlay(RoundedRectangle(cornerRadius: 18).stroke(LatchStyle.line, lineWidth: 1)).contextMenu { itemActions(item) }
    }
    private func entryLabel(_ name: String, subtitle: String, symbol: String, starred: Bool, selected: Bool?) -> some View {
        HStack(spacing: 14) {
            Image(systemName: selected.map { $0 ? "checkmark.circle.fill" : "circle" } ?? symbol)
                .font(.title2.weight(.light)).foregroundStyle(LatchStyle.accent).frame(width: 36)
            VStack(alignment: .leading, spacing: 5) {
                Text(name).font(.subheadline.weight(.medium)).multilineTextAlignment(.leading).lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
                Text(subtitle).font(.caption).foregroundStyle(LatchStyle.muted).multilineTextAlignment(.leading)
            }
            Spacer(minLength: 0)
            if starred && !location.isTrash { Image(systemName: "star.fill").font(.caption).foregroundStyle(LatchStyle.accent) }
        }.frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
    }
    @ViewBuilder private func itemActions(_ item: VaultItem) -> some View {
        if location.isTrash {
            Button("Restore", systemImage: "arrow.uturn.backward") { perform("Restored to your vault.") { try store.restoreFromTrash([item.id]) } }
            Button("Delete permanently", systemImage: "trash", role: .destructive) { requestDelete([item.id]) }
        } else {
            Button("Rename", systemImage: "pencil") { sheet = .renameItem(item) }
            Button("Move to folder", systemImage: "folder") { sheet = .move([item.id]) }
            Button(item.isStarred ? "Remove star" : "Add to Starred", systemImage: "star") { perform("Updated Starred.") { try store.setStarred([item.id], value: !item.isStarred) } }
            Button("Make a copy", systemImage: "doc.on.doc") { perform("Copy saved in the same folder.") { try store.duplicate(item.id) } }
            Button("Export a copy", systemImage: "square.and.arrow.up") { sheet = .export(item) }
            Button("Share a copy", systemImage: "paperplane") { sheet = .share(item) }
            Button("Move to Trash", systemImage: "trash", role: .destructive) { requestDelete([item.id]) }
        }
    }
    @ViewBuilder private func folderActions(_ folder: VaultFolder) -> some View {
        Button("Folder details", systemImage: "info.circle") { sheet = .folderInfo(folder) }
        if location.isTrash {
            Button("Restore folder & contents", systemImage: "arrow.uturn.backward") { perform("Folder restored.") { try store.restoreFromTrash([folder.id]) } }
            Button("Delete permanently", systemImage: "trash", role: .destructive) { requestDelete([folder.id]) }
        } else {
            Button("Open folder", systemImage: "folder") { navigate(.folder(folder.id)) }
            Button("Add here", systemImage: "plus") { sheet = .add(folder.id) }
            Button("Rename", systemImage: "pencil") { sheet = .renameFolder(folder) }
            Button("Move to folder", systemImage: "folder.badge.arrow.right") { sheet = .move([folder.id]) }
            Button(folder.isStarred ? "Remove star" : "Add to Starred", systemImage: "star") { perform("Updated Starred.") { try store.setStarred([folder.id], value: !folder.isStarred) } }
            Button("Move to Trash", systemImage: "trash", role: .destructive) { requestDelete([folder.id]) }
        }
    }
    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {
            if selecting { Button("Done") { selecting = false; selection.removeAll() } }
            else {
                if !location.isTrash && available { Button("Add", systemImage: "plus") { sheet = .add(location.folderID) } }
                Menu {
                    Button("Select items", systemImage: "checkmark.circle") { selecting = true }.disabled(visibleIDs.isEmpty)
                    if !location.isTrash { Button("New folder", systemImage: "folder.badge.plus") { sheet = .newFolder(location.folderID) } }
                    Picker("Sort", selection: $sort) { ForEach(Sort.allCases, id: \.self) { Text($0.rawValue).tag($0) } }
                    Picker("Layout", selection: $layout) { Text("Grid").tag("grid"); Text("List").tag("list") }
                    if location.isTrash { Button("Empty Trash", systemImage: "trash", role: .destructive) { requestDelete(allTrashIDs) }.disabled(allTrashIDs.isEmpty) }
                    if location == .root { Button("Lock vault", systemImage: "lock") { store.lock() } }
                } label: { Image(systemName: "ellipsis.circle").frame(minWidth: 32, minHeight: 44) }.accessibilityLabel("File browser options")
            }
        }
        if selecting { ToolbarItem(placement: .topBarLeading) { Button(selection == visibleIDs ? "Deselect all" : "Select all") { selection = selection == visibleIDs ? [] : visibleIDs } } }
        else if location == .root { ToolbarItem(placement: .topBarLeading) { Button("Lock vault", systemImage: "lock") { store.lock() } } }
    }
    @ViewBuilder private var bottomBar: some View {
        if selecting {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    if location.isTrash {
                        Button("Restore", systemImage: "arrow.uturn.backward") { perform("Selection restored.") { try store.restoreFromTrash(selection); selection.removeAll(); selecting = false } }
                    } else {
                        Button("Move", systemImage: "folder") { sheet = .move(selection) }
                        Button(location == .starred ? "Unstar" : "Star", systemImage: location == .starred ? "star.slash" : "star") {
                            perform("Updated Starred.") { try store.setStarred(selection, value: location != .starred) }
                        }
                    }
                    Button(location.isTrash ? "Delete forever" : "Trash", systemImage: "trash", role: .destructive) { requestDelete(selection) }
                }.buttonStyle(.bordered).controlSize(.large).disabled(selection.isEmpty).padding(16)
            }.background(LatchStyle.background)
        } else if !location.isTrash && available {
            PrimaryButton(title: "Add a note, photo, or file", symbol: "plus") { sheet = .add(location.folderID) }
                .frame(maxWidth: 520).padding(.horizontal, 20).padding(.vertical, 10).frame(maxWidth: .infinity).background(LatchStyle.background)
                .overlay(alignment: .top) { Rectangle().fill(LatchStyle.line).frame(height: 1) }
        }
    }
    @ViewBuilder private func sheetView(_ destination: BrowserSheet) -> some View {
        switch destination {
        case .add(let folder): AddToVaultView(initialFolderID: folder) { navigate($0.map(VaultLocation.folder) ?? .root) }
        case .newFolder(let parent): FolderNameView(parentID: parent)
        case .renameItem(let item): RenameItemView(item: item)
        case .renameFolder(let folder): FolderNameView(parentID: folder.parentID, folder: folder)
        case .export(let item): ExportView(item: item)
        case .share(let item): ExportView(item: item, sharing: true)
        case .folderInfo(let folder): FolderInformationView(folder: folder)
        case .move(let ids):
            DestinationPicker(title: "Move to folder", actionTitle: "Move here", initialFolderID: location.folderID, excludedIDs: excludedDestinations(ids)) {
                try store.move(ids, to: $0); selection.removeAll(); selecting = false; message = "Moved to the chosen folder."
            }
        }
    }
    private var emptyState: some View {
        VStack(spacing: 18) {
            Image(systemName: !search.isEmpty ? "magnifyingglass" : (location.isTrash ? "trash" : "folder"))
                .font(.system(size: 38, weight: .ultraLight)).foregroundStyle(LatchStyle.accent)
            Text(!search.isEmpty ? "No matches yet." : (location.isTrash ? "All clear." : (location == .starred ? "Keep favorites close." : "A little room for more.")))
                .font(.system(.title2, design: .serif))
            Text(!search.isEmpty ? "Try another name or clear the type filter." : (location.isTrash ? "Deleted items appear here until you remove them permanently." :
                (location == .starred ? "Use the menu beside a file or folder to add a star." : "Tap + to add a note, photo, or file, or make a new folder.")))
                .font(.subheadline).foregroundStyle(LatchStyle.muted).multilineTextAlignment(.center)
            if !location.isTrash && location != .starred && search.isEmpty {
                Button("Create a folder", systemImage: "folder.badge.plus") { sheet = .newFolder(location.folderID) }.buttonStyle(.bordered).controlSize(.large)
            }
        }.padding(28).frame(maxWidth: .infinity, minHeight: 240).background(LatchStyle.canvas, in: RoundedRectangle(cornerRadius: 24))
    }
    private var storageSummary: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack { Label("On this iPhone", systemImage: "lock.shield"); Spacer(); Text(ByteCountFormatter.string(fromByteCount: Int64(store.usedBytes), countStyle: .file)) }
                .font(.caption).foregroundStyle(LatchStyle.muted)
            ProgressView(value: Double(store.usedBytes), total: Double(DiskVault.maximumVaultBytes)).tint(LatchStyle.accent)
            Text("50 MB in this development build · optional encrypted iCloud backup in Settings").font(.caption2).foregroundStyle(LatchStyle.muted)
        }.padding(.vertical, 12)
    }
    private func itemSubtitle(_ item: VaultItem) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(item.byteCount), countStyle: .file) + " · " +
            (resultPath(item) ?? item.modifiedAt.formatted(date: .abbreviated, time: .omitted))
    }
    private func resultPath(_ item: VaultItem) -> String? {
        (!search.isEmpty || location == .recent || location == .starred || (location == .root && kind != nil)) ? store.folderPath(item.folderID) : nil
    }
    private func entryCount(_ id: UUID) -> Int {
        if location.isTrash { return store.items.filter { $0.folderID == id }.count + store.folders.filter { $0.parentID == id }.count }
        return store.items.filter { $0.folderID == id && $0.trashedAt == nil }.count + store.folders.filter { $0.parentID == id && $0.trashedAt == nil }.count
    }
    private func excludedDestinations(_ ids: Set<UUID>) -> Set<UUID> {
        store.folders.filter { ids.contains($0.id) }.reduce(into: Set<UUID>()) { $0.formUnion(store.descendantFolderIDs($1.id)) }
    }
    private func toggle(_ id: UUID) { if selection.contains(id) { selection.remove(id) } else { selection.insert(id) }; store.activity() }
    private func requestDelete(_ ids: Set<UUID>) { deleteIDs = ids; confirmDelete = true }
    private func perform(_ success: String, action: () throws -> Void) {
        do { try action(); message = success; store.activity() }
        catch { store.errorMessage = error.localizedDescription }
    }
}
