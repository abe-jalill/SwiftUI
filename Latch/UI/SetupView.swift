import SwiftUI

struct SetupView: View {
    @EnvironmentObject private var store: VaultStore
    @State private var step = 0
    @State private var pin = ""
    @State private var confirmation = ""
    @State private var recoveryCode = ""
    @State private var recoveryCheck = ""
    @State private var error: String?
    @State private var acknowledged = false

    var body: some View {
        SheetScaffold(title: "Create your vault") {
            HStack(spacing: 6) {
                ForEach(0..<3) { index in Capsule().fill(index <= step ? Color.primary : LatchStyle.line).frame(height: 3) }
            }
            Eyebrow(text: "Step \(step + 1) of 3")
            if step == 0 { pinStep }
            else if step == 1 { recoveryStep }
            else { pairingStep }
            ErrorText(message: error)
            if step > 0 && !store.isBusy {
                Button("Back") { error = nil; step -= 1 }.font(.footnote)
            }
        }
        .interactiveDismissDisabled(store.isBusy)
        .privacyShield()
        .onDisappear { pin = ""; confirmation = ""; recoveryCode = ""; recoveryCheck = "" }
    }

    private var pinStep: some View {
        VStack(alignment: .leading, spacing: 22) {
            Text("A PIN that's\nonly yours.").font(.system(size: 35, weight: .regular, design: .serif))
            Text("Choose at least six digits. Use a different PIN from your iPhone passcode.")
                .font(.subheadline).foregroundStyle(.secondary)
            PINField(title: "Choose PIN", text: $pin)
            PINField(title: "Confirm PIN", text: $confirmation)
            PrimaryButton(title: "Continue", symbol: "arrow.right") {
                do {
                    try VaultCrypto.validatePIN(pin)
                    guard pin == confirmation else { throw LatchError.message("The two PINs don't match.") }
                    if recoveryCode.isEmpty { recoveryCode = try VaultCrypto.recoveryCode() }
                    error = nil
                    step = 1
                } catch { self.error = error.localizedDescription }
            }
        }
    }

    private var recoveryStep: some View {
        VStack(alignment: .leading, spacing: 22) {
            Text("Your spare way in.").font(.system(size: 35, weight: .regular, design: .serif))
            Text("Write this recovery key down and keep it away from your phone. It can replace both your tag and your PIN.")
                .font(.subheadline).foregroundStyle(.secondary)
            Text(recoveryCode)
                .font(.system(size: 21, weight: .medium, design: .monospaced)).lineSpacing(8)
                .padding(22).frame(maxWidth: .infinity, alignment: .leading)
                .background(LatchStyle.card, in: RoundedRectangle(cornerRadius: 20))
                .accessibilityLabel("Recovery key: \(recoveryCode)")
            Text("Uppercase and lowercase letters matter. Spaces are only for readability. This screen is shown during setup only.")
                .font(.caption).foregroundStyle(.secondary)
            TextField("Re-enter the complete recovery key", text: $recoveryCheck, axis: .vertical)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
                .font(.system(.footnote, design: .monospaced)).padding(16)
                .background(LatchStyle.card, in: RoundedRectangle(cornerRadius: 16))
            Toggle("I've stored it somewhere safe", isOn: $acknowledged).font(.footnote)
            PrimaryButton(title: "I've saved my recovery key", symbol: "arrow.right") {
                guard recoveryCheck.filter({ !$0.isWhitespace }) == recoveryCode.filter({ !$0.isWhitespace }) else {
                    error = "The recovery key doesn't match. Check each character and its case."
                    return
                }
                error = nil
                step = 2
            }
            .disabled(!acknowledged || recoveryCheck.isEmpty)
        }
    }

    private var pairingStep: some View {
        VStack(alignment: .leading, spacing: 22) {
            KeyArtwork(compact: true)
            Text("Meet your\nphysical key.").font(.system(size: 35, weight: .regular, design: .serif))
            Text("Use a blank, writable NFC sticker. We'll write a random secret to it and verify the result before creating your vault.")
                .font(.subheadline).foregroundStyle(.secondary)
            InfoRow(symbol: "house", title: "Give it a home", detail: "Inside a drawer or beside your desk. Keep it separate from your iPhone.")
            InfoRow(symbol: "lock", title: "A key and a PIN", detail: "The sticker alone won't open your vault. Ordinary NFC stickers can be copied, so keep your PIN private.")
            PrimaryButton(title: "Pair a blank tag", symbol: "wave.3.right", busy: store.isBusy) {
                Task {
                    error = nil
                    do { try await store.createVault(pin: pin, code: recoveryCode) }
                    catch { self.error = error.localizedDescription }
                }
            }
            Text("Local storage is on by default. You can enable encrypted iCloud backup in Settings.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

struct RecoveryView: View {
    @EnvironmentObject private var store: VaultStore
    @Environment(\.dismiss) private var dismiss
    @State private var code = ""
    @State private var pin = ""
    @State private var confirmation = ""
    @State private var error: String?
    @State private var acknowledged = false

    var body: some View {
        SheetScaffold(title: "Recover your vault") {
            KeyArtwork(compact: true)
            Text("A new key.\nYour same space.").font(.system(size: 35, weight: .regular, design: .serif))
            Text("Enter your recovery key, choose a new PIN, and pair a blank tag. Your current files will be encrypted again with a new vault key.")
                .font(.subheadline).foregroundStyle(.secondary)
            TextField("Recovery key", text: $code, axis: .vertical)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
                .font(.system(.body, design: .monospaced)).padding(16)
                .background(LatchStyle.card, in: RoundedRectangle(cornerRadius: 16))
            #if LATCH_UI_PREVIEW && targetEnvironment(simulator)
            Button("Use sample recovery key") { code = UIPreviewSupport.recoveryCode }
                .font(.footnote)
            #endif
            PINField(title: "New PIN", text: $pin)
            PINField(title: "Confirm new PIN", text: $confirmation)
            Toggle("Replace all currently paired tags", isOn: $acknowledged).font(.footnote)
            Text("Existing cloud backups keep their earlier keys. Keep your original recovery key; it still works after replacement.")
                .font(.caption).foregroundStyle(.secondary)
            ErrorText(message: error)
            PrimaryButton(title: "Pair replacement tag", symbol: "wave.3.right", busy: store.isBusy) {
                guard pin == confirmation else { error = "The two PINs don't match."; return }
                Task {
                    do { try await store.recoverAndReplace(code: code, pin: pin); dismiss() }
                    catch { self.error = error.localizedDescription }
                }
            }
            .disabled(!acknowledged || pin.count < 6 || code.isEmpty)
        }
        .interactiveDismissDisabled(store.isBusy)
        .privacyShield()
        .onDisappear { code = ""; pin = ""; confirmation = "" }
    }
}

struct AddKeyView: View {
    @EnvironmentObject private var store: VaultStore
    @Environment(\.dismiss) private var dismiss
    @State private var pin = ""
    @State private var verified = false
    @State private var error: String?

    var body: some View {
        SheetScaffold(title: "Add a backup key") {
            KeyArtwork(compact: true)
            Text("A second key.\nJust in case.").font(.system(size: 35, weight: .regular, design: .serif))
            Text(verified ? "Now scan a blank tag. Both keys will open this vault with your existing PIN." :
                "First, verify your existing PIN and physical key. Then we'll pair a second blank tag.")
                .font(.subheadline).foregroundStyle(.secondary)
            if !verified { PINField(title: "Current PIN", text: $pin) }
            ErrorText(message: error)
            PrimaryButton(title: verified ? "Pair blank tag" : "Verify current key", symbol: "wave.3.right", busy: store.isBusy) {
                Task {
                    error = nil
                    do {
                        if verified { try await store.addBackupTag(pin: pin); dismiss() }
                        else { try await store.authorize(pin: pin); verified = true }
                    } catch { self.error = error.localizedDescription; verified = false; pin = "" }
                }
            }
            .disabled(pin.count < 6)
            Text("Up to 16 keys can be paired with this vault. Store a backup key somewhere separate.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .interactiveDismissDisabled(store.isBusy)
        .privacyShield()
        .onDisappear { pin = "" }
    }
}
