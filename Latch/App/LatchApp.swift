import SwiftUI

@main
@MainActor
struct LatchApp: App {
    @StateObject private var store = VaultStore()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .preferredColorScheme(store.colorScheme)
                .tint(LatchStyle.accent)
                .foregroundStyle(LatchStyle.ink)
        }
    }
}
