import XCTest
import InkfoldCore
import PencilKit
@testable import Inkfold

final class InkRecolourTests: XCTestCase {
    private let loop = [CGPoint(x: 0, y: 0), CGPoint(x: 200, y: 0), CGPoint(x: 200, y: 200), CGPoint(x: 0, y: 200)]

    func testOnlyStrokesInsideTheLoopChangeColour() {
        let inside = TestPDFs.stroke(from: CGPoint(x: 20, y: 50), to: CGPoint(x: 150, y: 60))
        let outside = TestPDFs.stroke(from: CGPoint(x: 300, y: 300), to: CGPoint(x: 400, y: 320))
        let result = InkRecolour.recolour(PKDrawing(strokes: [inside, outside]), inside: loop, colourIndex: 2)
        XCTAssertEqual(result.changed, 1)
        assertSameColour(result.drawing.strokes[0].ink.color, ToolPalette.penColours[2].uiColor)
        assertSameColour(result.drawing.strokes[1].ink.color, outside.ink.color)
        XCTAssertEqual(result.drawing.strokes[0].ink.inkType, .pen)
    }

    func testHighlighterStrokesTakeTheHighlighterColour() {
        let marker = TestPDFs.stroke(from: CGPoint(x: 20, y: 100), to: CGPoint(x: 180, y: 100), width: 14, ink: .marker)
        let result = InkRecolour.recolour(PKDrawing(strokes: [marker]), inside: loop, colourIndex: 1)
        XCTAssertEqual(result.drawing.strokes[0].ink.inkType, .marker)
        assertSameColour(result.drawing.strokes[0].ink.color, ToolPalette.highlighterColours[1].uiColor)
    }

    func testMovedStrokesAreJudgedWhereTheyAppear() {
        var moved = TestPDFs.stroke(from: CGPoint(x: 20, y: 50), to: CGPoint(x: 150, y: 60))
        moved.transform = CGAffineTransform(translationX: 500, y: 0)
        let result = InkRecolour.recolour(PKDrawing(strokes: [moved]), inside: loop, colourIndex: 1)
        XCTAssertEqual(result.changed, 0)
    }
}

/// Compares two colours by their sRGB components, since PencilKit may hand back
/// a colour in a different colour space.
func assertSameColour(_ actual: UIColor, _ expected: UIColor, file: StaticString = #filePath, line: UInt = #line) {
    var a: (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
    var e: (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
    actual.getRed(&a.0, green: &a.1, blue: &a.2, alpha: &a.3)
    expected.getRed(&e.0, green: &e.1, blue: &e.2, alpha: &e.3)
    let gap = max(abs(a.0 - e.0), abs(a.1 - e.1), abs(a.2 - e.2), abs(a.3 - e.3))
    XCTAssertLessThan(gap, 0.02, "Got \(actual), expected \(expected)", file: file, line: line)
}
