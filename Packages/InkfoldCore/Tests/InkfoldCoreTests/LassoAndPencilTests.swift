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
    func testThePencilHoldsThePageStill() {
        XCTAssertEqual(ScrollLock.hold(pencilTouches: 1, touchRadii: []), .everything)
        XCTAssertEqual(ScrollLock.hold(pencilTouches: 1, touchRadii: [20.8, 20.8], isZooming: true), .everything)
        XCTAssertEqual(ScrollLock.hold(pencilTouches: 0, touchRadii: []), .nothing)
    }

    func testARestingHandHoldsThePageStill() {
        XCTAssertEqual(ScrollLock.hold(pencilTouches: 0, touchRadii: [72.9]), .everything)
        XCTAssertEqual(ScrollLock.hold(pencilTouches: 0, touchRadii: [20.8, 72.9]), .everything)
        XCTAssertEqual(ScrollLock.hold(pencilTouches: 0, touchRadii: [20.8, 52, 20.8]), .everything)
        XCTAssertEqual(ScrollLock.hold(pencilTouches: 0, touchRadii: [52]), .oneFingerScrolling)
    }

    func testAFingerOrThumbScrolls() {
        for radius in [20.8, 31.2, 37.2, 41.6] {
            XCTAssertEqual(ScrollLock.hold(pencilTouches: 0, touchRadii: [radius]), .nothing)
        }
    }

    func testAThumbAndFingerCanZoom() {
        XCTAssertEqual(ScrollLock.hold(pencilTouches: 0, touchRadii: [41.6, 20.8]), .nothing)
        XCTAssertEqual(ScrollLock.hold(pencilTouches: 0, touchRadii: [52, 41.6]), .nothing)
        XCTAssertEqual(ScrollLock.hold(pencilTouches: 0, touchRadii: [62.4, 20.8], isZooming: true), .nothing)
    }
}

final class ZoomLevelsTests: XCTestCase {
    func testStepsGoUpAndDownThroughFit() {
        XCTAssertEqual(ZoomLevels.up(from: 1, largest: 3), 1.25)
        XCTAssertEqual(ZoomLevels.up(from: 1.31, largest: 3), 1.5)
        XCTAssertEqual(ZoomLevels.up(from: 2.5, largest: 2.9), 2.9)
        XCTAssertEqual(ZoomLevels.up(from: 5, largest: 6), 6)
        XCTAssertEqual(ZoomLevels.down(from: 1.25), 1)
        XCTAssertEqual(ZoomLevels.down(from: 1), 0.75)
        XCTAssertEqual(ZoomLevels.down(from: 0.5), 0.5)
    }

    func testTheRangeReachesTheSharpestScaleAndTwiceFit() {
        XCTAssertEqual(ZoomLevels.scaleRange(fit: 1.36), 0.68...4)
        XCTAssertEqual(ZoomLevels.scaleRange(fit: 3), 1.5...6)
        XCTAssertTrue(ZoomLevels.isFit(1.005))
        XCTAssertFalse(ZoomLevels.isFit(1.05))
        XCTAssertEqual(ZoomLevels.percent(1.254), 125)
    }
}
