import XCTest
@testable import InkfoldCore

final class DrawingTipTests: XCTestCase {
    func testTheTipIsDueWithTheFirstPDFOnly() {
        var first = DrawingTipSchedule()
        XCTAssertTrue(first.pdfOpened(drawsWithFinger: false))
        XCTAssertFalse(first.pdfOpened(drawsWithFinger: false))
        var next = DrawingTipSchedule(timesShown: first.timesShown)
        XCTAssertFalse(next.pdfOpened(drawsWithFinger: false))
    }

    func testFingerDrawingAlreadyOnUsesUpTheFirstPDF() {
        var schedule = DrawingTipSchedule()
        XCTAssertFalse(schedule.pdfOpened(drawsWithFinger: true))
        XCTAssertFalse(schedule.pdfOpened(drawsWithFinger: false))
    }

    func testThreeDragsBringItBackOnceAndNeverAgain() {
        var schedule = DrawingTipSchedule(timesShown: 1)
        XCTAssertFalse(schedule.fingerDragged())
        XCTAssertFalse(schedule.fingerDragged())
        XCTAssertTrue(schedule.fingerDragged())
        XCTAssertEqual(schedule.timesShown, DrawingTipSchedule.mostShows)
        XCTAssertFalse(schedule.canRepeat)
        for _ in 0..<6 {
            XCTAssertFalse(schedule.fingerDragged())
        }
    }

    func testDragsAreCountedWithinOneSession() {
        var first = DrawingTipSchedule(timesShown: 1)
        _ = first.fingerDragged()
        _ = first.fingerDragged()
        var next = DrawingTipSchedule(timesShown: first.timesShown)
        XCTAssertFalse(next.fingerDragged())
    }

    func testWritingStopsItComingBack() {
        var schedule = DrawingTipSchedule(timesShown: 1)
        schedule.wrote()
        for _ in 0..<6 {
            XCTAssertFalse(schedule.fingerDragged())
        }
        XCTAssertEqual(schedule.timesShown, 1)
    }

    func testTheWordsMatchTheDesign() {
        XCTAssertEqual(DrawingTip.pencilWrites.title, "Apple Pencil writes. Your finger scrolls.")
        XCTAssertEqual(DrawingTip.fingerDraws.message, "No Apple Pencil? Turn on finger drawing.")
        XCTAssertEqual(DrawingTip.actionTitle, "Draw with finger")
    }
}
