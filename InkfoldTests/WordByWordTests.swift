import InkfoldCore
import os
import PDFKit
import PencilKit
import XCTest
@testable import Inkfold

final class WordByWordTests: XCTestCase {
    private struct Written {
        let text: String
        var strokes: [PKStroke]
        var dates: Set<Date> { Set(strokes.map(\.path.creationDate)) }
    }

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

    /// A page to write on in the pen font, word by word, that reads `words` without
    /// Vision. The pen only counts as resting after a long time.
    private func open(reading words: [Written] = [], after delay: TimeInterval = 0, printing: ((CGContext) -> Void)? = nil, unclear: @escaping () -> Set<String> = { [] }) throws -> (DocumentSession, PDFPage) {
        let url = folder.appendingPathComponent("Notes.pdf")
        let data = printing.map { draw in
            UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: TestPDFs.letter)).pdfData { context in
                context.beginPage()
                draw(context.cgContext)
            }
        }
        try (data ?? TestPDFs.data(pages: 1)).write(to: url)
        let file = DocumentFile(url: url)
        let session = try DocumentSession(file: file, data: file.read(), recordID: UUID(), startPage: 0)
        session.tool = .pen
        session.writesInPenFont = true
        session.changesWordByWord = true
        session.autoTidy.words.rest = 60
        if !words.isEmpty {
            session.autoTidy.words.read = { strokes, angle, _ in
                try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                return words.compactMap { word in
                    let own = strokes.filter { word.dates.contains($0.path.creationDate) }
                    guard !own.isEmpty else { return nil }
                    let bounds = PKDrawing(strokes: own).transformed(using: CGAffineTransform(rotationAngle: -angle)).bounds
                    return ReadWord(text: word.text, start: Double(bounds.minX), end: Double(bounds.maxX), isClear: !unclear().contains(word.text))
                }
            }
        }
        return (session, try XCTUnwrap(session.engine.document.page(at: 0)))
    }

    /// Words made from the other font's letters, with ordinary spaces unless `space`,
    /// in letter heights, says otherwise.
    private func write(_ text: String, at origin: CGPoint = CGPoint(x: 80, y: 300), size: Double = 11, space: Double = 1.3, spaces: [Double] = []) throws -> [Written] {
        let book = try XCTUnwrap(PenFontBook.book(for: .badScript))
        var x = origin.x
        var date = Date()
        return try text.split(separator: " ").enumerated().map { index, part in
            let word = String(part)
            let letters = try XCTUnwrap(book.words(in: word))
            let strokes = WritingRun.sample(of: letters, xHeight: book.xHeight, letterHeight: size).map { path -> PKStroke in
                date.addTimeInterval(0.01)
                return stroke(path.map { CGPoint(x: x + $0.x, y: origin.y + $0.y) }, at: date)
            }
            x = PKDrawing(strokes: strokes).bounds.maxX + (index < spaces.count ? spaces[index] : space) * size
            return Written(text: word, strokes: strokes)
        }
    }

    private func stroke(_ points: [CGPoint], at date: Date = Date()) -> PKStroke {
        let points = points.map {
            PKStrokePoint(location: $0, timeOffset: 0, size: CGSize(width: 2.6, height: 2.6), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
        }
        return PKStroke(ink: PKInk(.pen, color: .blue), path: PKStrokePath(controlPoints: points, creationDate: date))
    }

    /// Adds strokes one at a time, the way the canvas reports them.
    private func draw(_ strokes: [PKStroke], on page: PDFPage, in session: DocumentSession) {
        for stroke in strokes {
            session.autoTidy.penDown()
            lift(stroke, on: page, in: session)
        }
    }

    private func lift(_ stroke: PKStroke, on page: PDFPage, in session: DocumentSession) {
        session.autoTidy.penUp()
        handOver(stroke, on: page, in: session)
    }

    private func handOver(_ stroke: PKStroke, on page: PDFPage, in session: DocumentSession) {
        let drawing = PKDrawing(strokes: session.ink.lift(page).strokes + [stroke])
        session.autoTidy.strokesAdded([stroke], on: page)
        session.inkDidChange(on: page, drawing: drawing)
    }

    private func dates(on page: PDFPage, in session: DocumentSession) -> Set<Date> {
        Set(session.ink.lift(page).strokes.map(\.path.creationDate))
    }

    private func has(_ word: Written, on page: PDFPage, in session: DocumentSession) -> Bool {
        word.dates.isSubset(of: dates(on: page, in: session))
    }

    private func isGone(_ word: Written, from page: PDFPage, in session: DocumentSession) -> Bool {
        word.dates.isDisjoint(with: dates(on: page, in: session))
    }

    private func wait(_ seconds: TimeInterval = 10, until isDone: () -> Bool) -> Bool {
        let end = Date(timeIntervalSinceNow: seconds)
        while !isDone(), Date() < end {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))
        }
        return isDone()
    }

    func testAWordChangesOnceTheNextOneStartsAndUndoBringsBackOne() throws {
        let words = try write("people work better")
        let (session, page) = try open(reading: words)
        draw(words[0].strokes, on: page, in: session)
        XCTAssertFalse(wait(0.5) { !has(words[0], on: page, in: session) }, "It changed before the next word")

        draw(words[1].strokes, on: page, in: session)
        XCTAssertTrue(wait { isGone(words[0], from: page, in: session) })
        XCTAssertTrue(has(words[1], on: page, in: session))
        let one = session.ink.lift(page)

        draw(words[2].strokes, on: page, in: session)
        XCTAssertTrue(wait { isGone(words[1], from: page, in: session) })
        XCTAssertTrue(has(words[2], on: page, in: session))
        let letters = one.strokes.filter { !words[1].dates.contains($0.path.creationDate) }
        XCTAssertTrue(Set(letters.map(\.path.creationDate)).isSubset(of: dates(on: page, in: session)), "The first word changed twice")

        session.undoManager.undo()
        XCTAssertTrue(has(words[1], on: page, in: session))
        XCTAssertTrue(has(words[2], on: page, in: session))
        XCTAssertTrue(isGone(words[0], from: page, in: session))
        XCTAssertFalse(wait(0.5) { !has(words[1], on: page, in: session) }, "The undone word changed again")
        session.undoManager.undo()
        XCTAssertTrue(words.prefix(2).allSatisfy { has($0, on: page, in: session) })
    }

    func testTheLastWordChangesWhenThePenRests() throws {
        let words = try write("people work")
        let (session, page) = try open(reading: words)
        session.autoTidy.words.rest = 0.3
        draw(words.flatMap(\.strokes), on: page, in: session)
        XCTAssertTrue(wait { words.allSatisfy { isGone($0, from: page, in: session) } })
    }

    func testNothingChangesUnderThePenAndNoStrokeIsLost() throws {
        let words = try write("people work")
        let (session, page) = try open(reading: words)
        draw(words[0].strokes + [words[1].strokes[0]], on: page, in: session)
        session.autoTidy.penDown()
        XCTAssertFalse(wait(1) { !has(words[0], on: page, in: session) })
        lift(words[1].strokes[1], on: page, in: session)
        XCTAssertTrue(wait { isGone(words[0], from: page, in: session) })
        let left = dates(on: page, in: session)
        XCTAssertTrue(words[1].strokes.prefix(2).allSatisfy { left.contains($0.path.creationDate) })
    }

    func testAStrokeHandedOverLateIsNotLost() throws {
        let words = try write("people work")
        let (session, page) = try open(reading: words)
        draw(words[0].strokes, on: page, in: session)
        session.autoTidy.penDown()
        session.autoTidy.penUp()
        session.autoTidy.penDown()
        handOver(words[1].strokes[0], on: page, in: session)
        XCTAssertFalse(wait(0.7) { !has(words[0], on: page, in: session) })
        session.autoTidy.penUp()
        XCTAssertFalse(wait(0.25) { !has(words[0], on: page, in: session) }, "The page changed while a stroke was still on its way")
        handOver(words[1].strokes[1], on: page, in: session)
        XCTAssertTrue(wait { isGone(words[0], from: page, in: session) })
        let left = dates(on: page, in: session)
        XCTAssertTrue(words[1].strokes.prefix(2).allSatisfy { left.contains($0.path.creationDate) })
    }

    func testAStrokeErasedWhileItsWordIsReadStaysErased() throws {
        let words = try write("people work")
        let (session, page) = try open(reading: words, after: 0.3)
        draw(words.flatMap(\.strokes), on: page, in: session)
        _ = wait(0.1) { false }
        let erased = words[0].strokes[2].path.creationDate
        session.inkDidChange(on: page, drawing: PKDrawing(strokes: session.ink.lift(page).strokes.filter { $0.path.creationDate != erased }))
        XCTAssertTrue(wait { isGone(words[0], from: page, in: session) && session.undoManager.canUndo })
        XCTAssertFalse(wait(0.5) { dates(on: page, in: session).contains(erased) })
    }

    func testATickAfterAWordStaysATick() throws {
        let first = try write("people")
        let end = PKDrawing(strokes: first[0].strokes).bounds.maxX
        let tick = Written(text: "v", strokes: [stroke([CGPoint(x: end + 14, y: 293), CGPoint(x: end + 18, y: 300), CGPoint(x: end + 26, y: 284)], at: Date(timeIntervalSinceNow: 1))])
        let last = try write("work", at: CGPoint(x: end + 42, y: 300))
        let words = first + [tick] + last
        let (session, page) = try open(reading: words)
        session.autoTidy.words.rest = 0.1
        draw(words.flatMap(\.strokes), on: page, in: session)
        XCTAssertTrue(wait { isGone(first[0], from: page, in: session) && isGone(last[0], from: page, in: session) })
        XCTAssertFalse(wait(0.5) { !has(tick, on: page, in: session) })
    }

    func testACrossAfterAWordStaysACross() throws {
        let first = try write("people")
        let x = PKDrawing(strokes: first[0].strokes).bounds.maxX + 14
        let bars = [[CGPoint(x: x, y: 290), CGPoint(x: x + 10, y: 300)], [CGPoint(x: x + 10, y: 290), CGPoint(x: x, y: 300)]]
        let cross = Written(text: "x", strokes: bars.enumerated().map { stroke($1, at: Date(timeIntervalSinceNow: 1 + 0.01 * Double($0))) })
        let last = try write("work", at: CGPoint(x: x + 24, y: 300))
        let words = first + [cross] + last
        let (session, page) = try open(reading: words)
        session.autoTidy.words.rest = 0.1
        draw(words.flatMap(\.strokes), on: page, in: session)
        XCTAssertTrue(wait { isGone(first[0], from: page, in: session) && isGone(last[0], from: page, in: session) })
        XCTAssertFalse(wait(0.5) { !has(cross, on: page, in: session) })
    }

    func testAWordReadAsAMuchLongerOneStays() throws {
        var words = try write("people it work")
        words[1] = Written(text: "important", strokes: words[1].strokes)
        let (session, page) = try open(reading: words)
        session.autoTidy.words.rest = 0.1
        draw(words.flatMap(\.strokes), on: page, in: session)
        XCTAssertTrue(wait { isGone(words[0], from: page, in: session) && isGone(words[2], from: page, in: session) })
        XCTAssertTrue(has(words[1], on: page, in: session))
    }

    func testASumAtRestStaysAsWritten() throws {
        let words = try write("people 12 +")
        let (session, page) = try open(reading: words, after: 0.2)
        session.autoTidy.words.rest = 0.05
        draw(words.flatMap(\.strokes), on: page, in: session)
        XCTAssertTrue(wait { isGone(words[0], from: page, in: session) })
        XCTAssertFalse(wait(1.5) { !has(words[1], on: page, in: session) || !has(words[2], on: page, in: session) })
    }

    func testALateMarkIsReadWithItsWordAndAnUnderlineStays() throws {
        var words = try write("people work better")
        let letter = words[0].strokes[1].renderBounds
        let dot = stroke([CGPoint(x: letter.midX, y: letter.minY - 3), CGPoint(x: letter.midX + 0.4, y: letter.minY - 2.7)], at: Date(timeIntervalSinceNow: 1))
        words[0].strokes.append(dot)
        let (session, page) = try open(reading: words)
        draw(words[0].strokes.dropLast() + words[1].strokes, on: page, in: session)
        XCTAssertTrue(wait { isGone(words[0], from: page, in: session) })
        draw([dot], on: page, in: session)
        XCTAssertTrue(wait { isGone(words[0], from: page, in: session) }, "The late dot stayed beside the font's own")
        XCTAssertTrue(has(words[1], on: page, in: session))

        let second = PKDrawing(strokes: words[1].strokes).bounds
        let line = stroke((0...20).map { CGPoint(x: second.minX + second.width * Double($0) / 20, y: second.maxY + 2) }, at: Date(timeIntervalSinceNow: 2))
        draw([line] + words[2].strokes, on: page, in: session)
        XCTAssertTrue(wait { isGone(words[1], from: page, in: session) })
        XCTAssertTrue(dates(on: page, in: session).contains(line.path.creationDate))
    }

    func testAWordThatNoLongerReadsGetsItsOwnWritingBack() throws {
        var words = try write("people work")
        let more = try write("ed", at: CGPoint(x: PKDrawing(strokes: words[1].strokes).bounds.maxX + 2, y: 300))[0]
        words[1].strokes += more.strokes
        var unclear: Set<String> = []
        let (session, page) = try open(reading: words) { unclear }
        session.autoTidy.words.rest = 0.2
        draw(words[0].strokes + words[1].strokes.dropLast(more.strokes.count), on: page, in: session)
        XCTAssertTrue(wait { isGone(words[1], from: page, in: session) })
        unclear = ["work"]
        draw(more.strokes, on: page, in: session)
        XCTAssertTrue(wait { has(words[1], on: page, in: session) })
        XCTAssertTrue(isGone(words[0], from: page, in: session))
    }

    func testNumbersWaitForTheNextWordAndSumsStay() throws {
        let words = try write("room 12 at")
        let (session, page) = try open(reading: words)
        draw(words[0].strokes + words[1].strokes + words[2].strokes, on: page, in: session)
        XCTAssertTrue(wait { isGone(words[0], from: page, in: session) })
        XCTAssertFalse(wait(0.5) { !has(words[1], on: page, in: session) })
        session.autoTidy.words.rest = 0.1
        session.autoTidy.penDown()
        session.autoTidy.penUp()
        XCTAssertTrue(wait { words.allSatisfy { isGone($0, from: page, in: session) } })

        let sum = try write("2 + 5", at: CGPoint(x: 80, y: 400))
        let (other, blank) = try open(reading: sum)
        other.autoTidy.words.rest = 0.1
        draw(sum.flatMap(\.strokes), on: blank, in: other)
        XCTAssertFalse(wait(1) { !sum.allSatisfy { has($0, on: blank, in: other) } })
    }

    func testShortWordsChangeToo() throws {
        for phrase in ["it is on us to do it", "I want to go at 5", "be in at 10 or so"] {
            let words = try write(phrase)
            let (session, page) = try open(reading: words)
            session.autoTidy.words.rest = 0.1
            draw(words.flatMap(\.strokes), on: page, in: session)
            _ = wait(5) { words.allSatisfy { isGone($0, from: page, in: session) } }
            XCTAssertEqual(words.filter { !isGone($0, from: page, in: session) }.map(\.text), [], phrase)
        }
    }

    /// The empty stretches between the words on a page with one line, in letter heights.
    private func gaps(on page: PDFPage, in session: DocumentSession) -> [Double] {
        var gaps: [Double] = []
        var reached: Double?
        for stroke in session.ink.lift(page).strokes.map({ PenFontWriter.finePoints(of: $0).map { Double($0.x) } }).sorted(by: { $0.min()! < $1.min()! }) {
            if let end = reached, stroke.min()! - end > 5 {
                gaps.append((stroke.min()! - end) / (session.penFontSize ?? 11))
            }
            reached = max(reached ?? -.infinity, stroke.max()!)
        }
        return gaps
    }

    func testWordsWrittenFarApartCloseUpAndUndoPutsEachOneBack() throws {
        for font in PenFont.allCases {
            let words = try write("people work better when they rest", space: 2.9)
            let (session, page) = try open(reading: words)
            session.penFont = font
            session.autoTidy.words.rest = 0.2
            draw(words.flatMap(\.strokes), on: page, in: session)
            let written = session.ink.lift(page)
            XCTAssertEqual(try XCTUnwrap(gaps(on: page, in: session).max()), 2.9, accuracy: 0.4)
            XCTAssertTrue(wait { words.allSatisfy { isGone($0, from: page, in: session) } })
            let found = gaps(on: page, in: session)
            XCTAssertEqual(found.count, 5, "\(font): \(found)")
            XCTAssertLessThan(found.max() ?? 0, 1.7, "\(font): \(found)")
            words.indices.forEach { _ in session.undoManager.undo() }
            let back = session.ink.lift(page)
            XCTAssertEqual(back.strokes.map(\.path.creationDate), written.strokes.map(\.path.creationDate))
            assertRect(back.bounds, written.bounds, tolerance: 0.01)
        }
    }

    func testEveryWordOnALineHasOneSizeAlsoBesideInk() throws {
        for (text, left) in [("when we write it looks good", nil), ("when we write it looks good", 0), ("people work better together", 0), ("people work better together", 1)] as [(String, Int?)] {
            let words = try write(text, space: 2)
            let (session, page) = try open(reading: words) { left.map { [words[$0].text] } ?? [] }
            session.autoTidy.words.rest = 0.1
            draw(words.flatMap(\.strokes), on: page, in: session)
            let name = "\(text), \(left.map { words[$0].text } ?? "nothing") in ink"
            XCTAssertTrue(wait { words.indices.allSatisfy { $0 == left || isGone(words[$0], from: page, in: session) } }, name)
            XCTAssertEqual(try XCTUnwrap(session.penFontSize), 10, accuracy: 1.5, name)
            let found = gaps(on: page, in: session)
            XCTAssertLessThan(found.max() ?? 0, 1.8, "\(name): \(found)")
        }
    }

    func testUnevenGapsComeOutEven() throws {
        let words = try write("people work better when they rest", spaces: [2.9, 0.9, 2.5, 1.4, 2])
        let (session, page) = try open(reading: words)
        session.autoTidy.words.rest = 0.2
        draw(words.flatMap(\.strokes), on: page, in: session)
        XCTAssertTrue(wait { words.allSatisfy { isGone($0, from: page, in: session) } })
        let found = gaps(on: page, in: session)
        XCTAssertEqual(found.count, 5, "\(found)")
        XCTAssertLessThan((found.max() ?? 0) - (found.min() ?? 0), 0.8, "\(found)")
        XCTAssertLessThan(found.max() ?? 0, 1.7, "\(found)")
    }

    func testAWordThatStaysInInkClosesUpToo() throws {
        let words = try write("people work better", space: 2.6)
        let (session, page) = try open(reading: words) { ["work"] }
        session.autoTidy.words.rest = 0.2
        draw(words.flatMap(\.strokes), on: page, in: session)
        XCTAssertTrue(wait { isGone(words[0], from: page, in: session) && isGone(words[2], from: page, in: session) })
        XCTAssertTrue(has(words[1], on: page, in: session))
        let found = gaps(on: page, in: session)
        XCTAssertEqual(found.count, 2, "\(found)")
        XCTAssertLessThan(found.max() ?? 0, 1.7, "\(found)")
    }

    func testAnUnclearWordIsReadAgainWithTheWordsAfterIt() throws {
        let words = try write("people work better together")
        let (session, page) = try open(reading: words)
        session.autoTidy.words.rest = 0.2
        let read = session.autoTidy.words.read
        session.autoTidy.words.read = { strokes, angle, height in
            let isHelped = strokes.contains { words[2].dates.contains($0.path.creationDate) }
            return await read(strokes, angle, height).map { word in
                ReadWord(text: word.text, start: word.start, end: word.end, isClear: isHelped || word.text != "people")
            }
        }
        draw(words.prefix(2).flatMap(\.strokes), on: page, in: session)
        XCTAssertTrue(wait { isGone(words[1], from: page, in: session) })
        XCTAssertTrue(has(words[0], on: page, in: session))

        draw(words.dropFirst(2).flatMap(\.strokes), on: page, in: session)
        XCTAssertTrue(wait { words.allSatisfy { isGone($0, from: page, in: session) } })
        let found = gaps(on: page, in: session)
        XCTAssertEqual(found.count, 3, "\(found)")
        XCTAssertLessThan(found.max() ?? 0, 1.7, "\(found)")
        (1...3).forEach { _ in session.undoManager.undo() }
        XCTAssertEqual(words.map { has($0, on: page, in: session) }, [true, false, true, true])
        session.undoManager.undo()
        XCTAssertTrue(has(words[1], on: page, in: session))
    }

    func testAWordNobodyCanReadIsLeftAloneAfterTheSecondTry() throws {
        let words = try write("people work better together")
        let (session, page) = try open(reading: words) { ["people"] }
        session.autoTidy.words.rest = 0.2
        let read = session.autoTidy.words.read
        let tries = OSAllocatedUnfairLock(initialState: 0)
        session.autoTidy.words.read = { strokes, angle, height in
            tries.withLock { $0 += 1 }
            return await read(strokes, angle, height)
        }
        draw(words.flatMap(\.strokes), on: page, in: session)
        XCTAssertTrue(wait { words.dropFirst().allSatisfy { isGone($0, from: page, in: session) } })
        XCTAssertFalse(wait(1.5) { isGone(words[0], from: page, in: session) })
        XCTAssertLessThanOrEqual(tries.withLock { $0 }, words.count + 3)
    }

    func testANumberThatWaitedLeavesNoHole() throws {
        let words = try write("room 25 has people", space: 2.6)
        let (session, page) = try open(reading: words)
        session.autoTidy.words.rest = 0.2
        draw(words.flatMap(\.strokes), on: page, in: session)
        XCTAssertTrue(wait { words.allSatisfy { isGone($0, from: page, in: session) } })
        let found = gaps(on: page, in: session)
        XCTAssertEqual(found.count, 3, "\(found)")
        XCTAssertLessThan(found.max() ?? 0, 1.7, "\(found)")
    }

    func testANoteFourLetterHeightsAwayStaysWhereItIs() throws {
        let words = try write("people work better", space: 1.6)
        let end = PKDrawing(strokes: words[2].strokes).bounds.maxX
        let note = try write("remember", at: CGPoint(x: end + 4 * 11, y: 300))[0]
        let (session, page) = try open(reading: words + [note])
        session.autoTidy.words.rest = 0.2
        draw((words + [note]).flatMap(\.strokes), on: page, in: session)
        XCTAssertTrue(wait { (words + [note]).allSatisfy { isGone($0, from: page, in: session) } })
        let start = PKDrawing(strokes: note.strokes).bounds.minX
        let set = session.ink.lift(page).strokes.map(\.renderBounds.minX).filter { $0 > start - 11 }.min()
        XCTAssertEqual(try XCTUnwrap(set), start, accuracy: 5)
    }

    func testWordsDoNotSlideOverAHighlight() throws {
        let words = try write("people work better", space: 2.6)
        let middle = (PKDrawing(strokes: words[0].strokes).bounds.maxX + PKDrawing(strokes: words[1].strokes).bounds.minX) / 2
        let (session, page) = try open(reading: words)
        let line = PKStroke(ink: PKInk(.marker, color: .yellow), path: stroke((0...10).map { CGPoint(x: middle, y: 288 + CGFloat($0)) }).path)
        session.inkDidChange(on: page, drawing: PKDrawing(strokes: [line]))
        session.autoTidy.words.rest = 0.2
        draw(words.flatMap(\.strokes), on: page, in: session)
        XCTAssertTrue(wait { words.allSatisfy { isGone($0, from: page, in: session) } })
        let bounds = session.ink.lift(page).strokes.filter { $0.ink.inkType != .marker }.map(\.renderBounds)
        XCTAssertFalse(bounds.contains { $0.minX < middle && $0.maxX > middle })
        let next = try XCTUnwrap(bounds.map(\.minX).filter { $0 > middle }.min())
        XCTAssertLessThan(next, middle + 11, "It stayed where it was written")
    }

    func testAHighlightAddedWhileAWordIsReadKeepsItInPlace() throws {
        let words = try write("people work better", space: 2.6)
        let middle = (PKDrawing(strokes: words[0].strokes).bounds.maxX + PKDrawing(strokes: words[1].strokes).bounds.minX) / 2
        let (session, page) = try open(reading: words, after: 0.8)
        session.autoTidy.words.rest = 0.2
        draw(words.flatMap(\.strokes), on: page, in: session)
        XCTAssertTrue(wait { isGone(words[0], from: page, in: session) })
        XCTAssertTrue(has(words[1], on: page, in: session))
        let line = PKStroke(ink: PKInk(.marker, color: .yellow), path: stroke((0...10).map { CGPoint(x: middle, y: 288 + CGFloat($0)) }).path)
        session.inkDidChange(on: page, drawing: PKDrawing(strokes: session.ink.lift(page).strokes + [line]))
        XCTAssertTrue(wait { words.allSatisfy { isGone($0, from: page, in: session) } })
        let bounds = session.ink.lift(page).strokes.filter { $0.ink.inkType != .marker }.map(\.renderBounds)
        XCTAssertFalse(bounds.contains { $0.minX < middle && $0.maxX > middle })
        XCTAssertLessThan(try XCTUnwrap(bounds.map(\.minX).filter { $0 > middle }.min()), middle + 11)
    }

    /// Where the second of two words written far apart starts, and where it was written.
    private func secondWord(over printing: @escaping (CGContext, CGFloat) -> Void) throws -> (set: CGFloat, written: CGFloat) {
        let words = try write("people work", space: 2.6)
        let written = PKDrawing(strokes: words[1].strokes).bounds.minX
        let middle = (PKDrawing(strokes: words[0].strokes).bounds.maxX + written) / 2
        let (session, page) = try open(reading: words, printing: { printing($0, middle) })
        session.autoTidy.words.rest = 0.2
        draw(words.flatMap(\.strokes), on: page, in: session)
        XCTAssertTrue(wait { words.allSatisfy { isGone($0, from: page, in: session) } })
        var reached = CGFloat.infinity
        for bounds in session.ink.lift(page).strokes.map(\.renderBounds).sorted(by: { $0.minX < $1.minX }) {
            if bounds.minX > reached + 3 { return (bounds.minX, written) }
            reached = max(reached.isInfinite ? 0 : reached, bounds.maxX)
        }
        throw CocoaError(.featureUnsupported)
    }

    private func rule(_ context: CGContext, every spacing: CGFloat = 24) {
        context.setStrokeColor(UIColor(white: 0.6, alpha: 1).cgColor)
        context.setLineWidth(0.5)
        for y in stride(from: 12, to: 792, by: spacing) {
            context.strokeLineSegments(between: [CGPoint(x: 40, y: y), CGPoint(x: 580, y: y)])
        }
    }

    private func scan(_ context: CGContext, printing: (CGContext) -> Void) {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.5
        let picture = UIGraphicsImageRenderer(size: TestPDFs.letter, format: format).image { image in
            UIColor(white: 0.86, alpha: 1).setFill()
            image.fill(CGRect(origin: .zero, size: TestPDFs.letter))
            printing(image.cgContext)
            var random: UInt64 = 5
            for _ in 0..<60_000 {
                random = random &* 6364136223846793005 &+ 1442695040888963407
                UIColor(white: CGFloat(random >> 60) / 16, alpha: 0.15).setFill()
                image.fill(CGRect(x: Double((random >> 20) % 6120) / 10, y: Double((random >> 40) % 7920) / 10, width: 0.7, height: 0.7))
            }
        }
        UIGraphicsPushContext(context)
        picture.draw(in: CGRect(origin: .zero, size: TestPDFs.letter))
        UIGraphicsPopContext()
    }

    func testWordsCloseUpOnRuledAndScannedPages() throws {
        for (name, isScan) in [("ruled", false), ("scan", true)] {
            let found = try secondWord { context, _ in
                if isScan {
                    self.scan(context) { self.rule($0) }
                } else {
                    self.rule(context)
                }
            }
            XCTAssertLessThan(found.set, found.written - 10, name)
        }
    }

    func testWordsDoNotSlideOverPrint() throws {
        let label = { (context: CGContext, middle: CGFloat) in
            UIGraphicsPushContext(context)
            ("No:" as NSString).draw(at: CGPoint(x: middle - 7, y: 290), withAttributes: [.font: UIFont.systemFont(ofSize: 9)])
            UIGraphicsPopContext()
        }
        let border = { (context: CGContext, middle: CGFloat) in
            context.setStrokeColor(UIColor.black.cgColor)
            context.setLineWidth(0.5)
            context.stroke(CGRect(x: 60, y: 280, width: middle - 60, height: 30))
            context.stroke(CGRect(x: middle, y: 280, width: 200, height: 30))
        }
        let prints: [(String, (CGContext, CGFloat) -> Void)] = [
            ("label", label),
            ("border", border),
            ("label on ruled paper", { self.rule($0); label($0, $1) }),
            ("scanned border", { context, middle in self.scan(context) { self.rule($0); border($0, middle) } })
        ]
        for (name, printing) in prints {
            let found = try secondWord(over: printing)
            XCTAssertEqual(found.set, found.written, accuracy: 4, name)
        }
    }

    func testWritingGoesOnBesideAWordThatClosedUp() throws {
        let first = try write("people work", space: 2.6)
        let (session, page) = try open(reading: first)
        session.autoTidy.words.rest = 0.2
        draw(first.flatMap(\.strokes), on: page, in: session)
        XCTAssertTrue(wait { first.allSatisfy { isGone($0, from: page, in: session) } })
        let shown = session.ink.lift(page)
        let next = try write("better", at: CGPoint(x: shown.bounds.maxX + 14, y: 300))[0]
        session.autoTidy.words.read = { strokes, _, _ in
            let own = strokes.filter { next.dates.contains($0.path.creationDate) }
            let bounds = PKDrawing(strokes: own).bounds
            return own.isEmpty ? [] : [ReadWord(text: "better", start: Double(bounds.minX), end: Double(bounds.maxX), isClear: true)]
        }
        draw(next.strokes, on: page, in: session)
        XCTAssertTrue(wait { isGone(next, from: page, in: session) })
        XCTAssertTrue(Set(shown.strokes.map(\.path.creationDate)).isSubset(of: dates(on: page, in: session)), "The words before it were read again")
        XCTAssertEqual(gaps(on: page, in: session).count, 2)
    }

    func testTidyingWorksWordByWord() throws {
        let words = try write("people work better together")
        let (session, page) = try open()
        session.writesInPenFont = false
        session.tidiesAsYouWrite = true
        draw(words.flatMap(\.strokes), on: page, in: session)
        let original = PKDrawing(strokes: words.flatMap(\.strokes))
        XCTAssertTrue(wait { session.undoManager.canUndo }, "Nothing was tidied before the pen rested")
        XCTAssertEqual(session.ink.lift(page).strokes.count, original.strokes.count)
        for stroke in words[3].strokes {
            let now = try XCTUnwrap(session.ink.lift(page).strokes.first { $0.path.creationDate == stroke.path.creationDate })
            assertRect(now.renderBounds, stroke.renderBounds, tolerance: 0.01)
        }
    }

    func testWordsAreReadFromTheirInk() throws {
        let words = try write("people work better together")
        let (session, page) = try open()
        session.autoTidy.words.rest = 0.3
        for stroke in words.flatMap(\.strokes) {
            draw([stroke], on: page, in: session)
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
        }
        XCTAssertTrue(wait(20) { words.filter { isGone($0, from: page, in: session) }.count >= 3 }, "Too few words were read")
    }

    func testTheChoiceIsRememberedAndOffAtFirst() throws {
        let (session, _) = try open()
        XCTAssertTrue(session.changesWordByWord)
        let (again, _) = try open()
        XCTAssertTrue(again.changesWordByWord)
        clearSettings()
        let url = folder.appendingPathComponent("Notes.pdf")
        let file = DocumentFile(url: url)
        XCTAssertFalse(try DocumentSession(file: file, data: file.read(), recordID: UUID(), startPage: 0).changesWordByWord)
    }
}
