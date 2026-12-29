import SwiftUI
import PhotosUI
import UniformTypeIdentifiers
import UIKit

struct VaultHomeView: View {
    @EnvironmentObject private var store: VaultStore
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

    private var filtered: [VaultItem] {
        store.items.filter { (filter == nil || $0.kind == filter) &&
            (search.isEmpty || $0.name.localizedCaseInsensitiveContains(search)) }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    header
                    HStack(spacing: 6) {
                        Circle().fill(Color.primary).frame(width: 5, height: 5)
                        Text("UNLOCKED").tracking(1.6)
                        Text("·  THIS IPHONE").tracking(1.2).foregroundStyle(.secondary)
                    }.font(.system(size: 9, weight: .semibold))
                    VStack(alignment: .leading, spacing: 10) {
                        Text("A little space.\nOnly yours.")
                            .font(.system(size: 38, weight: .regular, design: .serif)).lineSpacing(0)
                        Text("\(store.items.count) private \(store.items.count == 1 ? "item" : "items") · \(ByteCountFormatter.string(fromByteCount: Int64(store.usedBytes), countStyle: .file))")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    backupCard
                    if filter == nil && search.isEmpty {
                        VStack(alignment: .leading, spacing: 0) {
                            Eyebrow(text: "Your folders")
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(alignment: .top, spacing: 18) {
                                    ForEach(ItemKind.allCases, id: \.self) { kind in
                                        GlassFolderCard(kind: kind, items: store.items.filter { $0.kind == kind },
                                            onBrowse: { filter = kind }, onAdd: { addToFolder(kind) })
                                            .frame(width: 170)
                                    }
                                }
                                .padding(.bottom, 12)
                            }
                            .scrollClipDisabled()
                        }
                    }
                    if !store.items.isEmpty { searchField }
                    filters
                    if filtered.isEmpty { emptyState }
                    else {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 145), spacing: 12)], spacing: 12) {
                            ForEach(filtered) { item in
                                NavigationLink { ItemDetailView(item: item) } label: { ItemCard(item: item) }
                                    .buttonStyle(.plain)
                            }
                        }
                    }
                    Label("Encrypted here. Opened by you.", systemImage: "lock.shield")
                        .font(.caption2).foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(.vertical, 16)
                }
                .padding(24).frame(maxWidth: 720).frame(maxWidth: .infinity)
            }
            .background(LatchStyle.background)
            .toolbar(.hidden, for: .navigationBar)
            .safeAreaInset(edge: .bottom) {
                PrimaryButton(title: "Add something private", symbol: "plus") { addMenu = true }
                    .padding(.horizontal, 24).padding(.top, 12).padding(.bottom, 8)
                    .background(LatchStyle.background.opacity(0.97))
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
        HStack {
            Text("latch").font(.system(size: 32, weight: .regular, design: .serif))
            Spacer()
            Button { store.lock() } label: {
                Image(systemName: "lock").frame(width: 43, height: 43).background(LatchStyle.card, in: Circle())
            }.accessibilityLabel("Lock vault now")
            Button { settings = true } label: {
                Image(systemName: "slider.horizontal.3").frame(width: 43, height: 43).background(LatchStyle.card, in: Circle())
            }.accessibilityLabel("Vault settings")
        }
    }

    private var backupCard: some View {
        Button { settings = true } label: {
            HStack(spacing: 14) {
                Image(systemName: store.preferences.cloudBackup ? "icloud" : "iphone").font(.system(size: 24, weight: .ultraLight))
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
            .background(LatchStyle.card, in: RoundedRectangle(cornerRadius: 20))
        }.buttonStyle(.plain)
    }

    private var searchField: some View {
        HStack {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Find something", text: $search).font(.subheadline).onChange(of: search) { _, _ in store.activity() }
        }.padding(14).background(LatchStyle.card, in: RoundedRectangle(cornerRadius: 14))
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
        Button { filter = kind } label: {
            Text(label).font(.footnote.weight(.medium)).padding(.horizontal, 19).padding(.vertical, 11)
                .foregroundStyle(filter == kind ? Color(uiColor: .systemBackground) : Color.primary)
                .background(filter == kind ? Color.primary : LatchStyle.card, in: Capsule())
        }.accessibilityAddTraits(filter == kind ? .isSelected : [])
    }

    private var emptyState: some View {
        VStack(spacing: 17) {
            Image(systemName: search.isEmpty ? "square.stack.3d.up" : "magnifyingglass")
                .font(.system(size: 33, weight: .ultraLight)).padding(.top, 22)
            Text(search.isEmpty ? "Room for what matters." : "Nothing here yet.")
                .font(.system(size: 23, weight: .regular, design: .serif))
            Text(search.isEmpty ? "Add a photo, write a note, or bring a file.\nYour originals stay where they are." : "Try another name or category.")
                .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                .padding(.bottom, 22)
        }
        .frame(maxWidth: .infinity, minHeight: 220)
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
    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack {
                Image(systemName: item.kind.symbol).font(.system(size: 25, weight: .ultraLight))
                Spacer()
                Image(systemName: "arrow.up.right").font(.system(size: 10)).foregroundStyle(.secondary)
            }.frame(height: 52, alignment: .top)
            Text(item.name).font(.subheadline.weight(.medium)).lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
            Text(item.createdAt.formatted(date: .abbreviated, time: .omitted))
                .font(.caption2).foregroundStyle(.secondary)
        }
        .padding(18).frame(maxWidth: .infinity, minHeight: 170, alignment: .topLeading)
        .background(LatchStyle.card, in: RoundedRectangle(cornerRadius: 20))
        .accessibilityElement(children: .combine)
    }
}
