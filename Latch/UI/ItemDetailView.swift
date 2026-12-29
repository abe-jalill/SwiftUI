import SwiftUI
import UniformTypeIdentifiers
import PDFKit
import UIKit

struct ItemDetailView: View {
    private let initialItem: VaultItem
    init(item: VaultItem) { initialItem = item }
    @EnvironmentObject private var store: VaultStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var data: Data?
    @State private var image: UIImage?
    @State private var text: String?
    @State private var error: String?
    @State private var confirmDelete = false
    @State private var export = false
    @State private var shareCopy = false
    @State private var showInfo = false
    @State private var editNote = false
    @State private var rename = false
    @State private var move = false
    private var item: VaultItem { store.items.first(where: { $0.id == initialItem.id }) ?? initialItem }

    var body: some View {
        GeometryReader { geometry in
            let inset: CGFloat = geometry.size.width < 380 ? 16 : 24
            Group {
                if dynamicTypeSize.isAccessibilitySize {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 24) {
                            heading(compact: false)
                            preview.frame(height: max(360, geometry.size.height * 0.7))
                            FileInformation(item: item)
                        }.padding(inset)
                    }
                } else if geometry.size.width >= 760 {
                    HStack(alignment: .top, spacing: 28) {
                        preview.frame(maxWidth: .infinity, maxHeight: .infinity)
                        ScrollView {
                            VStack(alignment: .leading, spacing: 28) {
                                heading(compact: false)
                                FileInformation(item: item)
                            }
                        }.frame(width: 248)
                    }.padding(inset)
                } else {
                    VStack(alignment: .leading, spacing: 18) {
                        heading(compact: geometry.size.height < 430)
                        preview.frame(maxWidth: .infinity, maxHeight: .infinity)
                    }.padding(inset)
                }
            }
            .frame(maxWidth: 1320, maxHeight: .infinity).frame(maxWidth: .infinity)
        }
        .background(LatchStyle.background)
        .navigationTitle(item.kind == .note ? "Private note" : "Private file")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar(.visible, for: .tabBar)
        .safeAreaInset(edge: .bottom, spacing: 0) { actionBar }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("File information", systemImage: "info.circle") { showInfo = true }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    if item.kind == .note { Button("Edit note", systemImage: "square.and.pencil") { editNote = true } }
                    Button("Rename", systemImage: "pencil") { rename = true }
                    Button("Move to folder", systemImage: "folder") { move = true }
                    Button(item.isStarred ? "Remove star" : "Add to Starred", systemImage: "star") {
                        do { try store.setStarred([item.id], value: !item.isStarred) } catch { self.error = error.localizedDescription }
                    }
                    Button("Make a copy", systemImage: "doc.on.doc") {
                        do { try store.duplicate(item.id) } catch { self.error = error.localizedDescription }
                    }
                    Button("Export a copy", systemImage: "square.and.arrow.up") { export = true }
                    Button("Share a copy", systemImage: "paperplane") { shareCopy = true }
                    Button("File information", systemImage: "info.circle") { showInfo = true }
                    Button("Move to Trash", systemImage: "trash", role: .destructive) { confirmDelete = true }
                } label: { Image(systemName: "ellipsis").frame(minWidth: 32, minHeight: 44) }
                    .accessibilityLabel("File actions")
            }
        }
        .task(id: item.modifiedAt) {
            do {
                let contents = try store.contents(item)
                data = contents
                image = UIImage(data: contents)
                if image == nil, item.byteCount <= 1_000_000,
                   item.kind == .note || UTType(item.contentType)?.conforms(to: .text) == true {
                    text = String(data: contents, encoding: .utf8)
                }
            }
            catch { self.error = error.localizedDescription }
        }
        .onDisappear { data = nil; image = nil; text = nil }
        .alert("Couldn't complete that", isPresented: Binding(get: { error != nil && data != nil }, set: { if !$0 { error = nil } })) {
            Button("OK", role: .cancel) { error = nil }
        } message: { Text(error ?? "") }
        .confirmationDialog("Move this item to Trash?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Move to Trash", role: .destructive) {
                do { try store.delete(item); dismiss() }
                catch { self.error = error.localizedDescription }
            }
        } message: { Text("You can restore it from Trash. It stays encrypted and still counts toward storage.") }
        .sheet(isPresented: $export) { ExportView(item: item) }
        .sheet(isPresented: $shareCopy) { ExportView(item: item, sharing: true) }
        .sheet(isPresented: $editNote) { NoteComposerView(item: item) }
        .sheet(isPresented: $rename) { RenameItemView(item: item) }
        .sheet(isPresented: $move) {
            DestinationPicker(title: "Move to folder", actionTitle: "Move here", initialFolderID: item.folderID) { try store.move([item.id], to: $0) }
        }
        .sheet(isPresented: $showInfo) {
            SheetScaffold(title: "File information") {
                heading(compact: false)
                FileInformation(item: item)
            }.privacyShield()
        }
    }

    private func heading(compact: Bool) -> some View {
        VStack(alignment: .leading, spacing: compact ? 4 : 10) {
            if !compact { Eyebrow(text: item.kind == .note ? "A thought, kept safe" : "Kept just for you") }
            Text(item.name)
                .font(.system(compact ? .title3 : .title, design: .serif))
                .lineLimit(showInfo || dynamicTypeSize.isAccessibilitySize ? nil : (compact ? 1 : 3))
                .textSelection(.enabled)
                .accessibilityAddTraits(.isHeader)
            if !compact {
                Label(item.createdAt.formatted(date: .abbreviated, time: .omitted), systemImage: item.kind.symbol)
                    .font(.caption).foregroundStyle(LatchStyle.muted)
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var preview: some View {
        Group {
            if let data = data {
                if let image = image {
                    PrivatePhoto(image: image, name: item.name)
                } else if UTType(item.contentType)?.conforms(to: .pdf) == true {
                    PrivatePDF(data: data)
                } else if let text = text {
                    PrivateText(text: text)
                } else {
                    ScrollView {
                        VStack(spacing: 20) {
                            Image(systemName: "doc.badge.lock")
                                .font(.system(size: 52, weight: .ultraLight)).foregroundStyle(LatchStyle.accent)
                                .padding(28).background(LatchStyle.accentSoft, in: RoundedRectangle(cornerRadius: 28))
                            Text("Safely tucked away.").font(.system(.title2, design: .serif))
                            Text("This file doesn't have an in-app preview. Export a copy to open it in a compatible app.")
                                .font(.subheadline).foregroundStyle(LatchStyle.muted).multilineTextAlignment(.center)
                            Button("Export a copy", systemImage: "square.and.arrow.up") { export = true }
                                .buttonStyle(.bordered).controlSize(.large)
                        }.padding(28).frame(maxWidth: 480).frame(maxWidth: .infinity)
                    }
                }
            } else if let error = error {
                ScrollView { ErrorText(message: error).padding(24) }
            } else {
                ProgressView("Opening your file…").frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(LatchStyle.card)
        .clipShape(RoundedRectangle(cornerRadius: 24))
        .overlay(RoundedRectangle(cornerRadius: 24).stroke(LatchStyle.line, lineWidth: 1))
    }

    private var actionBar: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                exportButton.frame(maxWidth: .infinity)
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 16) {
                        Label {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Private by design").font(.caption.weight(.semibold))
                                Text("Encrypted on this iPhone").font(.caption2).foregroundStyle(LatchStyle.muted)
                            }
                        } icon: { Image(systemName: "lock.shield").foregroundStyle(LatchStyle.accent) }
                        .fixedSize(horizontal: true, vertical: false)
                        Spacer(minLength: 0)
                        exportButton.fixedSize(horizontal: true, vertical: false)
                    }
                    HStack(spacing: 12) {
                        Image(systemName: "lock.shield").foregroundStyle(LatchStyle.accent).accessibilityLabel("Encrypted file")
                        Spacer(minLength: 0)
                        exportButton
                    }
                }
            }
        }
        .padding(.horizontal, 20).padding(.vertical, 12)
        .frame(maxWidth: 1320).frame(maxWidth: .infinity)
        .background(LatchStyle.background)
        .overlay(alignment: .top) { Rectangle().fill(LatchStyle.line).frame(height: 1) }
    }

    private var exportButton: some View {
        Button { export = true } label: {
            Label("Export copy", systemImage: "square.and.arrow.up")
                .font(.subheadline.weight(.semibold)).padding(.vertical, 6)
                .frame(maxWidth: dynamicTypeSize.isAccessibilitySize ? .infinity : nil)
        }.buttonStyle(.borderedProminent).tint(LatchStyle.button).controlSize(.large)
    }
}

private struct PrivatePDF: UIViewRepresentable {
    let data: Data
    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.displayDirection = .vertical
        view.document = PDFDocument(data: data)
        view.backgroundColor = UIColor(LatchStyle.canvas)
        return view
    }
    func updateUIView(_ uiView: PDFView, context: Context) {}
    static func dismantleUIView(_ uiView: PDFView, coordinator: ()) { uiView.document = nil }
}

struct NoteComposerView: View {
    var item: VaultItem? = nil
    @EnvironmentObject private var store: VaultStore
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var text = ""
    @State private var error: String?
    @State private var expectedSession: UUID?

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 18) {
                Eyebrow(text: "Just for you")
                TextField("Give it a title", text: $title, axis: .vertical)
                    .font(.system(.title, design: .serif)).lineLimit(1...3)
                    .onChange(of: title) { _, value in title = String(value.prefix(240)); store.activity() }
                TextEditor(text: $text).scrollContentBackground(.hidden).font(.body).lineSpacing(6)
                    .onChange(of: text) { _, _ in store.activity() }
                    .overlay(alignment: .topLeading) {
                        if text.isEmpty { Text("A thought worth keeping.").foregroundStyle(.tertiary).padding(.top, 8).padding(.leading, 5).allowsHitTesting(false) }
                    }
                    .padding(16).background(LatchStyle.card, in: RoundedRectangle(cornerRadius: 22))
                    .overlay(RoundedRectangle(cornerRadius: 22).stroke(LatchStyle.line, lineWidth: 1))
                ErrorText(message: error)
                Label("Encrypted when you save.", systemImage: "lock").font(.caption).foregroundStyle(.secondary)
            }.padding(20).frame(maxWidth: 760).frame(maxWidth: .infinity)
                .background(LatchStyle.background)
                .navigationTitle(item == nil ? "New note" : "Edit note").navigationBarTitleDisplayMode(.inline)
                .keyboardDismissToolbar()
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") {
                            do {
                                if let item = item { try store.updateNote(item.id, title: title, text: text, expectedSession: expectedSession) }
                                else { try store.addNote(title: title, text: text) }
                                dismiss()
                            }
                            catch { self.error = error.localizedDescription }
                        }.fontWeight(.semibold).disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
        }
        .privacyShield()
        .task {
            expectedSession = store.sessionID
            if let item = item {
                do {
                    title = item.name
                    guard let content = String(data: try store.contents(item), encoding: .utf8) else { throw LatchError.message("This note isn't readable UTF-8 text.") }
                    text = content
                } catch { self.error = error.localizedDescription }
            }
        }
        .onDisappear { title = ""; text = ""; expectedSession = nil }
    }
}

struct VaultFileDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.data] }
    var data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw LatchError.invalidArchive }
        self.data = data
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

struct ExportView: View {
    let item: VaultItem
    var sharing = false
    @EnvironmentObject private var store: VaultStore
    @Environment(\.dismiss) private var dismiss
    @State private var pin = ""
    @State private var error: String?
    @State private var document: VaultFileDocument?
    @State private var exporter = false
    @State private var shareSheet = false

    var body: some View {
        SheetScaffold(title: sharing ? "Share a copy" : "Export a copy") {
            Image(systemName: "square.and.arrow.up").font(.system(size: 38, weight: .ultraLight)).padding(.vertical, 12)
            Text("A copy outside\nyour vault.").font(.system(.largeTitle, design: .serif))
            Text(sharing ? "The shared copy won't have Latch protection. Verify your PIN and physical key before choosing an app or recipient." :
                "The exported copy won't have Latch protection. Verify your PIN and physical key before choosing where to save it.")
                .font(.subheadline).foregroundStyle(.secondary)
            PINField(text: $pin)
            ErrorText(message: error)
            PrimaryButton(title: sharing ? "Verify and share" : "Verify and choose location", symbol: "wave.3.right", busy: store.isBusy) {
                Task {
                    do {
                        try await store.authorize(pin: pin)
                        try store.requireRecentAuthorization()
                        document = VaultFileDocument(data: try store.contents(item))
                        pin = ""
                        if sharing { shareSheet = true } else { exporter = true }
                    } catch { self.error = error.localizedDescription; pin = "" }
                }
            }.disabled(pin.count < 6)
        }
        .privacyShield()
        .interactiveDismissDisabled(store.isBusy)
        .sheet(isPresented: $shareSheet, onDismiss: { document = nil; dismiss() }) {
            if let document = document {
                ShareCopySheet(data: document.data, name: item.kind == .note ? item.name + ".txt" : item.name,
                               contentType: item.contentType) { shareSheet = false }.privacyShield()
            }
        }
        .fileExporter(isPresented: $exporter, document: document,
                      contentType: UTType(item.contentType) ?? .data,
                      defaultFilename: item.kind == .note ? item.name + ".txt" : item.name) { result in
            document = nil
            switch result {
            case .success: dismiss()
            case .failure(let error): self.error = error.localizedDescription
            }
        }
        .onDisappear { pin = ""; document = nil }
    }
}

/// Provides the authorized copy in memory; Latch doesn't create a plaintext sharing cache.
private struct ShareCopySheet: UIViewControllerRepresentable {
    let data: Data
    let name: String
    let contentType: String
    let completed: @MainActor () -> Void

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let provider = NSItemProvider()
        provider.suggestedName = name
        let payload = data
        let filename = name
        let finish = completed
        provider.registerDataRepresentation(forTypeIdentifier: UTType(contentType)?.identifier ?? UTType.data.identifier, visibility: .all) { completion in
            completion(payload, nil)
            return nil
        }
        let configuration = UIActivityItemsConfiguration(itemProviders: [provider])
        configuration.metadataProvider = { key in key == .title ? filename : nil }
        let controller = UIActivityViewController(activityItemsConfiguration: configuration)
        controller.completionWithItemsHandler = { _, _, _, _ in Task { @MainActor in finish() } }
        return controller
    }
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

struct VaultCamera: UIViewControllerRepresentable {
    let onImage: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }
    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: VaultCamera
        init(parent: VaultCamera) { self.parent = parent }
        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let image = info[.originalImage] as? UIImage { parent.onImage(image) }
            parent.dismiss()
        }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { parent.dismiss() }
    }
}
