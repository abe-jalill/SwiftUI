import SwiftUI
import PhotosUI
import UniformTypeIdentifiers
import UIKit

struct VaultHomeView: View {
    @EnvironmentObject private var store: VaultStore
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .body) private var minimumCardWidth: CGFloat = 152
    @State private var filter: ItemKind?
    @State private var search = ""
    @State private var settings = false
    @State private var addMenu = false
    @State private var newNote = false
    @State private var importFile = false
    @State private var importPhoto = false
    @State private var camera = false
    @State private var photo: PhotosPickerItem?
    @State private var importSession: UUID?
    @State private var sortOrder = SortOrder.newest

    private enum SortOrder: String, CaseIterable {
        case newest = "Newest first"
        case name = "Name A–Z"
    }

    private var filtered: [VaultItem] {
        store.items.filter { (filter == nil || $0.kind == filter) &&
            (search.isEmpty || $0.name.localizedCaseInsensitiveContains(search)) }
            .sorted { sortOrder == .newest ? $0.createdAt > $1.createdAt :
                $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    header
                    VStack(alignment: .leading, spacing: 10) {
                        Label("Vault unlocked", systemImage: "lock.open")
                            .font(.caption.weight(.medium)).foregroundStyle(LatchStyle.accent)
                            .padding(.horizontal, 12).padding(.vertical, 8)
                            .background(LatchStyle.accentSoft, in: Capsule())
                        Text("Your private space.")
                            .font(.system(.largeTitle, design: .serif)).padding(.top, 4)
                            .accessibilityAddTraits(.isHeader)
                        Text("\(store.items.count) private \(store.items.count == 1 ? "item" : "items") · \(ByteCountFormatter.string(fromByteCount: Int64(store.usedBytes), countStyle: .file))")
                            .font(.subheadline).foregroundStyle(LatchStyle.muted)
                    }
                    if filter == nil && search.isEmpty { folderSection }
                    if !store.items.isEmpty { searchField }
                    filters
                    HStack {
                        Eyebrow(text: filter?.title ?? "All items")
                        Spacer(minLength: 12)
                        Menu {
                            Picker("Sort items", selection: $sortOrder) {
                                ForEach(SortOrder.allCases, id: \.self) { order in Text(order.rawValue).tag(order) }
                            }
                        } label: {
                            Label("Sort", systemImage: "arrow.up.arrow.down")
                                .font(.caption.weight(.medium)).frame(minHeight: 44)
                        }.accessibilityLabel("Sort files: \(sortOrder.rawValue)")
                    }
                    .padding(.bottom, -12)
                    if filtered.isEmpty { emptyState }
                    else {
                        LazyVGrid(columns: dynamicTypeSize.isAccessibilitySize ? [GridItem(.flexible())] :
                            [GridItem(.adaptive(minimum: minimumCardWidth), spacing: 14)], spacing: 14) {
                            ForEach(filtered) { item in
                                NavigationLink { ItemDetailView(item: item) } label: { ItemCard(item: item) }
                                    .buttonStyle(.plain)
                            }
                        }
                    }
                    backupCard
                    Label("Encrypted here. Opened by you.", systemImage: "lock.shield")
                        .font(.caption).foregroundStyle(LatchStyle.muted).frame(maxWidth: .infinity).padding(.vertical, 8)
                }
                .padding(20).frame(maxWidth: 1000).frame(maxWidth: .infinity)
            }
            .background(LatchStyle.background)
            .toolbar(.hidden, for: .navigationBar)
            .safeAreaInset(edge: .bottom) {
                PrimaryButton(title: "Add something private", symbol: "plus") { addMenu = true }
                    .frame(maxWidth: 520).padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 10)
                    .frame(maxWidth: .infinity).background(LatchStyle.background)
                    .overlay(alignment: .top) { Rectangle().fill(LatchStyle.line).frame(height: 1) }
            }
            .confirmationDialog("Add to your vault", isPresented: $addMenu, titleVisibility: .visible) {
                Button("Write a note") { newNote = true }
                Button("Import a photo") { importSession = store.sessionID; importPhoto = true }
                Button("Import a file") { importSession = store.sessionID; importFile = true }
                if UIImagePickerController.isSourceTypeAvailable(.camera) {
                    Button("Take a private photo") { importSession = store.sessionID; camera = true }
                }
            }
            .sheet(isPresented: $settings) { SettingsView() }
            .sheet(isPresented: $newNote) { NoteComposerView() }
            .sheet(isPresented: $camera) {
                VaultCamera { image in
                    camera = false
                    guard let data = image.jpegData(compressionQuality: 0.9) else { return }
                    addPhoto(data, type: UTType.jpeg.identifier)
                }.ignoresSafeArea().privacyShield()
            }
            .photosPicker(isPresented: $importPhoto, selection: $photo, matching: .images)
            .onChange(of: photo) { _, selected in
                guard let selected = selected else { return }
                let expected = importSession
                Task {
                    defer { photo = nil }
                    do {
                        guard let data = try await selected.loadTransferable(type: Data.self) else {
                            throw LatchError.message("This photo couldn't be loaded.")
                        }
                        try store.addData(data, name: "Photo \(Date().formatted(date: .abbreviated, time: .shortened))",
                            kind: .photo, contentType: selected.supportedContentTypes.first?.identifier ?? UTType.image.identifier,
                            expectedSession: expected)
                    } catch { store.errorMessage = error.localizedDescription }
                }
            }
            .fileImporter(isPresented: $importFile, allowedContentTypes: [.item], allowsMultipleSelection: false) { result in
                do {
                    if let url = try result.get().first { try store.importFile(url, expectedSession: importSession) }
                } catch { store.errorMessage = error.localizedDescription }
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                brand
                if !dynamicTypeSize.isAccessibilitySize { Spacer(); headerActions }
            }
            if dynamicTypeSize.isAccessibilitySize { HStack { headerActions; Spacer() } }
        }
    }

    private var brand: some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text("latch").font(.system(.largeTitle, design: .serif))
            Text(".").font(.system(.largeTitle, design: .serif)).foregroundStyle(LatchStyle.accent)
        }.accessibilityElement(children: .ignore).accessibilityLabel("Latch")
    }

    private var headerActions: some View {
        HStack(spacing: 10) {
            Button { store.lock() } label: {
                Image(systemName: "lock").frame(width: 44, height: 44).background(LatchStyle.accentSoft, in: Circle())
            }.accessibilityLabel("Lock vault now")
            Button { settings = true } label: {
                Image(systemName: "slider.horizontal.3").frame(width: 44, height: 44).background(LatchStyle.card, in: Circle())
                    .overlay(Circle().stroke(LatchStyle.line, lineWidth: 1))
            }.accessibilityLabel("Vault settings")
        }
    }

    private var folderSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            Eyebrow(text: "A place for everything")
            if dynamicTypeSize >= .xxxLarge {
                VStack(spacing: 12) {
                    ForEach(ItemKind.allCases, id: \.self) { kind in folder(kind) }
                }.padding(.top, 16)
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: 20) {
                        ForEach(ItemKind.allCases, id: \.self) { kind in folder(kind).frame(minWidth: 160) }
                    }
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(alignment: .top, spacing: 20) {
                            ForEach(ItemKind.allCases, id: \.self) { kind in folder(kind).frame(width: 176) }
                        }.padding(.bottom, 12)
                    }.scrollClipDisabled()
                }
            }
        }
    }

    private func folder(_ kind: ItemKind) -> some View {
        GlassFolderCard(kind: kind, items: store.items.filter { $0.kind == kind },
                        onBrowse: { filter = kind }, onAdd: { addToFolder(kind) })
    }

    private var backupCard: some View {
        Button { settings = true } label: {
            HStack(spacing: 14) {
                Image(systemName: store.preferences.cloudBackup ? "icloud" : "iphone")
                    .font(.title2.weight(.light)).foregroundStyle(LatchStyle.accent)
                    .frame(width: 44, height: 48)
                VStack(alignment: .leading, spacing: 4) {
                    Text(store.preferences.cloudBackup ? (store.isBackingUp ? "Backing up securely" : "iCloud backup is on") : "Safe here. Back it up, too.")
                        .font(.footnote.weight(.semibold))
                    Text(store.preferences.cloudBackup ? "Encrypted snapshots in your iCloud." : "Add an encrypted copy in your iCloud.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Image(systemName: "arrow.up.right").font(.footnote)
            }
            .padding(18).frame(maxWidth: .infinity, alignment: .leading)
            .background(LatchStyle.accentSoft, in: RoundedRectangle(cornerRadius: 22))
        }.buttonStyle(.plain)
    }

    private var searchField: some View {
        HStack {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Find something", text: $search).font(.subheadline).onChange(of: search) { _, _ in store.activity() }
            if !search.isEmpty {
                Button("Clear search", systemImage: "xmark.circle.fill") { search = "" }
                    .labelStyle(.iconOnly).foregroundStyle(LatchStyle.muted).frame(minWidth: 32, minHeight: 32)
            }
        }.padding(.horizontal, 16).padding(.vertical, 8).frame(minHeight: 52)
            .background(LatchStyle.card, in: RoundedRectangle(cornerRadius: 17))
            .overlay(RoundedRectangle(cornerRadius: 17).stroke(LatchStyle.line, lineWidth: 1))
    }

    private var filters: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                filterButton("All", kind: nil)
                ForEach(ItemKind.allCases, id: \.self) { kind in filterButton(kind.title, kind: kind) }
            }
        }
    }

    private func filterButton(_ label: String, kind: ItemKind?) -> some View {
        Button { filter = kind; store.activity() } label: {
            Text(label).font(.subheadline.weight(.medium)).padding(.horizontal, 20).padding(.vertical, 12)
                .foregroundStyle(filter == kind ? Color.white : LatchStyle.muted)
                .background(filter == kind ? LatchStyle.button : LatchStyle.canvas, in: Capsule())
        }.accessibilityAddTraits(filter == kind ? .isSelected : [])
    }

    private var emptyState: some View {
        VStack(spacing: 17) {
            Image(systemName: search.isEmpty ? "square.stack.3d.up" : "magnifyingglass")
                .font(.system(size: 33, weight: .ultraLight)).padding(.top, 22)
            Text(search.isEmpty ? "Room for what matters." : "Nothing here yet.")
                .font(.system(.title2, design: .serif))
            Text(search.isEmpty ? "Add a photo, write a note, or bring a file.\nYour originals stay where they are." : "Try another name or category.")
                .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                .padding(.bottom, 22)
        }
        .padding(.horizontal, 20).frame(maxWidth: .infinity, minHeight: 220)
        .overlay(RoundedRectangle(cornerRadius: 23).stroke(LatchStyle.line, style: StrokeStyle(lineWidth: 1, dash: [5, 5])))
    }

    private func addPhoto(_ data: Data, type: String) {
        do {
            try store.addData(data, name: "Photo \(Date().formatted(date: .abbreviated, time: .shortened))",
                              kind: .photo, contentType: type, expectedSession: importSession)
        } catch { store.errorMessage = error.localizedDescription }
    }

    private func addToFolder(_ kind: ItemKind) {
        importSession = store.sessionID
        switch kind {
        case .note: newNote = true
        case .photo: importPhoto = true
        case .file: importFile = true
        }
    }
}

struct ItemCard: View {
    let item: VaultItem
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Image(systemName: item.kind.symbol).font(.title2.weight(.light))
                    .foregroundStyle(LatchStyle.accent).frame(width: 48, height: 48)
                    .background(LatchStyle.accentSoft, in: RoundedRectangle(cornerRadius: 15))
                Spacer()
                Image(systemName: "arrow.up.right").font(.caption).foregroundStyle(LatchStyle.muted)
            }
            Text(item.name).font(.subheadline.weight(.semibold)).lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
                .frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .leading, spacing: 4) {
                Text(ByteCountFormatter.string(fromByteCount: Int64(item.byteCount), countStyle: .file))
                Text(item.createdAt.formatted(date: .abbreviated, time: .omitted))
            }.font(.caption).foregroundStyle(LatchStyle.muted)
        }
        .padding(18).frame(maxWidth: .infinity, minHeight: 170, alignment: .topLeading)
        .background(LatchStyle.card, in: RoundedRectangle(cornerRadius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(LatchStyle.line, lineWidth: 1))
        .shadow(color: .black.opacity(0.025), radius: 12, y: 4)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens this item in the private reader")
    }
}
