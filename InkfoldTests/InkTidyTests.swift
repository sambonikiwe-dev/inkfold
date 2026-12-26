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
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
    }

    private func openSession() throws -> DocumentSession {
        let url = folder.appendingPathComponent("Notes.pdf")
        try TestPDFs.data(pages: 1).write(to: url)
        let file = DocumentFile(url: url)
        return try DocumentSession(file: file, data: file.read(), recordID: UUID(), startPage: 0)
    }

    /// A stroke through `points`, thicker and pressed harder towards its end.
    private func stroke(_ points: [CGPoint], colour: UIColor = .blue) -> PKStroke {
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
        return PKStroke(ink: PKInk(.pen, color: colour), path: PKStrokePath(controlPoints: path, creationDate: Date()))
    }

    /// A row of "n" and "u" shapes that bobs up and down, turned by `degrees`.
    private func writing(degrees: CGFloat, at origin: CGPoint) -> [PKStroke] {
        let bobs: [CGFloat] = [0, 3, -3, 2, -2, 3, 0, -3, 2]
        let turn = CGAffineTransform(translationX: origin.x, y: origin.y).rotated(by: degrees * .pi / 180)
        return bobs.enumerated().map { place, bob in
            let x = CGFloat(place) * 13 + CGFloat(place / 3) * 14
            let isArch = place % 2 == 0
            let letter = (0...30).map { step -> CGPoint in
                let share = CGFloat(step) / 30
                let across = x + 8 * share
                let rise = 11 * pow(abs(2 * share - 1), 4)
                return CGPoint(x: across, y: bob + (isArch ? rise - 11 : -rise))
            }
            return stroke(letter.map { $0.applying(turn) })
        }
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
        session.undoManager.groupsByEvent = false
        let page = try XCTUnwrap(session.engine.document.page(at: 0))
        let original = PKDrawing(strokes: writing(degrees: 20, at: CGPoint(x: 100, y: 300)))
        session.inkDidChange(on: page, drawing: original)
        session.tool = .lasso
        session.lassoAction = .tidy

        session.undoManager.beginUndoGrouping()
        session.finishLasso(on: page, inside: everything)
        session.undoManager.endUndoGrouping()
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
        XCTAssertEqual(session.ink.lift(page), original)
        XCTAssertFalse(session.undoManager.canUndo)
        XCTAssertEqual(session.tidyMessage, "Nothing changed. Circle a whole line of writing")
        session.lassoAction = .move
        XCTAssertNil(session.tidyMessage)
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
