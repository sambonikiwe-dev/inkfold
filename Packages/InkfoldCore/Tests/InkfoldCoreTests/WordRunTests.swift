import CoreGraphics
import XCTest
@testable import InkfoldCore

final class WordRunTests: XCTestCase {
    private let page = CGRect(x: 0, y: 0, width: 612, height: 792)
    private let phrases = ["it is on us to go", "a pig is in it", "he is at a house", "all is in the hut", "go to a hotel", "tell us of it", "see it again until the plane stops"]

    /// The strokes of each word of a line, and the first stroke of the next word.
    private func words(of phrase: String, seed: UInt64, degrees: Double) -> [[[CGPoint]]] {
        let strokes = MadeUpWriting(seed: seed, shake: 0.15).strokes(phrase, at: CGPoint(x: 80, y: 400), degrees: degrees)
        var rest = strokes[...]
        return phrase.split(separator: " ").map { part in
            let count = MadeUpWriting().strokes(String(part), at: .zero).count
            defer { rest = rest.dropFirst(count) }
            return Array(rest.prefix(count))
        }
    }

    func testEveryWordIsFoundWholeAtItsOwnSizeAndHeight() throws {
        var misses: [String] = []
        for degrees in [0.0, -8, 6] {
            for seed in UInt64(1)...6 {
                for phrase in phrases {
                    let texts = phrase.split(separator: " ").map(String.init)
                    let words = self.words(of: phrase, seed: seed, degrees: degrees)
                    for index in words.indices {
                        let before = words[..<index].flatMap { $0 }
                        let after = index + 1 < words.count ? [words[index + 1][0]] : []
                        let own = Set(before.count..<before.count + words[index].count)
                        let name = "\(phrase)[\(texts[index])] seed \(seed) \(degrees)°"
                        guard let found = WritingRun.word(own, in: before + words[index] + after, page: page) else {
                            misses.append("\(name): nothing")
                            continue
                        }
                        let run = found.fitted(to: [MadeUpWriting.penWord(texts[index])], saying: texts[index], xHeight: 10)
                        let middle = CGPoint(x: (run.start + run.end) / 2, y: run.base((run.start + run.end) / 2))
                        let place = InkMath.turned(InkMath.turned(middle, by: -run.angle), by: degrees * .pi / 180)
                        let level = InkMath.turned(CGPoint(x: 80, y: 400), by: degrees * .pi / 180)
                        let drop = Double(place.y - level.y)
                        if Set(run.strokes) != own || run.letterHeight < 6.5 || run.letterHeight > 13 || abs(drop) > 5 {
                            misses.append(String(format: "\(name): %d of %d, height %.1f, off by %.1f, angle %.2f", run.strokes.count, own.count, run.letterHeight, drop, run.angle))
                        }
                    }
                }
            }
        }
        XCTAssertEqual(misses, [])
    }

    func testAWordShowsWhetherItsInkIsWideEnough() throws {
        let letterWidth = MadeUpWriting.penWord("houseuntilhouse").width / 10 / 15
        for seed in UInt64(1)...6 {
            let word = MadeUpWriting(seed: seed, shake: 0.15).strokes("house", at: CGPoint(x: 80, y: 400))
            let run = try XCTUnwrap(WritingRun.word(Set(word.indices), in: word, page: page))
            let stretch = { (text: String) in run.stretch(to: [MadeUpWriting.penWord(text)], saying: text, xHeight: 10, letterWidth: letterWidth) }
            XCTAssertEqual(try XCTUnwrap(stretch("house")), 0, accuracy: 0.25)
            XCTAssertGreaterThan(try XCTUnwrap(stretch("houseuntilhouse")), 0.7)
            XCTAssertLessThan(try XCTUnwrap(stretch("til")), -0.5)
            XCTAssertNil(stretch("it"))
        }
    }

    func testANarrowHandIsLearnt() {
        var hand = HandWidth()
        XCTAssertTrue(hand.fits(0.4))
        XCTAssertFalse(hand.fits(0.8))
        [0.5, 0.4, 0.6, -0.4, 0.5].forEach { hand.learn($0) }
        XCTAssertTrue(hand.fits(0.8))
        XCTAssertFalse(hand.fits(-0.2))
    }

    func testAWordTooWideForItsInkComesOutSmaller() throws {
        let word = MadeUpWriting().strokes("house", at: CGPoint(x: 80, y: 400)).map { stroke in
            stroke.map { CGPoint(x: 80 + 0.5 * ($0.x - 80), y: $0.y) }
        }
        let run = try XCTUnwrap(WritingRun.word(Set(word.indices), in: word, page: page))
        let fitted = run.fitted(to: [MadeUpWriting.penWord("house")], saying: "house", xHeight: 10)
        XCTAssertLessThan(fitted.letterHeight, 7)
        XCTAssertEqual(fitted.base(90), 400, accuracy: 2.5)
    }

    func testALongFBelongsToItsWord() throws {
        let letters = MadeUpWriting().strokes("o", at: CGPoint(x: 80, y: 400))
        let stem = MadeUpWriting.line((112, 383), (108, 381), (102, 386), (96, 404), (92, 408.4))
        let word = letters + [stem, MadeUpWriting.line((93, 391), (103, 391))]
        let run = try XCTUnwrap(WritingRun.word(Set(word.indices), in: word, page: page))
        XCTAssertEqual(Set(run.strokes), Set(word.indices))

        let level = PenWord(strokes: MadeUpWriting.penWord("o").strokes + [MadeUpWriting.line((14, 0), (14, 20))], width: 20)
        let fitted = run.fitted(to: [level], saying: "of", xHeight: 10)
        XCTAssertEqual(fitted.letterHeight, 9.5, accuracy: 1)
        XCTAssertEqual(fitted.base(90), 400, accuracy: 1.5)
    }

    func testAnUnderlineAndAStrikeAreLeftOut() throws {
        let word = MadeUpWriting().strokes("it", at: CGPoint(x: 80, y: 400))
        let rules = [MadeUpWriting.line((78, 404), (100, 404)), MadeUpWriting.line((70, 393), (110, 392))]
        let run = try XCTUnwrap(WritingRun.word([0, 1, 2, 3, 4, 5], in: word + rules, page: page))
        XCTAssertEqual(Set(run.strokes), Set(word.indices))
    }

    func testAWordEndsBeforeTheNextOne() throws {
        let words = self.words(of: "on us", seed: 2, degrees: 0)
        let run = try XCTUnwrap(WritingRun.word(Set(words[0].indices), in: words[0] + words[1], page: page))
        XCTAssertLessThan(run.limit, InkSpan(words[1][0].map { InkMath.turned($0, by: run.angle) }).minX)
        XCTAssertGreaterThan(run.limit, run.end)
    }
}
