# Latch

A native, iPhone-only SwiftUI vault opened with an NFC sticker and a separate PIN. Local storage is the default. Encrypted, versioned iCloud backups are optional.

**Status: native iPhone app, version 0.2.0.** Debug and Release use the same persistent app and onboarding. There is no separate sample-data configuration or fixed demo PIN. The build uses the current Apple SDK and requires iOS 26 or later. Native storage and UI interaction checks run in [GitHub Actions](https://github.com/abe-jalill/SwiftUI/actions). Device NFC/CloudKit/signing checks remain on the acceptance checklist.

## Included

- Native SwiftUI typed `Tab`/`TabView`, persistent visible tab bar, system Liquid Glass buttons, and native segmented/menu/inline `Picker` controls: Vault, Keys, Settings; native toggles, pickers, forms, sheets, navigation, and file export.
- Native layered glass folder cards, with material fronts, paper stacks, opening animation, and direct links to real vault items. The visual reference was supplied from [Glassmorphism Folder Cards by @kedhareswer](https://21st.dev/@kedhareswer/components/glass-folder-cards); no React runtime is used.
- Warm white surfaces with deep burnt-orange accents, a complementary dark theme, and system appearance. Adaptive grids, large-text layouts, native controls, and reduced-motion support.
- Setup: six-or-more-digit PIN, generated case-sensitive recovery key with full re-entry confirmation, blank tag pairing, and read-back verification.
- A single local vault containing photos, UTF-8 notes, and files. Import from Photos/Files, or capture a photo directly into the vault.
- A guided **+ → type → review/name → folder → save** flow, with multi-file/photo imports, preparation/saving progress, Stop, per-item errors, retry of unsaved items, and an Open folder completion action.
- User-created nested folders, folder creation inside the destination picker, rename, move, file copies, stars, Recents, global/type/folder search, and grid/list layouts with sorting.
- Multi-select move/star/unstar/Trash/restore/permanent delete. Trash is encrypted and retained until removed. Notes can be edited; edits preserve identity and commit a new encrypted blob before releasing the old one.
- Native share-sheet copies and file export both require fresh PIN + tag authentication. Shared/exported copies leave vault protection.
- A dedicated private reader: pinch/double-tap/button photo zoom, a scrolling PDF canvas, selectable notes with adjustable reading size, and file metadata. Compact, landscape, wide-window, and accessibility layouts use the available space. Export requires fresh PIN + tag authentication and explicitly creates an unprotected copy outside the vault.
- Multiple independent NFC keys for the same vault, up to 16. Each has its own random secret and key envelope.
- Recovery replaces all current tags, accepts a new PIN, rotates the random data key, and re-encrypts current items.
- Immediate or custom background locking; a separate idle timeout. App-switcher privacy cover, including sensitive sheets. Session checks reject stale imports and authentication results after locking.
- Optional CloudKit private-database snapshots with manual and debounced backup, status/error reporting, and a restore flow available before vault creation.
- XCTest coverage for cryptographic round trips, authenticated data, key rotation, recovery, metadata encryption, malformed archives, deletion, PIN validation, and auto-lock boundaries.

This build supports **one vault, 1,000 items, 500 folders, 32 folder levels, 20 MB per item, and 50 MB of content total including Trash**. Up to 20 files or pictures can be selected in one import. Read the [file-management guide](docs/FILE_MANAGEMENT.md) for the complete paths and limits. Shared cloud links, live collaboration, multi-device sync, and multiple independent vaults remain future work. No server, account registration, analytics, or third-party runtime packages are required.

## Open and configure

1. On a Mac with a compatible Xcode and iOS SDK, open `Latch.xcodeproj`. The minimum deployment target is iOS 26; use the current Xcode SDK.
2. Select the **Latch** app target. Under Signing & Capabilities choose your Apple Developer team and change `com.yourcompany.Latch` to your own unique bundle identifier, for example `com.yourname.Latch`.
3. Confirm **Near Field Communication Tag Reading** is enabled. Its reader format is NDEF. Provisioning a real NFC build requires the Apple Developer Program.
4. For optional iCloud backup, enable **iCloud → CloudKit**, create/select `iCloud.<your bundle identifier>`, and confirm the app build setting `CLOUDKIT_CONTAINER_IDENTIFIER` matches it. Its default value follows `PRODUCT_BUNDLE_IDENTIFIER`.
5. If testing local storage first without configuring iCloud, remove the iCloud capability and its two entitlements, retain NFC, and leave the placeholder cloud identifier. Backup will report that this build is not configured; local storage remains independent.
6. Keep `Info.plist`, `Latch.entitlements`, the privacy manifest, and the AppIcon asset in the target. They are already referenced by the project.

No credentials or developer team identifiers are committed. The app intentionally refuses to treat the placeholder CloudKit container as a working backup service.

## Build the app from Windows

Connect this repository to Codemagic and select **Latch - iPhone app** (`ios-app`). It uses `xcode: latest` and builds the actual Release app. The Simulator artifact is `Latch-Simulator.zip`, containing `Latch.app`. Use an iOS 26-or-newer Simulator; an iOS 16/17/18 host cannot run this build.

Create your own PIN and recovery key on first launch. Files and settings persist across app launches. The Simulator uses a persistent virtual NFC adapter because it has no physical NFC hardware; select virtual keys in Settings. Device binaries compile real Core NFC and protected Keychain counters. There is no device NFC bypass.

The `native-tests` workflow runs storage tests and an XCUITest that creates a vault, switches all three native tabs, operates the native segmented selector, creates a folder/note, checks that tabs work inside the reader, and verifies the note after relaunch. Screenshots and test results are retained. See [Codemagic setup](docs/CODEMAGIC.md).

## Test NFC on a real iPhone

NFC requires an installed app on an NFC-capable iPhone running iOS 26 or later. A browser preview or Simulator cannot test a physical tag.

**Directly from Xcode:** connect and trust the iPhone, enable Developer Mode if prompted, select it as the run destination, and choose Product → Run. This is the shortest development loop. It requires access to a Mac with Xcode and appropriate signing.

**Through TestFlight:** archive a signed build using Xcode or a configured macOS cloud build runner, upload it to your App Store Connect app, add yourself as an internal tester, and install it using Apple's TestFlight app. External testers need Apple's beta review. NFC then works on the real iPhone. Cloud builds replace owning a Mac, not the Apple Developer membership or signing setup. No cloud build runner or App Store Connect account has been configured by this project yet.

Start with three blank NTAG213/215/216 stickers: primary, backup, and replacement. Hold the top of the iPhone close to a single tag. The app writes an app-specific MIME NDEF record, so pairing and unlocking are initiated **inside the app**, with Apple's system scanning sheet. A tag does not automatically open the app in the background.

The tag payload is 74 bytes, plus NDEF metadata, and fits a standard NTAG213. The app verifies the written bytes. It refuses to overwrite nonempty tags, accepts an explicitly empty NDEF record, and distinguishes a zero-length-message error from connection or corruption errors. If setup is interrupted after a write but before the local vault is created, retry while the same setup is still open. After process termination, use another blank tag or deliberately erase the unused tag using a trusted NFC utility. Never erase the only key to a vault you still need.

## iCloud schema and TestFlight

The app uses only the configured container's **private database**. Records use this schema:

| Record type | Field | Type |
| --- | --- | --- |
| `LatchSnapshot` | `createdAt` | Date/Time |
| `LatchSnapshot` | `byteCount` | Int64 |
| `LatchSnapshot` | `payload` | Asset |

In CloudKit Console, configure the record type's `recordName` field as queryable and `createdAt` as sortable. Test backup/list/restore in the development environment. **Deploy the schema to Production before TestFlight**, whose builds use the production CloudKit environment. A missing index, quota problem, unavailable account, or network failure is shown as a backup error, not success.

Each successful backup appends a snapshot. The restore UI lists the newest 20; older versions are not deleted automatically. Backups consume the user's iCloud allowance. Disabling backup stops new scheduled work and keeps existing snapshots; an upload already accepted by CloudKit may finish. This is versioned backup, not multi-device synchronization. The UI never overwrites an existing local vault during restore.

## Storage and key design

- The local directory is `Application Support/LatchVault`, excluded from automatic OS/iCloud device backups. Explicit CloudKit backup is opt-in. Files use complete file protection and atomic file writes.
- A random 256-bit vault key encrypts the catalog and each item with Apple CryptoKit AES-GCM. Associated data binds each object to its format, vault UUID, and item UUID. Plaintext filenames and notes are inside the encrypted catalog. Object filenames are UUIDs.
- Every tag stores a separate random 256-bit secret and an identifier. A tag + PIN wrapping key is produced using CommonCrypto PBKDF2-HMAC-SHA256 with a random per-envelope salt and 600,000 rounds. It wraps the random vault key; it is not used directly as the file encryption key.
- A separate random 256-bit recovery secret, encoded as a case-sensitive 43-character base64url string with spaces, wraps the vault key through CryptoKit HKDF-SHA256 and AES-GCM. Recovery is intentionally an alternative to **both** tag and PIN. Keep it offline and separate from the phone.
- PINs, tag secrets, and unwrapped vault keys are not written to preferences, the local vault, or CloudKit. The tag secret necessarily exists on the ordinary readable NFC sticker.
- An app-local Keychain retry counter delays attempts after five failures. It is not a claim of hardware-enforced or offline-proof rate limiting. There is no automatic wipe.
- A background grace period retains the unlocked key in process memory; the default is instant lock. A monotonic elapsed-time check runs before displaying content on return. Background timers are best effort. Locking discards the app's references to keys and plaintext models; Swift/UIKit do not guarantee that every historical memory copy has been zeroed.
- Replacing a tag re-encrypts the current vault under a new random data key. It does not revoke access to previously downloaded files or earlier cloud backups. Atomic directory replacement is used only after the replacement snapshot is complete.
- Snapshots contain the wrapped-key header, sealed catalog, and sealed objects. They expose ordinary backup metadata such as size, date, and tag labels, but not plaintext item names/content or the factors needed to open them.

An ordinary sticker is **copyable** and is not a hardware security key. A short PIN and a copied tag should not be marketed as equivalent to a secure hardware authenticator. Use established Apple primitives and obtain independent implementation review before shipping private user data.

## Checks

Native tests, on a configured Mac:

```sh
xcodebuild -list -project Latch.xcodeproj
xcrun simctl list devices available
# Replace SIMULATOR_UUID with an available iPhone simulator identifier.
bash scripts/test-native.sh 'platform=iOS Simulator,id=SIMULATOR_UUID'
```

The Simulator runs the storage/crypto tests and lets you inspect onboarding and native controls. A normal build has **no simulated NFC unlock or production bypass**. The hardware-dependent setup/unlock steps require a real iPhone.

Portable tooling:

```sh
python3 scripts/generate_project.py  # regenerate after adding/removing Swift files
python3 scripts/verify_project.py    # project references, scheme, plist, resource checks
```

See `docs/DEVICE_TESTING.md` for the acceptance checklist, `docs/VALIDATION.md` for completed and pending checks, and `docs/ROADMAP.md` for the next slices. Native build/test results must be recorded separately from portable checks.
