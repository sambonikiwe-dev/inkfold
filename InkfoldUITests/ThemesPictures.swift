import XCTest

/// Pictures of the themes page, for a scratch branch only. The one failure at the end is on purpose, so CI prints them.
final class ThemesPictures: XCTestCase {
    private func open(_ extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-InkfoldAdPlaceholder", "-InkfoldThemesSample"] + extra
        app.launch()
        return app
    }

    private func shot(_ name: String) {
        Thread.sleep(forTimeInterval: 1.5)
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func themes(_ app: XCUIApplication) {
        let button = app.buttons["Themes"]
        _ = button.waitForExistence(timeout: 15)
        button.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let row = app.buttons["Theme list AI usage depth"]
        if row.waitForExistence(timeout: 10) { row.tap() }
    }

    func testPictures() {
        continueAfterFailure = true
        XCUIDevice.shared.orientation = .landscapeLeft
        var app = open()
        shot("1-library")
        themes(app)
        shot("2-landscape")
        app.buttons["Theme list Untagged highlights"].tap()
        shot("3-untagged")
        app.buttons["Open in PDF"].firstMatch.tap()
        _ = app.buttons["Done"].waitForExistence(timeout: 20)
        shot("4-reader")
        XCUIDevice.shared.appearance = .dark
        app = open()
        themes(app)
        shot("5-dark")
        XCUIDevice.shared.orientation = .portrait
        shot("6-portrait")
        app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'My note'")).firstMatch.tap()
        shot("7-portrait-tagging")
        XCUIDevice.shared.appearance = .light
        app = open(["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"])
        let button = app.buttons["Themes"]
        _ = button.waitForExistence(timeout: 15)
        button.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        shot("8-portrait-large-text")
        XCUIDevice.shared.orientation = .landscapeLeft
        shot("9-landscape-large-text")
        XCUIDevice.shared.orientation = .portrait
        XCTFail("Pictures taken")
    }
}
