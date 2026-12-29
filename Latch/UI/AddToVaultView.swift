import SwiftUI
import PhotosUI
import UniformTypeIdentifiers
import UIKit

struct AddToVaultView: View {
    var initialFolderID: UUID? = nil
    let onOpenFolder: (UUID?) -> Void
    @EnvironmentObject private var store: VaultStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var stage = Stage.choose
    @State private var source: Source?
    @State private var destination: UUID?
    @State private var chooseDestination = false
    @State private var createFolder = false
    @State private var createdFolderName: String?
    @State private var pickFiles = false
    @State private var pickPhotos = false
    @State private var takePhoto = false
    @State private var urls: [URL] = []
    @State private var photos: [PhotosPickerItem] = []
    @State private var cameraData: Data?
    @State private var name = ""
    @State private var note = ""
    @State private var expectedSession: UUID?
    @State private var error: String?
    @State private var pending: [Int] = []
    @State private var failures: [ImportFailure] = []
    @State private var savedCount = 0
    @State private var status = ""
    @State private var stopped = false
    @State private var task: Task<Void, Never>?

    private enum Stage { case choose, review, importing, finished }
    private enum Source { case note, files, photos, camera }
    private struct ImportFailure: Identifiable { let id: Int; let message: String }
    private var count: Int {
        switch source { case .files: return urls.count; case .photos: return photos.count; case .note, .camera: return 1; case nil: return 0 }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    switch stage {
                    case .choose: choices
                    case .review: review
                    case .importing: importing
                    case .finished: finished
                    }
                    ErrorText(message: error)
                }.padding(24).frame(maxWidth: 640).frame(maxWidth: .infinity)
            }
            .background(LatchStyle.background)
            .navigationTitle(stage == .choose ? "Add to vault" : (stage == .review ? "Review & save" : "Your import"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if stage == .importing { Button("Stop") { task?.cancel() } }
                    else if stage == .review { Button("Back") { clearDraft(); stage = .choose } }
                    else { Button("Close") { dismiss() } }
                }
            }
            .keyboardDismissToolbar()
        }
        .privacyShield().interactiveDismissDisabled(stage == .importing)
        .onAppear { if expectedSession == nil { destination = initialFolderID; expectedSession = store.sessionID } }
        .onDisappear { task?.cancel(); expectedSession = nil; clearDraft() }
        .sheet(isPresented: $chooseDestination) {
            DestinationPicker(initialFolderID: destination) { destination = $0 }
        }
        .sheet(isPresented: $createFolder) {
            FolderNameView(parentID: destination, onCreated: { folder in
                destination = folder.id; createdFolderName = folder.name; stage = .finished
            })
        }
        .sheet(isPresented: $takePhoto) {
            VaultCamera { image in
                guard let data = image.jpegData(compressionQuality: 0.9) else { error = "The camera photo couldn't be prepared."; return }
                cameraData = data; name = defaultPhotoName; stage = .review
            }.ignoresSafeArea().privacyShield()
        }
        .photosPicker(isPresented: $pickPhotos, selection: $photos, maxSelectionCount: 20, matching: .images)
        .onChange(of: photos) { _, value in
            if !value.isEmpty { name = defaultPhotoName; stage = .review }
        }
        .fileImporter(isPresented: $pickFiles, allowedContentTypes: [.item], allowsMultipleSelection: true) { result in
            do {
                let selected = try result.get()
                guard !selected.isEmpty else { return }
                guard selected.count <= 20 else { throw LatchError.message("Choose up to 20 files per import.") }
                urls = selected; name = selected.first?.lastPathComponent ?? "File"; stage = .review
            } catch { if (error as NSError).code != 3072 { self.error = error.localizedDescription } }
        }
    }

    private var choices: some View {
        VStack(alignment: .leading, spacing: 16) {
            Eyebrow(text: "1 of 2 · Choose what to add")
            Text("Make room for it.").font(.system(.largeTitle, design: .serif))
            Text("Choose something to keep, then choose where it belongs.").font(.subheadline).foregroundStyle(LatchStyle.muted)
            choice("Text note", detail: "Write something just for you", symbol: "square.and.pencil") { source = .note; name = ""; stage = .review }
            choice("Files", detail: "PDFs, documents, and other files · select several", symbol: "doc.badge.plus") { source = .files; pickFiles = true }
            choice("Pictures", detail: "Choose up to 20 from your photo library", symbol: "photo.on.rectangle.angled") { source = .photos; pickPhotos = true }
            if UIImagePickerController.isSourceTypeAvailable(.camera) {
                choice("Camera", detail: "Take a photo directly into your vault", symbol: "camera") { source = .camera; takePhoto = true }
            }
            Divider().padding(.vertical, 6)
            choice("New folder", detail: "Create a folder in \(store.folderPath(destination))", symbol: "folder.badge.plus") { createFolder = true }
            Text("Files stay on this iPhone. Imports leave the originals in Photos or Files. Up to 20 MB per item and 50 MB total, including Trash.")
                .font(.caption).foregroundStyle(LatchStyle.muted)
        }
    }

    private func choice(_ title: String, detail: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(alignment: .center, spacing: 16) {
                Image(systemName: symbol).font(.title2.weight(.light)).foregroundStyle(LatchStyle.accent)
                    .frame(width: 48, height: 52).background(LatchStyle.accentSoft, in: RoundedRectangle(cornerRadius: 16))
                VStack(alignment: .leading, spacing: 5) {
                    Text(title).font(.headline)
                    Text(detail).font(.caption).foregroundStyle(LatchStyle.muted)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(LatchStyle.accent)
            }.padding(16).frame(maxWidth: .infinity, alignment: .leading)
                .background(LatchStyle.card, in: RoundedRectangle(cornerRadius: 22))
                .overlay(RoundedRectangle(cornerRadius: 22).stroke(LatchStyle.line, lineWidth: 1))
        }.buttonStyle(.plain).accessibilityLabel(title).accessibilityHint(detail)
    }

    private var review: some View {
        VStack(alignment: .leading, spacing: 22) {
            Eyebrow(text: "2 of 2 · Choose a home")
            Text(source == .note ? "A thought worth keeping." : "Ready to tuck away.")
                .font(.system(.title, design: .serif))
            if count == 1 {
                TextField(source == .note ? "Note title" : "File name", text: $name, axis: .vertical)
                    .accessibilityIdentifier("import.name")
                    .font(.title3).textFieldStyle(.roundedBorder)
            } else {
                Label("\(count) \(source == .photos ? "pictures" : "files") selected", systemImage: source == .photos ? "photo.stack" : "doc.on.doc")
                    .font(.headline)
                if source == .files {
                    ForEach(urls.indices, id: \.self) { index in Text(urls[index].lastPathComponent).font(.caption).foregroundStyle(LatchStyle.muted) }
                }
            }
            if source == .note {
                TextEditor(text: $note).font(.body).lineSpacing(6).scrollContentBackground(.hidden)
                    .frame(minHeight: 180).padding(12).background(LatchStyle.card, in: RoundedRectangle(cornerRadius: 18))
                    .overlay(RoundedRectangle(cornerRadius: 18).stroke(LatchStyle.line, lineWidth: 1))
                    .accessibilityLabel("Note text")
                    .accessibilityIdentifier("import.noteBody")
            }
            if source == .camera, let cameraData = cameraData, let image = UIImage(data: cameraData) {
                Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 220).clipShape(RoundedRectangle(cornerRadius: 18))
            }
            DestinationRow(path: store.folderPath(destination)) { chooseDestination = true }.accessibilityIdentifier("import.destination")
            Text("You can open a folder or create a new one in the folder picker. Matching filenames get a number; existing files are kept.")
                .font(.caption).foregroundStyle(LatchStyle.muted)
            PrimaryButton(title: count == 1 ? "Save to vault" : "Save \(count) items", symbol: "arrow.down.to.line") { start() }
                .disabled(count == 0 || (source == .note && note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty))
        }
    }

    private var importing: some View {
        VStack(alignment: .leading, spacing: 24) {
            ZStack {
                Circle().fill(LatchStyle.accentSoft).frame(width: 100, height: 100)
                Image(systemName: "tray.and.arrow.down").font(.system(size: 36, weight: .light)).foregroundStyle(LatchStyle.accent)
                    .symbolEffect(.pulse, options: .repeating, isActive: !reduceMotion)
            }.frame(maxWidth: .infinity).padding(.vertical, 20)
            Text("Finding its place.").font(.system(.largeTitle, design: .serif))
            Text(status).font(.subheadline).foregroundStyle(LatchStyle.muted).accessibilityAddTraits(.updatesFrequently)
            ProgressView(value: Double(savedCount), total: Double(max(count, 1)))
                .tint(LatchStyle.accent).animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: savedCount)
            HStack {
                Text("\(savedCount) of \(count) saved").contentTransition(.numericText())
                Spacer()
                ProgressView()
            }.font(.caption)
            Label(store.folderPath(destination), systemImage: "folder").font(.caption).foregroundStyle(LatchStyle.muted)
            Text("Preparing each item, then encrypting and saving it locally. Stop keeps items already saved.").font(.caption).foregroundStyle(LatchStyle.muted)
        }
    }

    private var finished: some View {
        VStack(alignment: .leading, spacing: 22) {
            Image(systemName: pending.isEmpty ? "checkmark.circle.fill" : "exclamationmark.circle")
                .font(.system(size: 58, weight: .light)).foregroundStyle(LatchStyle.accent)
                .padding(24).background(LatchStyle.accentSoft, in: RoundedRectangle(cornerRadius: 28))
            Text(createdFolderName != nil ? "Your folder is ready." : (pending.isEmpty ? "Safely tucked away." : "Let's finish this."))
                .font(.system(.largeTitle, design: .serif))
            if let createdFolderName = createdFolderName { Text(createdFolderName).font(.headline) }
            else {
                Text("\(savedCount) \(savedCount == 1 ? "item" : "items") saved\(pending.isEmpty ? "." : "; \(pending.count) not saved.")")
                    .font(.headline)
            }
            Label(store.folderPath(destination), systemImage: "folder").font(.subheadline).foregroundStyle(LatchStyle.muted)
            if stopped { Text("Import stopped. Items already saved are in your vault.").font(.caption).foregroundStyle(LatchStyle.muted) }
            ForEach(failures) { failure in ErrorText(message: failure.message) }
            if !pending.isEmpty { PrimaryButton(title: "Retry unsaved items", symbol: "arrow.clockwise") { start(retry: true) } }
            PrimaryButton(title: "Open folder", symbol: "folder") { onOpenFolder(destination); dismiss() }
            Button("Done") { dismiss() }.font(.body.weight(.medium)).frame(maxWidth: .infinity, minHeight: 44)
        }.transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.96)))
    }

    private var defaultPhotoName: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH.mm.ss"
        return "Photo " + formatter.string(from: Date())
    }

    private func start(retry: Bool = false) {
        if !retry { pending = Array(0..<count); savedCount = 0 }
        failures = []; stopped = false; error = nil; stage = .importing
        task = Task { await runImport() }
    }

    @MainActor private func runImport() async {
        let session = expectedSession
        do { try store.beginImport(expectedSession: session) }
        catch { failures = [ImportFailure(id: -1, message: error.localizedDescription)]; stage = .finished; task = nil; return }
        defer { store.endImport(expectedSession: session) }
        let work = pending
        var unsaved = [Int]()
        for (position, index) in work.enumerated() {
            if Task.isCancelled { unsaved.append(contentsOf: work[position...]); stopped = true; break }
            do {
                guard expectedSession != nil, store.sessionID == expectedSession else { throw LatchError.locked }
                status = "Preparing item \(index + 1) of \(count)…"
                let payload = try await payload(at: index)
                try Task.checkCancellation()
                status = "Encrypting and saving \(payload.name)…"
                await Task.yield()
                try Task.checkCancellation()
                try store.addData(payload.data, name: payload.name, kind: payload.kind, contentType: payload.contentType,
                                  expectedSession: expectedSession, folderID: destination)
                savedCount += 1
            } catch is CancellationError {
                unsaved.append(contentsOf: work[position...]); stopped = true; break
            } catch {
                unsaved.append(index)
                failures.append(ImportFailure(id: index, message: "Item \(index + 1): \(error.localizedDescription)"))
                if !store.isUnlocked { unsaved.append(contentsOf: work.dropFirst(position + 1)); break }
            }
        }
        pending = unsaved
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.3)) { stage = .finished }
        task = nil
    }

    @MainActor private func payload(at index: Int) async throws -> ImportPayload {
        switch source {
        case .files:
            let url = urls[index]
            let result = try await Task.detached(priority: .userInitiated) { try VaultImport.readFile(url) }.value
            return ImportPayload(data: result.data, name: count == 1 ? name : result.name, kind: result.kind, contentType: result.contentType)
        case .photos:
            let photo = photos[index]
            guard let data = try await photo.loadTransferable(type: Data.self) else { throw LatchError.message("The photo couldn't be loaded.") }
            return ImportPayload(data: data, name: count == 1 ? name : "\(name) \(index + 1)", kind: .photo,
                                 contentType: photo.supportedContentTypes.first?.identifier ?? UTType.image.identifier)
        case .camera:
            guard let data = cameraData else { throw LatchError.message("The camera photo is no longer available.") }
            return ImportPayload(data: data, name: name, kind: .photo, contentType: UTType.jpeg.identifier)
        case .note:
            return ImportPayload(data: Data(note.utf8), name: name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Untitled note" : name,
                                 kind: .note, contentType: UTType.plainText.identifier)
        case nil: throw LatchError.message("Choose something to add first.")
        }
    }

    private func clearDraft() { urls = []; photos = []; cameraData = nil; name = ""; note = ""; source = nil; error = nil }
}
