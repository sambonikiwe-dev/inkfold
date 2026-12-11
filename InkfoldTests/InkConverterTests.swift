import PDFKit
import PencilKit
import XCTest
@testable import Inkfold

final class InkConverterTests: XCTestCase {
    func testStrokeRoundTripsOnUprightPage() throws {
        try assertRoundTrip(rotation: 0)
    }

    func testStrokeRoundTripsOnSidewaysPage() throws {
        try assertRoundTrip(rotation: 90)
    }

    func testStrokeRoundTripsOnUpsideDownPage() throws {
        try assertRoundTrip(rotation: 180)
    }

    func testAnnotationIsStandardInkMarkedAsInkfold() throws {
        let page = TestPDFs.document(pages: 1).page(at: 0)!
        let stroke = TestPDFs.stroke(from: CGPoint(x: 100, y: 100), to: CGPoint(x: 300, y: 200))
        let annotation = try XCTUnwrap(InkConverter.annotation(for: stroke, mapper: page.inkfoldMapper))
        XCTAssertEqual(annotation.type, "Ink")
        XCTAssertTrue(InkConverter.isInkfoldInk(annotation))
        XCTAssertFalse(annotation.paths?.isEmpty ?? true)
    }

    func testTopOfDisplayIsHighInPDFSpace() throws {
        let page = TestPDFs.document(pages: 1).page(at: 0)!
        let stroke = TestPDFs.stroke(from: CGPoint(x: 100, y: 50), to: CGPoint(x: 200, y: 50))
        let annotation = try XCTUnwrap(InkConverter.annotation(for: stroke, mapper: page.inkfoldMapper))
        XCTAssertGreaterThan(annotation.bounds.midY, 700)
    }

    func testInkSurvivesSavingAndReopening() throws {
        let document = TestPDFs.document(pages: 1)
        let page = document.page(at: 0)!
        let stroke = TestPDFs.stroke(from: CGPoint(x: 120, y: 300), to: CGPoint(x: 400, y: 340))
        page.addAnnotation(try XCTUnwrap(InkConverter.annotation(for: stroke, mapper: page.inkfoldMapper)))

        let data = try XCTUnwrap(document.dataRepresentation())
        let reopened = try XCTUnwrap(PDFDocument(data: data)?.page(at: 0))
        let ink = reopened.annotations.filter(InkConverter.isInkfoldInk)
        XCTAssertEqual(ink.count, 1)
        let strokes = InkConverter.strokes(from: ink[0], mapper: reopened.inkfoldMapper)
        XCTAssertEqual(strokes.count, 1)
        assertRect(try XCTUnwrap(strokes.first).renderBounds, stroke.renderBounds, tolerance: 4)
    }

    func testRebuildsStrokeWhenStoredCopyIsMissing() throws {
        let page = TestPDFs.document(pages: 1).page(at: 0)!
        let stroke = TestPDFs.stroke(from: CGPoint(x: 100, y: 100), to: CGPoint(x: 300, y: 260))
        let annotation = try XCTUnwrap(InkConverter.annotation(for: stroke, mapper: page.inkfoldMapper))
        annotation.removeValue(forAnnotationKey: InkKeys.stroke)
        let strokes = InkConverter.strokes(from: annotation, mapper: page.inkfoldMapper)
        XCTAssertEqual(strokes.count, 1)
        assertRect(try XCTUnwrap(strokes.first).renderBounds, stroke.renderBounds, tolerance: 6)
    }

    private func assertRoundTrip(rotation: Int, file: StaticString = #filePath, line: UInt = #line) throws {
        let page = TestPDFs.document(pages: 1).page(at: 0)!
        page.rotation = rotation
        let mapper = page.inkfoldMapper
        let stroke = TestPDFs.stroke(from: CGPoint(x: 80, y: 120), to: CGPoint(x: 260, y: 220))
        let annotation = try XCTUnwrap(InkConverter.annotation(for: stroke, mapper: mapper), file: file, line: line)
        let pageBox = page.bounds(for: .cropBox)
        XCTAssertTrue(pageBox.intersects(annotation.bounds), "Ink landed off the page at \(annotation.bounds)", file: file, line: line)
        let back = InkConverter.strokes(from: annotation, mapper: mapper)
        XCTAssertEqual(back.count, 1, file: file, line: line)
        assertRect(try XCTUnwrap(back.first, file: file, line: line).renderBounds, stroke.renderBounds, tolerance: 2, file: file, line: line)
    }
}
