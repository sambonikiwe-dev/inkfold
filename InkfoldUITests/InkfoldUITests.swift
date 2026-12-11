import XCTest

final class InkfoldUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func launch(withSample: Bool, extraArguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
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
        app.staticTexts["Page \(number)"].press(forDuration: 1.2)
    }

    func testLibraryOffersToOpenAPDF() {
        let app = launch(withSample: false)
        XCTAssertTrue(app.buttons["Open PDF"].firstMatch.waitForExistence(timeout: 15))
    }

    func testSampleOpensInReaderAndCloses() {
        let app = openSample()
        XCTAssertTrue(app.staticTexts["Saved"].exists)
        press(app.buttons["Done"])
        let row = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Inkfold Sample'")).firstMatch
        if !row.waitForExistence(timeout: 15) {
            XCTFail("The sample isn't listed after closing. Screen:\n\(app.debugDescription)")
        }
    }

    func testInsertingAPageAddsARow() {
        let app = openSample()
        openPages(app)
        XCTAssertTrue(app.staticTexts["Page 2"].exists)
        XCTAssertFalse(app.staticTexts["Page 3"].exists)
        pageMenu(2, in: app)
        let insertAfter = app.buttons.matching(NSPredicate(format: "label ENDSWITH 'page after'")).firstMatch
        choose(insertAfter)
        XCTAssertTrue(app.staticTexts["Page 3"].waitForExistence(timeout: 10))
    }

    func testSplittingAPageMakesTwo() {
        let app = openSample()
        openPages(app)
        pageMenu(1, in: app)
        choose(app.buttons["Split into two pages"])
        if !app.staticTexts["Page 3"].waitForExistence(timeout: 15) {
            XCTFail("The page didn't split. Screen:\n\(app.debugDescription)")
        }
    }

    func testFingerDrawingMarksTheFileEdited() {
        let app = openSample(extraArguments: ["-allowsFingerDrawing", "YES"])
        let window = app.windows.firstMatch
        let changed = NSPredicate(format: "label == 'Edited' OR label == 'Saving…'")
        var marked = false
        for attempt in 0..<3 where !marked {
            let y = 0.4 + Double(attempt) * 0.1
            let start = window.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: y))
            let end = window.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: y + 0.05))
            start.press(forDuration: 0.2, thenDragTo: end)
            marked = app.staticTexts.matching(changed).firstMatch.waitForExistence(timeout: 5)
        }
        XCTAssertTrue(marked, "Drawing didn't mark the file edited. Screen:\n\(app.debugDescription)")
        XCTAssertTrue(app.staticTexts["Saved"].waitForExistence(timeout: 15), "The drawing didn't save")
    }

    func testLassoCanSwitchToRecolour() {
        let app = openSample()
        press(app.buttons["Lasso"])
        press(app.buttons["Recolour"])
        if !app.buttons["Recolour with colour 1"].waitForExistence(timeout: 10) {
            XCTFail("The recolour colours didn't appear. Screen:\n\(app.debugDescription)")
        }
    }

    func testPencilSettingsOpenFromTheMoreMenu() {
        let app = openSample()
        press(app.buttons["More"])
        press(app.buttons["Pencil and touch"])
        if !app.switches["Draw with finger"].waitForExistence(timeout: 10) {
            XCTFail("The Pencil and touch settings didn't open. Screen:\n\(app.debugDescription)")
        }
    }

    func testNotesAndHighlightsListOpens() {
        let app = openSample()
        press(app.buttons["More"])
        press(app.buttons["Notes and highlights"])
        if !app.staticTexts["No notes or highlights yet"].waitForExistence(timeout: 10) {
            XCTFail("The notes and highlights list didn't open. Screen:\n\(app.debugDescription)")
        }
    }

    func testResearchBoardOpensFromTheLibrary() {
        let app = launch(withSample: false)
        press(app.buttons["Research"])
        if !app.staticTexts["No research project yet"].waitForExistence(timeout: 10) && !app.buttons["Codebook"].exists {
            XCTFail("The research board didn't open. Screen:\n\(app.debugDescription)")
        }
    }
}
