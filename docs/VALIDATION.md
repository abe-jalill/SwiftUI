# Validation record

## Completed in the Windows workspace

- `python scripts/verify_project.py` checks Swift source references, Xcode objects, the shared scheme, plist files, entitlements, and assets.
- The generated `project.pbxproj` was parsed using the `xcode` 3.0.1 OpenStep project parser. Both `Latch` and `LatchTests` targets were found.
- Swift sources were parsed with the tree-sitter Swift grammar without syntax error or missing nodes, using the persistent Node validation runtime. This does not type-check Apple framework calls.
- `codemagic.yaml` parses and defines separate unsigned SwiftUI Preview and normal Debug/XCTest workflows. Preview is a separate Xcode configuration with a simulator-only sample-data path.
- Independent PBKDF2 and AES-GCM combined-format fixtures were computed using Python `hashlib` and `cryptography`, and included in the native tests. The Swift implementations still need to run those tests.
- All app-icon resources are opaque PNGs with the intended dimensions.
- The source ZIP is read back and checked against the current source files byte for byte.

## Native CI findings

The first macOS run compiled the normal app and tests with Xcode 16.4, and 14 of 15 original tests passed. The counter test attempted Keychain writes from an unsigned test host and failed. Counter storage is now injected for that unit test; the device app still defaults to `KeychainAttemptCounterStorage`. An additional test verifies that persistence failures deny access rather than silently resetting the counter. The real signed Keychain integration remains on the device checklist.

## Pending

- Native Swift compilation, linking, SwiftUI rendering, and compiler/concurrency warnings.
- The updated 16-test suite and the separate Preview build must pass in macOS CI.
- Real-iPhone NFC, Keychain, camera, lifecycle, and FileManager directory replacement tests.
- Configured CloudKit development and production backup/list/restore tests.
- Signing, TestFlight upload, device installation, accessibility/visual review, and independent security review.

This workspace has no Xcode/Apple SDK, connected iPhone, signing team, CloudKit container, or attached Cloud SwiftUI preview guest. Native verification will come from the included macOS CI workflows; a build has not yet been represented as successful without observing its result.

## Optional syntax tooling

The iOS app has no third-party runtime dependencies. Development-only parsers can be installed into the ignored `.tooling` directory:

```sh
npm install --prefix .tooling --ignore-scripts --no-audit --no-fund web-tree-sitter@0.20.8 tree-sitter-wasms@0.1.13 xcode@3.0.1
node scripts/check_swift_syntax.cjs
```

On this Windows Node 24 setup, the CLI parser completed parsing and then crashed during process cleanup. The successful syntax result above was obtained in the persistent Node runtime instead. Do not treat the CLI's printed result alone as a passing process exit. Native Xcode tests remain the required check.
