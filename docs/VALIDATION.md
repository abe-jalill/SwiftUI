# Validation record

## Completed in the Windows workspace

- `python scripts/verify_project.py` checks Swift source references, Xcode objects, the shared scheme, plist files, entitlements, and assets.
- The generated `project.pbxproj` was parsed using the `xcode` 3.0.1 OpenStep project parser. Both `Latch` and `LatchTests` targets were found.
- Swift sources were parsed with the tree-sitter Swift grammar without syntax error or missing nodes, using the persistent Node validation runtime. This does not type-check Apple framework calls.
- `codemagic.yaml` parses and defines separate unsigned SwiftUI Preview and normal Debug/XCTest workflows. Preview is a separate Xcode configuration with a simulator-only sample-data path.
- Independent PBKDF2 and AES-GCM combined-format fixtures were computed using Python `hashlib` and `cryptography`, and passed in the native tests.
- All app-icon resources are opaque PNGs with the intended dimensions.
- The source ZIP is read back and checked against the current source files byte for byte.

## Native CI findings

The first macOS run compiled the normal app and tests with Xcode 16.4, and 14 of 15 original tests passed. The counter test attempted Keychain writes from an unsigned test host and failed. Counter storage is now injected for that unit test; the device app still defaults to `KeychainAttemptCounterStorage`. An additional test verifies that persistence failures deny access rather than silently resetting the counter. The real signed Keychain integration remains on the device checklist.

Commit `405fd4014a724653d9ed27459cfe2ec4689692fb` passed the complete [macOS workflow](https://github.com/abe-jalill/SwiftUI/actions/runs/52434879060): normal Debug compilation, 16 tests with zero failures, and the universal simulator Preview build. The workflow used Xcode 16.4. The remaining log warnings concerned stripping signed XCTest support libraries and skipped App Intents metadata; no App Intents dependency is intended.

The warm-white/orange responsive SwiftUI redesign at `d71aa7f1d006e1a705c6691782113f08d41a7c30` also passed the complete [macOS workflow](https://github.com/abe-jalill/SwiftUI/actions/runs/52439079579): normal app compilation, all 16 tests with zero failures, and the separate arm64/x86_64 simulator Preview build. No Swift source errors appeared in the completed job log. The same XCTest stripping and unused App Intents metadata warnings remain.

The redesigned project contains 21 Swift source references and 76 Xcode objects. Portable project validation and Swift syntax parsing passed. The main custom text/button color pairs were checked numerically: light accent 8.64:1, light body 15.39:1, light secondary 5.01:1, light button 8.76:1, dark accent 9.80:1, dark secondary 8.14:1, and dark button 6.75:1. These checks do not replace testing the rendered controls, materials, or accessibility behavior.

## Pending

- File-management source `9f0f45a18eeea2e12b2cf65bb2b180d1fd772b2b`: complete [native compilation, 33 tests, and simulator Preview build](https://github.com/abe-jalill/SwiftUI/actions/runs/52557485701). Portable validation passes for 27 Swift sources and 88 project objects, and syntax parsing reports zero errors. Earlier file-manager source `1579c25` compiled its app/test targets before its run was canceled for the newer source; its tests did not finish. Do not treat the earlier 16-test green run as validation of the new file manager.

- Visual verification on small and large iPhones, portrait/landscape, light/dark appearance, and accessibility text sizes. Compilation alone does not verify every layout.
- Real-iPhone NFC, Keychain, camera, lifecycle, and FileManager directory replacement tests.
- Configured CloudKit development and production backup/list/restore tests.
- Signing, TestFlight upload, device installation, accessibility/visual review, and independent security review.

This workspace has no Xcode/Apple SDK, connected iPhone, signing team, CloudKit container, or attached Cloud SwiftUI preview guest. Native compilation and test results come from the included macOS CI workflows.

## Optional syntax tooling

The iOS app has no third-party runtime dependencies. Development-only parsers can be installed into the ignored `.tooling` directory:

```sh
npm install --prefix .tooling --ignore-scripts --no-audit --no-fund web-tree-sitter@0.20.8 tree-sitter-wasms@0.1.13 xcode@3.0.1
node scripts/check_swift_syntax.cjs
```

On this Windows Node 24 setup, the CLI parser completed parsing and then crashed during process cleanup. The successful syntax result above was obtained in the persistent Node runtime instead. Do not treat the CLI's printed result alone as a passing process exit. Native Xcode tests remain the required check.
