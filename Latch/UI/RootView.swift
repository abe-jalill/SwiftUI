import SwiftUI
import UIKit

struct RootView: View {
    @EnvironmentObject private var store: VaultStore
    @Environment(\.scenePhase) private var scenePhase
    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        Group {
            if let message = store.startupError {
                ContentUnavailableView {
                    Label("Your vault needs attention", systemImage: "lock.trianglebadge.exclamationmark")
                } description: { Text(message) }
            } else if !store.hasVault {
                WelcomeView()
            } else if store.isUnlocked {
                VaultShellView().id(store.sessionID)
            } else {
                LockedView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(LatchStyle.background)
        #if LATCH_UI_PREVIEW && targetEnvironment(simulator)
        .safeAreaInset(edge: .top, spacing: 0) {
            Text("UI PREVIEW · SAMPLE FILES · PIN 123456")
                .font(.system(size: 9, weight: .medium)).tracking(0.8)
                .foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(.vertical, 7)
                .background(LatchStyle.background)
        }
        #endif
        .privacyShield()
        .simultaneousGesture(TapGesture().onEnded { store.activity() })
        .simultaneousGesture(DragGesture(minimumDistance: 12).onChanged { _ in store.activity() })
        .onChange(of: scenePhase) { _, phase in store.sceneChanged(phase) }
        .onReceive(timer) { _ in store.checkIdle() }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.protectedDataWillBecomeUnavailableNotification)) { _ in store.lock() }
        .alert("Couldn't complete that", isPresented: Binding(get: { store.errorMessage != nil }, set: { if !$0 { store.errorMessage = nil } })) {
            Button("OK", role: .cancel) { store.errorMessage = nil }
        } message: { Text(store.errorMessage ?? "") }
    }
}

struct PrivacyCurtain: View {
    var body: some View {
        ZStack {
            LatchStyle.background.ignoresSafeArea()
            VStack(spacing: 18) {
                Image(systemName: "lock").font(.system(size: 35, weight: .ultraLight))
                Text("latch").font(.system(size: 28, weight: .regular, design: .serif))
            }
        }
        .accessibilityLabel("Vault contents hidden")
    }
}

private struct PrivacyShield: ViewModifier {
    @EnvironmentObject private var store: VaultStore
    func body(content: Content) -> some View {
        content
            .accessibilityHidden(store.obscured)
            .overlay { if store.obscured { PrivacyCurtain() } }
    }
}

extension View {
    func privacyShield() -> some View { modifier(PrivacyShield()) }
}

struct WelcomeView: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var setup = false
    @State private var restore = false

    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                VStack(spacing: 0) {
                    if dynamicTypeSize.isAccessibilitySize {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("latch").font(.system(.largeTitle, design: .serif))
                            Eyebrow(text: "A physical kind of private")
                        }.frame(maxWidth: .infinity, alignment: .leading).padding(.bottom, 24)
                    } else { HStack {
                        Text("latch").font(.system(.largeTitle, design: .serif))
                        Spacer()
                        Eyebrow(text: "A physical kind of private")
                    }
                    .padding(.bottom, 34) }
                    KeyArtwork().padding(.vertical, 12)
                    Eyebrow(text: "Your key. Your space.").padding(.top, 28)
                    Text("Some things\nare just yours.")
                        .font(.system(.largeTitle, design: .serif))
                        .multilineTextAlignment(.center).lineSpacing(0)
                        .padding(.top, 15)
                    Text("A quiet home for your photos, notes, and files.\nOpened with a physical key and your PIN.")
                        .font(.subheadline).foregroundStyle(.secondary)
                        .multilineTextAlignment(.center).padding(.top, 18)
                    Spacer(minLength: 35)
                    PrimaryButton(title: "Create your vault", symbol: "arrow.right") { setup = true }
                    Button("Restore from iCloud") { restore = true }
                        .font(.footnote.weight(.medium)).padding(.top, 23)
                    Label("On your iPhone. No account needed.", systemImage: "iphone")
                        .font(.caption2).foregroundStyle(.secondary).padding(.top, 30)
                }
                .padding(28).frame(maxWidth: 560)
                .frame(minHeight: geometry.size.height)
                .frame(maxWidth: .infinity)
            }
        }
        .sheet(isPresented: $setup) { SetupView() }
        .sheet(isPresented: $restore) { RestoreView() }
    }
}

struct LockedView: View {
    @EnvironmentObject private var store: VaultStore
    @State private var pin = ""
    @State private var error: String?
    @State private var recovery = false

    var body: some View {
        ScrollView {
            VStack(spacing: 25) {
                Text("latch").font(.system(.largeTitle, design: .serif)).padding(.top, 24)
                KeyArtwork().padding(.top, 25)
                Eyebrow(text: "A space only you can open")
                Text("Welcome back.").font(.system(.largeTitle, design: .serif))
                Text("Enter your PIN, then tap your physical key.")
                    .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                PINField(text: $pin).padding(.top, 10)
                #if LATCH_UI_PREVIEW && targetEnvironment(simulator)
                Text("Demo PIN: 123456. Physical key scans are simulated.")
                    .font(.caption).foregroundStyle(.secondary)
                #endif
                ErrorText(message: error)
                PrimaryButton(title: "Tap key to unlock", symbol: "wave.3.right", busy: store.isBusy) {
                    Task {
                        error = nil
                        do { try await store.unlock(pin: pin); pin = "" }
                        catch { self.error = error.localizedDescription; pin = "" }
                    }
                }
                .disabled(pin.count < 6)
                Button("Lost your key or PIN?") { pin = ""; recovery = true }
                    .font(.footnote).padding(.top, 10)
                Label("Your files stay encrypted while locked.", systemImage: "lock.shield")
                    .font(.caption).foregroundStyle(.secondary).padding(.top, 20)
            }
            .padding(28).frame(maxWidth: 500).frame(maxWidth: .infinity)
        }
        .sheet(isPresented: $recovery) { RecoveryView() }
        .onDisappear { pin = "" }
    }
}
