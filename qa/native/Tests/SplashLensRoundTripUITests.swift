import XCTest

final class SplashLensRoundTripUITests: XCTestCase {
    private final class ProbeResult: @unchecked Sendable {
        private let lock=NSLock()
        private var reached=false
        func mark(_ value:Bool){ lock.lock(); reached=value; lock.unlock() }
        func read()->Bool { lock.lock(); defer{lock.unlock()}; return reached }
    }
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
        dismissVoluntarySurvey()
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

    private func dismissVoluntarySurvey() {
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
            dismissVoluntarySurvey()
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
            dismissVoluntarySurvey()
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
        rotate(.portrait, "keyboard-return", landscape: false)
        XCTAssertEqual(search.value as? String,"E05")
        let done = app.buttons["Done"].firstMatch
        if done.exists && done.isHittable { done.tap() }
        let result = app.buttons.matching(NSPredicate(format:"label BEGINSWITH[c] 'E05' AND label CONTAINS[c] 'flue' AND label CONTAINS[c] 'temperature'")).firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 12))
        if !app.keyboards.firstMatch.exists && app.windows.firstMatch.frame.intersects(result.frame) {
            capture("equipment-code-result")
        }
        assertStoreControls()
    }

    func testAccountKeepsUnsentDraft() {
        enterTools()
        openScannerWithoutCamera()
        tapVisible(app.buttons["ACCOUNT"].firstMatch)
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
        openScannerWithoutCamera()
        capture("scanner-without-camera")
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

    func testOnePublicPhotoSelectedLocally() {
        enterTools()
        openScannerWithoutCamera()
        tapVisible(app.buttons["Pick Gallery"].firstMatch)
        XCTAssertTrue(app.buttons["Cancel"].firstMatch.waitForExistence(timeout: 12))
        // PHPicker is a separate system view. Its grid is not exposed as the
        // app's collectionViews.cells. Do not tap an arbitrary Apple sample.
        // Wait for pixels of the one positively identified public icon.
        let end=Date().addingTimeInterval(55)
        var confirmed: CGVector?
        repeat {
            if let image=XCUIScreen.main.screenshot().image.cgImage {
                confirmed=publicIconLocation(image)
            }
            if confirmed != nil { break }
            RunLoop.current.run(until:Date().addingTimeInterval(0.75))
        } while Date()<end
        capture("gallery-synthetic-picker")
        guard let pos=confirmed else { XCTFail("Known public fixture not uniquely visible in PHPicker"); return }
        app.coordinate(withNormalizedOffset:pos).tap()
        let add = app.buttons["Add"].firstMatch
        if add.exists && add.isHittable { add.tap() }
        // Deliberately use the tiny icon: the hosted image preflight must identify
        // its low resolution after the native bridge decodes it. No inference call.
        let decoded=app.staticTexts["Move closer"].firstMatch.waitForExistence(timeout:20)
        if !decoded { capture("gallery-fixture-result-missing") }
        XCTAssertTrue(decoded,
                      "Expected the actual low-resolution image result; picker dismissal alone is insufficient")
        XCTAssertTrue(app.buttons["Choose another photo"].firstMatch.exists)
        capture("one-photo-local-result")
        // No fourth capture, account, remote AI request or claim of recognition.
        tapVisible(app.buttons["Errors"].firstMatch)
        XCTAssertTrue(app.searchFields["Search equipment codes, symptoms, and brands"].firstMatch.waitForExistence(timeout: 10))
    }

    private func originProbe(reachable: Bool) {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest = 6
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        let done = expectation(description:"Independent simulator origin probe")
        let url = URL(string:"https://app.splashlens.com/?store=ios&qa_network_probe="+UUID().uuidString)!
        session.dataTask(with:url) { data,response,error in
            if reachable {
                XCTAssertNil(error)
                XCTAssertEqual((response as? HTTPURLResponse)?.statusCode,200)
                XCTAssertTrue(String(data:data ?? Data(),encoding:.utf8)?.contains("SplashLens") == true)
            } else {
                XCTAssertNil(response, "Cold URLSession probe was not blocked on this simulator")
                let err = error as NSError?
                XCTAssertEqual(err?.domain,NSURLErrorDomain)
                XCTAssertTrue([NSURLErrorCannotConnectToHost,NSURLErrorCannotFindHost,NSURLErrorNotConnectedToInternet,
                               NSURLErrorDNSLookupFailed,NSURLErrorNetworkConnectionLost,NSURLErrorTimedOut].contains(err?.code ?? 0))
            }
            done.fulfill()
        }.resume()
        wait(for:[done],timeout:12)
    }

    private func publicIconLocation(_ image: CGImage) -> CGVector? {
        // 8x8 sRGB fingerprint of the same SHA-pinned 40x40 public icon that
        // the isolated add-only helper imported. This is test code only.
        let reference=Array(Data(base64Encoded:"A3yzBIXGAH/FBIXHBIXHAH/FBIXGA3yzBIXGAIHGKpfPlcvnlcvnKpfPAIHGBIXGBobIAH/Ei8bler3heb3hjcfmAH7EB4fIA4THAHnCa7fei8blkMjmY7LcAH3EAIHFA4THc7rgodHqpdPrb7jfiMTkmc3oNp3SCYfJSqbWO5/Te77hjcfmXbDbQKHUM5vSAoPGDYrKDYnJI5TOLJjQE4zKDYrKCIbHA3yzAIPFAILGBIXHCYfIAIPHAILFAnyz")!)
        let w=150, h=Int((Double(image.height)*Double(w)/Double(image.width)).rounded())
        guard h>w && h<500 && reference.count==192 else {return nil}
        var pixels=[UInt8](repeating:0,count:w*h*4)
        let drew=pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let space=CGColorSpace(name: CGColorSpace.sRGB),
                  let ctx=CGContext(data:buffer.baseAddress,width:w,height:h,bitsPerComponent:8,bytesPerRow:4*w,space:space,
                                    bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue|CGBitmapInfo.byteOrder32Big.rawValue) else{return false}
            ctx.interpolationQuality = .high
            ctx.draw(image,in:CGRect(x:0,y:0,width:w,height:h))
            return true
        }
        guard drew else{return nil}
        // The actual iPhone portrait picker presents three square thumbnails
        // per row. Search all columns/vertical offsets; reject ambiguous matches.
        let size=w/3
        var results=[(s:Int,x:Int,y:Int)]()
        for x in [0,size,2*size] {
            for y in stride(from:0,through:h-size,by:2) {
                var total=0
                for j in 0..<8 {for i in 0..<8 {
                    let cy=y+(2*j+1)*size/16, cx=x+(2*i+1)*size/16
                    for c in 0..<3 {
                        var sum=0
                        for dy in [-2,0,2] {for dx in [-2,0,2] {sum+=Int(pixels[((cy+dy)*w+cx+dx)*4+c])}}
                        total+=abs(sum/9-Int(reference[(j*8+i)*3+c]))
                    }
                }}
                results.append((total/192,x,y))
            }
        }
        guard let best=results.min(by:{$0.s<$1.s}),best.s<=18 else{return nil}
        let independent=results.filter{$0.x != best.x || abs($0.y-best.y)>size/2}
        guard independent.allSatisfy({$0.s>=best.s+10}) else{return nil}
        return CGVector(dx:(CGFloat(best.x)+CGFloat(size)/2)/CGFloat(w),dy:(CGFloat(best.y)+CGFloat(size)/2)/CGFloat(h))
    }

    private func manualOfflineWitness() {
        enterTools()
        let nav=app.buttons["Errors"].firstMatch
        let s = app.searchFields["Search equipment codes, symptoms, and brands"].firstMatch
        tapVisible(nav)
        if !s.waitForExistence(timeout:4) {
            // The seed failure screenshot still showed the actual Counter home.
            // Re-enter Errors ONLY when that original interactive view is still
            // visible, and still require the complete code lookup below.
            let intro=app.staticTexts["Pick what is in front of you."].firstMatch
            XCTAssertTrue(intro.exists && nav.isHittable && app.windows.firstMatch.frame.intersects(intro.frame))
            nav.tap()
        }
        tapVisible(s)
        s.typeText("E"); XCTAssertEqual(s.value as? String,"E")
        s.typeText("0"); XCTAssertEqual(s.value as? String,"E0")
        s.typeText("5"); XCTAssertEqual(s.value as? String,"E05")
        let hit = app.buttons.matching(NSPredicate(format:"label BEGINSWITH[c] 'E05' AND label CONTAINS[c] 'flue' AND label CONTAINS[c] 'temperature'")).firstMatch
        XCTAssertTrue(hit.waitForExistence(timeout:12))
    }

    func testWarmPublicManualAssets() {
        originProbe(reachable:true)
        manualOfflineWitness()
    }

    func testWarmOfflineManualLookup() {
        originProbe(reachable:false)
        manualOfflineWitness()
        capture("warm-offline-code-answer")
    }

    func testColdOfflineThenOnlineRetry() {
        originProbe(reachable:false)
        let retry=app.buttons["Try again"].firstMatch
        let visible=retry.waitForExistence(timeout:45)
        if !visible || !retry.isHittable {
            // Before the assertion, on a clean anonymous simulator only.
            capture("cold-missing-retry")
            let web=app.webViews.firstMatch
            print("cold-state appForeground=\(app.state == .runningForeground) web=\(web.exists) webButtons=\(web.buttons.count) webTexts=\(web.staticTexts.count)")
            for label in ["Counter mode","Errors","Try again","Pick Gallery","Continue to camera"] {
                let c=app.buttons[label].firstMatch
                print("cold-public-button \(label): exists=\(c.exists) hittable=\(c.exists && c.isHittable)")
            }
            for label in ["Using a saved copy of Field Tools.","Field Tools could not open. Check your connection and try again."] {
                print("cold-public-notice \(label): exists=\(app.staticTexts[label].firstMatch.exists)")
            }
        }
        XCTAssertTrue(visible,"Never-launched candidate did not expose native retry with the origin blocked")
        XCTAssertTrue(retry.isHittable)
        XCTAssertFalse(app.buttons["Errors"].firstMatch.exists, "Unexpected cached shell on never-launched simulator")
        capture("cold-offline-retry")
        // The host restores the real origin after XCTest's named cold-screen
        // attachment. Verify live HTTPS from THIS simulator, not a tmp-file
        // acknowledgement from a different XCTest installation.
        let deadline=Date().addingTimeInterval(65)
        var online=false
        repeat {
            let cfg=URLSessionConfiguration.ephemeral
            cfg.urlCache=nil; cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
            cfg.timeoutIntervalForRequest=4; cfg.timeoutIntervalForResource=5
            let session=URLSession(configuration:cfg)
            let done=expectation(description:"Origin probe after native retry appeared")
            let result=ProbeResult()
            let probe=URL(string:"https://app.splashlens.com/?store=ios&qa_network_probe="+UUID().uuidString)!
            session.dataTask(with:probe) { data,response,error in
                result.mark(error == nil && (response as? HTTPURLResponse)?.statusCode == 200 &&
                    String(data:data ?? Data(),encoding:.utf8)?.contains("SplashLens") == true)
                done.fulfill()
            }.resume()
            wait(for:[done],timeout:8)
            online=result.read()
            session.invalidateAndCancel()
            if !online { RunLoop.current.run(until:Date().addingTimeInterval(1)) }
        } while !online && Date()<deadline
        XCTAssertTrue(online,"Real origin did not return after host saw native retry on this same device")
        originProbe(reachable:true)
        retry.tap()
        enterTools()
        XCTAssertFalse(retry.exists)
        capture("cold-online-recovered")
    }
}
