# Next slices

The first build deliberately uses one vault and multiple independent physical keys. It does not offer a fake switch for independent spaces before their encryption and routing are implemented.

1. Native build and real-device validation; fix SDK/concurrency/UI issues found there.
2. Small, well-defined UI test fixtures for the Simulator, injected into a temporary test repository rather than a production NFC bypass.
3. Larger-file streaming/resumable transfers. Note editing, multi-file imports, progress/Stop/retry, nested folders, organization, sharing, and recoverable Trash are implemented.
4. Backup history management: browse older snapshots, safely delete selected cloud versions, and show storage usage.
5. Multiple independent spaces, each with a separate random encryption key, tag access list, and explicit recovery scope. Optional master tag may hold access to several spaces through separate envelopes.
6. PIN changes, per-key revocation, recovery-key rotation, and clear effects on old backups.
7. Streaming authenticated file encryption and resumable backup for larger photos/documents and videos, using an established reviewed format.
8. Stronger hardware-authenticator option after the sticker-key experience has been validated.

No app locking/Screen Time, web vault, analytics, automatic sharing, decoy PIN, or screenshot-prevention claims are included in this build.
