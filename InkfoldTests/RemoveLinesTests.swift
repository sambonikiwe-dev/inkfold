import InkfoldCore
import PDFKit
import PencilKit
import XCTest
@testable import Inkfold

/// Lines added inside a page can be taken out again, also after reopening the file.
final class RemoveLinesTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        UserDefaults.standard.removeObject(forKey: "newPageStyle")
    }

    override func tearDownWithError() throws {
        UserDefaults.standard.removeObject(forKey: "newPageStyle")
        try? FileManager.default.removeItem(at: folder)
    }

    private func openSession(_ data: Data) throws -> DocumentSession {
        let url = folder.appendingPathComponent("\(UUID().uuidString).pdf")
        try data.write(to: url)
        let file = DocumentFile(url: url)
        return try DocumentSession(file: file, data: file.read(), recordID: UUID(), startPage: 0)
    }

    private func paragraphs() -> Data {
        UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: TestPDFs.letter)).pdfData { context in
            context.beginPage()
            let font = UIFont.systemFont(ofSize: 14)
            ("Opening words" as NSString).draw(at: CGPoint(x: 72, y: 100), withAttributes: [.font: font])
            ("Closing words" as NSString).draw(at: CGPoint(x: 72, y: 500), withAttributes: [.font: font])
        }
    }

    private func columns() -> Data {
        UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: TestPDFs.letter)).pdfData { context in
            context.beginPage()
            let font = UIFont.systemFont(ofSize: 14)
            for index in 0..<10 {
                let y = 100 + CGFloat(index) * 20
                ("Left column line number \(index)" as NSString).draw(at: CGPoint(x: 60, y: y), withAttributes: [.font: font])
                ("Right column line number \(index)" as NSString).draw(at: CGPoint(x: 340, y: y), withAttributes: [.font: font])
            }
            ("A footer that runs across both of the columns" as NSString).draw(at: CGPoint(x: 150, y: 600), withAttributes: [.font: font])
        }
    }

    private func page(_ session: DocumentSession) throws -> PDFPage {
        try XCTUnwrap(session.engine.document.page(at: 0))
    }

    private func wordsY(_ words: String, in session: DocumentSession) throws -> CGFloat {
        let found = session.engine.document.findString(words, withOptions: [])
        XCTAssertEqual(found.count, 1, "\"\(words)\" shows \(found.count) times")
        let page = try page(session)
        return page.inkfoldMapper.toDisplay(try XCTUnwrap(found.first).bounds(for: page)).minY
    }

    private func waitForUndoGroup() {
        RunLoop.current.run(until: Date().addingTimeInterval(0.05))
    }

    func testRemovingLinesPutsTextHighlightsNotesAndInkBack() throws {
        let session = try openSession(paragraphs())
        let start = try page(session)
        let ink = TestPDFs.stroke(from: CGPoint(x: 100, y: 560), to: CGPoint(x: 300, y: 570))
        session.inkDidChange(on: start, drawing: PKDrawing(strokes: [ink]))
        let highlight = PDFAnnotation(bounds: CGRect(x: 72, y: 276, width: 90, height: 14), forType: .highlight, withProperties: nil)
        start.addAnnotation(highlight)
        _ = session.engine.addNote(text: "Check this", at: CGPoint(x: 400, y: 200), on: start)
        let before = try wordsY("Closing words", in: session)

        session.addSpace(onPage: 0, atDisplayY: 300)
        XCTAssertEqual(try wordsY("Closing words", in: session), before + 120, accuracy: 0.5)
        session.addMoreSpace()
        XCTAssertEqual(session.spacePlacement, .added(pageIndex: 0, endY: 540, lines: 10))
        session.finishAddingSpace()

        session.chooseSpace(onPage: 0, at: CGPoint(x: 200, y: 400))
        XCTAssertEqual(session.spacePlacement, .added(pageIndex: 0, endY: 540, lines: 10))
        session.removeSpace()
        XCTAssertEqual(session.spacePlacement, .removed(lines: 10))
        let after = try page(session)
        XCTAssertEqual(after.inkfoldMapper.displaySize.height, TestPDFs.letter.height, accuracy: 0.5)
        XCTAssertEqual(try wordsY("Closing words", in: session), before, accuracy: 0.5)
        assertRect(try XCTUnwrap(session.ink.lift(after).strokes.first).renderBounds, ink.renderBounds, tolerance: 4)
        assertRect(try XCTUnwrap(after.annotations.first { $0.type == "Highlight" }).bounds, highlight.bounds, tolerance: 0.5)
        let note = try XCTUnwrap(after.annotations.first { $0.type == "Text" })
        XCTAssertEqual(note.contents, "Check this")
        XCTAssertEqual(note.bounds.midY, 200, accuracy: 0.5)
        XCTAssertEqual(after.addedSpaces, [])
    }

    func testLinesComeOutAfterTheFileIsClosedAndReopened() throws {
        for style in [PaperStyle.lined, .blank, .grid] {
            UserDefaults.standard.set(style.rawValue, forKey: "newPageStyle")
            let session = try openSession(paragraphs())
            session.addSpace(onPage: 0, atDisplayY: 300)
            let reopened = try openSession(XCTUnwrap(session.exportData()))
            XCTAssertEqual(try page(reopened).addedSpaces.map(\.lines), [5], "\(style)")
            XCTAssertEqual(reopened.notesAndHighlights().count, 0, "The record shows up as a note")
            reopened.chooseSpace(onPage: 0, at: CGPoint(x: 300, y: 350))
            reopened.removeSpace()
            XCTAssertEqual(reopened.spacePlacement, .removed(lines: 5), "\(style)")
            XCTAssertEqual(try page(reopened).inkfoldMapper.displaySize.height, TestPDFs.letter.height, accuracy: 0.5)
        }
    }

    /// A file as Inkfold saved it before it kept a record of added lines.
    private func withoutRecords(_ session: DocumentSession) throws -> Data {
        let document = try XCTUnwrap(PDFDocument(data: XCTUnwrap(session.exportData())))
        let page = try XCTUnwrap(document.page(at: 0))
        page.annotations.filter(SpaceMarker.isMarker).forEach(page.removeAnnotation)
        return try XCTUnwrap(document.dataRepresentation())
    }

    func testLinesAddedBeforeThereWasARecordAreRecognised() throws {
        let session = try openSession(paragraphs())
        let before = try wordsY("Closing words", in: session)
        session.addSpace(onPage: 0, atDisplayY: 300)
        session.addMoreSpace()
        let old = try openSession(withoutRecords(session))
        let rules = PictureFinder.find(on: try page(old)).rules
        XCTAssertEqual(try page(old).addedSpaces.map(\.lines), [10], "Rules found: \(rules)")
        old.chooseSpace(onPage: 0, at: CGPoint(x: 300, y: 350))
        old.removeSpace()
        XCTAssertEqual(old.spacePlacement, .removed(lines: 10))
        XCTAssertEqual(try wordsY("Closing words", in: old), before, accuracy: 0.5)
    }

    func testOlderLinesInAColumnComeOut() throws {
        let session = try openSession(columns())
        let last = try wordsY("Right column line number 9", in: session)
        let footer = try wordsY("A footer", in: session)
        session.addSpace(onPage: 0, atDisplayY: 170, displayX: 450)
        XCTAssertEqual(try wordsY("Right column line number 9", in: session), last + 120, accuracy: 0.5)
        let old = try openSession(withoutRecords(session))
        let rules = PictureFinder.find(on: try page(old)).rules
        let space = try XCTUnwrap(try page(old).addedSpaces.first, "Rules found: \(rules)")
        old.chooseSpace(onPage: 0, at: CGPoint(x: space.area.midX, y: space.area.midY))
        old.removeSpace()
        XCTAssertEqual(try wordsY("Right column line number 9", in: old), last, accuracy: 0.5)
        XCTAssertEqual(try wordsY("Left column line number 9", in: old), last, accuracy: 0.5)
        XCTAssertEqual(try wordsY("A footer", in: old), footer, accuracy: 0.5)
    }

    func testAPageOfRuledPaperIsNotAddedLines() throws {
        let session = try openSession(paragraphs())
        session.insertPage(style: .lined, at: 1, sizedLike: 0)
        let reopened = try openSession(XCTUnwrap(session.exportData()))
        XCTAssertEqual(try XCTUnwrap(reopened.engine.document.page(at: 1)).addedSpaces, [])
        XCTAssertFalse(PictureFinder.find(on: try XCTUnwrap(reopened.engine.document.page(at: 1))).rules.isEmpty, "The rules weren't read, so this proves nothing")
    }

    func testLinesInBothColumnsComeOutInEitherOrder() throws {
        for removesRightFirst in [true, false] {
            let session = try openSession(columns())
            let last = try wordsY("Right column line number 9", in: session)
            let footer = try wordsY("A footer", in: session)
            session.addSpace(onPage: 0, atDisplayY: 170, displayX: 450)
            session.addSpace(onPage: 0, atDisplayY: 210, displayX: 100)
            XCTAssertEqual(try page(session).addedSpaces.count, 2)
            XCTAssertEqual(try wordsY("Left column line number 9", in: session), last + 120, accuracy: 0.5)
            for wantsRight in [removesRightFirst, !removesRightFirst] {
                let space = try XCTUnwrap(try page(session).addedSpaces.first { ($0.area.midX > 306) == wantsRight })
                session.chooseSpace(onPage: 0, at: CGPoint(x: space.area.midX, y: space.area.midY))
                session.removeSpace()
            }
            XCTAssertEqual(try page(session).addedSpaces, [])
            XCTAssertEqual(try wordsY("Right column line number 9", in: session), last, accuracy: 0.5)
            XCTAssertEqual(try wordsY("Left column line number 9", in: session), last, accuracy: 0.5)
            XCTAssertEqual(try wordsY("A footer", in: session), footer, accuracy: 0.5)
        }
    }

    func testWritingInTheLinesIsAskedAboutAndUndoBringsItBack() throws {
        let session = try openSession(paragraphs())
        session.addSpace(onPage: 0, atDisplayY: 300)
        waitForUndoGroup()
        let withLines = try page(session)
        let answer = TestPDFs.stroke(from: CGPoint(x: 100, y: 350), to: CGPoint(x: 300, y: 352))
        session.inkDidChange(on: withLines, drawing: PKDrawing(strokes: [answer]))

        session.removeSpace()
        XCTAssertTrue(session.asksToRemoveWriting, "The writing would go without a question")
        XCTAssertTrue(try page(session) === withLines, "The page changed before you answered")
        session.removeSpaceAndWriting()
        XCTAssertEqual(session.ink.lift(try page(session)).strokes.count, 0)
        waitForUndoGroup()

        session.undoManager.undo()
        XCTAssertTrue(try page(session) === withLines)
        assertRect(try XCTUnwrap(session.ink.lift(withLines).strokes.first).renderBounds, answer.renderBounds, tolerance: 0.5)
        let saved = try XCTUnwrap(PDFDocument(data: XCTUnwrap(session.exportData()))?.page(at: 0))
        XCTAssertEqual(saved.annotations.filter(InkConverter.isInkfoldInk).count, 1)
        waitForUndoGroup()

        session.undoManager.redo()
        XCTAssertEqual(try page(session).inkfoldMapper.displaySize.height, TestPDFs.letter.height, accuracy: 0.5)
        waitForUndoGroup()
        session.undoManager.undo()
        waitForUndoGroup()
        session.undoManager.undo()
        XCTAssertEqual(try page(session).inkfoldMapper.displaySize.height, TestPDFs.letter.height, accuracy: 0.5, "Adding the lines should undo too")
        XCTAssertFalse(session.undoManager.canUndo)
    }

    func testWritingBesideTheColumnIsNeverLost() throws {
        let session = try openSession(columns())
        session.addSpace(onPage: 0, atDisplayY: 170, displayX: 450)
        let space = try XCTUnwrap(try page(session).addedSpaces.first)
        let strip = try XCTUnwrap(GapPlanner.emptyStrips(beside: space, pageWidth: 612).first)
        let written = TestPDFs.stroke(from: CGPoint(x: 100, y: strip.midY), to: CGPoint(x: 250, y: strip.midY + 5))
        session.inkDidChange(on: try page(session), drawing: PKDrawing(strokes: [written]))
        session.removeSpace()
        XCTAssertEqual(session.spacePlacement, .removed(lines: 5))
        let kept = try XCTUnwrap(session.ink.lift(try page(session)).strokes.first)
        assertRect(kept.renderBounds, written.renderBounds, tolerance: 4)
    }

    func testLinesComeOutOfAPageTurnedSinceTheyWereAdded() throws {
        let session = try openSession(paragraphs())
        session.addSpace(onPage: 0, atDisplayY: 300)
        session.rotatePage(at: 0, clockwise: true)
        let turned = try page(session)
        let space = try XCTUnwrap(turned.addedSpaces.first)
        let added = PageSpaceMapper(pageBox: turned.bounds(for: .cropBox), rotation: space.rotation)
        let middle = turned.inkfoldMapper.toDisplay(added.toPDF(CGPoint(x: space.area.midX, y: space.area.midY)))
        session.chooseSpace(onPage: 0, at: middle)
        session.removeSpace()
        let after = try page(session)
        XCTAssertEqual(after.rotation, 90)
        XCTAssertEqual(after.inkfoldMapper.displaySize.width, TestPDFs.letter.height, accuracy: 0.5)
    }

    func testSpaceAddedBelowAPageComesOutToo() throws {
        let session = try openSession(paragraphs())
        session.splitPage(at: 0, mode: .extendDown, style: .lined)
        XCTAssertEqual(try page(session).inkfoldMapper.displaySize.height, TestPDFs.letter.height * 2, accuracy: 0.5)
        session.chooseSpace(onPage: 0, at: CGPoint(x: 300, y: 1200))
        session.removeSpace()
        XCTAssertEqual(try page(session).inkfoldMapper.displaySize.height, TestPDFs.letter.height, accuracy: 0.5)
    }
}
