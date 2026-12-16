import InkfoldCore
import PDFKit
import PencilKit
import XCTest
@testable import Inkfold

/// Covers the fixes from the second iPad test: ink drawn at screen size, a
/// thinner fine pen, and writing space that stays in the column tapped.
final class RetestFixTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        UserDefaults.standard.removeObject(forKey: "newPageStyle")
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
    }

    private func openTwoColumnSession() throws -> DocumentSession {
        let data = UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: TestPDFs.letter)).pdfData { context in
            context.beginPage()
            let font = UIFont.systemFont(ofSize: 14)
            for index in 0..<10 {
                let y = 100 + CGFloat(index) * 20
                ("Left column line number \(index)" as NSString).draw(at: CGPoint(x: 60, y: y), withAttributes: [.font: font])
                ("Right column line number \(index)" as NSString).draw(at: CGPoint(x: 340, y: y), withAttributes: [.font: font])
            }
        }
        let url = folder.appendingPathComponent("Columns.pdf")
        try data.write(to: url)
        let file = DocumentFile(url: url)
        return try DocumentSession(file: file, data: file.read(), recordID: UUID(), startPage: 0)
    }

    func testSpaceOnATwoColumnPageOpensOnlyInTheTappedColumn() throws {
        let session = try openTwoColumnSession()
        let page = try XCTUnwrap(session.engine.document.page(at: 0))
        let left = TestPDFs.stroke(from: CGPoint(x: 80, y: 276), to: CGPoint(x: 250, y: 284))
        let right = TestPDFs.stroke(from: CGPoint(x: 360, y: 276), to: CGPoint(x: 520, y: 284))
        let footer = TestPDFs.stroke(from: CGPoint(x: 200, y: 600), to: CGPoint(x: 420, y: 610))
        session.inkDidChange(on: page, drawing: PKDrawing(strokes: [left, right, footer]))

        session.addSpace(onPage: 0, atDisplayY: 250, displayX: 450)
        guard case .added(0, _, 5) = session.spacePlacement else {
            return XCTFail("No space was added: \(session.spacePlacement)")
        }
        var grown = try XCTUnwrap(session.engine.document.page(at: 0))
        XCTAssertEqual(grown.inkfoldMapper.displaySize.height, TestPDFs.letter.height + 120, accuracy: 0.5)
        var strokes = sortedStrokes(on: grown, in: session)
        XCTAssertEqual(strokes.count, 3)
        assertRect(strokes[0].renderBounds, left.renderBounds, tolerance: 4)
        assertRect(strokes[1].renderBounds, right.renderBounds.offsetBy(dx: 0, dy: 120), tolerance: 4)
        assertRect(strokes[2].renderBounds, footer.renderBounds.offsetBy(dx: 0, dy: 120), tolerance: 4)

        session.addMoreSpace()
        grown = try XCTUnwrap(session.engine.document.page(at: 0))
        strokes = sortedStrokes(on: grown, in: session)
        assertRect(strokes[0].renderBounds, left.renderBounds, tolerance: 4)
        assertRect(strokes[1].renderBounds, right.renderBounds.offsetBy(dx: 0, dy: 240), tolerance: 4)
        assertRect(strokes[2].renderBounds, footer.renderBounds.offsetBy(dx: 0, dy: 240), tolerance: 4)
    }

    /// Strokes ordered left column, right column, then the full-width one below.
    private func sortedStrokes(on page: PDFPage, in session: DocumentSession) -> [PKStroke] {
        session.ink.lift(page).strokes.sorted { first, second in
            let a = first.renderBounds, b = second.renderBounds
            return abs(a.minY - b.minY) > 200 ? a.minY < b.minY : a.minX < b.minX
        }
    }

    func testSpaceOnASingleColumnPageStillSpansThePage() throws {
        let url = folder.appendingPathComponent("Notes.pdf")
        try TestPDFs.data(pages: 1).write(to: url)
        let file = DocumentFile(url: url)
        let session = try DocumentSession(file: file, data: file.read(), recordID: UUID(), startPage: 0)
        let page = try XCTUnwrap(session.engine.document.page(at: 0))
        let left = TestPDFs.stroke(from: CGPoint(x: 80, y: 600), to: CGPoint(x: 250, y: 610))
        let right = TestPDFs.stroke(from: CGPoint(x: 360, y: 600), to: CGPoint(x: 520, y: 610))
        session.inkDidChange(on: page, drawing: PKDrawing(strokes: [left, right]))

        session.addSpace(onPage: 0, atDisplayY: 400, displayX: 450)
        let grown = try XCTUnwrap(session.engine.document.page(at: 0))
        let strokes = session.ink.lift(grown).strokes.sorted { $0.renderBounds.minX < $1.renderBounds.minX }
        assertRect(strokes[0].renderBounds, left.renderBounds.offsetBy(dx: 0, dy: 120), tolerance: 4)
        assertRect(strokes[1].renderBounds, right.renderBounds.offsetBy(dx: 0, dy: 120), tolerance: 4)
    }

    func testTheCanvasDrawsAtTheSizeItIsShown() throws {
        let page = try XCTUnwrap(TestPDFs.document(pages: 1).page(at: 0))
        let stroke = TestPDFs.stroke(from: CGPoint(x: 100, y: 100), to: CGPoint(x: 300, y: 120))
        let overlay = PageCanvasView(page: page, drawing: PKDrawing(strokes: [stroke]))
        overlay.frame = CGRect(x: 0, y: 0, width: TestPDFs.letter.width * 2, height: TestPDFs.letter.height * 2)
        overlay.layoutIfNeeded()

        XCTAssertEqual(overlay.canvas.zoomScale, 2, accuracy: 0.01)
        assertRect(overlay.canvas.frame, overlay.bounds, tolerance: 0.5)
        assertRect(overlay.canvas.drawing.strokes[0].renderBounds, stroke.renderBounds, tolerance: 0.5)

        overlay.frame = CGRect(x: 0, y: 0, width: TestPDFs.letter.width, height: TestPDFs.letter.height)
        overlay.layoutIfNeeded()
        XCTAssertEqual(overlay.canvas.zoomScale, 1, accuracy: 0.01)
        assertRect(overlay.canvas.frame, overlay.bounds, tolerance: 0.5)
    }

    func testTheFinePenIsThinnerThanBefore() {
        let fine = DocumentSession.penWidth(ToolPalette.penWidths[0])
        let smallest = PKInkingTool.InkType.pen.validWidthRange.lowerBound
        XCTAssertEqual(fine, CGFloat(ToolPalette.penWidths[0]), accuracy: 0.01, "PencilKit's smallest pen width is \(smallest)")
        XCTAssertLessThan(fine, 1.2)
        XCTAssertEqual(ToolPalette.widths(for: .underline)[0], 1.2)
        XCTAssertGreaterThanOrEqual(fine, PKInkingTool.InkType.pen.validWidthRange.lowerBound)
        XCTAssertLessThan(fine, DocumentSession.penWidth(ToolPalette.penWidths[1]))
    }
}
