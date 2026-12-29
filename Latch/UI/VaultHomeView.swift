import SwiftUI

struct VaultHomeView: View {
    @State private var path: [VaultLocation] = []
    var body: some View {
        NavigationStack(path: $path) {
            VaultBrowserView(location: .root, navigate: navigate)
                .navigationDestination(for: VaultLocation.self) { location in
                    VaultBrowserView(location: location, navigate: navigate)
                }
        }
    }
    private func navigate(_ location: VaultLocation) {
        if location == .root { path.removeAll() }
        else if path.last != location { path.append(location) }
    }
}

struct ItemCard: View {
    let item: VaultItem
    var folderPath: String? = nil
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Image(systemName: item.kind.symbol).font(.title2.weight(.light))
                    .foregroundStyle(LatchStyle.accent).frame(width: 48, height: 48)
                    .background(LatchStyle.accentSoft, in: RoundedRectangle(cornerRadius: 15))
                Spacer(minLength: 30)
            }
            Text(item.name).font(.subheadline.weight(.semibold)).lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let folderPath = folderPath { Label(folderPath, systemImage: "folder").font(.caption).foregroundStyle(LatchStyle.muted).lineLimit(2) }
            VStack(alignment: .leading, spacing: 4) {
                Text(ByteCountFormatter.string(fromByteCount: Int64(item.byteCount), countStyle: .file))
                Text(item.modifiedAt.formatted(date: .abbreviated, time: .omitted))
            }.font(.caption).foregroundStyle(LatchStyle.muted)
            if item.isStarred { Label("Starred", systemImage: "star.fill").font(.caption2).foregroundStyle(LatchStyle.accent) }
        }
        .padding(18).frame(maxWidth: .infinity, minHeight: 180, alignment: .topLeading)
        .background(LatchStyle.card, in: RoundedRectangle(cornerRadius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(LatchStyle.line, lineWidth: 1))
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens this item in the private reader")
    }
}
