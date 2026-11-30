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

    private func enterTools() {
        let landing = app.buttons["Open Field Tools"].firstMatch
        if landing.waitForExistence(timeout: 10), landing.isHittable { landing.tap() }
        let english = app.buttons["English"].firstMatch
        if english.waitForExistence(timeout: 3), english.isHittable { english.tap() }
    }

    private func rotate(_ dir: UIDeviceOrientation, _ name: String, landscape: Bool) {
        XCUIDevice.shared.orientation = dir
        let stable = NSPredicate { _,_ in
            let rect = self.app.windows.firstMatch.frame
            return rect.width > 0 && (landscape ? rect.width > rect.height : rect.height > rect.width)
        }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: stable, object: nil)], timeout: 12), .completed)
        XCTAssertTrue(app.webViews.firstMatch.exists)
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
        let search = app.descendants(matching:.any).matching(NSPredicate(format:"label == %@", "Search equipment codes, symptoms, and brands")).firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 15), "Public equipment search not available")
        if !search.isHittable { app.swipeUp() }
        XCTAssertTrue(search.isHittable)
        search.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 8))
        search.typeText("QA17")
        rotate(.landscapeLeft, "keyboard-left", landscape: true)
        XCTAssertEqual(search.value as? String,"QA17")
        XCTAssertTrue(search.isHittable)
        rotate(.portrait, "keyboard-return", landscape: false)
        XCTAssertEqual(search.value as? String,"QA17")
    }
}
