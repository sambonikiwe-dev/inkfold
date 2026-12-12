import XCTest

/// Screenshots and slow walkthroughs for marketing, taken on the iPad simulator.
///
/// These run only when the test runner has `INKFOLD_MARKETING=1` (set as
/// `TEST_RUNNER_INKFOLD_MARKETING=1` for xcodebuild), so normal CI skips them.
/// Screenshots are kept as test attachments; the workflow records the screen
/// while each `testWalkthrough…` test runs.
final class MarketingCaptures: XCTestCase {
    override func setUpWithError() throws {
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment["INKFOLD_MARKETING"] == "1",
            "Marketing captures run only in the marketing workflow"
        )
        continueAfterFailure = true
        XCUIDevice.shared.orientation = .landscapeLeft
    }

    // MARK: - Helpers

    private func launch(fingerDrawing: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-InkfoldMarketingSample", "-newPageStyle", "grid"]
        if fingerDrawing {
            app.launchArguments += ["-allowsFingerDrawing", "YES"]
        }
        app.launch()
        if !app.buttons["Done"].waitForExistence(timeout: 40) {
            XCTFail("The sample slides didn't open. Screen:\n\(app.debugDescription)")
        }
        pause(2.5)
        return app
    }

    private func pause(_ seconds: TimeInterval) {
        Thread.sleep(forTimeInterval: seconds)
    }

    private func shot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func press(_ element: XCUIElement) {
        guard element.waitForExistence(timeout: 10) else {
            XCTFail("Missing \(element)")
            return
        }
        if element.isHittable {
            element.tap()
        } else {
            element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        }
    }

    private func choose(_ element: XCUIElement) {
        let ready = expectation(for: NSPredicate(format: "exists == true AND hittable == true"), evaluatedWith: element)
        if XCTWaiter().wait(for: [ready], timeout: 10) != .completed {
            XCTFail("\(element) never became tappable")
            return
        }
        element.tap()
    }

    private func openPages(_ app: XCUIApplication) {
        press(app.buttons["Pages"])
        _ = app.staticTexts["Page 1"].waitForExistence(timeout: 10)
    }

    private func point(_ app: XCUIApplication, _ x: Double, _ y: Double) -> XCUICoordinate {
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y))
    }

    /// A slow finger stroke, so a recording shows the ink going down.
    private func stroke(_ app: XCUIApplication, from: (Double, Double), to: (Double, Double)) {
        point(app, from.0, from.1).press(
            forDuration: 0.15,
            thenDragTo: point(app, to.0, to.1),
            withVelocity: XCUIGestureVelocity(260),
            thenHoldForDuration: 0.1
        )
    }

    // MARK: - Screenshots

    func test01ReaderWithMarkup() {
        let app = launch()
        shot("01-reader-markup")
        app.windows.firstMatch.swipeUp(velocity: .slow)
        pause(2)
        shot("02-reader-chart")
    }

    func test02PagesAndWritingSpace() {
        let app = launch()
        openPages(app)
        pause(1)
        shot("03-pages-sheet")
        press(app.buttons["Actions for page 2"])
        pause(1.5)
        shot("04-page-actions")
        choose(app.buttons["Add notes page after"])
        pause(1.5)
        shot("05-notes-page-added")
        press(app.navigationBars["Pages"].buttons["Done"])
        pause(2)
        shot("06-reader-after-insert")
    }

    func test03LassoRecolour() {
        let app = launch()
        press(app.buttons["Lasso"])
        press(app.buttons["Recolour"])
        pause(1.5)
        shot("07-lasso-recolour")
    }

    func test04NotesAndHighlights() {
        let app = launch()
        press(app.buttons["More"])
        pause(1)
        shot("08-more-menu")
        press(app.buttons["Notes and highlights"])
        pause(2)
        shot("09-notes-list")
    }

    func test05PencilSettings() {
        let app = launch()
        press(app.buttons["More"])
        press(app.buttons["Pencil and touch"])
        pause(2)
        shot("10-pencil-settings")
    }

    func test06Library() {
        let app = launch()
        press(app.buttons["Done"])
        pause(3)
        shot("11-library")
    }

    func test07DrawWithFinger() {
        let app = launch(fingerDrawing: true)
        stroke(app, from: (0.62, 0.30), to: (0.80, 0.30))
        stroke(app, from: (0.62, 0.34), to: (0.75, 0.34))
        pause(2)
        shot("12-finger-ink")
    }

    // MARK: - Walkthroughs for screen recordings

    /// About 15 seconds: the marked-up slide, a few new strokes, then a scroll.
    func testWalkthroughInk() {
        let app = launch(fingerDrawing: true)
        pause(2)
        stroke(app, from: (0.60, 0.70), to: (0.84, 0.70))
        pause(0.6)
        stroke(app, from: (0.60, 0.75), to: (0.78, 0.75))
        pause(0.6)
        stroke(app, from: (0.86, 0.66), to: (0.88, 0.70))
        stroke(app, from: (0.88, 0.70), to: (0.92, 0.62))
        pause(2.5)
        press(app.buttons["Undo"])
        pause(1)
        press(app.buttons["Redo"])
        pause(3)
    }

    /// About 20 seconds: open the Pages sheet, add a notes page after a slide, look at it.
    func testWalkthroughWritingSpace() {
        let app = launch()
        pause(1.5)
        openPages(app)
        pause(2)
        press(app.buttons["Actions for page 2"])
        pause(2.5)
        choose(app.buttons["Add notes page after"])
        pause(2.5)
        press(app.navigationBars["Pages"].buttons["Done"])
        pause(1.5)
        app.windows.firstMatch.swipeUp(velocity: .slow)
        pause(3)
    }

    /// About 15 seconds: lasso, recolour, then the notes and highlights list.
    func testWalkthroughTools() {
        let app = launch()
        pause(1.5)
        press(app.buttons["Lasso"])
        pause(1.5)
        press(app.buttons["Recolour"])
        pause(2.5)
        press(app.buttons["Pen"])
        pause(1)
        press(app.buttons["More"])
        pause(1.5)
        press(app.buttons["Notes and highlights"])
        pause(4)
    }

    /// About 12 seconds: close the file and land on the library.
    func testWalkthroughLibrary() {
        let app = launch()
        pause(1.5)
        press(app.buttons["Done"])
        pause(5)
    }
}
