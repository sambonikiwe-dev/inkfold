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
        for arguments in [[], ["-probeNoGuard"], ["-probeAutoScales"], ["-probeNoMarkup"]] {
            let app = openSample(extraArguments: arguments)
            sleep(1)
            if arguments.isEmpty {
                report.append("scrolls: " + app.scrollViews.allElementsBoundByIndex.map { "\($0.frame) \($0.identifier)" }.joined(separator: " ; "))
            }
            for name in ["Pen", "Lasso", "Select text"] {
                press(app.buttons[name])
                for element in ["window", "scroll"] {
                    let target = element == "window" ? app.windows.firstMatch : app.scrollViews.element(boundBy: app.scrollViews.count - 1)
                    target.pinch(withScale: 2, velocity: 2)
                    sleep(1)
                    report.append("\(arguments) \(name) \(element) in: \(app.buttons["Zoom"].value ?? "")")
                    target.pinch(withScale: 0.5, velocity: -2)
                    sleep(1)
                    report.append("\(arguments) \(name) \(element) out: \(app.buttons["Zoom"].value ?? "")")
                }
            }
            app.terminate()
        }
        for (i, line) in report.enumerated() { XCTContext.runActivity(named: "r\(i)") { _ in } ; print("PROBE", line) }
        continueAfterFailure = true
        for line in report { XCTFail("PROBE " + line) }
    }
}
