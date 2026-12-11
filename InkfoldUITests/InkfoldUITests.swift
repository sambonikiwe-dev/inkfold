import XCTest

final class InkfoldUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func launch(withSample: Bool) -> XCUIApplication {
        let app = XCUIApplication()
        if withSample {
            app.launchArguments.append("-InkfoldUITestSample")
        }
        app.launch()
        return app
    }

    private func openSample() -> XCUIApplication {
        let app = launch(withSample: true)
        if !app.buttons["Done"].waitForExistence(timeout: 30) {
            XCTFail("The sample PDF didn't open in the reader. Screen:\n\(app.debugDescription)")
        }
        return app
    }

    private func openPages(_ app: XCUIApplication) {
        app.buttons["Pages"].tap()
        if !app.staticTexts["Page 1"].waitForExistence(timeout: 10) {
            XCTFail("The Pages sheet didn't open. Screen:\n\(app.debugDescription)")
        }
    }

    func testLibraryOffersToOpenAPDF() {
        let app = launch(withSample: false)
        XCTAssertTrue(app.buttons["Open PDF"].firstMatch.waitForExistence(timeout: 15))
    }

    func testSampleOpensInReaderAndCloses() {
        let app = openSample()
        XCTAssertTrue(app.staticTexts["Saved"].exists)
        app.buttons["Done"].tap()
        XCTAssertTrue(app.staticTexts["Continue where you left off"].waitForExistence(timeout: 10))
    }

    func testInsertingAPageAddsARow() {
        let app = openSample()
        openPages(app)
        XCTAssertTrue(app.staticTexts["Page 2"].exists)
        XCTAssertFalse(app.staticTexts["Page 3"].exists)
        app.buttons["Actions for page 2"].tap()
        let insertAfter = app.buttons.matching(NSPredicate(format: "label ENDSWITH 'page after'")).firstMatch
        XCTAssertTrue(insertAfter.waitForExistence(timeout: 5))
        insertAfter.tap()
        XCTAssertTrue(app.staticTexts["Page 3"].waitForExistence(timeout: 10))
    }

    func testSplittingAPageMakesTwo() {
        let app = openSample()
        openPages(app)
        app.buttons["Actions for page 1"].tap()
        let writingSpace = app.buttons["Make writing space"]
        XCTAssertTrue(writingSpace.waitForExistence(timeout: 5))
        writingSpace.tap()
        let split = app.buttons["Split into two pages"]
        XCTAssertTrue(split.waitForExistence(timeout: 5))
        split.tap()
        XCTAssertTrue(app.staticTexts["Page 3"].waitForExistence(timeout: 10))
    }

    func testFingerDrawingMarksTheFileEdited() {
        let app = openSample()
        app.buttons["More"].tap()
        let toggle = app.switches["Draw with finger"].exists ? app.switches["Draw with finger"] : app.buttons["Draw with finger"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        toggle.tap()
        let page = app.windows.firstMatch
        let start = page.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.45))
        let end = page.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: end)
        let changed = NSPredicate(format: "label == 'Edited' OR label == 'Saving…'")
        XCTAssertTrue(app.staticTexts.matching(changed).firstMatch.waitForExistence(timeout: 5), "Drawing didn't mark the file edited")
        XCTAssertTrue(app.staticTexts["Saved"].waitForExistence(timeout: 15), "The drawing didn't save")
    }
}
