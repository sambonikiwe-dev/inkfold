import InkfoldCore
import PDFKit
import PencilKit
import XCTest
@testable import Inkfold

final class PenFontTests: XCTestCase {
    private let page = CGRect(x: 0, y: 0, width: 612, height: 792)
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        clearSettings()
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
        clearSettings()
    }

    private func clearSettings() {
        ["tidiesAsYouWrite", "writesInPenFont", "penFont", "changesWordByWord"].forEach(UserDefaults.standard.removeObject)
    }

    private func openSession() throws -> (DocumentSession, PDFPage) {
        let url = folder.appendingPathComponent("Notes.pdf")
        try TestPDFs.data(pages: 1).write(to: url)
        let file = DocumentFile(url: url)
        let session = try DocumentSession(file: file, data: file.read(), recordID: UUID(), startPage: 0)
        session.tool = .pen
        session.autoTidy.pause = 0.2
        return (session, try XCTUnwrap(session.engine.document.page(at: 0)))
    }

    /// Uneven, shaky handwriting made from the other font's letters.
    private func handwriting(_ text: String, at origin: CGPoint, size: Double = 11, colour: UIColor = .blue) throws -> [PKStroke] {
        let book = try XCTUnwrap(PenFontBook.book(for: .badScript))
        let words = try XCTUnwrap(book.words(in: text))
        var random = SeededNumbers(seed: 11)
        let start = Date()
        return WritingRun.sample(of: words, xHeight: book.xHeight, letterHeight: size).enumerated().map { index, path in
            let drop = random.next(in: -0.05...0.05) * size
            let points = path.map { point in
                PKStrokePoint(
                    location: CGPoint(x: origin.x + point.x * 1.15 + random.next(in: -0.02...0.02) * size, y: origin.y + point.y + drop),
                    timeOffset: 0,
                    size: CGSize(width: 2.2, height: 2.2),
                    opacity: 1,
                    force: 1,
                    azimuth: 0,
                    altitude: .pi / 2
                )
            }
            let date = start.addingTimeInterval(Double(index) * 0.01)
            return PKStroke(ink: PKInk(.pen, color: colour), path: PKStrokePath(controlPoints: points, creationDate: date))
        }
    }

    /// `text` as if read from `strokes`, each word clear and an even share wide.
    private func reading(_ text: String, in strokes: [PKStroke], unclear: Set<Int> = []) -> [ReadWord] {
        let bounds = PKDrawing(strokes: strokes).bounds
        let parts = text.split(separator: " ").map(String.init)
        let letters = Double(text.count)
        var done = 0
        return parts.enumerated().map { index, word in
            defer { done += word.count + 1 }
            let start = Double(bounds.minX) + Double(bounds.width) * Double(done) / letters
            let end = start + Double(bounds.width) * Double(word.count) / letters
            return ReadWord(text: word, start: start, end: end, isClear: !unclear.contains(index))
        }
    }

    private func dates(of strokes: [PKStroke]) -> Set<Date> { Set(strokes.map(\.path.creationDate)) }

    private func add(_ strokes: [PKStroke], to page: PDFPage, in session: DocumentSession) {
        let drawing = PKDrawing(strokes: session.ink.lift(page).strokes + strokes)
        session.autoTidy.strokesAdded(strokes, on: page)
        session.inkDidChange(on: page, drawing: drawing)
    }

    private func wait(_ seconds: TimeInterval = 20, until isDone: () -> Bool) -> Bool {
        let end = Date(timeIntervalSinceNow: seconds)
        while !isDone(), Date() < end {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
        }
        return isDone()
    }

    func testBothFontsWriteEverydayText() throws {
        for font in PenFont.allCases {
            let book = try XCTUnwrap(PenFontBook.book(for: font))
            for text in ["The quick brown fox jumps over a lazy dog", "ABCDEFGHIJKLMNOPQRSTUVWXYZ", "0123456789 (50%) £5 €6 $7",
                         "it's \"ok\", why? yes! a/b & c; d: e - f – “g” ‘h’ …", "sê môre geëerde šeba café über niño"] {
                XCTAssertEqual(book.words(in: text)?.count, text.split(separator: " ").count, "\(font.title): \(text)")
            }
            XCTAssertNil(book.words(in: "漢字"))
            XCTAssertNotNil(Bundle.main.url(forResource: font.fileName + "-licence", withExtension: "txt"))
            XCTAssertNotNil(PenFontSample.image(of: font, colour: .blue))
        }
    }

    func testReadWordsAreRewrittenAndOtherInkStays() async throws {
        let old = try handwriting("older words here", at: CGPoint(x: 80, y: 600))
        let new = try handwriting("add a short note", at: CGPoint(x: 80, y: 300), colour: .red)
        let marker = TestPDFs.stroke(from: CGPoint(x: 70, y: 296), to: CGPoint(x: 260, y: 296), width: 14, ink: .marker)
        let drawing = PKDrawing(strokes: [marker] + old + new)
        let result = await PenFontWriter.write(drawing, writtenAt: dates(of: new), in: .playwrite, page: page) { strokes, _, _ in self.reading("add a short note", in: strokes) }

        XCTAssertEqual(result.replaced.count, new.count)
        XCTAssertFalse(result.added.isEmpty)
        XCTAssertEqual(result.drawing.strokes.count, 1 + old.count + result.added.count)
        assertRect(result.drawing.strokes[0].renderBounds, marker.renderBounds, tolerance: 0.01)
        let before = PKDrawing(strokes: new).bounds
        let after = PKDrawing(strokes: result.added).bounds
        XCTAssertEqual(after.minX, before.minX, accuracy: 6)
        XCTAssertEqual(after.midY, before.midY, accuracy: 6)
        XCTAssertLessThan(after.maxX, before.maxX + 30)
        for stroke in result.added {
            assertSameColour(stroke.ink.color, .red)
            XCTAssertEqual(stroke.ink.inkType, PenFontWriter.inkType)
        }
    }

    func testAnUnclearWordKeepsItsOwnInk() async throws {
        let new = try handwriting("notes from Nikiwe today", at: CGPoint(x: 80, y: 300))
        let result = await PenFontWriter.write(PKDrawing(strokes: new), writtenAt: dates(of: new), in: .playwrite, page: page) { strokes, _, _ in
            self.reading("notes from Nikiwe today", in: strokes, unclear: [2])
        }
        let kept = dates(of: result.drawing.strokes).intersection(dates(of: new))
        XCTAssertGreaterThan(kept.count, 4)
        XCTAssertLessThan(kept.count, new.count / 2)
        XCTAssertEqual(kept.count + result.replaced.count, new.count)
        XCTAssertTrue(dates(of: result.kept).isSubset(of: kept))
        XCTAssertGreaterThan(result.kept.count, 4)
        XCTAssertFalse(result.added.isEmpty)
    }

    func testUnclearWritingSumsAndForeignLettersStay() async throws {
        let new = try handwriting("add a short note", at: CGPoint(x: 80, y: 300))
        let drawing = PKDrawing(strokes: new)
        for text in ["", "a + b = c", "2019", "x", "漢字 漢字"] {
            let result = await PenFontWriter.write(drawing, writtenAt: dates(of: new), in: .playwrite, page: page) { strokes, _, _ in self.reading(text, in: strokes) }
            XCTAssertEqual(result.drawing, drawing, text)
            XCTAssertTrue(result.replaced.isEmpty)
        }
    }

    func testTheReaderPrefersThePersonsLanguagesThenEnglish() {
        let supported = ["en-US", "fr-FR", "zh-Hans", "nl-NL"]
        XCTAssertEqual(HandwritingReader.languages(from: supported, preferred: ["en-ZA", "fr-ZA", "zh-Hans"]), ["en-US", "fr-FR"])
        XCTAssertEqual(HandwritingReader.languages(from: supported, preferred: ["zu-ZA"]), ["en-US"])
    }

    func testOnlyNamesAndNumbersMayBeMissingFromTheDictionary() {
        for word in ["Nomsa", "SAP", "25", "3rd", "PR32", "Lindiwe,"] {
            XCTAssertTrue(HandwritingReader.canBeUnknown(word), word)
        }
        for word in ["deanup", "wite", "tuRV", "HaRNINg", "I", "x"] {
            XCTAssertFalse(HandwritingReader.canBeUnknown(word), word)
        }
    }

    func testHandwritingIsReadAndRewrittenWhenThePenRests() throws {
        let (session, page) = try openSession()
        session.writesInPenFont = true
        let text = "people work better together"
        let strokes = try handwriting(text, at: CGPoint(x: 80, y: 300))
        add(strokes, to: page, in: session)
        let original = session.ink.lift(page)
        XCTAssertTrue(wait { session.ink.lift(page) != original }, "Nothing was rewritten")
        let left = Set(session.ink.lift(page).strokes.map(\.path.creationDate)).intersection(dates(of: strokes))
        XCTAssertTrue(left.isEmpty)

        session.undoManager.undo()
        XCTAssertEqual(session.ink.lift(page), original)
        XCTAssertFalse(wait(1) { session.ink.lift(page) != original }, "Undone writing was rewritten again")
        session.undoManager.redo()
        XCTAssertNotEqual(session.ink.lift(page), original)
    }

    func testNothingIsRewrittenWhileThePenIsDownOrWithTheFontOff() throws {
        let (session, page) = try openSession()
        add(try handwriting("people work better together", at: CGPoint(x: 80, y: 300)), to: page, in: session)
        let original = session.ink.lift(page)
        XCTAssertFalse(wait(1) { session.ink.lift(page) != original })

        session.writesInPenFont = true
        add(try handwriting("when they talk often", at: CGPoint(x: 80, y: 400)), to: page, in: session)
        let both = session.ink.lift(page)
        session.autoTidy.penDown()
        XCTAssertFalse(wait(1.5) { session.ink.lift(page) != both })
        session.autoTidy.penUp()
        XCTAssertTrue(wait { session.ink.lift(page) != both })
    }

    func testRewrittenWordsAreSavedInThePDF() async throws {
        let new = try handwriting("add a short note", at: CGPoint(x: 80, y: 300))
        let result = await PenFontWriter.write(PKDrawing(strokes: new), writtenAt: dates(of: new), in: .badScript, page: page) { strokes, _, _ in self.reading("add a short note", in: strokes) }
        let data = try XCTUnwrap(InkStore.data(TestPDFs.data(pages: 1), adding: [InkStore.PendingInk(pageIndex: 0, drawing: result.drawing)]))
        let saved = try XCTUnwrap(PDFDocument(data: data)?.page(at: 0))
        XCTAssertEqual(saved.annotations.filter { $0.type == "Ink" }.count, result.added.count)
        let widths = saved.annotations.compactMap { $0.border?.lineWidth }
        XCTAssertTrue(widths.allSatisfy { $0 > 0.5 && $0 < 2 }, "Saved as thick as handwriting: \(widths)")
        let lifted = InkStore().lift(saved)
        assertRect(lifted.bounds, result.drawing.bounds, tolerance: 1)

        let stripped = try XCTUnwrap(PDFDocument(data: data)?.page(at: 0))
        XCTAssertFalse(stripped.annotations.isEmpty)
        for annotation in stripped.annotations {
            annotation.removeValue(forAnnotationKey: InkKeys.stroke)
            let rebuilt = InkConverter.strokes(from: annotation, mapper: stripped.inkfoldMapper)
            XCTAssertEqual(rebuilt.map(\.ink.inkType), [PenFontWriter.inkType])
            XCTAssertTrue(rebuilt.allSatisfy { $0.path[0].size.width > 2 }, "Too thin for PencilKit to draw")
        }
    }

    func testThinHandwritingIsNotTakenForFontLetters() throws {
        let page = try XCTUnwrap(TestPDFs.document(pages: 1).page(at: 0))
        let stroke = TestPDFs.stroke(from: CGPoint(x: 100, y: 300), to: CGPoint(x: 160, y: 320), width: 2.6)
        let annotation = try XCTUnwrap(InkConverter.annotation(for: stroke, mapper: page.inkfoldMapper))
        annotation.removeValue(forAnnotationKey: InkKeys.stroke)
        let border = PDFBorder()
        border.lineWidth = 1.2
        annotation.border = border
        let rebuilt = try XCTUnwrap(InkConverter.strokes(from: annotation, mapper: page.inkfoldMapper).first)
        XCTAssertEqual(rebuilt.ink.inkType, .pen)
        XCTAssertEqual(PenLineWidth.drawn(atSize: Double(rebuilt.path[0].size.width)), 1.2, accuracy: 0.05)
    }

    func testTheChoiceIsRemembered() throws {
        let (session, _) = try openSession()
        XCTAssertFalse(session.writesInPenFont)
        XCTAssertEqual(session.penFont, .playwrite)
        session.writesInPenFont = true
        session.penFont = .badScript
        let (again, _) = try openSession()
        XCTAssertEqual(again.activePenFont, .badScript)
    }
}

/// Repeatable random numbers.
private struct SeededNumbers {
    private var state: UInt64

    init(seed: UInt64) { state = seed &* 7919 &+ 17 }

    mutating func next(in range: ClosedRange<Double>) -> Double {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return range.lowerBound + Double(state >> 33) / Double(UInt32.max >> 1) * (range.upperBound - range.lowerBound)
    }
}
