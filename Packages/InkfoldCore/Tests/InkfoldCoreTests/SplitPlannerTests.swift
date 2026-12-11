import XCTest
import CoreGraphics
@testable import InkfoldCore

final class SplitPlannerTests: XCTestCase {
    private let letter = CGRect(x: 0, y: 0, width: 612, height: 792)

    func testTwoPagesKeepThePageSizeWithEqualWritingSpace() {
        let outputs = SplitPlanner.plan(mode: .twoPages, pageBox: letter, rotation: 0)
        XCTAssertEqual(outputs.count, 2)
        for output in outputs {
            XCTAssertEqual(output.pageBox, CGRect(x: 0, y: 0, width: 612, height: 792))
            XCTAssertEqual(output.writingArea, CGRect(x: 0, y: 396, width: 612, height: 396))
        }
        XCTAssertEqual(outputs[0].sourceRegion, CGRect(x: 0, y: 396, width: 612, height: 396))
        XCTAssertEqual(outputs[0].translation, CGPoint(x: 0, y: 0))
        XCTAssertEqual(outputs[1].sourceRegion, CGRect(x: 0, y: 0, width: 612, height: 396))
        XCTAssertEqual(outputs[1].translation, CGPoint(x: 0, y: 396))
    }

    func testHalvesLandAtTheTopOfEachNewPage() {
        let box = CGRect(x: 20, y: 30, width: 600, height: 800)
        for rotation in [0, 90, 180, 270] {
            let old = PageSpaceMapper(pageBox: box, rotation: rotation)
            let outputs = SplitPlanner.plan(mode: .twoPages, pageBox: box, rotation: rotation)
            let half = Double(old.displaySize.height) / 2
            for (index, output) in outputs.enumerated() {
                let displayPoint = CGPoint(x: 15, y: Double(index) * half + 10)
                let pdfPoint = old.toPDF(displayPoint)
                let moved = CGPoint(x: pdfPoint.x + output.translation.x, y: pdfPoint.y + output.translation.y)
                let shown = output.mapper.toDisplay(moved)
                XCTAssertEqual(Double(shown.x), 15, accuracy: 1e-6, "rotation \(rotation) half \(index)")
                XCTAssertEqual(Double(shown.y), 10, accuracy: 1e-6, "rotation \(rotation) half \(index)")
                XCTAssertEqual(output.rotation, rotation)
                XCTAssertEqual(Double(output.mapper.displaySize.width), Double(old.displaySize.width), accuracy: 1e-6)
            }
        }
    }

    func testExtendDownAddsHalfAPageBelow() {
        let outputs = SplitPlanner.plan(mode: .extendDown, pageBox: letter, rotation: 0, writingSpaceRatio: 0.5)
        XCTAssertEqual(outputs.count, 1)
        XCTAssertEqual(outputs[0].pageBox.size, CGSize(width: 612, height: 1188))
        XCTAssertEqual(outputs[0].translation, CGPoint(x: 0, y: 396))
        XCTAssertEqual(outputs[0].writingArea, CGRect(x: 0, y: 792, width: 612, height: 396))
    }

    func testNotesPageAfterLeavesThePageAlone() {
        XCTAssertTrue(SplitPlanner.plan(mode: .notesPageAfter, pageBox: letter, rotation: 0).isEmpty)
    }

    func testAnnotationsFollowTheHalfHoldingTheirCentre() {
        let outputs = SplitPlanner.plan(mode: .twoPages, pageBox: letter, rotation: 0)
        XCTAssertEqual(SplitPlanner.outputIndex(for: CGRect(x: 50, y: 700, width: 40, height: 20), in: outputs), 0)
        XCTAssertEqual(SplitPlanner.outputIndex(for: CGRect(x: 50, y: 100, width: 40, height: 20), in: outputs), 1)
        XCTAssertEqual(SplitPlanner.outputIndex(for: CGRect(x: 50, y: 380, width: 40, height: 40), in: outputs), 0)
        XCTAssertEqual(SplitPlanner.outputIndex(for: CGRect(x: 50, y: -60, width: 10, height: 10), in: outputs), 1)
        XCTAssertNil(SplitPlanner.outputIndex(for: .zero, in: []))
    }
}
