import InkfoldCore
import PDFKit
import PencilKit
import XCTest
@testable import Inkfold

/// Covers the fixes from the first test on a real iPad: pages that don't change
/// under the writing hand, and space opened inside a page.
final class IPadTestFixTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        UserDefaults.standard.removeObject(forKey: "newPageStyle")
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
    }

    private func openSession(data: Data = TestPDFs.data(pages: 2)) throws -> DocumentSession {
        let url = folder.appendingPathComponent("Notes.pdf")
        try data.write(to: url)
        let file = DocumentFile(url: url)
        return try DocumentSession(file: file, data: file.read(), recordID: UUID(), startPage: 0)
    }

    private func inkCount(on page: PDFPage) -> Int {
        page.annotations.filter(InkConverter.isInkfoldInk).count
    }

    private func dataWithInk(at points: (CGPoint, CGPoint)) throws -> Data {
        let document = TestPDFs.document(pages: 2)
        let page = try XCTUnwrap(document.page(at: 0))
        let stroke = TestPDFs.stroke(from: points.0, to: points.1)
        page.addAnnotation(try XCTUnwrap(InkConverter.annotation(for: stroke, mapper: page.inkfoldMapper)))
        return try XCTUnwrap(document.dataRepresentation())
    }

    func testInkComesOffThePagesBeforeTheReaderShowsThem() throws {
        let session = try openSession(data: dataWithInk(at: (CGPoint(x: 100, y: 300), CGPoint(x: 300, y: 320))))
        let page = try XCTUnwrap(session.engine.document.page(at: 0))
        XCTAssertEqual(inkCount(on: page), 0)
        XCTAssertTrue(session.ink.isLive(page))
        XCTAssertEqual(session.ink.lift(page).strokes.count, 1)
    }

    func testSavingNeverChangesTheShownPages() throws {
        let session = try openSession()
        let page = try XCTUnwrap(session.engine.document.page(at: 0))
        let stroke = TestPDFs.stroke(from: CGPoint(x: 100, y: 400), to: CGPoint(x: 300, y: 420))
        session.inkDidChange(on: page, drawing: PKDrawing(strokes: [stroke]))
        let before = page.annotations.count

        let data = try XCTUnwrap(session.exportData())
        XCTAssertEqual(page.annotations.count, before, "Exporting wrote into the page on screen")
        let saved = try XCTUnwrap(PDFDocument(data: data)?.page(at: 0))
        XCTAssertEqual(inkCount(on: saved), 1)

        let done = expectation(description: "saved")
        session.saveNow { done.fulfill() }
        wait(for: [done], timeout: 10)
        XCTAssertEqual(session.saveState, .saved)
        XCTAssertEqual(page.annotations.count, before, "Saving wrote into the page on screen")
        let onDisk = try XCTUnwrap(PDFDocument(url: folder.appendingPathComponent("Notes.pdf"))?.page(at: 0))
        XCTAssertEqual(inkCount(on: onDisk), 1)
    }

    func testScrollingAPageAwayKeepsItsCanvasAndLeavesThePageAlone() throws {
        let session = try openSession()
        let view = PDFView(frame: CGRect(x: 0, y: 0, width: 800, height: 1000))
        view.document = session.engine.document
        let page = try XCTUnwrap(session.engine.document.page(at: 0))
        let provider = session.overlayProvider
        let first = try XCTUnwrap(provider.pdfView(view, overlayViewFor: page) as? PageCanvasView)
        let stroke = TestPDFs.stroke(from: CGPoint(x: 100, y: 400), to: CGPoint(x: 300, y: 420))
        first.setDrawing(PKDrawing(strokes: [stroke]))

        provider.pdfView(view, willEndDisplayingOverlayView: first, for: page)
        XCTAssertEqual(inkCount(on: page), 0, "The page changed as it left the screen")
        XCTAssertEqual(session.ink.lift(page).strokes.count, 1, "The ink wasn't kept")
        let again = provider.pdfView(view, overlayViewFor: page)
        XCTAssertTrue(again === first, "The canvas was rebuilt instead of reused")
    }

    func testAddSpaceOpensFiveLinesAtTheSpotAndCanGrow() throws {
        let session = try openSession()
        let page = try XCTUnwrap(session.engine.document.page(at: 0))
        let above = TestPDFs.stroke(from: CGPoint(x: 100, y: 200), to: CGPoint(x: 300, y: 210))
        let below = TestPDFs.stroke(from: CGPoint(x: 100, y: 600), to: CGPoint(x: 300, y: 610))
        session.inkDidChange(on: page, drawing: PKDrawing(strokes: [above, below]))
        let height = TestPDFs.letter.height

        session.addSpace(onPage: 0, atDisplayY: 400)
        XCTAssertEqual(session.pageCount, 2)
        XCTAssertEqual(session.spacePlacement, .added(pageIndex: 0, endY: 520, lines: 5))
        let grown = try XCTUnwrap(session.engine.document.page(at: 0))
        XCTAssertEqual(grown.inkfoldMapper.displaySize.height, height + 120, accuracy: 0.5)
        XCTAssertEqual(inkCount(on: grown), 0, "Ink should be back on the canvas, not on the page")
        let strokes = session.ink.lift(grown).strokes.sorted { $0.renderBounds.minY < $1.renderBounds.minY }
        XCTAssertEqual(strokes.count, 2)
        assertRect(strokes[0].renderBounds, above.renderBounds, tolerance: 4)
        assertRect(strokes[1].renderBounds, below.renderBounds.offsetBy(dx: 0, dy: 120), tolerance: 4)

        session.addMoreSpace()
        XCTAssertEqual(session.spacePlacement, .added(pageIndex: 0, endY: 640, lines: 10))
        let taller = try XCTUnwrap(session.engine.document.page(at: 0))
        XCTAssertEqual(taller.inkfoldMapper.displaySize.height, height + 240, accuracy: 0.5)

        session.finishAddingSpace()
        XCTAssertEqual(session.spacePlacement, .idle)
    }

    func testSpaceNeverCutsThroughAPrintedLine() throws {
        let session = try openSession()
        session.addSpace(onPage: 0, atDisplayY: 85)
        guard case .added(_, let endY, _) = session.spacePlacement else {
            return XCTFail("No space was added")
        }
        XCTAssertGreaterThan(endY - 120, 95, "The space started inside the \"Page 1\" line")
    }

    func testChoosingASpotTurnsDrawingOff() throws {
        let session = try openSession()
        session.beginAddingSpace()
        XCTAssertEqual(session.spacePlacement, .choosing)
        session.tool = .highlighter
        XCTAssertEqual(session.spacePlacement, .idle, "Picking a tool should leave space mode")
    }

    func testNotePopUpsMoveWithTheirHighlight() throws {
        let engine = try PDFKitEngine(data: TestPDFs.data(pages: 1))
        let page = try XCTUnwrap(engine.document.page(at: 0))
        let highlight = PDFAnnotation(bounds: CGRect(x: 72, y: 680, width: 200, height: 14), forType: .highlight, withProperties: nil)
        let popup = PDFAnnotation(bounds: CGRect(x: 612, y: 600, width: 180, height: 94), forType: .popup, withProperties: nil)
        highlight.popup = popup
        page.addAnnotation(highlight)
        page.addAnnotation(popup)

        XCTAssertTrue(engine.insertGap(atPage: 0, displayY: 300, height: 120, style: .lined))
        let grown = try XCTUnwrap(engine.document.page(at: 0))
        let highlights = grown.annotations.filter { $0.type == "Highlight" }
        let popups = grown.annotations.filter { $0.type == "Popup" }
        XCTAssertEqual(highlights.count, 1)
        XCTAssertEqual(popups.count, 1, "Pop-ups: \(popups.map(\.bounds))")
        assertRect(try XCTUnwrap(highlights.first).bounds, highlight.bounds.offsetBy(dx: 0, dy: 120), tolerance: 0.5)
        assertRect(try XCTUnwrap(highlights.first?.popup).bounds, popup.bounds.offsetBy(dx: 0, dy: 120), tolerance: 0.5)
        assertRect(try XCTUnwrap(popups.first).bounds, popup.bounds.offsetBy(dx: 0, dy: 120), tolerance: 0.5)
    }
}
