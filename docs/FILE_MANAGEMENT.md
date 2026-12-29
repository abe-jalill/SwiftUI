# File management

## Add something

1. Tap **+** in the navigation bar or **Add a note, photo, or file** at the bottom.
2. Choose **Text note**, **Files**, **Pictures**, **Camera**, or **New folder**. Files and Pictures support up to 20 selections. Camera appears on devices with a camera.
3. Review the selection. Give a single item a name; write the body for a text note.
4. Tap **Save to** to choose the vault's top level or enter a folder. **New folder here** creates a child folder and opens it in the picker. Tap **Choose this folder** to confirm the destination.
5. Tap **Save to vault**. The progress screen reports preparation, encryption/saving, and the number actually saved. It uses an animated tray, progress bar, and completion transition; Reduce Motion is respected. This is a local import, not a simulated network upload.
6. Completion shows what succeeded and any item errors. **Retry unsaved items** retries only unsuccessful items. **Open folder** takes you to the destination; **Done** closes the sheet.

**Stop** cancels remaining work and keeps completed items. Cancellation is checked after asynchronous reads and before saving. Locking the vault invalidates the import session, so a stale picker or read cannot insert content into a later session. Foreground imports pause the idle timer; background locking and the privacy curtain still apply.

Imports leave originals in Photos/Files. The private camera writes directly to the vault. Existing names are kept; a new conflicting filename gets a numbered suffix.

## Browse and organize

- Tap a folder card to enter it. Native back navigation returns to the previous screen. The current folder path is visible.
- Use a visible **…** menu or a context menu on a file/folder. Files support rename, move, star/unstar, make a copy, export, share a copy, and Trash. Folders support open, add here, rename, move, star/unstar, details, and Trash.
- **Move to folder** opens the same destination picker. Selected folders and their descendants are excluded as destinations. Moves cannot create cycles or exceed 32 folder levels. Name collisions at the destination receive numbered suffixes.
- **Make a copy** duplicates a file in its existing folder with a separate identifier and encrypted object. Folder-tree duplication and clipboard cut/paste are not included.
- Open a note and choose **Edit note**. Saving preserves its identifier, creation date, folder, and star. Its new ciphertext is staged before the encrypted catalog is committed; an unsuccessful catalog save retains the original content.
- Choose **Select items** from browser options, then tap entries or **Select all**. The bottom bar offers move, star/unstar, and Trash; in Trash it offers restore and permanent delete. Selection applies to the visible results.
- Browser options include grid/list layout and file sorting by modification date, creation date, name, or size. Layout choice is remembered.
- Root search covers active files and folders throughout the vault. Searching inside a folder includes its descendants. Type filters at the vault root show that type across the vault. Global results show their folder path.
- **Recents** lists active items; **Starred** shows starred items and folders. Trash search covers its top-level entries; restoring a trashed folder includes the content deleted with it.

## Trash

Deleting normally moves content to encrypted Trash. It remains there until restored or permanently deleted and continues to count toward storage. Deleting a folder includes its active descendants. Previously deleted items retain their independent Trash entries.

Restore returns an entry to its original folder when available, otherwise to the vault's top level. Reused names receive a numbered suffix. Restoring a folder restores the items deleted with that folder, while independently deleted items stay in Trash.

**Empty Trash** removes all Trash entries, even if the current view is filtered. Permanent deletion asks for confirmation. Older iCloud snapshots may still contain earlier versions; removing a local item does not erase those snapshots.

## Sharing and backup

**Export a copy** saves through the native Files exporter. **Share a copy** opens the native iPhone share sheet. Both require a fresh PIN and NFC scan and warn that the outgoing copy is outside Latch protection. The share-sheet item provider is created from in-memory data; Latch does not create a plaintext sharing-cache directory. Receiving apps and the operating system manage the copies they receive.

Optional iCloud backup continues to store encrypted versioned snapshots, including folders, stars, edited notes, and Trash. This is a local vault with optional backup, not a Google Drive/Dropbox cloud-service replacement: public sharing links, shared cloud folders, real-time collaboration, automatic multi-device sync, per-file version-history UI, folder-tree copying, and bulk export/sharing are not implemented.

## Compatibility and limits

Catalog version 2 adds organization metadata. This app reads earlier version-one catalogs and keeps their items at the vault's top level. The next mutation writes version 2, which earlier app versions cannot read; do not downgrade after migrating. Earlier encrypted snapshots remain readable by this version.

Development limits are 1,000 items, 500 folders, 32 folder levels, 20 MB per item, 50 MB total content including Trash, and 20 selected items per import. Large-file streaming, resumable transfers, and broader media previews remain future work. File types without an in-app reader can be exported or shared to a compatible app.

The share provider follows Apple's [activity-items configuration API](https://developer.apple.com/documentation/uikit/uiactivityitemsconfiguration/init%28itemproviders%3A%29). Device-specific sharing targets, NFC, CloudKit, and rendered UI flows still need the acceptance checks in [DEVICE_TESTING.md](DEVICE_TESTING.md).
