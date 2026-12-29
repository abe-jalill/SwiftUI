import SwiftUI

/// Uses the platform tab bar, including the user's system accessibility and interaction settings.
struct VaultShellView: View {
    @EnvironmentObject private var store: VaultStore
    @State private var selection = 0

    var body: some View {
        TabView(selection: $selection) {
            VaultHomeView()
                .tabItem { Label("Vault", systemImage: "square.grid.2x2") }
                .tag(0)
            KeysView()
                .tabItem { Label("Keys", systemImage: "key.horizontal") }
                .tag(1)
            SettingsView(embedded: true)
                .tabItem { Label("Settings", systemImage: "slider.horizontal.3") }
                .tag(2)
        }
        .toolbarBackground(LatchStyle.background, for: .tabBar)
        .toolbarBackground(.visible, for: .tabBar)
        .onChange(of: selection) { _, _ in store.activity() }
    }
}

struct KeysView: View {
    @EnvironmentObject private var store: VaultStore
    @State private var addKey = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    Eyebrow(text: "A physical kind of private")
                    Text("A real set\nof keys.").font(.system(.largeTitle, design: .serif))
                    Text("Every key below opens your personal vault with your PIN.")
                        .font(.subheadline).foregroundStyle(.secondary)
                    ForEach(store.header?.keys ?? []) { key in
                        HStack(spacing: 18) {
                            Image(systemName: "wave.3.right").font(.title.weight(.ultraLight)).foregroundStyle(LatchStyle.accent)
                                .frame(width: 58, height: 62).background(LatchStyle.accentSoft, in: RoundedRectangle(cornerRadius: 16))
                            VStack(alignment: .leading, spacing: 6) {
                                Text(key.name).font(.subheadline.weight(.medium))
                                Text("Paired · Tag + PIN").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "checkmark.circle.fill").font(.body.weight(.light)).foregroundStyle(LatchStyle.accent)
                        }.padding(18).background(LatchStyle.card, in: RoundedRectangle(cornerRadius: 22))
                            .overlay(RoundedRectangle(cornerRadius: 22).stroke(LatchStyle.line, lineWidth: 1))
                    }
                    PrimaryButton(title: "Add a backup key", symbol: "plus") { addKey = true }.disabled(store.keyCount >= 16)
                    InfoRow(symbol: "house", title: "Keep a spare somewhere safe", detail: "A backup tag is another physical key. Store it away from your primary tag and your iPhone.")
                    InfoRow(symbol: "arrow.triangle.2.circlepath", title: "Lost a key?", detail: "Lock your vault and choose recovery to pair a replacement. Your recovery key lets you replace all currently paired tags.")
                }
                .padding(24).frame(maxWidth: 620).frame(maxWidth: .infinity)
            }
            .background(LatchStyle.background)
            .navigationTitle("Your keys").navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $addKey) { AddKeyView() }
        }
    }
}
