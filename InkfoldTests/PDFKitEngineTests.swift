import InkfoldCore
import PDFKit
import XCTest
@testable import Inkfold

final class PDFKitEngineTests: XCTestCase {
    private func makeEngine(pages: Int = 2) throws -> PDFKitEngine {
        try PDFKitEngine(data: TestPDFs.data(pages: pages))
    }

    func testRejectsDataThatIsNotAPDF() {
        XCTAssertThrowsError(try PDFKitEngine(data: Data("hello".utf8)))
    }

    func testInsertBlankPageMatchesReferenceSize() throws {
        let engine = try makeEngine()
        XCTAssertTrue(engine.insertBlankPage(style: .lined, at: 1, sizedLike: 0))
        XCTAssertEqual(engine.pageCount, 3)
        let inserted = try XCTUnwrap(engine.document.page(at: 1))
        assertRect(inserted.bounds(for: .cropBox), CGRect(origin: .zero, size: TestPDFs.letter), tolerance: 0.5)
    }

    func testEveryPaperStyleMakesAPage() throws {
        let engine = try makeEngine(pages: 1)
        for style in PaperStyle.allCases {
            XCTAssertTrue(engine.insertBlankPage(style: style, at: engine.pageCount, sizedLike: 0), "\(style)")
        }
        XCTAssertEqual(engine.pageCount, 1 + PaperStyle.allCases.count)
    }

    func testSplitIntoTwoPagesKeepsPageSize() throws {
        let engine = try makeEngine()
        XCTAssertTrue(engine.splitPage(at: 0, mode: .twoPages, style: .lined))
        XCTAssertEqual(engine.pageCount, 3)
        for index in 0..<2 {
            let page = try XCTUnwrap(engine.document.page(at: index))
            assertRect(page.bounds(for: .cropBox), CGRect(origin: .zero, size: TestPDFs.letter), tolerance: 0.5)
        }
    }

    func testExtendDownDoublesHeight() throws {
        let engine = try makeEngine()
        XCTAssertTrue(engine.splitPage(at: 1, mode: .extendDown, style: .grid))
        XCTAssertEqual(engine.pageCount, 2)
        let page = try XCTUnwrap(engine.document.page(at: 1))
        XCTAssertEqual(page.bounds(for: .cropBox).height, TestPDFs.letter.height * 2, accuracy: 0.5)
    }

    func testNotesPageAfterAddsAPage() throws {
        let engine = try makeEngine()
        XCTAssertTrue(engine.splitPage(at: 0, mode: .notesPageAfter, style: .cornell))
        XCTAssertEqual(engine.pageCount, 3)
    }

    func testSplitMovesInkWithItsHalf() throws {
        let engine = try makeEngine(pages: 1)
        let page = try XCTUnwrap(engine.document.page(at: 0))
        let bottom = TestPDFs.stroke(from: CGPoint(x: 100, y: 600), to: CGPoint(x: 300, y: 650))
        page.addAnnotation(try XCTUnwrap(InkConverter.annotation(for: bottom, mapper: page.inkfoldMapper)))

        XCTAssertTrue(engine.splitPage(at: 0, mode: .twoPages, style: .blank))
        let top = try XCTUnwrap(engine.document.page(at: 0))
        let lower = try XCTUnwrap(engine.document.page(at: 1))
        XCTAssertEqual(top.annotations.filter(InkConverter.isInkfoldInk).count, 0)
        let moved = lower.annotations.filter(InkConverter.isInkfoldInk)
        XCTAssertEqual(moved.count, 1)
        let strokes = InkConverter.strokes(from: try XCTUnwrap(moved.first), mapper: lower.inkfoldMapper)
        let expected = bottom.renderBounds.offsetBy(dx: 0, dy: -TestPDFs.letter.height / 2)
        assertRect(try XCTUnwrap(strokes.first).renderBounds, expected, tolerance: 2)
    }

    func testDuplicateRotateMoveAndDelete() throws {
        let engine = try makeEngine()
        let second = engine.document.page(at: 1)
        XCTAssertTrue(engine.duplicatePage(at: 0))
        XCTAssertEqual(engine.pageCount, 3)

        XCTAssertTrue(engine.rotatePage(at: 0, clockwise: true))
        XCTAssertEqual(engine.document.page(at: 0)?.rotation, 90)
        XCTAssertTrue(engine.rotatePage(at: 0, clockwise: false))
        XCTAssertEqual(engine.document.page(at: 0)?.rotation, 0)

        XCTAssertTrue(engine.movePage(from: 2, to: 0))
        XCTAssertTrue(engine.document.page(at: 0) === second)

        XCTAssertTrue(engine.deletePage(at: 0))
        XCTAssertTrue(engine.deletePage(at: 0))
        XCTAssertEqual(engine.pageCount, 1)
        XCTAssertFalse(engine.deletePage(at: 0), "The last page can't be deleted")
    }

    func testEditedDocumentSerializesAndReopens() throws {
        let engine = try makeEngine()
        engine.insertBlankPage(style: .dotted, at: 2, sizedLike: 1)
        _ = engine.splitPage(at: 0, mode: .twoPages, style: .lined)
        let data = try XCTUnwrap(engine.serialized())
        XCTAssertEqual(PDFDocument(data: data)?.pageCount, 4)
    }
}
