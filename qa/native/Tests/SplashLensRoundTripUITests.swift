import XCTest

final class SplashLensRoundTripUITests: XCTestCase {
    let app = XCUIApplication(bundleIdentifier: "com.splashlens.app")

    override func setUpWithError() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        app.launch()
        XCTAssertTrue(app.webViews.firstMatch.waitForExistence(timeout: 30), "Native WKWebView did not open")
    }

    override func tearDownWithError() throws {
        XCUIDevice.shared.orientation = .portrait
    }

    private func capture(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "public-qa-" + name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func tapVisible(_ element: XCUIElement, timeout: TimeInterval = 12,
                            file: StaticString = #filePath, line: UInt = #line) {
        let exists = element.waitForExistence(timeout: timeout)
        if !exists { captureFailure() }
        XCTAssertTrue(exists, "Expected control missing", file: file, line: line)
        if !element.isHittable {
            for _ in 0..<4 {
                app.webViews.firstMatch.swipeUp()
                if element.isHittable { break }
            }
        }
        if !element.isHittable { captureFailure() }
        XCTAssertTrue(element.isHittable, "Control not reachable", file: file, line: line)
        element.tap()
    }

    private func enterTools() {
        // The installed store shell opens on Counter, not the marketing page.
        let ready = app.buttons["Errors"].firstMatch.waitForExistence(timeout: 30)
        if !ready { captureFailure() }
        XCTAssertTrue(ready, "Counter navigation unavailable at startup")
    }

    private func captureFailure() {
        let suffix = name.contains("Account") ? "account" : name.contains("Gallery") ? "gallery" : "search"
        // Fresh anonymous simulator only. Print presence, not an unrestricted accessibility dump.
        let labels = ["Counter","Errors","Scan","Verify email","Try again","Open Field Tools","Continue to camera","Pick Gallery"]
        for label in labels {
            let control = app.buttons[label].firstMatch
            print("public-control \(label): exists=\(control.exists) hittable=\(control.exists && control.isHittable)")
        }
        capture("failure-" + suffix)
    }

    private func assertStoreControls() {
        let p = NSPredicate(format: "label MATCHES[c] %@", ".*(checkout|subscribe now|buy now|start paid plan|restore purchases).*")
        let paid = app.buttons.matching(p).allElementsBoundByIndex + app.links.matching(p).allElementsBoundByIndex
        XCTAssertFalse(paid.contains(where: { $0.isHittable }), "Unexpected purchase/restore action in the Free Core shell")
    }

    private func rotate(_ dir: UIDeviceOrientation, _ name: String, landscape: Bool) {
        XCUIDevice.shared.orientation = dir
        let stable = NSPredicate { _,_ in
            let rect = self.app.windows.firstMatch.frame
            return rect.width > 0 && (landscape ? rect.width > rect.height : rect.height > rect.width)
        }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: stable, object: nil)], timeout: 12), .completed)
        XCTAssertTrue(app.webViews.firstMatch.exists)
        let nav = app.buttons["Errors"].firstMatch
        if !name.hasPrefix("keyboard") && !name.hasPrefix("account") {
            XCTAssertTrue(nav.isHittable)
            XCTAssertTrue(app.windows.firstMatch.frame.contains(nav.frame), "Bottom navigation clipped by screen edge")
        }
        capture(name)
    }

    func testActualWrapperRotatesAndReturnsToPortrait() {
        enterTools()
        let button = app.webViews.firstMatch.buttons.firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 25), "Hosted public UI did not load; a blank web view is not acceptance")
        rotate(.portrait, "portrait", landscape: false)
        rotate(.landscapeLeft, "landscape-left", landscape: true)
        rotate(.landscapeRight, "landscape-right", landscape: true)
        rotate(.portrait, "portrait-return", landscape: false)
    }

    func testPublicEquipmentSearchRetainsDraftThroughRotation() {
        enterTools()
        tapVisible(app.buttons["Errors"].firstMatch)
        let search = app.searchFields["Search equipment codes, symptoms, and brands"].firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 15), "Public equipment search not available")
        if !search.isHittable { app.swipeUp() }
        XCTAssertTrue(search.isHittable)
        search.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 8))
        search.typeText("E05")
        capture("keyboard-before-rotation")
        XCTAssertEqual(search.value as? String, "E05", "Typing changed the query before rotation")
        rotate(.landscapeLeft, "keyboard-left", landscape: true)
        XCTAssertEqual(search.value as? String,"E05")
        XCTAssertTrue(search.isHittable)
        rotate(.portrait, "keyboard-return", landscape: false)
        XCTAssertEqual(search.value as? String,"E05")
        let done = app.buttons["Done"].firstMatch
        if done.exists && done.isHittable { done.tap() }
        let result = app.buttons.matching(NSPredicate(format:"label BEGINSWITH[c] 'E05' AND label CONTAINS[c] 'flue' AND label CONTAINS[c] 'temperature'")).firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 12))
        assertStoreControls()
    }

    func testAccountKeepsUnsentDraft() {
        enterTools()
        tapVisible(app.buttons["Scan"].firstMatch)
        tapVisible(app.buttons.matching(NSPredicate(format: "label ==[c] 'account'")).firstMatch)
        tapVisible(app.buttons["Verify email"].firstMatch)
        let email = app.textFields.matching(NSPredicate(format:"label CONTAINS[c] 'Work email' OR placeholderValue == 'you@company.com'")).firstMatch
        tapVisible(email)
        email.typeText("qa@example.invalid")
        XCTAssertTrue(app.keyboards.firstMatch.exists)
        rotate(.landscapeRight, "account-right-draft", landscape: true)
        XCTAssertEqual(email.value as? String, "qa@example.invalid")
        rotate(.portrait, "account-return-draft", landscape: false)
        XCTAssertEqual(email.value as? String, "qa@example.invalid")
        // Never submit a form or trigger an email.
        let done = app.buttons["Done"].firstMatch
        if done.exists && done.isHittable { done.tap() }
        tapVisible(app.buttons["Not now"].firstMatch)
        assertStoreControls()
    }

    func testGalleryCancelAndManualRecovery() {
        enterTools()
        tapVisible(app.buttons["Scan"].firstMatch)
        let start = app.buttons["Continue to camera"].firstMatch
        if start.waitForExistence(timeout: 3) && start.isHittable { start.tap() }
        let picker = app.buttons["Pick Gallery"].firstMatch
        tapVisible(picker)
        let cancel = app.buttons["Cancel"].firstMatch
        XCTAssertTrue(cancel.waitForExistence(timeout: 10), "Native gallery did not open")
        capture("gallery-picker")
        cancel.tap()
        tapVisible(app.buttons["Code Lookup"].firstMatch)
        let field = app.textFields.matching(NSPredicate(format:"placeholderValue == 'Type a model number or equipment code'")).firstMatch
        tapVisible(field)
        field.typeText("E05")
        XCTAssertEqual(field.value as? String, "E05")
        capture("gallery-manual-recovery")
        assertStoreControls()
    }
}
