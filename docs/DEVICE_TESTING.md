# Device acceptance checklist

Use disposable test files. Record the iPhone model, iOS version, build number, installation route (Xcode/TestFlight), tag chip, and CloudKit environment. Do not use a screen-only demo to mark NFC tests complete.

## Local vault

- [ ] Fresh launch shows onboarding with no sign-up requirement.
- [ ] PINs shorter than six ASCII digits and mismatched confirmations are rejected.
- [ ] Recovery confirmation checks the entire code and preserves character case.
- [ ] Pair a blank tag; cancel and retry; move the tag early; scan two tags; scan a tag with an existing URL. Existing data must never be overwritten.
- [ ] Add one note, one image from Photos, one image from the vault camera, a PDF, and another file type.
- [ ] Images from the vault camera do not appear in Photos. Imported originals remain where they were.
- [ ] Force-quit and reopen: the vault is locked. Correct tag + PIN opens the original data.
- [ ] Wrong PIN, unrelated tag, and modified tag payload do not unlock.
- [ ] Five failed PIN attempts trigger a retry delay; force-quitting does not immediately reset the counter.
- [ ] Export requires another PIN + tag scan, produces the correct file, and warns that the exported copy is outside the vault.
- [ ] Delete an item, reopen the app, and confirm the item stays deleted locally.
- [ ] Oversize files show the 20 MB limit without producing a broken catalog.

## SwiftUI and locking

- [ ] Vault/Keys/Settings use a native tab bar. Toggling the theme, iCloud switch, and lock pickers works with VoiceOver and larger text sizes.
- [ ] Test light/dark/system modes on small and large iPhones and in landscape.
- [ ] With instant locking, Home/app switching removes content and requires a new PIN + tap.
- [ ] With five-second grace, returning before five seconds resumes; returning at/after five seconds locks.
- [ ] Repeat after leaving the app for several minutes so iOS suspends it; lock correctness must not depend on a running timer.
- [ ] Open a note, recovery sheet, export sheet, and backup-key sheet, then open the app switcher. Snapshots must not expose their contents.
- [ ] Interrupt NFC with Home, a phone call, or device locking. A late callback must not reopen the vault.
- [ ] Start a Photos/Files import, leave long enough to lock, then finish picking. The stale result must not be saved into a subsequent session.
- [ ] Verify the idle timeout while reading, scrolling, typing, and interacting with native controls.
- [ ] Locking from Settings or the header dismisses sensitive views and sheets.

## Native UI layout checks (Simulator or iPhone)

These checks do not require an NFC sticker when using the separate simulator Preview configuration. They exercise the same SwiftUI screens as the normal app.

- [ ] Check a small iPhone, a standard iPhone, and a large iPhone in portrait and landscape. Folder cards scroll horizontally on narrow screens and fit across wider screens; the item grid adapts to the available width.
- [ ] Check light, dark, and system appearance. Light surfaces are warm white with a deep burnt-orange accent (`#80330D`); controls retain readable contrast in both themes.
- [ ] Check default text, the largest standard text size, and accessibility text sizes. Folder cards become stacked controls, the item grid becomes a single column, and long content can scroll.
- [ ] Open a portrait photo and a landscape photo. Pinch, double-tap, use the zoom buttons, pan, and rotate the phone. Reset returns to fit; zoom controls remain reachable.
- [ ] Open a multi-page PDF, scroll and pinch, and rotate the phone. The canvas uses the available height rather than a fixed preview height.
- [ ] Open a long note and a UTF-8 text file. Select text, change reading size, and verify the text scrolls independently of the navigation/actions.
- [ ] Open a file with a long name and a file without an in-app preview. File information, export, back navigation, and delete remain reachable.
- [ ] On a wide landscape screen, check the reader and information sidebar. On narrow screens, information opens in a native sheet and the action bar simplifies when necessary.
- [ ] Compose a long note with the keyboard open, including at larger text sizes. The title can wrap, the editor scrolls, and Save/Cancel remain in the native toolbar.
- [ ] Turn on Reduce Motion and VoiceOver. Folder opening and zoom controls remain usable without relying on animation or gestures alone.

## Keys and recovery

- [ ] Authenticate the primary tag + PIN, pair a second blank tag, and open the same files with either key.
- [ ] Recover using the written code, a new PIN, and a third blank tag.
- [ ] Verify existing files still open, the old tags fail against the current vault, and the original recovery code still works.
- [ ] Cancel recovery before writing, interrupt during writing, and simulate a low-storage write failure. The original vault must remain usable until replacement commits.
- [ ] A recovery code alone does not restore files that were never backed up.

## iCloud

- [ ] Without iCloud enabled, imports and local unlock make no CloudKit upload.
- [ ] Enable backup with a configured development container; verify a successful snapshot appears in the private database.
- [ ] Make changes and verify a new snapshot is appended, leaving the earlier one intact.
- [ ] Airplane mode, full iCloud quota, signed-out account, and missing indexes report failure without deleting local items.
- [ ] On a second installation using the same iCloud account, restore a snapshot before creating a new vault. It remains locked until authenticated.
- [ ] Confirm the snapshot's catalog, images, notes, and keys round-trip.
- [ ] Repeat backup/list/restore using TestFlight and the Production CloudKit schema.
- [ ] Restore an older snapshot after tag replacement; clearly confirm it uses that snapshot's earlier tag/PIN or the saved recovery key.
- [ ] Disable backup and confirm future local changes do not schedule uploads. Existing snapshots remain.

## Release gates

- [ ] Native `xcodebuild test` passes; review compiler warnings, concurrency diagnostics, and FileManager directory replacement behavior.
- [ ] Review file protection, Keychain access, abandoned pairing tags, temporary export data, snapshot quotas, and key lifetime with an iOS/security engineer.
- [ ] Complete the current App Store privacy and encryption-export declarations using the actual implementation. The bundled privacy manifest is a starting declaration, not a substitute for that review.
- [ ] Confirm backup retention/deletion controls and recovery documentation before a public release.
