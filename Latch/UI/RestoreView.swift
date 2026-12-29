import SwiftUI

struct RestoreView: View {
    @EnvironmentObject private var store: VaultStore
    @State private var snapshots: [CloudSnapshot] = []
    @State private var loading = true
    @State private var error: String?
    @State private var selected: CloudSnapshot?

    var body: some View {
        SheetScaffold(title: "Restore from iCloud") {
            Image(systemName: "arrow.down.icloud").font(.system(size: 40, weight: .ultraLight)).padding(.vertical, 10)
            Text("Bring your\nspace back.").font(.system(size: 35, weight: .regular, design: .serif))
            Text("Choose a snapshot from the same iCloud account. You'll still need its physical key and PIN, or its recovery key, to open it.")
                .font(.subheadline).foregroundStyle(.secondary)
            if loading { ProgressView("Looking for encrypted backups…").font(.footnote) }
            if !loading && snapshots.isEmpty && error == nil {
                Text("No snapshots found. Check that you're using the iCloud account you backed up with.").font(.subheadline).foregroundStyle(.secondary)
            }
            ForEach(snapshots) { snapshot in
                Button { selected = snapshot } label: {
                    HStack(spacing: 15) {
                        Image(systemName: "archivebox").font(.title3.weight(.light))
                        VStack(alignment: .leading, spacing: 5) {
                            Text(snapshot.createdAt.formatted(date: .abbreviated, time: .shortened)).font(.subheadline.weight(.medium))
                            Text(ByteCountFormatter.string(fromByteCount: snapshot.byteCount, countStyle: .file)).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "arrow.down").font(.footnote)
                    }.padding(18).background(LatchStyle.card, in: RoundedRectangle(cornerRadius: 18))
                }.buttonStyle(.plain).disabled(store.isBusy)
            }
            if store.isBusy { ProgressView("Restoring encrypted files…") }
            ErrorText(message: error)
            if !loading {
                Button("Check again", systemImage: "arrow.clockwise") { Task { await load() } }.font(.footnote)
            }
            Text("The 20 newest snapshots are shown. This copies a snapshot to your iPhone and leaves the cloud copy intact.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .task { await load() }
        .interactiveDismissDisabled(store.isBusy)
        .privacyShield()
        .confirmationDialog("Restore this snapshot?", isPresented: Binding(get: { selected != nil }, set: { if !$0 { selected = nil } }), titleVisibility: .visible) {
            if let selected = selected {
                Button("Restore encrypted vault") {
                    Task {
                        do { try await store.restore(selected) }
                        catch { self.error = error.localizedDescription }
                        self.selected = nil
                    }
                }
            }
        }
    }

    private func load() async {
        loading = true
        error = nil
        do { snapshots = try await store.cloud.list() }
        catch { self.error = error.localizedDescription }
        loading = false
    }
}
