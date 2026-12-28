import XCTest
@testable import InkfoldCore

final class WritingRunTests: XCTestCase {
    private let page = CGRect(x: 0, y: 0, width: 612, height: 792)
    private let word = PenWord(strokes: [[CGPoint(x: 0, y: 0), CGPoint(x: 0, y: 500)], [CGPoint(x: 0, y: 500), CGPoint(x: 2000, y: 0)]], width: 2000)

    private func runs(_ strokes: [[CGPoint]], new: Set<Int>? = nil) -> [WritingRun] {
        WritingRun.find(in: strokes, new: new ?? Set(strokes.indices), page: page)
    }

    func testALineOfWritingIsOneRun() throws {
        let strokes = MadeUpWriting(seed: 3).strokes("then a long note", at: CGPoint(x: 60, y: 200))
        let found = runs(strokes)
        XCTAssertEqual(found.count, 1)
        let run = try XCTUnwrap(found.first)
        XCTAssertEqual(Set(run.strokes), Set(strokes.indices))
        XCTAssertEqual(run.angle, 0, accuracy: 0.06)
        XCTAssertEqual(run.letterHeight, 10, accuracy: 2.5)
        XCTAssertEqual(run.base(run.start), 200, accuracy: 3)
    }

    func testOnlyNewWritingIsInTheRun() throws {
        let old = MadeUpWriting(seed: 4).strokes("the plan is", at: CGPoint(x: 60, y: 300))
        let new = MadeUpWriting(seed: 5).strokes("in the note", at: CGPoint(x: 210, y: 300))
        let found = runs(old + new, new: Set(old.count..<(old.count + new.count)))
        XCTAssertEqual(found.count, 1)
        XCTAssertEqual(Set(found.flatMap(\.strokes)), Set(old.count..<(old.count + new.count)))
        XCTAssertGreaterThan(try XCTUnwrap(found.first).start, 205)
    }

    func testAShortWordAloneCountsAsLevel() throws {
        let found = runs(MadeUpWriting(seed: 6).strokes("not", at: CGPoint(x: 80, y: 400)))
        XCTAssertEqual(found.count, 1)
        XCTAssertEqual(try XCTUnwrap(found.first).angle, 0, accuracy: 0.0001)
    }

    func testTheBarOfATStaysWithItsWord() throws {
        let word = MadeUpWriting(seed: 3).strokes("then a long note", at: CGPoint(x: 80, y: 200))
        let bar = MadeUpWriting.line((60, 180), (78, 181))
        let stem = MadeUpWriting.line((69, 181), (69, 200))
        XCTAssertEqual(runs([bar, stem] + word).map { Set($0.strokes) }, [Set(0..<(word.count + 2))])
    }

    func testAnUnderlineIsLeftOut() throws {
        let word = MadeUpWriting(seed: 3).strokes("then a long note", at: CGPoint(x: 80, y: 200))
        let found = runs(word + [MadeUpWriting.line((80, 206), (104, 206)), MadeUpWriting.line((80, 208), (200, 208))])
        XCTAssertEqual(Set(found.flatMap(\.strokes)), Set(word.indices))
    }

    func testOnlyClearWordsAreTaken() throws {
        let words = ["then", "a", "long", "note"]
        let strokes = MadeUpWriting(seed: 3).strokes(words.joined(separator: " "), at: CGPoint(x: 80, y: 200))
        let run = try XCTUnwrap(runs(strokes).first)
        let width = run.end - run.start
        let read = [(0.0, 0.27), (0.35, 0.42), (0.48, 0.72), (0.76, 1.0)].enumerated().map { index, place in
            ReadWord(text: words[index], start: run.start + place.0 * width, end: run.start + place.1 * width, isClear: index != 2)
        }
        let parts = run.parts(reading: read)
        XCTAssertEqual(parts.map(\.words), [["then", "a"], ["note"]])
        XCTAssertLessThan(parts[0].run.end, parts[1].run.start)
        XCTAssertLessThan(parts[0].run.limit, run.start + 0.48 * width)
        XCTAssertLessThan(parts.reduce(0) { $0 + $1.run.strokes.count }, strokes.count)
        let vague = read.map { ReadWord(text: $0.text, start: $0.start, end: $0.end, isClear: $0.text == "a") }
        XCTAssertTrue(run.parts(reading: vague).isEmpty)
    }

    func testTidyStillLeavesAShortWordAlone() {
        let strokes = MadeUpWriting(seed: 6).strokes("on", at: CGPoint(x: 80, y: 400))
        XCTAssertTrue(HandwritingTidy.tidy(strokes).strokes.isEmpty)
    }

    func testADrawnBoxIsNotARun() {
        let box = MadeUpWriting.line((100, 300), (200, 300), (200, 360), (100, 360), (100, 300))
        XCTAssertTrue(runs([box]).isEmpty)
    }

    func testWordsFollowTheSlantOfTheLine() throws {
        let strokes = MadeUpWriting(seed: 7).strokes("then a long note", at: CGPoint(x: 100, y: 300), degrees: 20)
        let run = try XCTUnwrap(runs(strokes).first)
        let set = try XCTUnwrap(run.setting([word, word], xHeight: 500, size: 10))
        let feet = [try XCTUnwrap(set[0].first), try XCTUnwrap(set[2].first)]
        let angle = atan2(Double(feet[1].y - feet[0].y), Double(feet[1].x - feet[0].x)) * 180 / .pi
        XCTAssertEqual(angle, 20, accuracy: 4)
        XCTAssertEqual(Double(feet[0].x), 100, accuracy: 6)
        XCTAssertEqual(Double(feet[0].y), 300, accuracy: 6)
    }

    func testWordsMuchLongerOrShorterThanTheWritingAreRefused() throws {
        let run = try XCTUnwrap(runs(MadeUpWriting(seed: 3).strokes("then a long note", at: CGPoint(x: 60, y: 200))).first)
        XCTAssertNil(run.setting([PenWord(strokes: word.strokes, width: 300)], xHeight: 500, size: 10))
        XCTAssertNil(run.setting([PenWord(strokes: word.strokes, width: 40_000)], xHeight: 500, size: 10))
        XCTAssertNil(run.setting([], xHeight: 500, size: 10))
    }

    func testWordsStayOnThePage() throws {
        let strokes = MadeUpWriting(seed: 8).strokes("then a long note", at: CGPoint(x: 60, y: 200))
        let right = strokes.joined().map { Double($0.x) }.max() ?? 0
        let narrow = CGRect(x: 0, y: 0, width: right + 6, height: 792)
        let run = try XCTUnwrap(WritingRun.find(in: strokes, new: Set(strokes.indices), page: narrow).first)
        let scale = 10.0 / 500
        let wide = PenWord(strokes: [[CGPoint(x: 0, y: 0), CGPoint(x: 1, y: 0)]], width: (right - 60) * 1.2 / scale)
        XCTAssertNotNil(run.setting([wide], xHeight: 500, size: 10))
        let tooWide = PenWord(strokes: wide.strokes, width: (right - 60) * 1.6 / scale)
        XCTAssertNil(run.setting([tooWide], xHeight: 500, size: 10))
    }

    func testTheSizeStaysUntilTheWritingClearlyChanges() throws {
        let run = try XCTUnwrap(runs(MadeUpWriting(seed: 3).strokes("then a long note", at: CGPoint(x: 60, y: 200))).first)
        XCTAssertEqual(run.size(after: nil), run.letterHeight)
        XCTAssertEqual(run.size(after: 1.2 * run.letterHeight), 1.2 * run.letterHeight)
        XCTAssertEqual(run.size(after: 2 * run.letterHeight), run.letterHeight)
    }

    func testInkIsRepeatableAndStaysNearThePenWidth() {
        let path = MadeUpWriting.line((0, 0), (0, 40), (30, 10))
        let ink = PenInk.points(along: path, width: 2, seed: 9)
        XCTAssertEqual(ink, PenInk.points(along: path, width: 2, seed: 9))
        XCTAssertNotEqual(ink, PenInk.points(along: path, width: 2, seed: 10))
        XCTAssertTrue(ink.allSatisfy { $0.width > 1 && $0.width < 2.6 })
        XCTAssertGreaterThan(Set(ink.map(\.width)).count, 5)
        XCTAssertEqual(PenLineWidth.drawn(atSize: PenLineWidth.size(drawing: 1.3)), 1.3, accuracy: 0.0001)
    }

    func testLettersAreReadFromTheirNumbers() throws {
        let data = Data(#"{"unitsPerEm":1000,"xHeight":500,"glyphs":{"7":[[0,1,2,3],[4,5]]}}"#.utf8)
        let letters = try JSONDecoder().decode(PenLetters.self, from: data)
        XCTAssertEqual(letters.strokes(for: 7), [[CGPoint(x: 0, y: 1), CGPoint(x: 2, y: 3)], [CGPoint(x: 4, y: 5)]])
        XCTAssertNil(letters.strokes(for: 8))
    }
}
