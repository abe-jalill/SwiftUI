# Build the actual iPhone app

1. Connect `abe-jalill/SwiftUI` in Codemagic and use `codemagic.yaml` on `main`.
2. Choose **Latch - iPhone app** (`ios-app`). The workflow uses `xcode: latest`, requires an iOS SDK of 26 or newer, and builds the normal Release app.
3. Download `Latch-Simulator.zip` or use the `Latch.app` artifact in a current iOS Simulator host. The runtime must be iOS 26 or newer. This is an arm64 Simulator app, not a signed iPhone IPA.
4. Complete normal onboarding with your own PIN and recovery key. The app persists its encrypted vault across launches. Only the Simulator's NFC hardware is simulated. Real iPhone builds use Core NFC.

There is no `Preview` build configuration, disposable sample vault, automatic unlock, or demo PIN. The app has one bundle identifier and the standard Debug/Release configurations.

**Latch - native storage and UI interaction tests** (`native-tests`) runs the storage suite and a real XCUITest for tabs, selectors, folder/note creation, and relaunch persistence. It uses the same app, normal onboarding, and Simulator hardware adapter. It does not bypass authentication or inject a sample vault.

The app workflow also compiles the real `iphoneos` implementation without signing, to check device-only code. Installing on a physical iPhone or distributing through TestFlight still needs your Apple signing configuration. No credentials, team, paid service, or billing settings are added by this repository.

If a browser-hosted Simulator is used to run the `.app`, its provider may call that service an app preview. That describes the remote hosting service; the binary is the actual app. An older hosting runtime cannot display the latest system controls. Codemagic's hosting service is optional and is not enabled or purchased by this project.

Toolchain references: [Codemagic latest Xcode policy](https://docs.codemagic.io/specs/xcode-update-policy/) and [Apple's native Liquid Glass adoption guide](https://developer.apple.com/documentation/TechnologyOverviews/adopting-liquid-glass).
