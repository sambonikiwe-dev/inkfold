import XCTest
@testable import InkfoldCore

final class PenLineWidthTests: XCTestCase {
    func testDrawnWidthMatchesWhatWasMeasured() {
        for (size, width) in [(2.4, 0.79), (2.67, 1.33), (3, 2), (3.5, 3), (4, 4), (5, 6)] {
            XCTAssertEqual(PenLineWidth.drawn(atSize: size), width, accuracy: 0.02)
        }
        XCTAssertEqual(PenLineWidth.drawn(atSize: 1), 0)
    }

    func testSizeGivesBackTheDrawnWidth() {
        for width in [0.25, 0.8, 1.34, 4] {
            XCTAssertEqual(PenLineWidth.drawn(atSize: PenLineWidth.size(drawing: width)), width, accuracy: 1e-9)
        }
        XCTAssertGreaterThan(PenLineWidth.drawn(atSize: PenLineWidth.size(drawing: 0)), 0)
    }
}
