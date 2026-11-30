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
        // Avoid leaving later tests on the scanner. Never reset the app or its storage.
        let decline = app.buttons["Use photo or lookup"].firstMatch
        if decline.exists && decline.isHittable { decline.tap() }
        let errors = app.buttons["Errors"].firstMatch
        if errors.exists && errors.isHittable { errors.tap() }
    }

    private func capture(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "public-qa-" + name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func tapVisible(_ element: XCUIElement, timeout: TimeInterval = 12,
                            file: StaticString = #filePath, line: UInt = #line) {
        dismissOptionalFieldFeedback()
        let exists = element.waitForExistence(timeout: timeout)
        if !exists { captureFailure() }
        XCTAssertTrue(exists, "Expected control missing", file: file, line: line)
        if !element.isHittable {
            for _ in 0..<4 {
                if element.frame.midY < app.windows.firstMatch.frame.midY {
                    app.webViews.firstMatch.swipeDown()
                } else {
                    app.webViews.firstMatch.swipeUp()
                }
                if element.isHittable { break }
            }
        }
        if !element.isHittable { captureFailure() }
        XCTAssertTrue(element.isHittable, "Control not reachable", file: file, line: line)
        element.tap()
    }

    private func dismissOptionalFieldFeedback() {
        // Only the named voluntary tester survey. Never send feedback or touch
        // the account sheet's similarly named cancel button.
        let close = app.buttons["Close feedback"].firstMatch
        guard close.exists else { return }
        if !close.isHittable {
            let done=app.toolbars.buttons["Done"].firstMatch
            if app.keyboards.firstMatch.exists && done.exists && done.isHittable { done.tap() }
            if !close.isHittable { app.webViews.firstMatch.swipeDown() }
        }
        if close.isHittable { close.tap() }
        else {
            let later=app.buttons["Not Now"].firstMatch
            if !later.isHittable { app.webViews.firstMatch.swipeUp() }
            XCTAssertTrue(later.isHittable,"Named feedback dialog has no reachable dismiss action")
            later.tap()
        }
        let gone=NSPredicate { _,_ in !close.exists }
        XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:gone,object:nil)],timeout:5),.completed)
    }

    private func enterTools() {
        // On repeat launches the last field tab may be Scan. A real consent sheet
        // covers the navigation; swiping the obscured nav isn't a user action.
        let nav = app.buttons["Counter mode"].firstMatch
        let decline = app.buttons["Use photo or lookup"].firstMatch
        let deadline = Date().addingTimeInterval(35)
        var requestedCounter=false
        repeat {
            dismissOptionalFieldFeedback()
            if decline.exists && decline.isHittable { decline.tap() }
            let intro = app.staticTexts["Pick what is in front of you."].firstMatch
            if intro.exists && nav.exists && nav.isHittable && app.windows.firstMatch.frame.intersects(intro.frame) { return }
            if !requestedCounter && !app.keyboards.firstMatch.exists && nav.exists && nav.isHittable {
                nav.tap()
                requestedCounter=true
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        } while Date() < deadline
        captureFailure()
        XCTFail("Could not reach Counter by navigating the real startup UI")
    }

    private func openScannerWithoutCamera() {
        // Use the actual Counter PartSnap card. This explicitly chooses parts,
        // unlike Scan which may reopen the user's previous Lookup sub-tab.
        let card=app.buttons.matching(NSPredicate(format:"label BEGINSWITH[c] 'PartSnap' AND label CONTAINS[c] 'model number'")).firstMatch
        let normal=app.buttons.matching(NSPredicate(format:"label BEGINSWITH[c] 'Part' AND label CONTAINS[c] 'Open PartSnap'")).firstMatch
        tapVisible(card.exists && card.isHittable ? card : normal)
        let decline = app.buttons["Use photo or lookup"].firstMatch
        let gallery = app.buttons["Pick Gallery"].firstMatch
        let deadline = Date().addingTimeInterval(20)
        repeat {
            dismissOptionalFieldFeedback()
            if decline.exists && decline.isHittable { decline.tap() }
            if gallery.exists && gallery.isHittable && (!decline.exists || !decline.isHittable) { return }
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        } while Date() < deadline
        captureFailure()
        XCTFail("Scanner did not reach a visible no-camera recovery choice")
    }

    private func captureFailure() {
        let suffix = name.contains("Account") ? "account" : name.contains("Gallery") ? "gallery" : "search"
        // Fresh anonymous simulator only. Print presence, not an unrestricted accessibility dump.
        let labels = ["Counter mode","Errors","Scan","ACCOUNT","Verify email","Try again","Use photo or lookup","Continue to camera","Pick Gallery"]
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
        // Distinguish keyboard input loss from rotation. Ensure each character lands.
        for (key, expected) in [("E","E"),("0","E0"),("5","E05")] {
            search.typeText(key)
            let typed = NSPredicate { _,_ in search.value as? String == expected }
            let result = XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: typed, object:nil)], timeout: 5)
            if result != .completed { capture("keyboard-before-rotation") }
            XCTAssertEqual(result,.completed,"Keyboard did not enter the expected character")
        }
        capture("keyboard-before-rotation")
        XCTAssertEqual(search.value as? String, "E05", "Typing changed the query before rotation")
        rotate(.landscapeLeft, "keyboard-left", landscape: true)
        XCTAssertEqual(search.value as? String,"E05")
        XCTAssertTrue(search.isHittable)
        let leftReadable=checkEditingViewport(search,"keyboard-settled-left")
        rotate(.portrait, "keyboard-return", landscape: false)
        XCTAssertEqual(search.value as? String,"E05")
        let portraitReadable=checkEditingViewport(search,"keyboard-settled-return")
        XCTAssertTrue(leftReadable && portraitReadable,"Retained E05 text must be readable after both keyboard transitions")
        let done = app.buttons["Done"].firstMatch
        if done.exists && done.isHittable { done.tap() }
        let result = app.buttons.matching(NSPredicate(format:"label BEGINSWITH[c] 'E05' AND label CONTAINS[c] 'flue' AND label CONTAINS[c] 'temperature'")).firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 12))
        if !app.keyboards.firstMatch.exists && app.windows.firstMatch.frame.intersects(result.frame) {
            capture("equipment-code-result")
        }
        assertStoreControls()
    }

    private func checkEditingViewport(_ field:XCUIElement,_ name:String) -> Bool {
        let keyboard=app.keyboards.firstMatch
        let done=app.toolbars.buttons["Done"].firstMatch
        let window=app.windows.firstMatch
        // Window rotation and WebKit's scrolling/keyboard animation need not
        // finish together. Inspect the settled, still-focused editable field
        // before dismissing the keyboard or deliberately scrolling the page.
        let end=Date().addingTimeInterval(7)
        var continuouslyVisibleSince:Date?
        var passed=false
        repeat {
            let f=field.frame, w=window.frame
            let keyboardTop=min(keyboard.frame.minY,done.exists ? done.frame.minY : keyboard.frame.minY)
            let clear=keyboard.exists && field.isHittable && f.width>0 && f.height>0 &&
                w.contains(CGPoint(x:f.midX,y:f.midY)) && f.midY+6<keyboardTop
            if clear {
                if let since=continuouslyVisibleSince,Date().timeIntervalSince(since)>=0.7 {passed=true;break}
                if continuouslyVisibleSince==nil {continuouslyVisibleSince=Date()}
            } else {continuouslyVisibleSince=nil}
            RunLoop.current.run(until:Date().addingTimeInterval(0.2))
        } while Date()<end
        capture(name)
        print("Editing bounds \(name): field=\(field.frame) keyboard=\(keyboard.frame) done=\(done.exists ? done.frame : .zero) window=\(window.frame)")
        return passed
    }

    func testAccountKeepsUnsentDraft() {
        enterTools()
        openScannerWithoutCamera()
        tapVisible(app.buttons["ACCOUNT"].firstMatch)
        tapVisible(app.buttons["Verify email"].firstMatch)
        let email = app.textFields.matching(NSPredicate(format:"label CONTAINS[c] 'Work email' OR placeholderValue == 'you@company.com'")).firstMatch
        tapVisible(email)
        var entered = ""
        for character in "qa@example.invalid" {
            entered.append(character)
            email.typeText(String(character))
            let expected = entered
            let applied = NSPredicate { _,_ in email.value as? String == expected }
            let status = XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:applied,object:nil)], timeout:5)
            if status != .completed { capture("account-before-rotation") }
            XCTAssertEqual(status,.completed,"Email input changed before any rotation")
        }
        XCTAssertEqual(email.value as? String,"qa@example.invalid")
        capture("account-before-rotation")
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
        openScannerWithoutCamera()
        capture("scanner-without-camera")
        let picker = app.buttons["Pick Gallery"].firstMatch
        tapVisible(picker)
        let cancel = app.buttons["Cancel"].firstMatch
        XCTAssertTrue(cancel.waitForExistence(timeout: 10), "Native gallery did not open")
        capture("gallery-picker")
        cancel.tap()
        tapVisible(app.buttons["Code Lookup"].firstMatch)
        let field = app.textFields.matching(NSPredicate(format:"placeholderValue == %@", "Type error code (e.g. E05, ERR 3, LO, FLO)")).firstMatch
        tapVisible(field)
        for (key,want) in [("E","E"),("0","E0"),("5","E05")] {
            field.typeText(key)
            XCTAssertEqual(field.value as? String,want)
        }
        XCTAssertEqual(field.value as? String, "E05")
        capture("gallery-manual-recovery")
        assertStoreControls()
    }

    func testStoreManualAnswerPortrait() {
        enterTools()
        tapVisible(app.buttons["Errors"].firstMatch)
        let s=app.searchFields["Search equipment codes, symptoms, and brands"].firstMatch
        tapVisible(s)
        for (key,want) in [("E","E"),("0","E0"),("5","E05")] {
            s.typeText(key)
            XCTAssertEqual(s.value as? String,want)
        }
        let hit=app.buttons.matching(NSPredicate(format:"label BEGINSWITH[c] 'E05' AND label CONTAINS[c] 'flue' AND label CONTAINS[c] 'temperature'")).firstMatch
        let keyboard=app.keyboards.firstMatch
        XCTAssertTrue(keyboard.exists, "Expected native keyboard after typing E05")
        let done=app.toolbars.buttons["Done"].firstMatch
        XCTAssertTrue(done.waitForExistence(timeout:8) && done.isHittable,"Keyboard Done is not reachable")
        done.tap()
        let hidden=NSPredicate { _,_ in !keyboard.exists }
        XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:hidden,object:nil)],timeout:8),.completed)
        XCTAssertEqual(s.value as? String,"E05")
        tapVisible(hit)
        XCTAssertTrue(hit.isHittable)
        XCTAssertTrue(app.buttons["Text it"].firstMatch.waitForExistence(timeout:8),"Expected expanded result actions")
        XCTAssertFalse(app.keyboards.firstMatch.exists,"Do not use a keyboard-obscured result for the listing")
        capture("equipment-code-answer-portrait")
    }

    func testPublicPrivacyAndSupportLinks() {
        enterTools()
        tapVisible(app.links["Privacy & help"].firstMatch)
        for label in ["Privacy","Terms","Support","Delete account or data"] {
            let link=app.links[label].firstMatch
            XCTAssertTrue(link.exists && link.isHittable,"Footer link not reachable: "+label)
        }
        capture("public-help-footer")
        let safari=XCUIApplication(bundleIdentifier:"com.apple.mobilesafari")
        // Merely read public pages. No email, support or deletion form is submitted.
        for (label,heading) in [("Privacy","Privacy Policy"),("Support","SplashLens Support")] {
            tapVisible(app.links[label].firstMatch)
            // The prior run's own teardown found MobileSafari foreground just
            // after the 15-second first-launch deadline. Never launch Safari
            // from the driver: the actual in-app tap has to do that itself.
            let opened=safari.wait(for:.runningForeground,timeout:50)
            if !opened {
                capture("policy-handoff-missing")
                print("Policy handoff for \(label): app=\(app.state.rawValue) safari=\(safari.state.rawValue)")
            }
            XCTAssertTrue(opened,"In-app link did not open Safari")
            let visible=safari.webViews.firstMatch.descendants(matching:.any).matching(
                NSPredicate(format:"label ==[c] %@",heading)).firstMatch
            let loaded=visible.waitForExistence(timeout:30)
            if !loaded { capture("policy-heading-missing") }
            XCTAssertTrue(loaded,"Expected public destination body did not load")
            capture(label=="Privacy" ? "public-privacy-safari" : "public-support-safari")
            app.activate()
            XCTAssertTrue(app.wait(for:.runningForeground,timeout:10))
        }
    }
}
