import SwiftUI

enum LatchStyle {
    static let background = Color(uiColor: .systemGroupedBackground)
    static let card = Color(uiColor: .secondarySystemGroupedBackground)
    static let muted = Color.secondary
    static let line = Color.primary.opacity(0.10)
}

struct PrimaryButton: View {
    let title: String
    var symbol: String? = nil
    var busy = false
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                if busy { ProgressView().tint(Color(uiColor: .systemBackground)) }
                Text(title).font(.system(size: 16, weight: .semibold))
                if let symbol = symbol { Image(systemName: symbol).font(.system(size: 15, weight: .semibold)) }
            }
            .frame(maxWidth: .infinity, minHeight: 54)
            .foregroundStyle(Color(uiColor: .systemBackground))
            .background(Color.primary, in: Capsule())
        }
        .disabled(busy)
        .accessibilityLabel(title)
    }
}

struct Eyebrow: View {
    let text: String
    var body: some View {
        Text(text.uppercased()).font(.system(size: 10, weight: .semibold)).tracking(2.4).foregroundStyle(.secondary)
    }
}

struct KeyArtwork: View {
    var compact = false
    var body: some View {
        ZStack {
            Circle().stroke(LatchStyle.line, lineWidth: 1).frame(width: compact ? 154 : 248)
            Circle().stroke(LatchStyle.line, style: StrokeStyle(lineWidth: 1, dash: [2, 7])).frame(width: compact ? 126 : 204)
            RoundedRectangle(cornerRadius: compact ? 25 : 35)
                .fill(LatchStyle.card)
                .frame(width: compact ? 96 : 142, height: compact ? 96 : 142)
                .shadow(color: .black.opacity(0.06), radius: 25, y: 12)
                .overlay {
                    Image(systemName: "lock").font(.system(size: compact ? 32 : 48, weight: .ultraLight))
                }
                .rotationEffect(.degrees(-8))
            Circle().fill(Color.primary).frame(width: 7, height: 7).offset(x: compact ? 71 : 118, y: compact ? -28 : -40)
        }
        .frame(maxWidth: .infinity)
        .frame(height: compact ? 170 : 270)
        .accessibilityHidden(true)
    }
}

struct InfoRow: View {
    let symbol: String
    let title: String
    let detail: String
    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            Image(systemName: symbol).font(.system(size: 20, weight: .light)).frame(width: 28).padding(.top, 2)
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(detail).font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

struct ErrorText: View {
    let message: String?
    var body: some View {
        if let message = message {
            Label(message, systemImage: "exclamationmark.circle")
                .font(.footnote).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
                .padding(14).frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.red.opacity(0.07), in: RoundedRectangle(cornerRadius: 16))
                .accessibilityLabel("Error: \(message)")
        }
    }
}

struct PINField: View {
    var title = "PIN"
    @Binding var text: String
    var body: some View {
        SecureField(title, text: $text)
            .keyboardType(.numberPad)
            .textContentType(.none)
            .font(.system(size: 22, weight: .medium, design: .monospaced))
            .padding(18)
            .background(LatchStyle.card, in: RoundedRectangle(cornerRadius: 16))
            .onChange(of: text) { _, value in text = String(value.filter { $0.isASCII && $0.isNumber }.prefix(64)) }
    }
}

struct SheetScaffold<Content: View>: View {
    let title: String
    private let content: Content
    @Environment(\.dismiss) private var dismiss

    init(title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) { content }
                    .padding(24).frame(maxWidth: 560)
                    .frame(maxWidth: .infinity)
            }
            .background(LatchStyle.background)
            .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
        }
    }
}
