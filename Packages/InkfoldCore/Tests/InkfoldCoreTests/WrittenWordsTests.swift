import CoreGraphics
import XCTest
@testable import InkfoldCore

final class WrittenWordsTests: XCTestCase {
    private let text = "the planet is going up again until it stops ahead"

    private func places(of strokes: [[CGPoint]], in words: inout WrittenWords) -> [WrittenWords.Place] {
        strokes.map { words.add($0) }
    }

    private func starts(in places: [WrittenWords.Place]) -> Int {
        places.filter { if case .startsWord = $0 { return true } else { return false } }.count
    }

    func testGapsBetweenWordsAreToldFromGapsBetweenLetters() {
        for degrees in [0.0, 10, -30] {
            for seed in [UInt64(4), 5, 6] {
                var words = WrittenWords()
                let line = MadeUpWriting(seed: seed, shake: 0.15).strokes(text, at: CGPoint(x: 80, y: 300), degrees: degrees)
                XCTAssertEqual(starts(in: places(of: line, in: &words)), 10, "\(degrees) degrees, seed \(seed)")
            }
        }
    }

    func testAWordOnTheNextLineIsNewAndDoesNotContinueTheLine() {
        var words = WrittenWords()
        _ = places(of: MadeUpWriting().strokes("using the pen again", at: CGPoint(x: 80, y: 300)), in: &words)
        let next = MadeUpWriting().strokes("then", at: CGPoint(x: 80, y: 335))
        XCTAssertEqual(words.add(next[0]), .startsWord(continuesLine: false))
        XCTAssertEqual(words.add(next[1]), .joinsLast)
    }

    func testADotWrittenLateGoesToItsWord() throws {
        var words = WrittenWords()
        var strokes = MadeUpWriting().strokes("using the", at: CGPoint(x: 80, y: 300))
        let dot = try XCTUnwrap(strokes.firstIndex { InkSpan($0).width < 2 && InkSpan($0).height < 2 })
        strokes.append(strokes.remove(at: dot))
        let found = places(of: strokes, in: &words)
        XCTAssertEqual(starts(in: found), 2)
        XCTAssertEqual(found.last, .marks(0))
    }

    func testAStrokeCanBeGivenAWordOfItsOwn() {
        var words = WrittenWords()
        let strokes = MadeUpWriting().strokes("on", at: CGPoint(x: 80, y: 300))
        XCTAssertEqual(places(of: strokes, in: &words), [.startsWord(continuesLine: false), .joinsLast])
        words.startWordWithLastStroke()
        let dot = [CGPoint(x: 80, y: 287), CGPoint(x: 80.3, y: 287.3)]
        XCTAssertEqual(words.add(dot), .marks(0))
    }

    func testThePenGoesByWhatTheLastWordLooksLikeNow() {
        let hand = MadeUpWriting(space: 26)
        let line = hand.strokes("up us at", at: CGPoint(x: 80, y: 300))
        let first = Array(line.prefix(hand.strokes("up", at: .zero).count + hand.strokes("us", at: .zero).count))
        let shown = Array(first.suffix(2)).map { stroke in stroke.map { CGPoint(x: $0.x - 20, y: $0.y) } }
        let end = InkSpan(shown.flatMap { $0 }).maxX

        var beside = WrittenWords()
        XCTAssertEqual(starts(in: places(of: first, in: &beside)), 2)
        beside.show(1, as: shown)
        let next = hand.strokes("at", at: CGPoint(x: end + 13, y: 300))
        XCTAssertEqual(places(of: next, in: &beside).first, .startsWord(continuesLine: true))

        var further = WrittenWords()
        _ = places(of: first, in: &further)
        further.show(1, as: shown.map { stroke in stroke.map { CGPoint(x: $0.x - 25, y: $0.y) } })
        XCTAssertEqual(places(of: Array(line.dropFirst(first.count)), in: &further).first, .startsWord(continuesLine: true))
    }

    func testAnotherColumnIsNoPartOfTheSentence() {
        for (space, apart) in [(14.0, 40.0), (20, 40), (26, 52)] {
            for seed in [UInt64(4), 5, 6] {
                var words = WrittenWords()
                let hand = MadeUpWriting(seed: seed, shake: 0.15, space: space)
                let line = hand.strokes("the planet is going up", at: CGPoint(x: 80, y: 300))
                let found = places(of: line, in: &words).filter { if case .startsWord = $0 { return true } else { return false } }
                XCTAssertEqual(found.dropFirst(), ArraySlice(repeating: .startsWord(continuesLine: true), count: 4), "space \(space) seed \(seed)")
                let end = InkSpan(line.flatMap { $0 }).maxX
                let note = hand.strokes("note", at: CGPoint(x: end + apart, y: 300))
                XCTAssertEqual(words.add(note[0]), .startsWord(continuesLine: false), "space \(space) seed \(seed)")
            }
        }
    }

    func testTheGapsLearntSurviveStartingOver() {
        var words = WrittenWords()
        let line = MadeUpWriting(seed: 4, shake: 0.15).strokes(text, at: CGPoint(x: 80, y: 300))
        _ = places(of: line, in: &words)
        words.startOver()
        XCTAssertEqual(starts(in: places(of: line, in: &words)), 10)
    }
}
