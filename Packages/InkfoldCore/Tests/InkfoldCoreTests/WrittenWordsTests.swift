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

    func testTheGapsLearntSurviveStartingOver() {
        var words = WrittenWords()
        let line = MadeUpWriting(seed: 4, shake: 0.15).strokes(text, at: CGPoint(x: 80, y: 300))
        _ = places(of: line, in: &words)
        words.startOver()
        XCTAssertEqual(starts(in: places(of: line, in: &words)), 10)
    }
}
