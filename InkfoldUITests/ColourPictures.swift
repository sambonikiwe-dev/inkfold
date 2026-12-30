import XCTest

/// Pictures of the launch colours, for a scratch branch only.
final class ColourPictures: XCTestCase {
    private func shot(_ name: String) {
        Thread.sleep(forTimeInterval: 2)
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func press(_ element: XCUIElement) {
        guard element.waitForExistence(timeout: 30) else { return XCTFail("Missing \(element)") }
        element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    }

    private func open(_ extra: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-InkfoldAdPlaceholder", "-drawingTipShows", "2", "-allowsFingerDrawing", "YES"] + extra
        app.launch()
        return app
    }

    private func drag(_ app: XCUIApplication, _ y: Double) {
        let window = app.windows.firstMatch
        window.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: y))
            .press(forDuration: 0.1, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: y + 0.03)))
    }

    private func pictures(_ mode: String) {
        continueAfterFailure = true
        XCUIDevice.shared.orientation = .landscapeLeft
        var app = open(["-InkfoldUITestSample"])
        press(app.buttons["Pen colour and thickness"])
        press(app.buttons["Teal"])
        shot("\(mode)-1-pen-options")
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.9)).tap()
        Thread.sleep(forTimeInterval: 1)
        drag(app, 0.5)
        drag(app, 0.6)
        shot("\(mode)-2-toolbar-teal-ink")
        press(app.buttons["Underline"])
        press(app.buttons["Underline colour and thickness"])
        shot("\(mode)-3-underline-options")
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.9)).tap()
        press(app.buttons["Lasso"])
        press(app.buttons["Recolour"])
        shot("\(mode)-4-recolour")
        app = open(["-InkfoldThemesSample"])
        shot("\(mode)-5-library")
        press(app.buttons["Themes"])
        press(app.buttons["Theme list AI usage depth"])
        shot("\(mode)-6-themes")
    }

    func testLight() {
        XCUIDevice.shared.appearance = .light
        pictures("light")
    }

    func testDark() {
        XCUIDevice.shared.appearance = .dark
        pictures("dark")
    }
}
