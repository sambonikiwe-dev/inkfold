import XCTest
import CoreGraphics
@testable import InkfoldCore

final class GeometryAndPaperTests: XCTestCase {
    func testAnnotationBoundsCoverLineWidth() {
        let bounds = StrokeGeometry.annotationBounds(
            for: [CGPoint(x: 10, y: 10), CGPoint(x: 30, y: 20)],
            lineWidth: 4,
            margin: 1
        )
        XCTAssertEqual(bounds, CGRect(x: 7, y: 7, width: 26, height: 16))
        XCTAssertEqual(StrokeGeometry.annotationBounds(for: [], lineWidth: 4), .zero)
    }

    func testRelativePointsAndAverageWidth() {
        let points = StrokeGeometry.relative([CGPoint(x: 5, y: 7)], to: CGPoint(x: 2, y: 3))
        XCTAssertEqual(points, [CGPoint(x: 3, y: 4)])
        XCTAssertEqual(StrokeGeometry.averageWidth([2, 4, .nan, 0]), 3)
        XCTAssertEqual(StrokeGeometry.averageWidth([], fallback: 1.5), 1.5)
    }

    func testSimplifyKeepsEndsAndDropsCrowdedPoints() {
        let points = (0...10).map { CGPoint(x: Double($0) * 0.4, y: 0) }
        let simplified = StrokeGeometry.simplify(points, minimumDistance: 1)
        XCTAssertEqual(simplified.first, points.first)
        XCTAssertEqual(simplified.last, points.last)
        XCTAssertLessThan(simplified.count, points.count)
    }

    func testLinedPaperRules() {
        let marks = PaperTemplate.marks(for: .lined, in: CGRect(x: 0, y: 0, width: 200, height: 100), spacing: 24)
        XCTAssertEqual(marks.segments.map { Double($0.start.y) }, [24, 48, 72])
        XCTAssertTrue(marks.dots.isEmpty)
    }

    func testBlankDottedAndCornell() {
        let rect = CGRect(x: 0, y: 0, width: 120, height: 120)
        XCTAssertEqual(PaperTemplate.marks(for: .blank, in: rect), PaperMarks())
        XCTAssertEqual(PaperTemplate.marks(for: .dotted, in: rect, spacing: 24).dots.count, 16)
        let cornell = PaperTemplate.marks(for: .cornell, in: CGRect(x: 0, y: 0, width: 600, height: 800))
        XCTAssertEqual(cornell.segments.filter(\.isStrong).count, 3)
    }

    func testToolPaletteRemembersPerToolChoices() {
        var palette = ToolPalette()
        palette.select(colourIndex: 2, for: .pen)
        palette.select(widthIndex: 9, for: .highlighter)
        XCTAssertEqual(palette.colour(for: .pen), ToolPalette.penColours[2])
        XCTAssertEqual(palette.width(for: .highlighter), ToolPalette.highlighterWidths.last)
        XCTAssertEqual(palette.colour(for: .highlighter), ToolPalette.highlighterColours[0])
        XCTAssertEqual(InkColour(hex: "#FF0000"), InkColour(red: 1, green: 0, blue: 0))
        XCTAssertNil(InkColour(hex: "nope"))
    }

    /// The choice is saved by position, so a green pen picked in an older version opens as teal.
    func testTheFourthPenIsTealAndASavedChoiceOfItStillWorks() throws {
        var palette = ToolPalette()
        palette.select(colourIndex: 3, for: .pen)
        let reopened = try JSONDecoder().decode(ToolPalette.self, from: JSONEncoder().encode(palette))
        XCTAssertEqual(reopened.colour(for: .pen), InkColour(hex: "#0C8599"))
        XCTAssertEqual(ToolPalette.colourNames(for: .pen), ["Black", "Blue", "Red", "Teal"])
        XCTAssertEqual(ToolPalette.colourNames(for: .pen).count, ToolPalette.penColours.count)
    }
}
