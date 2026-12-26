import InkfoldCore
import PDFKit
import PencilKit
import XCTest
@testable import Inkfold

final class InkTidyTests: XCTestCase {
    private let everything = [CGPoint(x: 0, y: 0), CGPoint(x: 612, y: 0), CGPoint(x: 612, y: 792), CGPoint(x: 0, y: 792)]
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        UserDefaults.standard.removeObject(forKey: "tidiesAsYouWrite")
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
        UserDefaults.standard.removeObject(forKey: "tidiesAsYouWrite")
    }

    private func openSession(pages: Int = 1) throws -> DocumentSession {
        let url = folder.appendingPathComponent("Notes.pdf")
        try TestPDFs.data(pages: pages).write(to: url)
        let file = DocumentFile(url: url)
        return try DocumentSession(file: file, data: file.read(), recordID: UUID(), startPage: 0)
    }

    /// A stroke through `points`, thicker and pressed harder towards its end.
    private func stroke(_ points: [CGPoint], writtenAt date: Date) -> PKStroke {
        let path = points.enumerated().map { offset, location -> PKStrokePoint in
            let share = CGFloat(offset) / CGFloat(max(points.count - 1, 1))
            return PKStrokePoint(
                location: location,
                timeOffset: TimeInterval(offset) * 0.01,
                size: CGSize(width: 2 + share, height: 2 + share),
                opacity: 1,
                force: 1 + share,
                azimuth: 0,
                altitude: .pi / 3
            )
        }
        return PKStroke(ink: PKInk(.pen, color: .blue), path: PKStrokePath(controlPoints: path, creationDate: date))
    }

    /// A row of "n" and "u" shapes that bobs up and down, turned by `degrees`.
    /// `places` picks which letters of the row to write.
    private func writing(degrees: CGFloat, at origin: CGPoint, places: Range<Int> = 0..<9) -> [PKStroke] {
        let bobs: [CGFloat] = [0, 3, -3, 2, -2, 3, 0, -3, 2]
        let turn = CGAffineTransform(translationX: origin.x, y: origin.y).rotated(by: degrees * .pi / 180)
        let start = Date()
        return places.map { place -> PKStroke in
            let bob = bobs[place % bobs.count]
            let x = CGFloat(place) * 13 + CGFloat(place / 3) * 14
            let isArch = place % 2 == 0
            let letter = (0...30).map { step -> CGPoint in
                let share = CGFloat(step) / 30
                let rise = 11 * pow(abs(2 * share - 1), 4)
                return CGPoint(x: x + 8 * share, y: bob + (isArch ? rise - 11 : -rise))
            }
            return stroke(letter.map { $0.applying(turn) }, writtenAt: start.addingTimeInterval(Double(place) * 0.01))
        }
    }

    private func wait(upTo seconds: TimeInterval = 10, for condition: @escaping () -> Bool) -> Bool {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in condition() }, object: nil)
        return XCTWaiter().wait(for: [expectation], timeout: seconds) == .completed
    }

    private func pass(_ seconds: TimeInterval) {
        RunLoop.main.run(until: Date(timeIntervalSinceNow: seconds))
    }

    /// Adds strokes one at a time, the way the canvas reports them.
    private func write(_ strokes: [PKStroke], on page: PDFPage, in session: DocumentSession) {
        for stroke in strokes {
            session.autoTidy.penDown()
            let drawing = PKDrawing(strokes: session.ink.lift(page).strokes + [stroke])
            session.autoTidy.strokesAdded([stroke], on: page)
            session.inkDidChange(on: page, drawing: drawing)
            session.autoTidy.penUp()
        }
    }

    private func openWritingSession(pages: Int = 1) throws -> (DocumentSession, PDFPage) {
        let session = try openSession(pages: pages)
        session.tool = .pen
        session.tidiesAsYouWrite = true
        session.autoTidy.pause = 0.2
        return (session, try XCTUnwrap(session.engine.document.page(at: 0)))
    }

    /// How far the lowest points of the letters are spread, across the writing.
    private func spread(of strokes: [PKStroke], degrees: CGFloat) -> CGFloat {
        let turn = CGAffineTransform(rotationAngle: -degrees * .pi / 180)
        let feet = strokes.map { stroke -> CGFloat in
            let toLine = stroke.transform.concatenating(turn)
            let heights = stroke.path.interpolatedPoints(by: .distance(1)).map { $0.location.applying(toLine).y }
            return heights.max() ?? 0
        }
        return (feet.max() ?? 0) - (feet.min() ?? 0)
    }

    func testTidyingKeepsTheAngleAndTheInk() throws {
        let strokes = writing(degrees: -30, at: CGPoint(x: 100, y: 400))
        let result = InkTidy.tidy(PKDrawing(strokes: strokes), inside: everything)
        XCTAssertEqual(result.lines, 1)
        XCTAssertEqual(result.drawing.strokes.count, strokes.count)
        XCTAssertLessThan(spread(of: result.drawing.strokes, degrees: -30), 0.6 * spread(of: strokes, degrees: -30))
        for (before, after) in zip(strokes, result.drawing.strokes) {
            XCTAssertEqual(after.ink.inkType, before.ink.inkType)
            assertSameColour(after.ink.color, before.ink.color)
            let first = try XCTUnwrap(after.path.first)
            let last = try XCTUnwrap(after.path.last)
            XCTAssertEqual(first.size.width, 2, accuracy: 0.15)
            XCTAssertEqual(last.size.width, 3, accuracy: 0.15)
            XCTAssertEqual(last.force, 2, accuracy: 0.15)
            assertRect(after.renderBounds, before.renderBounds, tolerance: 9)
        }
    }

    func testHighlighterAndUnselectedStrokesStayAsTheyWere() {
        let line = writing(degrees: 0, at: CGPoint(x: 100, y: 300))
        let other = writing(degrees: 0, at: CGPoint(x: 100, y: 600))
        let marker = TestPDFs.stroke(from: CGPoint(x: 95, y: 295), to: CGPoint(x: 260, y: 295), width: 14, ink: .marker)
        let loop = [CGPoint(x: 60, y: 250), CGPoint(x: 400, y: 250), CGPoint(x: 400, y: 350), CGPoint(x: 60, y: 350)]
        let result = InkTidy.tidy(PKDrawing(strokes: [marker] + line + other), inside: loop)
        XCTAssertEqual(result.lines, 1)
        assertRect(result.drawing.strokes[0].renderBounds, marker.renderBounds, tolerance: 0.01)
        for (before, after) in zip(other, result.drawing.strokes.suffix(other.count)) {
            assertRect(after.renderBounds, before.renderBounds, tolerance: 0.01)
        }
    }

    func testMovedStrokesAreTidiedWhereTheyAppear() {
        let shift = CGAffineTransform(translationX: 60, y: 40)
        let moved = writing(degrees: 0, at: CGPoint(x: 100, y: 300)).map { stroke -> PKStroke in
            var copy = stroke
            copy.transform = shift
            return copy
        }
        let result = InkTidy.tidy(PKDrawing(strokes: moved), inside: everything)
        XCTAssertEqual(result.lines, 1)
        for (before, after) in zip(moved, result.drawing.strokes) {
            assertRect(after.renderBounds, before.renderBounds, tolerance: 9)
        }
    }

    func testOneUndoBringsBackTheExactInk() throws {
        let session = try openSession()
        let page = try XCTUnwrap(session.engine.document.page(at: 0))
        let original = PKDrawing(strokes: writing(degrees: 20, at: CGPoint(x: 100, y: 300)))
        session.inkDidChange(on: page, drawing: original)
        session.tool = .lasso
        session.lassoAction = .tidy

        session.finishLasso(on: page, inside: everything)
        XCTAssertTrue(wait { session.undoManager.canUndo }, "Nothing was tidied")
        XCTAssertNotEqual(session.ink.lift(page), original)
        XCTAssertEqual(session.tidyMessage, "Tidied 1 line. Undo brings your original back")

        session.undoManager.undo()
        XCTAssertEqual(session.ink.lift(page), original)
        XCTAssertFalse(session.undoManager.canUndo)
        session.undoManager.redo()
        XCTAssertNotEqual(session.ink.lift(page), original)
    }

    func testADrawingIsLeftAloneAndSaysSo() throws {
        let session = try openSession()
        let page = try XCTUnwrap(session.engine.document.page(at: 0))
        let box = [CGPoint(x: 100, y: 300), CGPoint(x: 200, y: 300), CGPoint(x: 200, y: 360), CGPoint(x: 100, y: 360)]
        let sides = box.indices.map { TestPDFs.stroke(from: box[$0], to: box[($0 + 1) % 4]) }
        let original = PKDrawing(strokes: sides)
        session.inkDidChange(on: page, drawing: original)
        session.tool = .lasso
        session.lassoAction = .tidy
        session.finishLasso(on: page, inside: everything)
        XCTAssertTrue(wait { session.tidyMessage?.hasPrefix("Nothing to tidy there") == true })
        XCTAssertEqual(session.ink.lift(page), original)
        XCTAssertFalse(session.undoManager.canUndo)
        session.lassoAction = .move
        XCTAssertNil(session.tidyMessage)
    }

    func testInkThatChangesMeanwhileIsNotOverwritten() throws {
        let session = try openSession()
        let page = try XCTUnwrap(session.engine.document.page(at: 0))
        session.inkDidChange(on: page, drawing: PKDrawing(strokes: writing(degrees: 0, at: CGPoint(x: 100, y: 300))))
        session.tool = .lasso
        session.lassoAction = .tidy
        session.finishLasso(on: page, inside: everything)
        let newer = PKDrawing(strokes: writing(degrees: 0, at: CGPoint(x: 100, y: 500)))
        session.inkDidChange(on: page, drawing: newer)
        XCTAssertTrue(wait { session.tidyMessage?.hasPrefix("The page changed") == true })
        XCTAssertEqual(session.ink.lift(page), newer)
    }

    func testTidyAsIWriteIsOffAtFirst() throws {
        let session = try openSession()
        let page = try XCTUnwrap(session.engine.document.page(at: 0))
        XCTAssertFalse(session.tidiesAsYouWrite)
        session.autoTidy.pause = 0.1
        session.tool = .pen
        write(writing(degrees: 0, at: CGPoint(x: 100, y: 300)), on: page, in: session)
        pass(0.6)
        XCTAssertFalse(session.undoManager.canUndo)
    }

    func testWritingIsTidiedOnceAfterAPauseAndUndoSticks() throws {
        let (session, page) = try openWritingSession()
        let strokes = writing(degrees: -30, at: CGPoint(x: 100, y: 400))
        write(strokes, on: page, in: session)
        let original = session.ink.lift(page)
        XCTAssertFalse(session.undoManager.canUndo, "It tidied without waiting for a pause")
        XCTAssertTrue(wait { session.undoManager.canUndo }, "The writing wasn't tidied")
        let tidied = session.ink.lift(page)
        XCTAssertLessThan(spread(of: tidied.strokes, degrees: -30), 0.6 * spread(of: strokes, degrees: -30))

        session.autoTidy.penDown()
        session.autoTidy.penUp()
        pass(0.8)
        XCTAssertEqual(session.ink.lift(page), tidied, "The same line was tidied again")

        session.undoManager.undo()
        XCTAssertEqual(session.ink.lift(page), original)
        session.autoTidy.strokesAdded(original.strokes, on: page)
        session.autoTidy.penUp()
        pass(0.8)
        XCTAssertEqual(session.ink.lift(page), original, "Undone writing was tidied again")
    }

    func testNothingMovesWhileThePenIsDown() throws {
        let (session, page) = try openWritingSession()
        write(writing(degrees: 0, at: CGPoint(x: 100, y: 300)), on: page, in: session)
        session.autoTidy.penDown()
        pass(0.8)
        XCTAssertFalse(session.undoManager.canUndo)
        session.autoTidy.penUp()
        XCTAssertTrue(wait { session.undoManager.canUndo })
    }

    func testCarryingOnALineLeavesTheTidiedPartAlone() throws {
        let (session, page) = try openWritingSession()
        let origin = CGPoint(x: 100, y: 400)
        write(writing(degrees: 10, at: origin), on: page, in: session)
        XCTAssertTrue(wait { session.undoManager.canUndo })
        let first = session.ink.lift(page)
        let more = writing(degrees: 10, at: origin, places: 9..<15)
        write(more, on: page, in: session)
        XCTAssertTrue(wait { self.differs(session.ink.lift(page).strokes.suffix(more.count), more) }, "The rest of the line wasn't tidied")
        for (before, after) in zip(first.strokes, session.ink.lift(page).strokes) {
            assertRect(after.renderBounds, before.renderBounds, tolerance: 0.01)
        }
    }

    /// How uneven the writing in the saved file is, read back as a new document.
    private func savedSpread(degrees: CGFloat) throws -> CGFloat {
        let saved = try XCTUnwrap(PDFDocument(url: folder.appendingPathComponent("Notes.pdf")))
        let page = try XCTUnwrap(saved.page(at: 0))
        let strokes = InkStore().lift(page).strokes
        XCTAssertEqual(strokes.count, 9)
        return spread(of: strokes, degrees: degrees)
    }

    func testClosingRightAfterWritingSavesTheOriginalInk() throws {
        let (session, page) = try openWritingSession()
        let strokes = writing(degrees: 0, at: CGPoint(x: 100, y: 300))
        write(strokes, on: page, in: session)
        var isClosed = false
        session.close { isClosed = true }
        XCTAssertTrue(wait { isClosed })
        session.autoTidy.strokesAdded(strokes, on: page)
        session.autoTidy.penUp()
        pass(0.8)
        XCTAssertFalse(session.undoManager.canUndo, "Closing didn't stop the tidy")
        XCTAssertEqual(session.saveState, .saved)
        XCTAssertEqual(try savedSpread(degrees: 0), spread(of: strokes, degrees: 0), accuracy: 0.5)
    }

    func testATidyStillRunningAtCloseIsDropped() throws {
        let (session, page) = try openWritingSession()
        let strokes = writing(degrees: 0, at: CGPoint(x: 100, y: 300))
        session.inkDidChange(on: page, drawing: PKDrawing(strokes: strokes))
        session.tidyNewStrokes(Set(strokes.map(\.path.creationDate)), on: page)
        var isClosed = false
        session.close { isClosed = true }
        XCTAssertTrue(wait { isClosed })
        pass(0.8)
        XCTAssertFalse(session.undoManager.canUndo, "The tidy changed ink in a closed document")
        XCTAssertEqual(try savedSpread(degrees: 0), spread(of: strokes, degrees: 0), accuracy: 0.5)
    }

    func testLeavingTheAppSavesTheOriginalInk() throws {
        let (session, page) = try openWritingSession()
        let strokes = writing(degrees: 0, at: CGPoint(x: 100, y: 300))
        write(strokes, on: page, in: session)
        let original = session.ink.lift(page)
        session.tidyNewStrokes(Set(strokes.map(\.path.creationDate)), on: page)
        session.leaveApp(inBackground: true)
        XCTAssertTrue(wait { session.saveState == .saved })
        pass(0.8)
        XCTAssertEqual(session.ink.lift(page), original)
        XCTAssertFalse(session.undoManager.canUndo)
        XCTAssertEqual(try savedSpread(degrees: 0), spread(of: strokes, degrees: 0), accuracy: 0.5)
    }

    func testTurningThePageLeavesTheInkAsWritten() throws {
        let (session, page) = try openWritingSession(pages: 2)
        write(writing(degrees: 0, at: CGPoint(x: 100, y: 300)), on: page, in: session)
        let original = session.ink.lift(page)
        session.currentPageIndex = 1
        pass(0.8)
        XCTAssertEqual(session.ink.lift(page), original)
        XCTAssertFalse(session.undoManager.canUndo)
    }

    private func differs(_ strokes: ArraySlice<PKStroke>, _ others: [PKStroke]) -> Bool {
        zip(strokes, others).contains { abs($0.renderBounds.minY - $1.renderBounds.minY) > 0.3 }
    }

    func testTidiedInkIsSavedIntoThePDF() throws {
        let page = try XCTUnwrap(TestPDFs.document(pages: 1).page(at: 0))
        let strokes = writing(degrees: -30, at: CGPoint(x: 100, y: 400))
        let tidied = InkTidy.tidy(PKDrawing(strokes: strokes), inside: everything).drawing
        let mapper = page.inkfoldMapper
        for stroke in tidied.strokes {
            let annotation = try XCTUnwrap(InkConverter.annotation(for: stroke, mapper: mapper))
            let back = try XCTUnwrap(InkConverter.strokes(from: annotation, mapper: mapper).first)
            assertRect(back.renderBounds, stroke.renderBounds, tolerance: 1)
        }
    }
}
