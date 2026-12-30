import XCTest

final class InkfoldUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    /// Starts with finger drawing off and its tip used up, whatever earlier tests
    /// left on this simulator, unless `extraArguments` says otherwise.
    private func launch(withSample: Bool, extraArguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments.append("-InkfoldAdPlaceholder")
        for (key, value) in [("-allowsFingerDrawing", "NO"), ("-drawingTipShows", "2")] where !extraArguments.contains(key) {
            app.launchArguments += [key, value]
        }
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

    func testLibraryOffersToOpenAPDF() {
        let app = launch(withSample: false)
        XCTAssertTrue(app.buttons["Open PDF"].firstMatch.waitForExistence(timeout: 15))
    }

    func testSampleOpensInReaderAndCloses() {
        let app = openSample()
        XCTAssertTrue(app.staticTexts["Saved · This iPad"].exists)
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

    func testALocalCopyIsLabelledInTheLibrary() {
        let app = openSample()
        press(app.buttons["Done"])
        let label = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'This iPad (copy)'")).firstMatch
        XCTAssertTrue(label.waitForExistence(timeout: 15), "The sample isn't labelled as a copy. Screen:\n\(app.debugDescription)")
    }

    func testLibraryShowsOneBannerAlongTheBottom() {
        let app = openSample()
        press(app.buttons["Done"])
        let banner = app.descendants(matching: .any).matching(identifier: "Ad banner")
        XCTAssertTrue(banner.firstMatch.waitForExistence(timeout: 15), "No banner in the Library. Screen:\n\(app.debugDescription)")
        XCTAssertEqual(banner.count, 1)
        XCTAssertGreaterThan(banner.firstMatch.frame.minY, app.windows.firstMatch.frame.midY, "The banner isn't along the bottom")
    }

    func testLibraryMenuOffersAdPrivacyChoices() {
        let app = launch(withSample: false)
        press(app.buttons["Library options"])
        XCTAssertTrue(app.buttons["Ad privacy choices"].waitForExistence(timeout: 10), "No Ad privacy choices in the Library menu. Screen:\n\(app.debugDescription)")
    }

    func testLibraryMenuOffersThePrivacyPolicyAndSupport() {
        let app = launch(withSample: false, extraArguments: ["-InkfoldSampleLinks"])
        press(app.buttons["Library options"])
        XCTAssertTrue(app.buttons["Privacy policy"].waitForExistence(timeout: 10), "No Privacy policy in the Library menu. Screen:\n\(app.debugDescription)")
        XCTAssertTrue(app.buttons["Contact support"].exists)
    }

    func testTheWritingScreenHasNoAd() {
        let app = openSample()
        let banner = app.descendants(matching: .any).matching(identifier: "Ad banner").firstMatch
        XCTAssertFalse(banner.exists && banner.isHittable, "An ad shows over the page being written on")
    }

    func testNotesPageAfterAddsAPageAndSplitIsHidden() {
        let app = openSample()
        openPages(app)
        pageMenu(1, in: app)
        XCTAssertTrue(app.buttons["Add space below"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["Split into two pages"].exists)
        choose(app.buttons["Add notes page after"])
        if !app.staticTexts["Page 3"].waitForExistence(timeout: 15) {
            XCTFail("The notes page wasn't added. Screen:\n\(app.debugDescription)")
        }
    }

    func testAddingSpaceKeepsThePageCount() {
        let app = openSample()
        press(app.buttons["Add or remove writing space"])
        XCTAssertTrue(app.buttons["Cancel"].waitForExistence(timeout: 10), "No way to back out of adding space. Screen:\n\(app.debugDescription)")
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.55)).tap()
        XCTAssertTrue(app.buttons["Add 5 more lines"].waitForExistence(timeout: 10), "Tapping the page didn't add space. Screen:\n\(app.debugDescription)")
        let added = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Added 5 lines'")).firstMatch
        XCTAssertTrue(added.waitForExistence(timeout: 10), "Adding space didn't change the page. Screen:\n\(app.debugDescription)")
        XCTAssertTrue(app.staticTexts["Saved · This iPad"].waitForExistence(timeout: 15), "The taller page didn't save")
        openPages(app)
        XCTAssertTrue(app.staticTexts["Page 2"].exists)
        XCTAssertFalse(app.staticTexts["Page 3"].exists)
    }

    func testAddedLinesCanBePickedLaterAndRemoved() {
        let app = openSample()
        let spot = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.55))
        press(app.buttons["Add or remove writing space"])
        spot.tap()
        XCTAssertTrue(app.buttons["Remove lines"].waitForExistence(timeout: 10), "New lines can't be removed. Screen:\n\(app.debugDescription)")
        app.buttons.matching(identifier: "Done").allElementsBoundByIndex.last?.tap()
        XCTAssertTrue(app.buttons["Remove lines"].waitForNonExistence(timeout: 10))

        press(app.buttons["Add or remove writing space"])
        let lines = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.25))
        lines.tap()
        XCTAssertTrue(app.staticTexts["Added 5 lines"].waitForExistence(timeout: 10), "Tapping added lines didn't pick them. Screen:\n\(app.debugDescription)")
        press(app.buttons["Remove lines"])
        let removed = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Removed 5 lines'")).firstMatch
        XCTAssertTrue(removed.waitForExistence(timeout: 10), "The lines weren't removed. Screen:\n\(app.debugDescription)")
    }

    /// The zoom level in the top bar, as a percentage of the page's full width.
    private func zoomLevel(_ app: XCUIApplication) -> Int {
        let menu = app.buttons["Zoom"]
        XCTAssertTrue(menu.waitForExistence(timeout: 10), "No zoom level in the bar. Screen:\n\(app.debugDescription)")
        let shown = (menu.value as? String) ?? ""
        return Int(shown.filter(\.isNumber)) ?? 0
    }

    /// The spread is wide because iPadOS ignores a zoom until the fingers are well
    /// apart. Tapping the tool that is already on would open its colours instead.
    func testTwoFingersZoomInEveryTool() {
        let app = openSample()
        XCTAssertEqual(zoomLevel(app), 100)
        let page = app.scrollViews.element(boundBy: app.scrollViews.count - 1)
        XCTAssertTrue(app.buttons["Pen"].isSelected)
        for name in ["Pen", "Highlighter", "Underline", "Eraser", "Lasso", "Select text", "Sticky note"] {
            if name != "Pen" {
                press(app.buttons[name])
            }
            let before = zoomLevel(app)
            page.pinch(withScale: 4, velocity: 4)
            let zoomed = zoomLevel(app)
            XCTAssertGreaterThan(zoomed, before, "Couldn't zoom in with \(name)")
            page.pinch(withScale: 0.4, velocity: -2)
            XCTAssertLessThan(zoomLevel(app), zoomed, "Couldn't zoom out with \(name)")
        }
    }

    func testTheZoomMenuStepsInAndOut() {
        let app = openSample()
        press(app.buttons["Zoom"])
        choose(app.buttons["Zoom in"])
        choose(app.buttons["Zoom in"])
        XCTAssertTrue(app.buttons["Fit page width"].exists, "The zoom menu closed after one step")
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.8)).tap()
        XCTAssertEqual(zoomLevel(app), 150)
    }

    func testToolBarFloatsAtTheTopWithFullSizeButtons() {
        let app = openSample()
        let window = app.windows.firstMatch.frame
        for name in ["Pen", "Highlighter", "Underline", "Eraser", "Lasso", "Select text", "Sticky note"] {
            let button = app.buttons[name]
            XCTAssertTrue(button.waitForExistence(timeout: 10), "Missing the \(name) tool")
            XCTAssertGreaterThanOrEqual(button.frame.width, 44, "\(name) is narrower than 44 points")
            XCTAssertGreaterThanOrEqual(button.frame.height, 44, "\(name) is shorter than 44 points")
            XCTAssertLessThan(button.frame.midY, window.midY, "\(name) isn't in the top half of the screen")
        }
    }

    func testColourAndThicknessOpenFromTheSelectedTool() {
        let app = openSample()
        press(app.buttons["Pen colour and thickness"])
        if !app.buttons["Blue"].waitForExistence(timeout: 10) {
            XCTFail("The pen's colours didn't open. Screen:\n\(app.debugDescription)")
        }
        XCTAssertTrue(app.buttons["Teal"].exists)
        XCTAssertTrue(app.buttons["Fine"].exists)
        XCTAssertTrue(app.buttons["Bold"].exists)
    }

    func testUnderlineToolOffersStrikeOut() {
        let app = openSample()
        press(app.buttons["Underline"])
        press(app.buttons["Underline colour and thickness"])
        if !app.buttons["Strike out"].waitForExistence(timeout: 10) {
            XCTFail("The underline tool's options didn't open. Screen:\n\(app.debugDescription)")
        }
    }

    func testAFileOpenedAsACopySaysSo() {
        let app = openSample()
        XCTAssertTrue(app.buttons["Save back…"].waitForExistence(timeout: 10), "The copy banner isn't showing")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Copy on this iPad'")).firstMatch.exists)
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
        XCTAssertTrue(app.staticTexts["Saved · This iPad"].waitForExistence(timeout: 15), "The drawing didn't save")
    }

    private func tipButton(_ app: XCUIApplication) -> XCUIElement {
        app.buttons["Draw with finger"]
    }

    func testTheFirstPDFOffersToDrawWithAFinger() {
        let app = openSample(extraArguments: ["-drawingTipShows", "0"])
        let offer = tipButton(app)
        XCTAssertTrue(offer.waitForExistence(timeout: 10), "No tip on the first PDF. Screen:\n\(app.debugDescription)")
        let pen = app.buttons["Pen"].frame
        XCTAssertGreaterThan(offer.frame.minY, pen.maxY, "The tip covers the Pen button")
        XCTAssertLessThan(abs(offer.frame.minX - pen.minX), 44, "The tip isn't under the Pen button")
        press(offer)
        XCTAssertTrue(offer.waitForNonExistence(timeout: 5), "The tip stayed after turning on finger drawing")
        let window = app.windows.firstMatch
        let start = window.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.5))
        start.press(forDuration: 0.2, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.55)))
        let changed = NSPredicate(format: "label == 'Edited' OR label == 'Saving…'")
        XCTAssertTrue(app.staticTexts.matching(changed).firstMatch.waitForExistence(timeout: 5), "A finger didn't draw. Screen:\n\(app.debugDescription)")
    }

    func testTheTipComesBackOnceAfterThreeFingerDrags() {
        let app = openSample(extraArguments: ["-drawingTipShows", "0"])
        let window = app.windows.firstMatch
        press(app.buttons["Close tip"])
        XCTAssertTrue(tipButton(app).waitForNonExistence(timeout: 5), "The tip didn't close")
        for _ in 0..<3 {
            XCTAssertFalse(tipButton(app).exists)
            let start = window.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.7))
            start.press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.6)))
        }
        XCTAssertTrue(tipButton(app).waitForExistence(timeout: 5), "The tip didn't come back. Screen:\n\(app.debugDescription)")
    }

    func testLaterPDFsShowNoTip() {
        let app = openSample(extraArguments: ["-drawingTipShows", "1"])
        XCTAssertFalse(tipButton(app).waitForExistence(timeout: 3))
    }

    func testLassoCanSwitchToRecolour() {
        let app = openSample()
        press(app.buttons["Lasso"])
        press(app.buttons["Recolour"])
        if !app.buttons["Recolour with colour 1"].waitForExistence(timeout: 10) {
            XCTFail("The recolour colours didn't appear. Screen:\n\(app.debugDescription)")
        }
        XCTAssertEqual(app.buttons["Recolour with colour 4"].value as? String, "Teal")
    }

    func testLassoOffersTidy() {
        let app = openSample()
        press(app.buttons["Lasso"])
        press(app.buttons["Tidy"])
        if !app.staticTexts["Circle writing to tidy it. To write, pick the pen"].waitForExistence(timeout: 10) {
            XCTFail("The tidy hint didn't appear. Screen:\n\(app.debugDescription)")
        }
    }

    /// A straight drag can't circle anything, but the message shows that a drag on
    /// the page reaches the tidy lasso.
    func testDraggingWithTheTidyLassoReachesThePage() {
        let app = openSample(extraArguments: ["-allowsFingerDrawing", "YES"])
        press(app.buttons["Lasso"])
        press(app.buttons["Tidy"])
        let window = app.windows.firstMatch
        let answer = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Nothing to tidy there'")).firstMatch
        var answered = false
        for attempt in 0..<3 where !answered {
            let y = 0.4 + Double(attempt) * 0.1
            let start = window.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: y))
            let end = window.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: y + 0.05))
            start.press(forDuration: 0.1, thenDragTo: end)
            answered = answer.waitForExistence(timeout: 5)
        }
        XCTAssertTrue(answered, "The tidy lasso didn't answer a drag. Screen:\n\(app.debugDescription)")
    }

    func testThePenOffersTidyAsIWriteTurnedOff() {
        let app = openSample()
        press(app.buttons["Pen colour and thickness"])
        let toggle = app.switches["Tidy as I write"].firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 10), "The pen's options don't offer Tidy as I write. Screen:\n\(app.debugDescription)")
        XCTAssertEqual(toggle.value as? String, "0")
    }

    func testThePenOffersTwoFontsOnceTheSwitchIsOn() {
        let app = openSample(extraArguments: ["-writesInPenFont", "NO", "-penFont", "playwrite"])
        press(app.buttons["Pen colour and thickness"])
        let toggle = app.switches["Write in a font"].firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 10), "The pen's options don't offer a font. Screen:\n\(app.debugDescription)")
        XCTAssertEqual(toggle.value as? String, "0")
        XCTAssertFalse(app.buttons["Bad Script"].exists)
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        XCTAssertTrue(app.buttons["Playwrite New Zealand"].waitForExistence(timeout: 10), "No fonts showed. Screen:\n\(app.debugDescription)")
        XCTAssertTrue(app.buttons["Playwrite New Zealand"].isSelected)
        XCTAssertTrue(app.buttons["Bad Script"].exists)
    }

    func testWordByWordIsOfferedOnceWritingChanges() {
        let app = openSample(extraArguments: ["-tidiesAsYouWrite", "NO", "-writesInPenFont", "NO", "-changesWordByWord", "NO"])
        press(app.buttons["Pen colour and thickness"])
        let toggle = app.switches["Tidy as I write"].firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 10), "The pen's options don't offer Tidy as I write. Screen:\n\(app.debugDescription)")
        XCTAssertFalse(app.buttons["Word by word"].exists)
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        let choice = app.buttons["Word by word"]
        XCTAssertTrue(choice.waitForExistence(timeout: 10), "Word by word isn't offered. Screen:\n\(app.debugDescription)")
        XCTAssertTrue(app.buttons["When I pause"].isSelected)
        press(choice)
        XCTAssertTrue(choice.isSelected)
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

    /// Opens the Library with four sample PDFs that have tagged and untagged highlights.
    private func openThemes() -> XCUIApplication {
        XCUIDevice.shared.orientation = .landscapeLeft
        addTeardownBlock { XCUIDevice.shared.orientation = .portrait }
        let app = launch(withSample: false, extraArguments: ["-InkfoldThemesSample"])
        press(app.buttons["Themes"])
        if !app.buttons["Theme list AI usage depth"].waitForExistence(timeout: 15) {
            XCTFail("The themes page didn't open. Screen:\n\(app.debugDescription)")
        }
        return app
    }

    func testThemesPageShowsThemesExcerptsAndTagsSideBySide() {
        let app = openThemes()
        press(app.buttons["Theme list AI usage depth"])
        XCTAssertTrue(app.staticTexts["4 excerpts from 3 PDFs"].waitForExistence(timeout: 10), "Screen:\n\(app.debugDescription)")
        XCTAssertTrue(app.buttons["New theme"].exists)
        XCTAssertTrue(app.buttons["Save tags"].exists)
        XCTAssertTrue(app.buttons["Checkbox AI usage depth"].isSelected)
        XCTAssertFalse(app.buttons["Checkbox Adoption barriers"].isSelected)
        press(app.buttons["Subtopic filter Measurement"])
        XCTAssertTrue(app.staticTexts["My note: Possible measure. Check the scale they used."].waitForExistence(timeout: 10))
        XCTAssertEqual(app.buttons.matching(identifier: "Open in PDF").count, 1)
    }

    func testAnUntaggedHighlightCanBeTaggedFromThePage() {
        let app = openThemes()
        press(app.buttons["Theme list Untagged highlights"])
        XCTAssertTrue(app.staticTexts["2 highlights from 2 PDFs"].waitForExistence(timeout: 20), "Screen:\n\(app.debugDescription)")
        press(app.buttons["Checkbox Adoption barriers"])
        press(app.buttons["Save tags"])
        XCTAssertTrue(app.staticTexts["1 highlight from 1 PDF"].waitForExistence(timeout: 10), "Screen:\n\(app.debugDescription)")
    }

    func testAnExcerptOpensItsPDFAndThePageOpensFromThere() {
        let app = openThemes()
        press(app.buttons["Theme list Adoption barriers"])
        press(app.buttons["Open in PDF"])
        if !app.buttons["Done"].waitForExistence(timeout: 30) {
            XCTFail("The PDF didn't open. Screen:\n\(app.debugDescription)")
        }
        let onPage = expectation(for: NSPredicate(format: "value == '2 of 5'"), evaluatedWith: app.buttons["Go to page"])
        wait(for: [onPage], timeout: 10)
        let themesInReader = app.navigationBars["Adoption interviews.pdf"].buttons["Themes"]
        press(themesInReader)
        press(app.buttons["Theme list Planning horizon"])
        press(app.buttons["Back to PDF"])
        XCTAssertTrue(app.buttons["Highlighter"].waitForExistence(timeout: 10))
        press(themesInReader)
        press(app.buttons["Theme list Planning horizon"])
        press(app.buttons["Open in PDF"].firstMatch)
        XCTAssertTrue(app.navigationBars["Planning horizon study.pdf"].waitForExistence(timeout: 30), "The other PDF didn't open. Screen:\n\(app.debugDescription)")
    }

    func testThemesPageOpensFromTheLibraryAndGoesBack() {
        let app = launch(withSample: false)
        press(app.buttons["Themes"])
        XCTAssertTrue(app.buttons["Library"].waitForExistence(timeout: 10), "The themes page didn't open. Screen:\n\(app.debugDescription)")
        press(app.buttons["Library"])
        XCTAssertTrue(app.buttons["Open PDF"].firstMatch.waitForExistence(timeout: 10))
    }
}
