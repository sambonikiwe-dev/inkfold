import XCTest

final class InkfoldUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func launch(withSample: Bool, extraArguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments.append("-InkfoldAdPlaceholder")
        if withSample {
            app.launchArguments.append("-InkfoldUITestSample")
        }
        app.launchArguments += extraArguments
        app.launch()
        return app
    }

    private func openSample(extraArguments: [String] = []) -> XCUIApplication {
        let app = launch(withSample: true, extraArguments: extraArguments)
        if !app.buttons["Done"].waitForExistence(timeout: 30) {
            XCTFail("The sample PDF didn't open in the reader. Screen:\n\(app.debugDescription)")
        }
        return app
    }

    /// Taps the middle of an element, which still works for toolbar items that
    /// iPadOS reports as not hittable.
    private func press(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(element.waitForExistence(timeout: 10), "Missing \(element)", file: file, line: line)
        if element.isHittable {
            element.tap()
        } else {
            element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        }
    }

    /// Taps a menu item once its menu has finished appearing, since a tap during
    /// the animation can land on whatever sits behind the menu.
    private func choose(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        let ready = expectation(for: NSPredicate(format: "exists == true AND hittable == true"), evaluatedWith: element)
        if XCTWaiter().wait(for: [ready], timeout: 10) != .completed {
            XCTFail("\(element) never became tappable. Screen:\n\(XCUIApplication().debugDescription)", file: file, line: line)
        }
        element.tap()
    }

    private func openPages(_ app: XCUIApplication) {
        press(app.buttons["Pages"])
        if !app.staticTexts["Page 1"].waitForExistence(timeout: 10) {
            XCTFail("The Pages sheet didn't open. Screen:\n\(app.debugDescription)")
        }
    }

    private func pageMenu(_ number: Int, in app: XCUIApplication) {
        press(app.buttons["Actions for page \(number)"])
    }

    func testProbe() {
        var report: [String] = []
        for arguments in [[], ["-probeNoOverlay"], ["-probePlain"], ["-probePlain", "-probeNoOverlay"]] {
            let app = openSample(extraArguments: arguments)
            sleep(2)
            let target = app.scrollViews.element(boundBy: app.scrollViews.count - 1)
            for scale in [2.0, 0.6, 1.5] {
                target.pinch(withScale: scale, velocity: scale > 1 ? 1 : -1)
                sleep(2)
            }
            let log = ((app.buttons["Zoom"].value as? String) ?? "").components(separatedBy: " ")
            var chunk = ""
            for item in log {
                if chunk.count + item.count > 3500 { report.append("\(arguments) \(chunk)"); chunk = "" }
                chunk += item + " "
            }
            report.append("\(arguments) \(chunk)")
            app.terminate()
        }
        continueAfterFailure = true
        for line in report { XCTFail("PROBE " + line) }
    }
}
