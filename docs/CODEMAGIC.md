# SwiftUI preview from Windows

The repository contains two Codemagic workflows. Neither needs an Apple Developer account, signing certificates, an App Store Connect key, or TestFlight.

1. In Codemagic choose **Add application**, connect GitHub, and select this repository.
2. Choose the native iOS project type, then use the root `codemagic.yaml` configuration on `main`.
3. Select **Latch - SwiftUI simulator preview** (`swiftui-preview`) and start a build.
4. After a successful build, the artifacts include the native simulator `Latch.app` and `Latch-Simulator-Preview.zip`.
5. If Codemagic App Preview is enabled for your team, choose **Quick Launch** next to the `.app` artifact. Otherwise use your existing simulator-preview service and upload the zipped simulator app. The ZIP is not an IPA and cannot be installed on a physical iPhone.

Codemagic's integrated App Preview is a separate team feature with its own trial/billing. This project does not enable it, purchase minutes, or configure billing. See [Codemagic App Preview](https://docs.codemagic.io/yaml-distributing/app-preview/) for current availability.

## Preview behavior

- The `Preview` configuration compiles the actual SwiftUI app for iOS Simulator, using the same views as the device build.
- It opens into a temporary vault with sample photos, notes, and files. Samples are regenerated when the process restarts.
- The demo PIN is **123456**. Key scans are simulated only when **both** `LATCH_UI_PREVIEW` is defined and `targetEnvironment(simulator)` is true.
- Locking the preview and entering the demo PIN lets you test the locked flow. The recovery screen has a sample-key fill button.
- The preview has its own bundle identifier and no NFC/iCloud signing entitlements. Debug and Release device configurations retain real NFC + PIN requirements.
- iCloud controls do not upload in the preview unless a real supported container is configured; this workflow does not create one.

## Build validation

Run **Latch - native build and XCTest** (`native-tests`) to compile the normal Debug implementation and execute the native test suite. This is separate from Preview so mocked key scans cannot make security tests pass accidentally.

The shell uses `set -euo pipefail`: compiler or test failures remain failures even though output is written to a log. No signing step is included. Logs and XCTest results are preserved as artifacts.

Native build success must be established by a completed macOS build. Windows source parsing alone is not evidence that the app compiles against Apple's SDK.
