import SwiftUI
import UniformTypeIdentifiers
import PDFKit
import UIKit

struct ItemDetailView: View {
    let item: VaultItem
    @EnvironmentObject private var store: VaultStore
    @Environment(\.dismiss) private var dismiss
    @State private var data: Data?
    @State private var error: String?
    @State private var confirmDelete = false
    @State private var export = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                Eyebrow(text: item.kind.title)
                Text(item.name).font(.system(size: 30, weight: .regular, design: .serif)).textSelection(.enabled)
                Text(item.createdAt.formatted(date: .abbreviated, time: .shortened))
                    .font(.caption).foregroundStyle(.secondary)
                if let data = data {
                    if let image = UIImage(data: data) {
                        Image(uiImage: image).resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: 20))
                    } else if UTType(item.contentType)?.conforms(to: .pdf) == true {
                        PrivatePDF(data: data).frame(height: 500).clipShape(RoundedRectangle(cornerRadius: 16))
                    } else if item.byteCount <= 1_000_000,
                              item.kind == .note || UTType(item.contentType)?.conforms(to: .text) == true,
                              let text = String(data: data, encoding: .utf8) {
                        Text(text).font(.body).lineSpacing(7).textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading).padding(22)
                            .background(LatchStyle.card, in: RoundedRectangle(cornerRadius: 20))
                    } else {
                        ContentUnavailableView("Stored securely", systemImage: "doc.lock", description: Text("Export a copy to open this file in another app."))
                    }
                } else if error == nil { ProgressView().frame(maxWidth: .infinity) }
                ErrorText(message: error)
                Label("Visible only while this vault is unlocked.", systemImage: "lock.open")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .padding(24).frame(maxWidth: 720).frame(maxWidth: .infinity)
        }
        .background(LatchStyle.background)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("Export a copy", systemImage: "square.and.arrow.up") { export = true }
                    Button("Delete from vault", systemImage: "trash", role: .destructive) { confirmDelete = true }
                } label: { Image(systemName: "ellipsis.circle") }
            }
        }
        .task {
            do { data = try store.contents(item) }
            catch { self.error = error.localizedDescription }
        }
        .onDisappear { data = nil }
        .confirmationDialog("Delete this item from your vault?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete item", role: .destructive) {
                do { try store.delete(item); dismiss() }
                catch { self.error = error.localizedDescription }
            }
        } message: { Text("Earlier iCloud snapshots may still contain this item.") }
        .sheet(isPresented: $export) { ExportView(item: item) }
    }
}

private struct PrivatePDF: UIViewRepresentable {
    let data: Data
    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.document = PDFDocument(data: data)
        view.backgroundColor = .clear
        return view
    }
    func updateUIView(_ uiView: PDFView, context: Context) {}
    static func dismantleUIView(_ uiView: PDFView, coordinator: ()) { uiView.document = nil }
}

struct NoteComposerView: View {
    @EnvironmentObject private var store: VaultStore
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var text = ""
    @State private var error: String?

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 18) {
                Eyebrow(text: "Just for you")
                TextField("Give it a title", text: $title)
                    .font(.system(size: 30, weight: .regular, design: .serif))
                    .onChange(of: title) { _, value in title = String(value.prefix(240)); store.activity() }
                TextEditor(text: $text).scrollContentBackground(.hidden).font(.body)
                    .onChange(of: text) { _, _ in store.activity() }
                    .overlay(alignment: .topLeading) {
                        if text.isEmpty { Text("A thought worth keeping.").foregroundStyle(.tertiary).padding(.top, 8).padding(.leading, 5).allowsHitTesting(false) }
                    }
                ErrorText(message: error)
                Label("Encrypted when you save.", systemImage: "lock").font(.caption).foregroundStyle(.secondary)
            }.padding(24).background(LatchStyle.background)
                .navigationTitle("New note").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") {
                            do { try store.addNote(title: title, text: text); dismiss() }
                            catch { self.error = error.localizedDescription }
                        }.fontWeight(.semibold).disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
        }
        .privacyShield()
        .onDisappear { title = ""; text = "" }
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
    @EnvironmentObject private var store: VaultStore
    @Environment(\.dismiss) private var dismiss
    @State private var pin = ""
    @State private var error: String?
    @State private var document: VaultFileDocument?
    @State private var exporter = false

    var body: some View {
        SheetScaffold(title: "Export a copy") {
            Image(systemName: "square.and.arrow.up").font(.system(size: 38, weight: .ultraLight)).padding(.vertical, 12)
            Text("A copy outside\nyour vault.").font(.system(size: 35, weight: .regular, design: .serif))
            Text("The exported copy won't have Latch protection. Verify your PIN and physical key before choosing where to save it.")
                .font(.subheadline).foregroundStyle(.secondary)
            PINField(text: $pin)
            ErrorText(message: error)
            PrimaryButton(title: "Verify and choose location", symbol: "wave.3.right", busy: store.isBusy) {
                Task {
                    do {
                        try await store.authorize(pin: pin)
                        try store.requireRecentAuthorization()
                        document = VaultFileDocument(data: try store.contents(item))
                        pin = ""
                        exporter = true
                    } catch { self.error = error.localizedDescription; pin = "" }
                }
            }.disabled(pin.count < 6)
        }
        .privacyShield()
        .interactiveDismissDisabled(store.isBusy)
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
