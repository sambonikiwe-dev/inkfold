import XCTest
import CoreGraphics
@testable import InkfoldCore

final class LassoAndPencilTests: XCTestCase {
    private let square = [CGPoint(x: 0, y: 0), CGPoint(x: 100, y: 0), CGPoint(x: 100, y: 100), CGPoint(x: 0, y: 100)]

    func testPointsInsideAndOutsideASquare() {
        XCTAssertTrue(LassoGeometry.contains(square, CGPoint(x: 50, y: 50)))
        XCTAssertFalse(LassoGeometry.contains(square, CGPoint(x: 150, y: 50)))
        XCTAssertFalse(LassoGeometry.contains(square, CGPoint(x: 50, y: -1)))
    }

    func testTooFewPointsSelectNothing() {
        XCTAssertFalse(LassoGeometry.contains([CGPoint(x: 0, y: 0), CGPoint(x: 10, y: 10)], CGPoint(x: 5, y: 5)))
    }

    func testConcaveLoopLeavesTheNotchOut() {
        let shape = [CGPoint(x: 0, y: 0), CGPoint(x: 100, y: 0), CGPoint(x: 100, y: 100),
                     CGPoint(x: 60, y: 100), CGPoint(x: 60, y: 40), CGPoint(x: 40, y: 40),
                     CGPoint(x: 40, y: 100), CGPoint(x: 0, y: 100)]
        XCTAssertTrue(LassoGeometry.contains(shape, CGPoint(x: 20, y: 80)))
        XCTAssertFalse(LassoGeometry.contains(shape, CGPoint(x: 50, y: 80)))
    }

    func testStrokesNeedMostOfTheirPointsInside() {
        let inside = (0...10).map { CGPoint(x: 10 + Double($0) * 5, y: 50) }
        let straddling = (0...10).map { CGPoint(x: 80 + Double($0) * 5, y: 50) }
        let outside = (0...10).map { CGPoint(x: 200 + Double($0), y: 200) }
        XCTAssertEqual(LassoGeometry.selectedIndices(of: [inside, straddling, outside], loop: square), [0])
        XCTAssertFalse(LassoGeometry.selects([], loop: square))
    }

    func testEraserGestureFlipsBackToTheLastTool() {
        var pencil = PencilToolSwitch()
        XCTAssertEqual(pencil.tool(after: .eraser, current: .highlighter), .eraser)
        XCTAssertEqual(pencil.tool(after: .eraser, current: .eraser), .highlighter)
        XCTAssertNil(pencil.remembered)
    }

    func testPreviousToolGestureSwapsTwoTools() {
        var pencil = PencilToolSwitch(remembered: .highlighter)
        XCTAssertEqual(pencil.tool(after: .previousTool, current: .pen), .highlighter)
        XCTAssertEqual(pencil.tool(after: .previousTool, current: .highlighter), .pen)
    }

    func testNothingKeepsTheTool() {
        var pencil = PencilToolSwitch()
        XCTAssertEqual(pencil.tool(after: .nothing, current: .lasso), .lasso)
        XCTAssertNil(pencil.remembered)
    }
}

final class ScrollLockTests: XCTestCase {
    func testPencilAndPalmHoldThePageStill() {
        var lock = ScrollLock()
        XCTAssertFalse(lock.isLocked)
        lock.pencilDown()
        XCTAssertTrue(lock.isLocked)
        lock.palmDown()
        lock.pencilUp()
        XCTAssertTrue(lock.isLocked, "A resting palm still holds the page")
        lock.palmUp()
        XCTAssertFalse(lock.isLocked)
        lock.pencilUp()
        XCTAssertEqual(lock.pencilTouches, 0)
    }

    func testFingersAreNotPalms() {
        XCTAssertFalse(ScrollLock.isPalm(majorRadius: 20.8))
        XCTAssertTrue(ScrollLock.isPalm(majorRadius: 41.6))
    }
}
