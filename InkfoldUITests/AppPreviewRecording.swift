import XCTest

/// Drives Inkfold through the App Store preview's shots while the simulator screen is recorded.
/// Runs only from the preview workflow, which sets INKFOLD_RECORD_PREVIEW.
final class AppPreviewRecording: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["INKFOLD_RECORD_PREVIEW"] == "1", "Only the preview workflow records")
        continueAfterFailure = true
    }

    func testRecordAppPreview() throws {
        XCUIDevice.shared.orientation = .landscapeLeft
        app = XCUIApplication()
        app.launchArguments += ["-InkfoldPreviewSample", "-allowsFingerDrawing", "YES"]
        app.launch()
        XCTAssertTrue(app.buttons["Done"].waitForExistence(timeout: 40), "Reader didn't open:\n\(app.debugDescription)")
        mark("reader-open")
        print("PREVIEW-TREE\n\(app.debugDescription)")
        snap("01-reader")
        pause(2.5)

        mark("pen")
        draw([(0.155, 0.222), (0.555, 0.222), (0.555, 0.302), (0.155, 0.302), (0.155, 0.222)])
        pause(0.4)
        draw([(0.585, 0.262), (0.665, 0.262)])
        draw([(0.64, 0.24), (0.665, 0.262), (0.64, 0.284)])
        pause(0.4)
        draw([(0.755, 0.50), (0.77, 0.53), (0.80, 0.465)])
        snap("02-pen")
        pause(1.2)

        mark("highlighter")
        tap(app.buttons["Highlighter"])
        pause(0.6)
        draw([(0.178, 0.585), (0.755, 0.585)], duration: 0.08)
        snap("03-highlight")
        pause(1.2)

        mark("underline")
        tap(app.buttons["Underline"])
        pause(0.6)
        draw([(0.17, 0.758), (0.61, 0.758)], duration: 0.08)
        snap("04-underline")
        pause(1.5)

        mark("finger-off")
        setFingerDrawing()
        pause(0.8)
        mark("add-space")
        tap(app.buttons["Add space below"])
        pause(1.5)
        scrollPage(by: 0.62)
        pause(0.4)
        scrollPage(by: 0.62)
        pause(2.0)
        snap("05-space")

        mark("pages")
        tap(app.buttons["Pages"])
        _ = app.staticTexts["Page 1"].waitForExistence(timeout: 10)
        pause(1.2)
        tap(app.buttons["Actions for page 1"])
        let notesPage = app.buttons["Add notes page after"]
        _ = notesPage.waitForExistence(timeout: 10)
        pause(0.8)
        tap(notesPage)
        _ = app.staticTexts["Page 3"].waitForExistence(timeout: 15)
        snap("06-pages")
        pause(2.0)
        tap(app.buttons["Done"].firstMatch)
        pause(1.0)

        mark("go-to-notes-page")
        goToPage(2)
        pause(1.0)
        mark("finger-on")
        setFingerDrawing()
        pause(0.6)
        tap(app.buttons["Pen"])
        pause(0.6)
        mark("sketch")
        sketchProcessMap()
        snap("07-sketch")
        pause(2.5)

        mark("library")
        _ = app.staticTexts["Saved"].waitForExistence(timeout: 15)
        tap(app.buttons["Done"].firstMatch)
        pause(1.0)
        snap("08-library")
        print("PREVIEW-LIBRARY\n\(app.debugDescription)")
        pause(3.0)
        mark("end")
    }

    /// Three steps joined by arrows, drawn on the new notes page.
    private func sketchProcessMap() {
        let top = 0.30, bottom = 0.40, middle = 0.35
        for left in [0.18, 0.40, 0.62] {
            draw([(left, top), (left + 0.13, top), (left + 0.13, bottom), (left, bottom), (left, top)])
        }
        for start in [0.32, 0.54] {
            draw([(start, middle), (start + 0.07, middle)])
            draw([(start + 0.05, middle - 0.018), (start + 0.07, middle), (start + 0.05, middle + 0.018)])
        }
    }

    /// Flips "Draw with finger" in the More menu, so a one-finger drag scrolls instead of drawing.
    private func setFingerDrawing() {
        tap(app.buttons["More"])
        let toggle = app.switches["Draw with finger"].exists ? app.switches["Draw with finger"] : app.buttons["Draw with finger"]
        tap(toggle)
        if app.buttons["Draw with finger"].exists || app.switches["Draw with finger"].exists {
            app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.03)).tap()
        }
    }

    /// Jumps to a page with the reader's Go to page sheet.
    private func goToPage(_ number: Int) {
        tap(app.buttons["Go to page"])
        let field = app.textFields.firstMatch
        guard field.waitForExistence(timeout: 10) else {
            XCTFail("Go to page didn't open:\n\(app.debugDescription)")
            return
        }
        field.tap()
        field.typeText("\(number)")
        tap(app.buttons["Go"])
    }

    /// Drags the page up by a share of the window height, holding at the end so it doesn't fling.
    private func scrollPage(by share: Double) {
        let window = app.windows.firstMatch
        let start = window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.88))
        let end = window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.88 - share))
        start.press(forDuration: 0.05, thenDragTo: end, withVelocity: 700, thenHoldForDuration: 0.3)
    }

    private func draw(_ points: [(Double, Double)], duration: TimeInterval = 0.05) {
        let window = app.windows.firstMatch
        for (from, to) in zip(points, points.dropFirst()) {
            let start = window.coordinate(withNormalizedOffset: CGVector(dx: from.0, dy: from.1))
            let end = window.coordinate(withNormalizedOffset: CGVector(dx: to.0, dy: to.1))
            start.press(forDuration: duration, thenDragTo: end, withVelocity: 900, thenHoldForDuration: 0)
        }
    }

    private func tap(_ element: XCUIElement) {
        guard element.waitForExistence(timeout: 10) else {
            XCTFail("Missing \(element):\n\(app.debugDescription)")
            return
        }
        if element.isHittable {
            element.tap()
        } else {
            element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        }
    }

    private func pause(_ seconds: TimeInterval) {
        Thread.sleep(forTimeInterval: seconds)
    }

    /// Prints a wall-clock marker so the recording can be cut at each shot.
    private func mark(_ name: String) {
        print("PREVIEW-MARK \(name) \(Date().timeIntervalSince1970)")
    }

    private func snap(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
