import XCTest
import CoreGraphics
@testable import InkfoldCore

final class PageSpaceMapperTests: XCTestCase {
    private let letter = CGRect(x: 0, y: 0, width: 612, height: 792)

    func testUnrotatedPageFlipsY() {
        let mapper = PageSpaceMapper(pageBox: letter, rotation: 0)
        assertPoint(mapper.toDisplay(CGPoint(x: 0, y: 792)), CGPoint(x: 0, y: 0))
        assertPoint(mapper.toDisplay(CGPoint(x: 612, y: 0)), CGPoint(x: 612, y: 792))
        XCTAssertEqual(mapper.displaySize, CGSize(width: 612, height: 792))
    }

    func testOffsetCropBox() {
        let box = CGRect(x: 30, y: 40, width: 500, height: 700)
        let mapper = PageSpaceMapper(pageBox: box, rotation: 0)
        assertPoint(mapper.toDisplay(CGPoint(x: 30, y: 740)), .zero)
        assertPoint(mapper.toPDF(CGPoint(x: 500, y: 700)), CGPoint(x: 530, y: 40))
    }

    func testClockwiseQuarterTurnMovesTopLeftToTopRight() {
        let mapper = PageSpaceMapper(pageBox: letter, rotation: 90)
        XCTAssertEqual(mapper.displaySize, CGSize(width: 792, height: 612))
        assertPoint(mapper.toDisplay(CGPoint(x: 0, y: 792)), CGPoint(x: 792, y: 0))
        assertPoint(mapper.toDisplay(CGPoint(x: 612, y: 792)), CGPoint(x: 792, y: 612))
        assertPoint(mapper.toDisplay(CGPoint(x: 0, y: 0)), CGPoint(x: 0, y: 0))
    }

    func testHalfTurn() {
        let mapper = PageSpaceMapper(pageBox: letter, rotation: 180)
        assertPoint(mapper.toDisplay(CGPoint(x: 0, y: 792)), CGPoint(x: 612, y: 792))
        assertPoint(mapper.toDisplay(CGPoint(x: 612, y: 0)), CGPoint(x: 0, y: 0))
    }

    func testThreeQuarterTurnMovesTopLeftToBottomLeft() {
        let mapper = PageSpaceMapper(pageBox: letter, rotation: 270)
        assertPoint(mapper.toDisplay(CGPoint(x: 0, y: 792)), CGPoint(x: 0, y: 612))
        assertPoint(mapper.toDisplay(CGPoint(x: 612, y: 792)), CGPoint(x: 0, y: 0))
    }

    func testRoundTripForEveryRotation() {
        let box = CGRect(x: 12, y: -8, width: 400, height: 600)
        let sample = CGPoint(x: 123.5, y: 456.25)
        for rotation in [0, 90, 180, 270, -90, 450] {
            let mapper = PageSpaceMapper(pageBox: box, rotation: rotation)
            assertPoint(mapper.toPDF(mapper.toDisplay(sample)), sample)
            let shown = mapper.toDisplay(box)
            XCTAssertEqual(Double(shown.minX), 0, accuracy: 1e-9)
            XCTAssertEqual(Double(shown.minY), 0, accuracy: 1e-9)
            XCTAssertEqual(shown.size, mapper.displaySize)
        }
    }

    func testRotationNormalisation() {
        XCTAssertEqual(PageSpaceMapper.normalize(-90), 270)
        XCTAssertEqual(PageSpaceMapper.normalize(450), 90)
        XCTAssertEqual(PageSpaceMapper.normalize(360), 0)
    }

    func testTransformInverseAndConcatenation() {
        let t = PlaneTransform(a: 0, b: 1, c: -1, d: 0, tx: 10, ty: 20)
        guard let inverse = t.inverted else { return XCTFail("expected an inverse") }
        XCTAssertTrue(t.concatenating(inverse).isApproximatelyEqual(to: .identity))
        let p = CGPoint(x: 3, y: 4)
        let both = t.concatenating(.translation(x: 5, y: 6))
        assertPoint(both.apply(p), CGPoint(x: t.apply(p).x + 5, y: t.apply(p).y + 6))
    }

    private func assertPoint(_ actual: CGPoint, _ expected: CGPoint, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(Double(actual.x), Double(expected.x), accuracy: 1e-6, file: file, line: line)
        XCTAssertEqual(Double(actual.y), Double(expected.y), accuracy: 1e-6, file: file, line: line)
    }
}
