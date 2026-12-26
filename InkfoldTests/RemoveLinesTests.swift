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

    private func wordsY(_ words: String, in session: DocumentSession, line: UInt = #line) throws -> CGFloat {
        let found = session.search(words)
        XCTAssertEqual(found.count, 1, "\"\(words)\" shows \(found.count) times", line: line)
        let page = try page(session)
        return page.inkfoldMapper.toDisplay(try XCTUnwrap(found.first).selection.bounds(for: page)).minY
    }

    /// The page's rows that hold anything dark in the left and in the right half.
    private func darkRows(on page: PDFPage) throws -> [[Int]] {
        let size = page.inkfoldMapper.displaySize
        let image = try XCTUnwrap(PageThumbnailer.render(page, drawing: PKDrawing(), fitting: size, scale: 1))
        return [60..<290, 330..<560].map { columns in
            (0..<Int(size.height)).filter { y in
                stride(from: columns.lowerBound, to: columns.upperBound, by: 2).contains { x in
                    (PixelColour(at: CGPoint(x: CGFloat(x) + 0.5, y: CGFloat(y) + 0.5), in: image)?.brightness ?? 1) < 0.7
                }
            }
        }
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
        page.annotations.filter(\.isInkfoldRecord).forEach(page.removeAnnotation)
        return try XCTUnwrap(document.dataRepresentation())
    }

    func testLinesAddedBeforeThereWasARecordAreRecognised() throws {
        let session = try openSession(paragraphs())
        let before = try darkRows(on: page(session))
        session.addSpace(onPage: 0, atDisplayY: 300)
        session.addMoreSpace()
        let old = try openSession(withoutRecords(session))
        let rules = PictureFinder.find(on: try page(old)).rules
        XCTAssertEqual(try page(old).addedSpaces.map(\.lines), [10], "Rules found: \(rules)")
        old.chooseSpace(onPage: 0, at: CGPoint(x: 300, y: 350))
        old.removeSpace()
        XCTAssertEqual(old.spacePlacement, .removed(lines: 10))
        XCTAssertEqual(try darkRows(on: page(old)), before)
    }

    func testOlderLinesInAColumnComeOut() throws {
        let session = try openSession(columns())
        let before = try darkRows(on: page(session))
        session.addSpace(onPage: 0, atDisplayY: 170, displayX: 450)
        XCTAssertNotEqual(try darkRows(on: page(session)), before)
        let old = try openSession(withoutRecords(session))
        let rules = PictureFinder.find(on: try page(old)).rules
        let space = try XCTUnwrap(try page(old).addedSpaces.first, "Rules found: \(rules)")
        old.chooseSpace(onPage: 0, at: CGPoint(x: space.area.midX, y: space.area.midY))
        old.removeSpace()
        XCTAssertEqual(try darkRows(on: page(old)), before)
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

    /// Every part of a page with added lines is the whole original behind a
    /// window, so its hidden text must not turn up in searches or highlights.
    func testHiddenCopiesOfTheTextAreNeverFoundOrHighlighted() throws {
        let first = try openSession(columns())
        first.addSpace(onPage: 0, atDisplayY: 170, displayX: 450)
        let session = try openSession(XCTUnwrap(first.exportData()))
        let page = try page(session)
        XCTAssertNotNil(PageComposer.stored(for: page), "Saving changed the page, so its original isn't trusted")
        for number in 0..<10 {
            XCTAssertEqual(session.search("Right column line number \(number)").count, 1)
            XCTAssertEqual(session.search("Left column line number \(number)").count, 1)
        }
        XCTAssertEqual(page.printedLines.count, 21, "\(page.printedLines)")

        XCTAssertEqual(try highlight("Right column line number 6", in: session), "Right column line number 6")
    }

    func testTakingEveryLineOutGivesTheOriginalPageBack() throws {
        let session = try openSession(columns())
        let size = try XCTUnwrap(session.exportData()).count
        for _ in 0..<4 {
            session.addSpace(onPage: 0, atDisplayY: 170, displayX: 450)
            session.addMoreSpace()
            session.addSpace(onPage: 0, atDisplayY: 210, displayX: 100)
        }
        while let space = try page(session).addedSpaces.first {
            session.chooseSpace(onPage: 0, at: CGPoint(x: space.area.midX, y: space.area.midY))
            session.removeSpace()
        }
        XCTAssertEqual(try page(session).annotations.count, 0)
        XCTAssertLessThan(try XCTUnwrap(session.exportData()).count, size * 2, "The page still carries copies of itself")
    }

    /// Highlights a line of text the way the highlighter does and returns the words it took.
    private func highlight(_ words: String, in session: DocumentSession) throws -> String? {
        session.tool = .highlighter
        session.snapsToText = true
        let hit = try XCTUnwrap(session.search(words).first, "\"\(words)\" isn't on the page")
        let page = try page(session)
        let box = page.inkfoldMapper.toDisplay(hit.selection.bounds(for: page))
        let stroke = TestPDFs.stroke(from: CGPoint(x: box.minX - 5, y: box.midY), to: CGPoint(x: box.maxX + 5, y: box.midY), width: 12, ink: .marker)
        try XCTUnwrap(session.textSnap(for: stroke, on: page))()
        return session.lastHighlight?.text
    }

    func testHighlightsReadTheirOwnWordsOnPagesWithAddedLines() throws {
        let first = try openSession(columns())
        first.addSpace(onPage: 0, atDisplayY: 170, displayX: 450)
        for words in ["Right column line number 1", "Right column line number 6", "Left column line number 7"] {
            XCTAssertEqual(try highlight(words, in: first), words)
        }
        let saved = try openSession(XCTUnwrap(first.exportData()))
        XCTAssertEqual(Set(saved.notesAndHighlights().map(\.text)), ["Right column line number 1", "Right column line number 6", "Left column line number 7"])
        XCTAssertEqual(Set(HighlightReader.highlights(in: saved.engine.document).map(\.text)), ["Right column line number 1", "Right column line number 6", "Left column line number 7"])
    }

    func testATaggedHighlightKeepsItsWordsAndTagWhenLinesAreAdded() throws {
        let session = try openSession(columns())
        let words = "Right column line number 6"
        let footer = "A footer that runs across both of the columns"
        XCTAssertEqual(try highlight(words, in: session), words)
        XCTAssertEqual(try highlight(footer, in: session), footer)
        let theme = Construct(name: "Columns", colourHex: "#1E5EFF")
        let excerpt = Excerpt(documentID: session.recordID, documentName: "Columns.pdf", pageIndex: 0, text: words, constructIDs: [theme.id])
        let project = ResearchProject(name: "Study", constructs: [theme], excerpts: [excerpt])

        session.addSpace(onPage: 0, atDisplayY: 170, displayX: 450)
        session.addSpace(onPage: 0, atDisplayY: 170, displayX: 150)
        let reopened = try openSession(XCTUnwrap(session.exportData()))
        for document in [session.engine.document, reopened.engine.document] {
            var index = HighlightIndex()
            index.set(HighlightReader.highlights(in: document), for: session.recordID, name: "Columns.pdf", modified: nil)
            XCTAssertEqual(Set(index.documents.flatMap(\.highlights).map(\.text)), [words, footer])
            XCTAssertEqual(index.untagged(in: project).map(\.text), [footer], "A tagged highlight is listed as untagged")
        }
    }

    /// A page with a large picture, as a scan has, and with or without text.
    private func pictured(hasText: Bool) -> Data {
        var seed: UInt32 = 7
        let bytes = (0..<(900 * 900 * 4)).map { _ -> UInt8 in
            seed = seed &* 1_664_525 &+ 1_013_904_223
            return UInt8(truncatingIfNeeded: seed >> 24)
        }
        let image = CGDataProvider(data: Data(bytes) as CFData).flatMap { provider in
            CGImage(
                width: 900, height: 900, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: 3600, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: provider,
                decode: nil, shouldInterpolate: false, intent: .defaultIntent
            )
        }
        return UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: TestPDFs.letter)).pdfData { context in
            context.beginPage()
            if let image {
                UIImage(cgImage: image).draw(in: CGRect(x: 60, y: 500, width: 200, height: 200))
            }
            guard hasText else { return }
            for row in 0..<8 {
                ("Printed words in row \(row)" as NSString).draw(at: CGPoint(x: 72, y: 100 + CGFloat(row) * 40), withAttributes: [.font: UIFont.systemFont(ofSize: 14)])
            }
        }
    }

    func testBigPagesAreNotStoredTwiceAndStillComeBackRight() throws {
        for hasText in [true, false] {
            let session = try openSession(pictured(hasText: hasText))
            let before = try darkRows(on: page(session))
            let size = try XCTUnwrap(session.exportData()).count
            XCTAssertGreaterThan(size, PageComposer.largestStored, "The page is too small to prove anything")
            for _ in 0..<3 {
                session.addSpace(onPage: 0, atDisplayY: 250)
            }
            let grown = try XCTUnwrap(session.exportData())
            XCTAssertLessThan(Double(grown.count), Double(size) * 1.3, "Adding lines copied the page (text: \(hasText))")

            let reopened = try openSession(grown)
            XCTAssertNil(PageComposer.stored(for: try page(reopened)))
            if hasText {
                XCTAssertEqual(reopened.search("Printed words in row 6").count, 1)
                XCTAssertEqual(try highlight("Printed words in row 6", in: reopened), "Printed words in row 6")
                XCTAssertEqual(reopened.notesAndHighlights().map(\.text), ["Printed words in row 6"])
            }
            while let space = try page(reopened).addedSpaces.first {
                reopened.chooseSpace(onPage: 0, at: CGPoint(x: space.area.midX, y: space.area.midY))
                reopened.removeSpace()
            }
            if hasText {
                XCTAssertEqual(reopened.search("Printed words in row 6").count, 1)
            } else {
                XCTAssertEqual(try darkRows(on: page(reopened)), before)
            }
            XCTAssertLessThan(Double(try XCTUnwrap(reopened.exportData()).count), Double(size) * 1.5, "Taking lines out copied the page (text: \(hasText))")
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
