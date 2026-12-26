import PDFKit
import PencilKit
import XCTest
@testable import Inkfold

/// Highlighting a whole passage with one highlighter stroke, then tagging it to a theme.
final class PassageTagTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        UserDefaults.standard.removeObject(forKey: "snapsToText")
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
    }

    private static let lines = ["Hybrid work changes ties", "between colleagues who", "rarely meet in person", "A new paragraph starts"]

    private func openSession() throws -> DocumentSession {
        let data = UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: TestPDFs.letter)).pdfData { context in
            context.beginPage()
            for (index, line) in Self.lines.enumerated() {
                let y = 100 + CGFloat(index) * 30 + (index == 3 ? 40 : 0)
                (line as NSString).draw(at: CGPoint(x: 72, y: y), withAttributes: [.font: UIFont.systemFont(ofSize: 18)])
            }
        }
        let url = folder.appendingPathComponent("Passage.pdf")
        try data.write(to: url)
        let file = DocumentFile(url: url)
        return try DocumentSession(file: file, data: file.read(), recordID: UUID(), startPage: 0)
    }

    private func highlights(on page: PDFPage) -> [PDFAnnotation] {
        page.annotations.filter { $0.type == "Highlight" }
    }

    func testAStrokeDownTheMarginHighlightsTheLinesBesideIt() throws {
        let session = try openSession()
        let page = try XCTUnwrap(session.engine.document.page(at: 0))
        session.tool = .highlighter
        let margin = TestPDFs.stroke(from: CGPoint(x: 50, y: 98), to: CGPoint(x: 52, y: 182))
        let add = try XCTUnwrap(session.textSnap(for: margin, on: page), "The margin stroke didn't find the passage")
        add()
        XCTAssertEqual(highlights(on: page).count, 3, "Highlights: \(highlights(on: page).map(\.bounds))")
        let text = try XCTUnwrap(session.lastHighlight?.text)
        XCTAssertTrue(text.contains("Hybrid"), text)
        XCTAssertTrue(text.contains("rarely meet"), text)
        XCTAssertFalse(text.contains("new paragraph"), text)
    }

    func testTaggingTheLastHighlightOpensItForAThemeAndSubtopic() throws {
        let session = try openSession()
        let page = try XCTUnwrap(session.engine.document.page(at: 0))
        session.tool = .highlighter
        let drag = TestPDFs.stroke(from: CGPoint(x: 80, y: 105), to: CGPoint(x: 260, y: 172))
        try XCTUnwrap(session.textSnap(for: drag, on: page))()

        session.tagLastHighlight()
        let draft = try XCTUnwrap(session.excerptDraft)
        XCTAssertTrue(draft.isNew)
        XCTAssertTrue(draft.excerpt.text.contains("between colleagues"), draft.excerpt.text)
        XCTAssertEqual(draft.excerpt.pageIndex, 0)
        XCTAssertNil(session.lastHighlight)
    }

    func testAFlatStrokeStillHighlightsOneLine() throws {
        let session = try openSession()
        let page = try XCTUnwrap(session.engine.document.page(at: 0))
        session.tool = .highlighter
        let flat = TestPDFs.stroke(from: CGPoint(x: 72, y: 142), to: CGPoint(x: 240, y: 142), width: 12, ink: .marker)
        try XCTUnwrap(session.textSnap(for: flat, on: page))()
        XCTAssertEqual(highlights(on: page).count, 1)
        XCTAssertNotNil(session.lastHighlight)
    }

    func testAMarginStrokeOnATwoColumnPageStaysInItsColumn() throws {
        let data = UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: TestPDFs.letter)).pdfData { context in
            context.beginPage()
            let left = ["Left column first line", "left column second line", "left column third line"]
            let right = ["Right column first line", "right column second line", "right column third line"]
            for index in 0..<3 {
                let y = 100 + CGFloat(index) * 30
                (left[index] as NSString).draw(at: CGPoint(x: 60, y: y), withAttributes: [.font: UIFont.systemFont(ofSize: 16)])
                (right[index] as NSString).draw(at: CGPoint(x: 340, y: y), withAttributes: [.font: UIFont.systemFont(ofSize: 16)])
            }
        }
        let url = folder.appendingPathComponent("Columns.pdf")
        try data.write(to: url)
        let file = DocumentFile(url: url)
        let session = try DocumentSession(file: file, data: file.read(), recordID: UUID(), startPage: 0)
        let page = try XCTUnwrap(session.engine.document.page(at: 0))
        session.tool = .highlighter
        let margin = TestPDFs.stroke(from: CGPoint(x: 44, y: 98), to: CGPoint(x: 46, y: 182))
        try XCTUnwrap(session.textSnap(for: margin, on: page), "The margin stroke didn't find the passage")()

        let marked = highlights(on: page)
        XCTAssertEqual(marked.count, 3, "Highlights: \(marked.map(\.bounds))")
        XCTAssertTrue(marked.allSatisfy { $0.bounds.maxX < 320 }, "Highlights: \(marked.map(\.bounds))")
        let text = try XCTUnwrap(session.lastHighlight?.text)
        XCTAssertFalse(text.contains("Right column"), text)
    }

    func testUndoingTheLastHighlightStopsItBeingTagged() throws {
        let session = try openSession()
        let page = try XCTUnwrap(session.engine.document.page(at: 0))
        session.tool = .highlighter
        try XCTUnwrap(session.textSnap(for: TestPDFs.stroke(from: CGPoint(x: 50, y: 98), to: CGPoint(x: 52, y: 182)), on: page))()
        XCTAssertNotNil(session.lastHighlight)

        session.undoManager.undo()
        XCTAssertEqual(highlights(on: page).count, 0)
        XCTAssertNil(session.lastHighlight)
        session.tagLastHighlight()
        XCTAssertNil(session.excerptDraft)

        session.undoManager.redo()
        XCTAssertEqual(highlights(on: page).count, 3)
    }

    func testUndoingSomethingElseKeepsTheLastHighlight() throws {
        let session = try openSession()
        let page = try XCTUnwrap(session.engine.document.page(at: 0))
        session.tool = .highlighter
        session.undoManager.groupsByEvent = false
        session.undoManager.beginUndoGrouping()
        try XCTUnwrap(session.textSnap(for: TestPDFs.stroke(from: CGPoint(x: 50, y: 98), to: CGPoint(x: 52, y: 182)), on: page))()
        session.undoManager.endUndoGrouping()
        session.undoManager.beginUndoGrouping()
        session.saveNote(NoteDraft(page: page, point: CGPoint(x: 300, y: 300), existing: nil, text: ""), text: "Check this")
        session.undoManager.endUndoGrouping()

        session.undoManager.undo()
        XCTAssertEqual(highlights(on: page).count, 3)
        XCTAssertNotNil(session.lastHighlight)
    }

    func testChangingThePagesForgetsTheLastHighlight() throws {
        let session = try openSession()
        let page = try XCTUnwrap(session.engine.document.page(at: 0))
        session.tool = .highlighter
        try XCTUnwrap(session.textSnap(for: TestPDFs.stroke(from: CGPoint(x: 50, y: 98), to: CGPoint(x: 52, y: 182)), on: page))()
        session.insertPage(style: .lined, at: 0, sizedLike: 0)
        XCTAssertNil(session.lastHighlight, "The highlight is now on page 2, so its saved page number is wrong")
    }

    func testChangingToolForgetsTheLastHighlight() throws {
        let session = try openSession()
        let page = try XCTUnwrap(session.engine.document.page(at: 0))
        session.tool = .highlighter
        try XCTUnwrap(session.textSnap(for: TestPDFs.stroke(from: CGPoint(x: 50, y: 98), to: CGPoint(x: 52, y: 182)), on: page))()
        XCTAssertNotNil(session.lastHighlight)
        session.tool = .pen
        XCTAssertNil(session.lastHighlight)
    }
}
