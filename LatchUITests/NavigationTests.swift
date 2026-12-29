import XCTest

final class NavigationTests: XCTestCase {
    private let pin = "781942"
    private var app: XCUIApplication!

    @MainActor
    func testNativeTabsPickersFolderSaveAndPersistentRelaunch() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        if app.buttons["Create your vault"].waitForExistence(timeout: 5) {
            tap(app.buttons["Create your vault"])
            enter(app.secureTextFields["Choose PIN"], pin)
            enter(app.secureTextFields["Confirm PIN"], pin)
            keyboardDone()
            tap(app.buttons["Continue"])
            let recovery = app.staticTexts["setup.recoveryKey"]
            XCTAssertTrue(recovery.waitForExistence(timeout: 5))
            let code = recovery.label.replacingOccurrences(of: "Recovery key: ", with: "")
            enter(app.descendants(matching: .any)["setup.recoveryConfirmation"].firstMatch, code)
            keyboardDone()
            tap(app.switches["I've stored it somewhere safe"])
            tap(app.buttons["I've saved my recovery key"])
            tap(app.buttons["Pair a blank tag"])
        } else { unlock() }

        let bar = app.tabBars.firstMatch
        XCTAssertTrue(bar.waitForExistence(timeout: 15))
        tap(bar.buttons["Keys"])
        XCTAssertTrue(app.navigationBars["Your keys"].waitForExistence(timeout: 5))
        capture("Native Keys tab")
        tap(bar.buttons["Settings"])
        XCTAssertTrue(app.navigationBars["Your settings"].waitForExistence(timeout: 5))
        tap(app.descendants(matching: .any)["settings.themePicker"].firstMatch)
        tap(app.buttons["White"])
        capture("Native Settings and theme picker")
        tap(bar.buttons["Vault"])
        let typePicker = app.segmentedControls["browser.typePicker"]
        XCTAssertTrue(typePicker.waitForExistence(timeout: 5))
        tap(typePicker.buttons["Photos"])
        XCTAssertTrue(typePicker.buttons["Photos"].isSelected)
        tap(typePicker.buttons["Notes"])
        XCTAssertTrue(typePicker.buttons["Notes"].isSelected)
        tap(typePicker.buttons["All"])
        capture("Native Vault tab and segmented picker")

        let suffix = UUID().uuidString.prefix(6)
        let folder = "Saved \(suffix)"
        let title = "A real note \(suffix)"
        tap(app.buttons["Add"])
        tap(app.buttons["Text note"])
        enter(app.descendants(matching: .any)["import.name"].firstMatch, title)
        enter(app.textViews["import.noteBody"], "This note must survive a full app relaunch.")
        keyboardDone()
        tap(app.buttons["import.destination"])
        tap(app.buttons["New folder here"])
        enter(app.textFields["folder.name"], folder)
        keyboardDone()
        tap(app.buttons["Create folder"])
        XCTAssertTrue(app.navigationBars[folder].waitForExistence(timeout: 5))
        tap(app.buttons["Choose this folder"])
        tap(app.buttons["Save to vault"])
        XCTAssertTrue(app.staticTexts["Safely tucked away."].waitForExistence(timeout: 10))
        tap(app.buttons["Open folder"])
        tap(app.staticTexts[title].firstMatch)
        XCTAssertTrue(app.staticTexts["This note must survive a full app relaunch."].waitForExistence(timeout: 5))
        XCTAssertTrue(bar.buttons["Settings"].isHittable, "File readers must keep the native tab bar usable")
        capture("Note reader with working native tab bar")
        tap(bar.buttons["Keys"])
        XCTAssertTrue(app.navigationBars["Your keys"].waitForExistence(timeout: 5))
        tap(bar.buttons["Vault"])
        XCTAssertTrue(app.staticTexts[title].firstMatch.waitForExistence(timeout: 5))

        app.terminate()
        app.launch()
        unlock()
        tap(app.staticTexts[folder].firstMatch)
        tap(app.staticTexts[title].firstMatch)
        XCTAssertTrue(app.staticTexts["This note must survive a full app relaunch."].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["UI PREVIEW · SAMPLE FILES · PIN 123456"].exists)
        capture("Persisted note after relaunch")
    }

    @MainActor private func unlock() {
        enter(app.secureTextFields["PIN"], pin)
        keyboardDone()
        tap(app.buttons["Tap key to unlock"])
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 15))
    }
    @MainActor private func enter(_ element: XCUIElement, _ text: String) {
        tap(element); element.typeText(text)
    }
    @MainActor private func tap(_ element: XCUIElement) {
        XCTAssertTrue(element.waitForExistence(timeout: 10))
        for _ in 0..<4 {
            if element.isHittable { break }
            app.swipeUp()
        }
        XCTAssertTrue(element.isHittable)
        element.tap()
    }
    @MainActor private func keyboardDone() {
        if app.keyboards.firstMatch.exists { tap(app.buttons["Done"].firstMatch) }
    }
    @MainActor private func capture(_ name: String) {
        let image = XCTAttachment(screenshot: app.screenshot())
        image.name = name; image.lifetime = .keepAlways; add(image)
    }
}
