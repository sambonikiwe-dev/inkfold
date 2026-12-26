import InkfoldCore
import PDFKit
import PencilKit
import XCTest
@testable import Inkfold

/// Thumbnails show the handwriting that sits on the canvases over each page.
final class PageThumbnailTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
    }

    private func openSession(_ data: Data) throws -> DocumentSession {
        let url = folder.appendingPathComponent("Thumbnails.pdf")
        try data.write(to: url)
        let file = DocumentFile(url: url)
        return try DocumentSession(file: file, data: file.read(), recordID: UUID(), startPage: 0)
    }

    private func brightness(at point: CGPoint, in image: UIImage, of page: PDFPage) throws -> CGFloat {
        let fit = image.size.width / page.inkfoldMapper.displaySize.width
        return try XCTUnwrap(PixelColour(at: CGPoint(x: point.x * fit, y: point.y * fit), in: image)).brightness
    }

    @MainActor
    func testAThumbnailShowsHandwritingWhileThePDFIsOpen() async throws {
        let session = try openSession(TestPDFs.data(pages: 2))
        let page = try XCTUnwrap(session.engine.document.page(at: 0))
        let size = PageThumbnailView.size
        let blank = await session.thumbnail(ofPageAt: 0, fitting: size, scale: 2)
        XCTAssertGreaterThan(try brightness(at: CGPoint(x: 300, y: 400), in: XCTUnwrap(blank), of: page), 0.95)

        let stroke = TestPDFs.stroke(from: CGPoint(x: 200, y: 400), to: CGPoint(x: 400, y: 400), width: 14)
        session.inkDidChange(on: page, drawing: PKDrawing(strokes: [stroke]))
        let written = await session.thumbnail(ofPageAt: 0, fitting: size, scale: 2)
        let image = try XCTUnwrap(written)
        XCTAssertLessThan(try brightness(at: CGPoint(x: 300, y: 400), in: image, of: page), 0.4)
        XCTAssertGreaterThan(try brightness(at: CGPoint(x: 300, y: 600), in: image, of: page), 0.95)
        XCTAssertTrue(page.annotations.isEmpty, "Drawing a thumbnail changed the page on screen")

        let other = await session.thumbnail(ofPageAt: 1, fitting: size, scale: 2)
        XCTAssertGreaterThan(try brightness(at: CGPoint(x: 300, y: 400), in: XCTUnwrap(other), of: page), 0.95)
    }

    func testBlackInkStaysBlackInDarkMode() throws {
        let page = try XCTUnwrap(TestPDFs.document(pages: 1).page(at: 0))
        let stroke = TestPDFs.stroke(from: CGPoint(x: 200, y: 400), to: CGPoint(x: 400, y: 400), width: 14)
        var drawn: UIImage?
        UITraitCollection(userInterfaceStyle: .dark).performAsCurrent {
            drawn = PageThumbnailer.render(page, drawing: PKDrawing(strokes: [stroke]), fitting: PageThumbnailView.size, scale: 2)
        }
        XCTAssertLessThan(try brightness(at: CGPoint(x: 300, y: 400), in: XCTUnwrap(drawn), of: page), 0.4)
    }

    @MainActor
    func testATurnedPageLinesUpWithItsHandwriting() async throws {
        let data = UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: TestPDFs.letter)).pdfData { context in
            context.beginPage()
            UIColor.black.setFill()
            context.fill(CGRect(x: 40, y: 60, width: 80, height: 80))
        }
        let session = try openSession(data)
        session.rotatePage(at: 0, clockwise: true)
        let page = try XCTUnwrap(session.engine.document.page(at: 0))
        let mapper = page.inkfoldMapper
        XCTAssertEqual(mapper.displaySize, CGSize(width: 792, height: 612))
        let square = mapper.toDisplay(CGRect(x: 40, y: TestPDFs.letter.height - 140, width: 80, height: 80))
        let stroke = TestPDFs.stroke(from: CGPoint(x: 100, y: 500), to: CGPoint(x: 300, y: 500), width: 14)
        session.inkDidChange(on: page, drawing: PKDrawing(strokes: [stroke]))

        let drawn = await session.thumbnail(ofPageAt: 0, fitting: CGSize(width: 240, height: 320), scale: 2)
        let image = try XCTUnwrap(drawn)
        XCTAssertGreaterThan(image.size.width, image.size.height)
        XCTAssertLessThan(try brightness(at: CGPoint(x: square.midX, y: square.midY), in: image, of: page), 0.2)
        XCTAssertLessThan(try brightness(at: CGPoint(x: 200, y: 500), in: image, of: page), 0.4)
        XCTAssertGreaterThan(try brightness(at: CGPoint(x: 200, y: 200), in: image, of: page), 0.95)
    }

    @MainActor
    func testAThumbnailShowsTextHighlights() async throws {
        let session = try openSession(TestPDFs.data(pages: 1))
        let page = try XCTUnwrap(session.engine.document.page(at: 0))
        let highlight = PDFAnnotation(bounds: CGRect(x: 200, y: 300, width: 200, height: 100), forType: .square, withProperties: nil)
        highlight.interiorColor = .black
        page.addAnnotation(highlight)
        let drawn = await session.thumbnail(ofPageAt: 0, fitting: PageThumbnailView.size, scale: 2)
        XCTAssertLessThan(try brightness(at: CGPoint(x: 300, y: 792 - 350), in: XCTUnwrap(drawn), of: page), 0.4)
    }

    func testAPageAsksForANewThumbnailOnceWritingPauses() throws {
        let document = TestPDFs.document(pages: 2)
        let first = try XCTUnwrap(document.page(at: 0))
        let second = try XCTUnwrap(document.page(at: 1))
        let changes = ThumbnailChanges(delay: 0.05)
        changes.pageChanged(first)
        changes.pageChanged(first)
        XCTAssertEqual(changes.version(of: first), 0, "The thumbnail redrew in the middle of writing")
        let passed = expectation(description: "The change was passed on")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { passed.fulfill() }
        wait(for: [passed], timeout: 5)
        XCTAssertEqual(changes.version(of: first), 1)
        XCTAssertEqual(changes.version(of: second), 0)
    }

    func testEditingThePagesAsksForNewThumbnails() throws {
        let session = try openSession(TestPDFs.data(pages: 2))
        let before = session.thumbnailKey(forPageAt: 0)
        session.rotatePage(at: 0, clockwise: true)
        XCTAssertNotEqual(session.thumbnailKey(forPageAt: 0), before)
    }
}
