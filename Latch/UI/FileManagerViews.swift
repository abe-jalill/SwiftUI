import SwiftUI

enum VaultLocation: Hashable {
    case root, folder(UUID), recent, starred, trash
    var folderID: UUID? { if case .folder(let id) = self { return id }; return nil }
    var isTrash: Bool { self == .trash }
}

struct FolderNameView: View {
    var parentID: UUID?
    var folder: VaultFolder? = nil
    var onCreated: (VaultFolder) -> Void = { _ in }
    @EnvironmentObject private var store: VaultStore
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var error: String?
    @FocusState private var focused: Bool

    var body: some View {
        SheetScaffold(title: folder == nil ? "New folder" : "Rename folder") {
            Image(systemName: "folder.badge.plus").font(.largeTitle.weight(.light)).foregroundStyle(LatchStyle.accent)
            Text(folder == nil ? "A place of its own." : "Give it a new name.").font(.system(.title, design: .serif))
            Text(store.folderPath(folder?.parentID ?? parentID)).font(.caption).foregroundStyle(LatchStyle.muted)
            TextField("Folder name", text: $name).textInputAutocapitalization(.sentences)
                .accessibilityIdentifier("folder.name")
                .textFieldStyle(.roundedBorder).focused($focused).onSubmit(save)
            ErrorText(message: error)
            PrimaryButton(title: folder == nil ? "Create folder" : "Save name", symbol: "checkmark", action: save)
                .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .privacyShield()
        .onAppear { name = folder?.name ?? ""; focused = true }
    }

    private func save() {
        do {
            if let folder = folder { try store.rename(folder.id, to: name) }
            else { onCreated(try store.createFolder(name: name, parentID: parentID)) }
            dismiss()
        } catch { self.error = error.localizedDescription }
    }
}

struct RenameItemView: View {
    let item: VaultItem
    @EnvironmentObject private var store: VaultStore
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var error: String?

    var body: some View {
        SheetScaffold(title: "Rename item") {
            Image(systemName: "pencil.line").font(.largeTitle.weight(.light)).foregroundStyle(LatchStyle.accent)
            Text("A name that fits.").font(.system(.title, design: .serif))
            TextField("Name", text: $name, axis: .vertical).textFieldStyle(.roundedBorder)
            if item.kind != .note { Text("Keep the file extension if you want other apps to recognize the exported file.").font(.caption).foregroundStyle(LatchStyle.muted) }
            ErrorText(message: error)
            PrimaryButton(title: "Save name", symbol: "checkmark") {
                do { try store.rename(item.id, to: name); dismiss() }
                catch { self.error = error.localizedDescription }
            }.disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }.privacyShield().onAppear { name = item.name }
    }
}

struct DestinationPicker: View {
    var title = "Choose a folder"
    var actionTitle = "Choose this folder"
    var initialFolderID: UUID? = nil
    var excludedIDs: Set<UUID> = []
    let onSelect: (UUID?) throws -> Void
    @EnvironmentObject private var store: VaultStore
    @Environment(\.dismiss) private var dismiss
    @State private var path: [UUID] = []
    @State private var error: String?

    var body: some View {
        NavigationStack(path: $path) {
            level(nil)
                .navigationDestination(for: UUID.self) { id in level(id) }
        }
        .privacyShield()
        .onAppear {
            var next = initialFolderID
            var ancestors = [UUID]()
            var seen = Set<UUID>()
            while let id = next, seen.insert(id).inserted,
                  let folder = store.folders.first(where: { $0.id == id && $0.trashedAt == nil }), !excludedIDs.contains(id) {
                ancestors.insert(id, at: 0); next = folder.parentID
            }
            path = ancestors
        }
        .alert("Couldn't use this folder", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK", role: .cancel) { error = nil }
        } message: { Text(error ?? "") }
    }

    private func level(_ parent: UUID?) -> some View {
        DestinationLevel(parentID: parent, title: title, actionTitle: actionTitle, excludedIDs: excludedIDs,
            choose: {
                do { try onSelect(parent); dismiss() }
                catch { self.error = error.localizedDescription }
            }, created: { path.append($0.id) }, cancel: { dismiss() })
    }
}

private struct DestinationLevel: View {
    let parentID: UUID?
    let title: String
    let actionTitle: String
    let excludedIDs: Set<UUID>
    let choose: () -> Void
    let created: (VaultFolder) -> Void
    let cancel: () -> Void
    @EnvironmentObject private var store: VaultStore
    @State private var newFolder = false

    private var children: [VaultFolder] {
        store.folders.filter { $0.parentID == parentID && $0.trashedAt == nil && !excludedIDs.contains($0.id) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    var body: some View {
        List {
            Section {
                Label(store.folderPath(parentID), systemImage: "folder")
                    .font(.subheadline.weight(.medium)).foregroundStyle(LatchStyle.accent)
                    .fixedSize(horizontal: false, vertical: true)
            } header: { Text("Current destination") }
            .listRowBackground(LatchStyle.accentSoft)
            Section {
                ForEach(children) { folder in
                    NavigationLink(value: folder.id) { Label(folder.name, systemImage: "folder") }
                }
                if children.isEmpty { Text("No subfolders here. Save here or create a new folder.").font(.subheadline).foregroundStyle(LatchStyle.muted) }
                Button("New folder here", systemImage: "folder.badge.plus") { newFolder = true }
            }.listRowBackground(LatchStyle.card)
        }
        .scrollContentBackground(.hidden).background(LatchStyle.background)
        .navigationTitle(parentID.flatMap { id in store.folders.first { $0.id == id }?.name } ?? title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel", action: cancel) } }
        .safeAreaInset(edge: .bottom) {
            PrimaryButton(title: actionTitle, symbol: "checkmark", action: choose)
                .padding(20).frame(maxWidth: 600).frame(maxWidth: .infinity).background(LatchStyle.background)
        }
        .sheet(isPresented: $newFolder) { FolderNameView(parentID: parentID, onCreated: created) }
    }
}

struct DestinationRow: View {
    let path: String
    var title = "Save to"
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: "folder").foregroundStyle(LatchStyle.accent)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.caption).foregroundStyle(LatchStyle.muted)
                    Text(path).font(.subheadline.weight(.medium)).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right").font(.caption.weight(.semibold))
            }.padding(16).frame(maxWidth: .infinity, alignment: .leading)
                .background(LatchStyle.accentSoft, in: RoundedRectangle(cornerRadius: 18))
        }.buttonStyle(.plain)
        .accessibilityLabel("\(title): \(path). Change destination or create a folder.")
    }
}

struct FolderInformationView: View {
    let folder: VaultFolder
    @EnvironmentObject private var store: VaultStore
    private var descendants: Set<UUID> { store.descendantFolderIDs(folder.id) }
    private var contents: [VaultItem] {
        store.items.filter { $0.folderID.map { descendants.contains($0) } == true && (folder.trashedAt != nil || $0.trashedAt == nil) }
    }
    var body: some View {
        SheetScaffold(title: "Folder details") {
            Image(systemName: "folder").font(.largeTitle.weight(.ultraLight)).imageScale(.large).foregroundStyle(LatchStyle.accent)
            Text(folder.name).font(.system(.title, design: .serif)).textSelection(.enabled)
            Text(store.folderPath(folder.id)).font(.subheadline).foregroundStyle(LatchStyle.muted).textSelection(.enabled)
            VStack(alignment: .leading, spacing: 20) {
                detail("Files in this folder and subfolders", value: "\(contents.count)")
                detail("Storage used", value: ByteCountFormatter.string(fromByteCount: Int64(contents.reduce(0) { $0 + $1.byteCount }), countStyle: .file))
                detail("Created", value: folder.createdAt.formatted(date: .abbreviated, time: .shortened))
                detail("Modified", value: folder.modifiedAt.formatted(date: .abbreviated, time: .shortened))
                if let date = folder.trashedAt { detail("Moved to Trash", value: date.formatted(date: .abbreviated, time: .shortened)) }
                Label("Folder names and contents are encrypted in your vault.", systemImage: "lock.shield").font(.caption).foregroundStyle(LatchStyle.muted)
            }.padding(20).frame(maxWidth: .infinity, alignment: .leading).background(LatchStyle.accentSoft, in: RoundedRectangle(cornerRadius: 22))
        }.privacyShield()
    }
    private func detail(_ title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 5) { Text(title).font(.caption).foregroundStyle(LatchStyle.muted); Text(value).font(.subheadline) }
    }
}
