import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// The image stays in memory for this unlocked detail screen; no preview files are written.
struct PrivatePhoto: View {
    @EnvironmentObject private var store: VaultStore
    let image: UIImage
    let name: String
    @State private var zoom: CGFloat = 1
    @GestureState private var pinch: CGFloat = 1
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var scale: CGFloat { min(4, max(1, zoom * pinch)) }

    var body: some View {
        GeometryReader { geometry in
            ScrollView([.horizontal, .vertical]) {
                Image(uiImage: image)
                    .resizable().scaledToFit()
                    .frame(width: geometry.size.width * scale, height: geometry.size.height * scale)
                    .accessibilityLabel(name)
                    .accessibilityHint("Use the zoom controls to enlarge the photo, then scroll to pan.")
            }
            .background(LatchStyle.canvas)
            .onScrollPhaseChange { _, phase in if phase != .idle { store.activity() } }
            .simultaneousGesture(
                MagnificationGesture()
                    .updating($pinch) { value, state, _ in state = value }
                    .onEnded { value in zoom = min(4, max(1, zoom * value)) }
            )
            .onTapGesture(count: 2) { setZoom(zoom > 1 ? 1 : 2) }
            .onChange(of: geometry.size) { _, _ in zoom = 1 }
            .overlay(alignment: .bottomTrailing) { zoomControls.padding(14) }
        }
    }

    private var zoomControls: some View {
        HStack(spacing: 0) {
            Button { setZoom(zoom - 0.5) } label: {
                Image(systemName: "minus.magnifyingglass").frame(width: 44, height: 44)
            }.disabled(zoom <= 1).accessibilityLabel("Zoom out")
            Button { setZoom(1) } label: {
                Text("\(Int(scale * 100))%")
                    .font(.caption.monospacedDigit().weight(.medium)).frame(minWidth: 48, minHeight: 44)
            }.accessibilityLabel("Reset photo zoom").accessibilityValue("\(Int(scale * 100)) percent")
            Button { setZoom(zoom + 0.5) } label: {
                Image(systemName: "plus.magnifyingglass").frame(width: 44, height: 44)
            }.disabled(zoom >= 4).accessibilityLabel("Zoom in")
        }
        .buttonStyle(.plain)
        .background(.regularMaterial, in: Capsule())
        .overlay(Capsule().stroke(LatchStyle.line, lineWidth: 1))
    }

    private func setZoom(_ value: CGFloat) {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) { zoom = min(4, max(1, value)) }
    }
}

struct PrivateText: View {
    let text: String
    @EnvironmentObject private var store: VaultStore
    @State private var largeText = false

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Eyebrow(text: "Reading space")
                Spacer(minLength: 12)
                Button { largeText.toggle() } label: {
                    Image(systemName: "textformat.size").frame(minWidth: 44, minHeight: 44)
                        .background(largeText ? LatchStyle.accentSoft : Color.clear, in: RoundedRectangle(cornerRadius: 12))
                }
                .accessibilityLabel("Larger reading text")
                .accessibilityValue(largeText ? "On" : "Off")
            }.padding(.horizontal, 20).padding(.vertical, 8)
            Rectangle().fill(LatchStyle.line).frame(height: 1)
            ScrollView {
                Text(text)
                    .font(largeText ? .title3 : .body).lineSpacing(8)
                    .textSelection(.enabled)
                    .frame(maxWidth: 660, alignment: .leading)
                    .padding(24).frame(maxWidth: .infinity, alignment: .center)
            }
            .onScrollPhaseChange { _, phase in if phase != .idle { store.activity() } }
        }
    }
}

struct FileInformation: View {
    let item: VaultItem
    @EnvironmentObject private var store: VaultStore

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Label("Vault details", systemImage: "lock.shield")
                .font(.subheadline.weight(.semibold)).foregroundStyle(LatchStyle.accent)
            information("File type", value: UTType(item.contentType)?.localizedDescription ?? "File")
            information("Size", value: ByteCountFormatter.string(fromByteCount: Int64(item.byteCount), countStyle: .file))
            information("Folder", value: store.folderPath(item.folderID))
            information("Added", value: item.createdAt.formatted(date: .abbreviated, time: .shortened))
            information("Modified", value: item.modifiedAt.formatted(date: .abbreviated, time: .shortened))
            Divider().overlay(LatchStyle.line)
            Text("Contents are visible while your vault is unlocked. Exporting creates a separate copy outside Latch.")
                .font(.caption).foregroundStyle(LatchStyle.muted).fixedSize(horizontal: false, vertical: true)
        }
        .padding(20).frame(maxWidth: .infinity, alignment: .leading)
        .background(LatchStyle.accentSoft, in: RoundedRectangle(cornerRadius: 22))
    }

    private func information(_ title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.caption).foregroundStyle(LatchStyle.muted)
            Text(value).font(.subheadline).textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }.accessibilityElement(children: .combine)
    }
}
