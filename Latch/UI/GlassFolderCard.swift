import SwiftUI

/// Native SwiftUI interpretation of the supplied layered glass-folder design.
/// Files are separate views behind a material front; no web view or React runtime.
struct GlassFolderCard: View {
    let kind: ItemKind
    let items: [VaultItem]
    var onBrowse: () -> Void
    var onAdd: () -> Void
    @State private var isOpen = false
    @State private var isHovering = false
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var dark: Bool { colorScheme == .dark }

    var body: some View {
        if dynamicTypeSize >= .xxxLarge {
            VStack(alignment: .leading, spacing: 18) {
                Label(kind.title, systemImage: kind.symbol).font(.title3.weight(.semibold))
                Text("\(items.count) private \(items.count == 1 ? "item" : "items")").foregroundStyle(LatchStyle.muted)
                Button("Browse folder", action: onBrowse).buttonStyle(.borderedProminent)
                Button("Add an item", systemImage: "plus", action: onAdd).buttonStyle(.bordered)
            }
            .padding(20).frame(maxWidth: .infinity, alignment: .leading)
            .background(LatchStyle.accentSoft, in: RoundedRectangle(cornerRadius: 22))
        } else { visualFolder }
    }

    private var visualFolder: some View {
        VStack(alignment: .leading, spacing: 12) {
            ZStack(alignment: .bottom) {
                Button {
                    withAnimation(reduceMotion ? nil : .spring(response: 0.45, dampingFraction: 0.78)) { isOpen.toggle() }
                } label: {
                    ZStack(alignment: .bottom) {
                        FolderBack()
                            .fill(LinearGradient(colors: [LatchStyle.accentSoft, LatchStyle.accent.opacity(0.22)], startPoint: .topLeading, endPoint: .bottomTrailing))
                            .overlay(FolderBack().stroke(LatchStyle.accent.opacity(0.16), lineWidth: 0.7))
                            .frame(height: 137)
                        ForEach(Array(items.prefix(3).enumerated()), id: \.element.id) { index, item in
                            paper(item: item, index: index)
                        }
                        RoundedRectangle(cornerRadius: 17)
                            .fill(.ultraThinMaterial)
                            .overlay {
                                RoundedRectangle(cornerRadius: 17)
                                    .fill(LinearGradient(colors: [LatchStyle.card.opacity(0.48), LatchStyle.accentSoft.opacity(0.68)], startPoint: .topLeading, endPoint: .bottomTrailing))
                            }
                            .overlay(RoundedRectangle(cornerRadius: 17).stroke(.white.opacity(dark ? 0.22 : 0.8), lineWidth: 0.8))
                            .overlay(alignment: .bottomLeading) {
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(kind.title).font(.subheadline.weight(.semibold)).foregroundStyle(LatchStyle.ink)
                                    Text("\(items.count) \(items.count == 1 ? "item" : "items")")
                                        .font(.caption).foregroundStyle(LatchStyle.muted).contentTransition(.numericText())
                                }
                                .padding(17)
                            }
                            .frame(height: 112)
                            .rotation3DEffect(.degrees(reduceMotion ? 0 : (isOpen ? -24 : isHovering ? -10 : 0)),
                                              axis: (x: 1, y: 0, z: 0), anchor: .bottom, perspective: 0.5)
                            .shadow(color: .black.opacity(dark ? 0.20 : 0.07), radius: 12, y: 8)
                    }
                    .frame(height: 175, alignment: .bottom)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(kind.title), \(items.count) items. \(isOpen ? "Close" : "Open") folder")
                .onHover { value in
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { isHovering = value }
                }
                Menu {
                    Button("Browse \(kind.title.lowercased())", systemImage: "folder") { onBrowse() }
                    Button("Add to folder", systemImage: "plus") { onAdd() }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 15, weight: .medium))
                        .frame(width: 44, height: 44).background(.thinMaterial, in: Circle())
                }
                .accessibilityLabel("\(kind.title) folder options")
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                .padding(.trailing, 8).padding(.bottom, 8)
            }
            if isOpen {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(items.prefix(3)) { item in
                        NavigationLink { ItemDetailView(item: item) } label: {
                            Label(item.name, systemImage: item.kind.symbol)
                                .font(.caption).lineLimit(2).frame(minHeight: 44)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }.buttonStyle(.plain)
                    }
                    Button(items.isEmpty ? "Add your first item" : "Browse all") { items.isEmpty ? onAdd() : onBrowse() }
                        .font(.caption.weight(.semibold)).frame(minHeight: 44).foregroundStyle(LatchStyle.accent)
                }.padding(.horizontal, 6)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    private func paper(item: VaultItem, index: Int) -> some View {
        let position = Double(index - 1)
        return RoundedRectangle(cornerRadius: 9)
            .fill(dark ? Color(white: 0.23 + Double(index) * 0.06) : Color(white: 0.99 - Double(index) * 0.04))
            .overlay(RoundedRectangle(cornerRadius: 9).stroke(Color.primary.opacity(0.07), lineWidth: 0.5))
            .overlay(alignment: .topLeading) {
                VStack(alignment: .leading, spacing: 8) {
                    Image(systemName: item.kind.symbol).font(.system(size: 17, weight: .light)).foregroundStyle(LatchStyle.accent)
                    Text(item.name).font(.system(size: 7, weight: .medium)).lineLimit(2)
                    RoundedRectangle(cornerRadius: 2).fill(Color.primary.opacity(0.10)).frame(height: 2)
                }.padding(12)
            }
            .frame(width: 109, height: 119)
            .rotationEffect(.degrees(reduceMotion ? 0 : position * (isOpen ? 8 : 2)))
            .offset(x: position * (isOpen ? 21 : 6), y: isOpen ? -44 : isHovering ? -20 : -11)
            .shadow(color: .black.opacity(0.06), radius: 3, y: 2)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

private struct FolderBack: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let width = rect.width
        let height = rect.height
        path.move(to: CGPoint(x: 0, y: 24))
        path.addQuadCurve(to: CGPoint(x: 12, y: 12), control: CGPoint(x: 0, y: 12))
        path.addLine(to: CGPoint(x: width * 0.37, y: 12))
        path.addQuadCurve(to: CGPoint(x: width * 0.48, y: 23), control: CGPoint(x: width * 0.43, y: 12))
        path.addLine(to: CGPoint(x: width - 12, y: 23))
        path.addQuadCurve(to: CGPoint(x: width, y: 35), control: CGPoint(x: width, y: 23))
        path.addLine(to: CGPoint(x: width, y: height - 15))
        path.addQuadCurve(to: CGPoint(x: width - 15, y: height), control: CGPoint(x: width, y: height))
        path.addLine(to: CGPoint(x: 15, y: height))
        path.addQuadCurve(to: CGPoint(x: 0, y: height - 15), control: CGPoint(x: 0, y: height))
        path.closeSubpath()
        return path
    }
}
