import SwiftUI

struct SettingsView: View {
    var embedded = false
    @EnvironmentObject private var store: VaultStore
    @Environment(\.dismiss) private var dismiss
    @State private var addKey = false
    #if targetEnvironment(simulator)
    @State private var simulatorKey = ""
    #endif

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 15) {
                        Image(systemName: "lock.shield").font(.largeTitle.weight(.ultraLight)).foregroundStyle(LatchStyle.accent)
                        VStack(alignment: .leading, spacing: 5) {
                            Text("Your personal vault").font(.headline)
                            Text("\(store.keyCount) \(store.keyCount == 1 ? "physical key" : "physical keys") · Tag + PIN")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }.padding(.vertical, 12)
                }.listRowBackground(LatchStyle.card)
                Section("Locking") {
                    NavigationLink {
                        LockDelayView(background: true)
                    } label: { settingRow("After leaving", value: duration(store.preferences.lockDelay)) }
                    NavigationLink {
                        LockDelayView(background: false)
                    } label: { settingRow("When inactive", value: duration(store.preferences.idleDelay)) }
                    Button("Lock now", systemImage: "lock") { store.lock(); dismiss() }
                }.listRowBackground(LatchStyle.card)
                Section {
                    Button("Add a backup key", systemImage: "plus.circle") { addKey = true }.disabled(store.keyCount >= 16)
                    ForEach(store.header?.keys ?? []) { key in
                        Label(key.name, systemImage: "wave.3.right").font(.subheadline)
                    }
                } header: { Text("Physical keys") } footer: {
                    Text("All paired keys open this vault. To replace lost keys, lock the vault and choose recovery. Keep the recovery key you saved during setup.")
                }.listRowBackground(LatchStyle.card)
                Section {
                    Toggle("Encrypted iCloud backup", isOn: Binding(get: { store.preferences.cloudBackup }, set: { store.setCloudBackup($0) }))
                    if store.preferences.cloudBackup {
                        Button {
                            Task { await store.backupNow() }
                        } label: {
                            HStack {
                                Text(store.isBackingUp ? "Backing up…" : "Back up now")
                                Spacer()
                                if store.isBackingUp { ProgressView() }
                                else { Image(systemName: "arrow.clockwise.icloud") }
                            }
                        }.disabled(store.isBackingUp)
                        if let date = store.preferences.lastBackup {
                            LabeledContent("Last completed", value: date.formatted(date: .abbreviated, time: .shortened)).font(.footnote)
                        }
                        if let message = store.backupMessage { Text(message).font(.caption).foregroundStyle(.secondary) }
                    }
                } header: { Text("A second copy") } footer: {
                    Text("Optional versioned copies in your private iCloud storage. Only encrypted files and wrapped keys are uploaded. Turning this off keeps existing backups. Restore before creating a vault on a replacement iPhone.")
                }.listRowBackground(LatchStyle.card)
                Section("Appearance") {
                    Picker("Theme", selection: $store.preferences.appearance) {
                        ForEach(AppAppearance.allCases) { value in Text(value.label).tag(value.rawValue) }
                    }.pickerStyle(.menu).accessibilityIdentifier("settings.themePicker")
                }.listRowBackground(LatchStyle.card)
                #if targetEnvironment(simulator)
                Section {
                    Picker("Selected NFC key", selection: $simulatorKey) {
                        ForEach(store.header?.keys ?? []) { key in Text(key.name).tag(key.id.uuidString) }
                    }.pickerStyle(.menu)
                } header: { Text("Simulator hardware") } footer: {
                    Text("NFC is simulated on Simulator. Vault files, PIN checks, recovery and app functions use the normal persistent implementation. An iPhone uses real NFC.")
                }.listRowBackground(LatchStyle.card)
                #endif
                Section {
                    LabeledContent("Storage used", value: ByteCountFormatter.string(fromByteCount: Int64(store.usedBytes), countStyle: .file))
                    LabeledContent("Build", value: "\(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.2.0") (\(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "2"))")
                    Text("Imports leave the originals in Photos or Files. Private camera shots are saved directly to the vault. Exported copies are outside Latch protection.")
                        .font(.caption).foregroundStyle(.secondary)
                } header: { Text("On this iPhone") } footer: {
                    Text("This starter build supports one vault, files up to 20 MB, and 50 MB total. Ordinary NFC tags can be copied. Use test files until real-device and security validation are complete.")
                }.listRowBackground(LatchStyle.card)
            }
            .scrollContentBackground(.hidden).background(LatchStyle.background)
            .toggleStyle(.switch)
            .navigationTitle("Your settings").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if !embedded { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            }
            .sheet(isPresented: $addKey) { AddKeyView() }
            .onChange(of: store.preferences.appearance) { _, _ in store.activity() }
            #if targetEnvironment(simulator)
            .onAppear { simulatorKey = SimulatorHardware.selectedID?.uuidString ?? store.header?.keys.first?.id.uuidString ?? "" }
            .onChange(of: simulatorKey) { _, value in
                guard let id = UUID(uuidString: value) else { return }
                do { try SimulatorHardware.select(id); store.activity() }
                catch { store.errorMessage = error.localizedDescription }
            }
            #endif
        }
        .privacyShield()
    }

    private func settingRow(_ title: String, value: String) -> some View {
        LabeledContent(title, value: value)
    }

    private func duration(_ value: Double) -> String {
        if value == 0 { return "Instant" }
        if value >= 60 && value.truncatingRemainder(dividingBy: 60) == 0 { return "\(Int(value / 60)) min" }
        return "\(Int(value)) sec"
    }
}

struct LockDelayView: View {
    let background: Bool
    @EnvironmentObject private var store: VaultStore
    @State private var custom = ""
    @State private var error: String?

    private var selection: Binding<Double> {
        Binding(get: { background ? store.preferences.lockDelay : store.preferences.idleDelay }, set: {
            if background { store.preferences.lockDelay = $0 } else { store.preferences.idleDelay = $0 }
            store.activity()
        })
    }
    private var presets: [Double] { background ? [0, 5, 30, 300] : [60, 300, 900] }

    var body: some View {
        Form {
            Section {
                Picker("Lock delay", selection: selection) {
                    ForEach(presets, id: \.self) { value in
                        Text(value == 0 ? "Instant" : (value >= 60 ? "\(Int(value / 60)) minutes" : "\(Int(value)) seconds")).tag(value)
                    }
                    if !presets.contains(selection.wrappedValue) { Text("Custom: \(Int(selection.wrappedValue)) seconds").tag(selection.wrappedValue) }
                }.pickerStyle(.inline)
            } footer: {
                Text(background ? "Instant is the most private choice. A grace period lets you return without another PIN and tap; the vault key stays in memory during that period. Contents are hidden immediately." :
                    "The vault locks after this much time without interaction while you're using it.")
            }
            Section("Custom") {
                TextField("Seconds", text: $custom).keyboardType(.numberPad)
                Button("Use custom duration") {
                    let minimum = background ? 0.0 : 15.0
                    guard let value = Double(custom), value.isFinite, (minimum...3_600).contains(value) else {
                        error = "Enter a duration from \(Int(minimum)) to 3,600 seconds."
                        return
                    }
                    selection.wrappedValue = value
                    error = nil
                }.disabled(custom.isEmpty)
                if let error = error { Text(error).font(.caption).foregroundStyle(.red) }
                Text("Current duration: \(Int(selection.wrappedValue)) seconds").font(.caption).foregroundStyle(.secondary)
            }
        }
        .scrollContentBackground(.hidden).background(LatchStyle.background)
        .navigationTitle(background ? "After leaving" : "When inactive").navigationBarTitleDisplayMode(.inline)
    }
}
