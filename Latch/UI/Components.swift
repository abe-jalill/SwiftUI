import SwiftUI
import UIKit

enum LatchStyle {
    // Warm whites and deep burnt orange in light mode; each surface also has a dark counterpart.
    static let background = adaptive(0xFFFDFC, 0x171411)
    static let card = adaptive(0xFFFFFF, 0x241E19)
    static let canvas = adaptive(0xF8F2EC, 0x1C1713)
    // Raise the deep orange's brightness by 20% while preserving its hue.
    static let accent = adaptive(0x9A3D10, 0xF2AF80)
    static let accentSoft = adaptive(0xFBEEE3, 0x39271B)
    static let button = adaptive(0x9A3D10, 0xB54F1E)
    static let ink = adaptive(0x2C231C, 0xF8EFE7)
    static let muted = adaptive(0x796C61, 0xBAAA9C)
    static let line = adaptive(0xEDE2D9, 0x45362B)

    private static func adaptive(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(uiColor: UIColor { traits in
            let value = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat((value >> 16) & 255) / 255,
                           green: CGFloat((value >> 8) & 255) / 255,
                           blue: CGFloat(value & 255) / 255, alpha: 1)
        })
    }
}

struct PrimaryButton: View {
    let title: String
    var symbol: String? = nil
    var busy = false
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                if busy { ProgressView().tint(.white) }
                Text(title).font(.body.weight(.semibold)).multilineTextAlignment(.center)
                if let symbol = symbol { Image(systemName: symbol).font(.body.weight(.semibold)) }
            }
            .padding(.horizontal, 20).padding(.vertical, 16)
            .frame(maxWidth: .infinity, minHeight: 54)
        }
        .buttonStyle(.glassProminent).tint(LatchStyle.button)
        .controlSize(.large)
        .disabled(busy)
        .accessibilityLabel(title)
    }
}

struct Eyebrow: View {
    let text: String
    var body: some View {
        Text(text.uppercased()).font(.caption2.weight(.semibold)).foregroundStyle(LatchStyle.muted)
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
                    Image(systemName: "lock").font(.system(compact ? .title : .largeTitle).weight(.ultraLight)).foregroundStyle(LatchStyle.accent)
                }
                .rotationEffect(.degrees(-8))
            Circle().fill(LatchStyle.accent).frame(width: 7, height: 7).offset(x: compact ? 71 : 118, y: compact ? -28 : -40)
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
            Image(systemName: symbol).font(.title3.weight(.light)).foregroundStyle(LatchStyle.accent).frame(width: 28).padding(.top, 2)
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
            .font(.system(.title2, design: .monospaced).weight(.medium))
            .padding(18)
            .background(LatchStyle.card, in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(LatchStyle.line, lineWidth: 1))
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
            .keyboardDismissToolbar()
        }
    }
}

extension View {
    func keyboardDismissToolbar() -> some View {
        toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) }
            }
        }
    }
}
