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
        tap(app.buttons["Pen"])
        pause(0.6)
        let box = [(0.075, 0.245), (0.40, 0.245), (0.40, 0.335), (0.075, 0.335), (0.075, 0.245)]
        draw(box)
        pause(0.5)
        draw([(0.47, 0.30), (0.56, 0.30)])
        draw([(0.53, 0.28), (0.56, 0.30), (0.53, 0.32)])
        pause(0.4)
        draw([(0.80, 0.50), (0.815, 0.53), (0.85, 0.465)])
        snap("02-pen")
        pause(1.2)

        mark("highlighter")
        tap(app.buttons["Highlighter"])
        pause(0.6)
        draw([(0.075, 0.60), (0.55, 0.60)], duration: 0.08)
        snap("03-highlight")
        pause(1.2)

        mark("underline")
        tap(app.buttons["Underline"])
        pause(0.6)
        draw([(0.08, 0.70), (0.45, 0.70)], duration: 0.08)
        snap("04-underline")
        pause(1.5)

        mark("add-space")
        tap(app.buttons["Add space below"])
        pause(2.0)
        snap("05-space")
        tap(app.buttons["Pen"])
        pause(0.4)
        sketchProcessMap()
        snap("06-sketch")
        pause(1.5)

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
        snap("07-pages")
        pause(2.0)
        if app.buttons["Done"].exists {
            tap(app.buttons["Done"].firstMatch)
        }
        pause(1.0)

        mark("library")
        _ = app.staticTexts["Saved"].waitForExistence(timeout: 15)
        tap(app.buttons["Done"].firstMatch)
        pause(1.0)
        snap("08-library")
        print("PREVIEW-LIBRARY\n\(app.debugDescription)")
        pause(3.0)
        mark("end")
    }

    /// Three steps joined by arrows, drawn in the space added below the page.
    private func sketchProcessMap() {
        let top = 0.80, bottom = 0.88
        for left in [0.12, 0.34, 0.56] {
            draw([(left, top), (left + 0.13, top), (left + 0.13, bottom), (left, bottom), (left, top)])
        }
        for start in [0.26, 0.48] {
            draw([(start, 0.84), (start + 0.07, 0.84)])
            draw([(start + 0.05, 0.825), (start + 0.07, 0.84), (start + 0.05, 0.855)])
        }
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
