import CoreGraphics
import XCTest
@testable import InkfoldCore

final class WordRunTests: XCTestCase {
    private let page = CGRect(x: 0, y: 0, width: 612, height: 792)
    private let phrases = ["it is on us to go", "a pig is in it", "he is at a house", "all is in the hut", "go to a hotel", "tell us of it", "see it again until the plane stops"]

    /// The strokes of each word of a line, and the first stroke of the next word.
    private func words(of phrase: String, seed: UInt64, degrees: Double, space: Double = 14) -> [[[CGPoint]]] {
        let strokes = MadeUpWriting(seed: seed, shake: 0.15, space: space).strokes(phrase, at: CGPoint(x: 80, y: 400), degrees: degrees)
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
                        if Set(run.strokes) != own || run.letterHeight < 5.5 || run.letterHeight > 13 || abs(drop) > 5 {
                            misses.append(String(format: "\(name): %d of %d, height %.1f, off by %.1f, angle %.2f", run.strokes.count, own.count, run.letterHeight, drop, run.angle))
                        }
                    }
                }
            }
        }
        XCTAssertEqual(misses, [])
    }

    /// The words of a line set one after the other, the way the app does it, with each
    /// word's ink going where its letters went.
    private func set(_ words: [[[CGPoint]]], saying texts: [String]) throws -> [SetWord] {
        var places: [SetWord] = []
        var sizes = LetterSizes()
        var before: [[CGPoint]] = []
        for (index, text) in texts.enumerated() {
            let after = index + 1 < words.count ? [words[index + 1][0]] : []
            let own = Set(before.count..<before.count + words[index].count)
            let last = Set(before.indices.suffix(index > 0 ? words[index - 1].count : 0))
            let word = [MadeUpWriting.penWord(text)]
            let run = try XCTUnwrap(WritingRun.word(own, before: last, along: places.last?.angle, in: before + words[index] + after, page: page)).fitted(to: word, saying: text, xHeight: 10)
            let size = sizes.size(for: run.letterHeight, isShort: text.count < 3, line: places.last?.size, last: nil)
            sizes.learn(run.letterHeight)
            places.append(try XCTUnwrap(run.set(word[0], xHeight: 10, size: size, after: places.last, on: places.last)).place)
            let shift = places[index].shift
            before += words[index].map { stroke in stroke.map { CGPoint(x: $0.x + shift.dx, y: $0.y + shift.dy) } }
        }
        return places
    }

    private func gaps(in places: [SetWord]) -> [Double] {
        zip(places, places.dropFirst()).map { InkMath.distance($0.end, $1.start) / $0.size }
    }

    func testALineReadsAsOneSentenceHoweverWideItsGapsAre() throws {
        var misses: [String] = []
        for (space, degrees) in [(14.0, 0.0), (26, 0), (26, -8), (22, 6)] {
            for seed in UInt64(1)...3 {
                for phrase in phrases where !phrase.contains("f") {
                    let texts = phrase.split(separator: " ").map(String.init)
                    let words = self.words(of: phrase, seed: seed, degrees: degrees, space: space)
                    let places = try set(words, saying: texts)
                    let level = InkMath.turned(CGPoint(x: 80, y: 400), by: degrees * .pi / 180).y
                    let drops = places.map { abs(Double(InkMath.turned($0.end, by: degrees * .pi / 180).y - level)) }
                    let name = "\(phrase) seed \(seed) \(degrees)° space \(space)"
                    if gaps(in: places).contains(where: { $0 < 0.55 || $0 > 1.2 }) {
                        misses.append("\(name): gaps \(gaps(in: places).map { String(format: "%.1f", $0) }) at size \(places[0].size)")
                    }
                    if Set(places.map(\.size)).count > 1 {
                        misses.append("\(name): sizes \(places.map { String(format: "%.1f", $0.size) })")
                    }
                    if drops.contains(where: { $0 > 6 }) {
                        misses.append("\(name): off by \(drops.map { String(format: "%.1f", $0) })")
                    }
                }
            }
        }
        XCTAssertEqual(misses, [])
    }

    func testAWordFarAwayAndAMarkInBetweenStayWhereTheyAre() throws {
        let words = self.words(of: "house until", seed: 2, degrees: 0, space: 110)
        let apart = try set(words, saying: ["house", "until"])
        XCTAssertEqual(apart[1].start.x, apart[1].inkStart.x, accuracy: 0.5)
        XCTAssertNil(apart[0].pull(on: apart[1]))

        let near = self.words(of: "house until", seed: 2, degrees: 0, space: 34)
        let first = try set([near[0]], saying: ["house"])[0]
        let line = MadeUpWriting.line((first.inkEnd.x + 20, 380), (first.inkEnd.x + 20, 404))
        let strokes = near[0] + near[1] + [line]
        let own = Set(near[0].count..<near[0].count + near[1].count)
        let run = try XCTUnwrap(WritingRun.word(own, before: Set(near[0].indices), in: strokes, page: page))
        let place = try XCTUnwrap(run.set(MadeUpWriting.penWord("until"), xHeight: 10, size: first.size, after: first, on: first)).place
        XCTAssertGreaterThan(place.start.x, line[0].x)

        let ink = InkSpan(near[1].flatMap { $0 })
        let ring = MadeUpWriting.arc((ink.minX + ink.maxX) / 2, (ink.minY + ink.maxY) / 2, 0.5 * (ink.maxX - ink.minX) + 8, 18, 0, 350)
        let ringed = try XCTUnwrap(WritingRun.word(own, before: Set(near[0].indices), in: near[0] + near[1] + [ring], page: page))
        let inside = ringed.kept(size: first.size, after: first, on: first)
        XCTAssertEqual(inside.start.x, inside.inkStart.x, accuracy: 0.5, "A word left the ring drawn around it")

        let marked = try XCTUnwrap(WritingRun.word(own, before: Set(near[0].indices), around: [line], in: near[0] + near[1], page: page))
        XCTAssertGreaterThan(marked.kept(size: first.size, after: first, on: first).start.x, line[0].x, "It slid over a highlight")

        let highlight = MadeUpWriting.line((ink.minX + 4, 394), (ink.maxX + 3, 394))
        let lit = try XCTUnwrap(WritingRun.word(own, before: Set(near[0].indices), around: [highlight], in: near[0] + near[1], page: page))
        let under = lit.kept(size: first.size, after: first, on: first)
        XCTAssertEqual(under.start.x, under.inkStart.x, accuracy: 0.5, "A word left its highlight")
    }

    func testAWordStaysWhenThereIsPrintInTheGap() throws {
        let words = [[MadeUpWriting(seed: 2, shake: 0.15).strokes("see", at: CGPoint(x: 60, y: 60))],
                     [MadeUpWriting(seed: 3, shake: 0.15).strokes("again", at: CGPoint(x: 140, y: 60))]].map { $0[0] }
        let strokes = words[0] + words[1]
        let first = try set([words[0]], saying: ["see"])[0]
        let middle = Double(first.inkEnd.x + words[1][0][0].x) / 2
        let next = { (page: MadeUpPage) throws -> SetWord in
            let own = Set(words[0].count..<strokes.count)
            let run = try XCTUnwrap(WritingRun.word(own, before: Set(words[0].indices), in: strokes, page: self.page, printed: page.printed))
            return run.kept(size: first.size, after: first, on: first)
        }
        var paper = MadeUpPage()
        paper.rule(every: 20)
        let closed = try next(paper)
        XCTAssertLessThan(closed.shift.dx, -5)
        let apart = closed.moved(by: CGVector(dx: -closed.shift.dx, dy: -closed.shift.dy))
        XCTAssertNotNil(first.pull(on: apart, printed: paper.printed))

        var form = paper
        form.border(at: middle)
        XCTAssertEqual(try next(form).shift.dx, 0, accuracy: 0.5)
        XCTAssertNil(first.pull(on: apart, printed: form.printed))
        var label = paper
        label.label(at: middle - 8)
        XCTAssertEqual(try next(label).shift.dx, 0, accuracy: 0.5)
        XCTAssertNil(first.pull(on: apart, printed: label.printed))
    }

    func testAWordDoesNotShiftUpOntoPrintOrInk() throws {
        let words = [MadeUpWriting(seed: 2, shake: 0.15).strokes("see", at: CGPoint(x: 60, y: 60)),
                     MadeUpWriting(seed: 3, shake: 0.15).strokes("nose", at: CGPoint(x: 112, y: 68))]
        let strokes = words[0] + words[1]
        let first = try set([words[0]], saying: ["see"])[0]
        let ink = InkSpan(words[1].flatMap { $0 })
        let middle = (ink.minX + ink.maxX) / 2
        let place = { (page: MadeUpPage, marks: [[CGPoint]]) throws -> SetWord in
            let own = Set(words[0].count..<strokes.count)
            let run = try XCTUnwrap(WritingRun.word(own, before: Set(words[0].indices), around: marks, in: strokes, page: self.page, printed: page.printed))
            return run.kept(size: first.size, after: first, on: first)
        }
        let rise = { (word: SetWord) in Double(word.inkStart.y - word.start.y) }
        XCTAssertEqual(rise(try place(MadeUpPage(), [])), 6, accuracy: 2.5, "It joins the line when nothing is there")
        var form = MadeUpPage()
        form.label(at: middle - 8)
        XCTAssertEqual(rise(try place(form, [])), 0, accuracy: 0.5, "It moved up onto print")
        let above = 66 - 0.9 * first.size
        let line = MadeUpWriting.line((middle - 6, above), (middle + 6, above))
        XCTAssertEqual(rise(try place(MadeUpPage(), [line])), 0, accuracy: 0.5, "It moved up onto ink")
    }

    func testAWiderFontDoesNotGrowOverPrint() throws {
        let strokes = MadeUpWriting(seed: 3, shake: 0.15).strokes("again", at: CGPoint(x: 100, y: 60))
        let ink = InkSpan(strokes.flatMap { $0 })
        let word = MadeUpWriting.penWord("again")
        let size = 1.35 * (ink.maxX - ink.minX) / word.width * 10
        let end = { (page: MadeUpPage) throws -> Double in
            let run = try XCTUnwrap(WritingRun.word(Set(strokes.indices), in: strokes, page: self.page, printed: page.printed))
            return Double(try XCTUnwrap(run.set(word, xHeight: 10, size: size, after: nil, on: nil)).place.end.x)
        }
        XCTAssertGreaterThan(try end(MadeUpPage()), ink.maxX + 5)
        var form = MadeUpPage()
        form.border(at: ink.maxX + 3)
        XCTAssertLessThan(try end(form), ink.maxX + 1)
    }

    func testAWordPushedRightKeepsOffPrintAndInk() throws {
        let pushed = try pushedWord()
        let place = { (page: MadeUpPage, marks: [[CGPoint]]) throws -> SetWord in
            try pushed.run(page, marks).kept(size: pushed.first.size, after: pushed.first, on: pushed.first)
        }
        XCTAssertGreaterThan(try place(MadeUpPage(), []).shift.dx, 2, "It makes room when nothing is there")
        for distance in [0.5, 2] {
            var form = MadeUpPage()
            form.border(at: pushed.end + distance)
            XCTAssertEqual(try place(form, []).shift.dx, 0, accuracy: 0.1, "It was pushed over print \(distance) away")
        }
        for distance in [-0.5, 2] {
            let line = MadeUpWriting.line((pushed.end + distance, 50), (pushed.end + distance, 62))
            XCTAssertEqual(try place(MadeUpPage(), [line]).shift.dx, 0, accuracy: 0.1, "It was pushed over ink \(distance) away")
        }
    }

    func testAFontWordPushedRightKeepsOffPrintAndInk() throws {
        let pushed = try pushedWord()
        let place = { (page: MadeUpPage, marks: [[CGPoint]]) throws -> SetWord? in
            try pushed.run(page, marks).set(MadeUpWriting.penWord("again"), xHeight: 10, size: 1.25 * pushed.first.size, after: pushed.first, on: pushed.first)?.place
        }
        let free = try XCTUnwrap(try place(MadeUpPage(), []))
        XCTAssertGreaterThan(free.start.x, free.inkStart.x + 2)
        let stop = pushed.end + 1
        XCTAssertGreaterThan(Double(free.end.x), stop + 1)
        var form = MadeUpPage()
        form.border(at: stop)
        XCTAssertLessThan(Double(try place(form, [])?.end.x ?? 0), stop + 0.5, "It was pushed over print")
        let line = MadeUpWriting.line((stop, 50), (stop, 62))
        XCTAssertLessThan(Double(try place(MadeUpPage(), [line])?.end.x ?? 0), stop + 0.5, "It was pushed over ink")
    }

    /// A word written so close after another that the font makes the first one reach it.
    private func pushedWord() throws -> (first: SetWord, end: Double, run: (MadeUpPage, [[CGPoint]]) throws -> WritingRun) {
        let words = [MadeUpWriting(seed: 2, shake: 0.15).strokes("see", at: CGPoint(x: 60, y: 60)),
                     MadeUpWriting(seed: 3, shake: 0.15).strokes("again", at: CGPoint(x: 112, y: 60))]
        let ink = InkSpan(words[1].flatMap { $0 })
        let near = try set([words[0]], saying: ["see"])[0]
        let first = near.moved(by: CGVector(dx: ink.minX - 0.2 * near.size - Double(near.end.x), dy: 0))
        let strokes = words[0] + words[1]
        let own = Set(words[0].count..<strokes.count)
        return (first, ink.maxX, { page, marks in
            try XCTUnwrap(WritingRun.word(own, before: Set(words[0].indices), around: marks, in: strokes, page: self.page, printed: page.printed))
        })
    }

    func testAWordAfterOneWithATailStaysOnTheLine() throws {
        for (one, two) in [("pig", "house"), ("again", "house"), ("pig", "again"), ("is", "house")] {
            for drop in [0.0, 3] {
                let first = MadeUpWriting(seed: 2, shake: 0.15).strokes(one, at: CGPoint(x: 80, y: 400))
                let end = InkSpan(first.flatMap { $0 }).maxX
                let second = MadeUpWriting(seed: 3, shake: 0.15).strokes(two, at: CGPoint(x: end + 20, y: 400 + drop))
                let name = "\(one) \(two) \(drop)"
                let kept = try XCTUnwrap(WritingRun.word(Set(first.indices), in: first + [second[0]], page: page)).kept(size: 9, after: nil, on: nil)
                let own = Set(first.count..<first.count + second.count)
                let word = [MadeUpWriting.penWord(two)]
                let run = try XCTUnwrap(WritingRun.word(own, before: Set(first.indices), along: kept.angle, in: first + second, page: page))
                    .fitted(to: word, saying: two, xHeight: 10)
                let place = try XCTUnwrap(run.set(word[0], xHeight: 10, size: 9, after: kept, on: kept), name).place
                XCTAssertEqual(place.start.y, 400, accuracy: 4.5, name)
                XCTAssertEqual(place.end.y, 400, accuracy: 4.5, name)
                XCTAssertLessThan(InkMath.distance(kept.end, place.start) - abs(kept.end.y - place.start.y), 1.2 * 9, name)
            }
        }
    }

    func testAWordKeepsOffTheEndOfAnUnderline() throws {
        let words = self.words(of: "house until", seed: 2, degrees: 0, space: 30)
        let first = try set([words[0]], saying: ["house"])[0]
        let end = Double(first.end.x) + 9
        let own = Set(words[0].count..<words[0].count + words[1].count)
        let place = { (line: [CGPoint]) throws -> SetWord in
            let run = try XCTUnwrap(WritingRun.word(own, before: Set(words[0].indices), in: words[0] + words[1] + [line], page: self.page))
            return run.kept(size: first.size, after: first, on: first)
        }
        let underline = MadeUpWriting.line((90, 402), (end, 402))
        XCTAssertGreaterThan(try place(underline).start.x, CGFloat(end))
        let ruled = MadeUpWriting.line((60, 402), (400, 402))
        XCTAssertLessThan(try place(ruled).start.x, CGFloat(end), "A line under both words kept them apart")

        let far = try place(ruled).moved(by: CGVector(dx: 20, dy: 0))
        let pull = try XCTUnwrap(first.pull(on: far, around: [underline]))
        XCTAssertGreaterThan(far.moved(by: pull).start.x, CGFloat(end))
    }

    func testALateWordPullsTheNextOneBackToIt() throws {
        let words = self.words(of: "see it again", seed: 3, degrees: 0, space: 30)
        let places = try set(words, saying: ["see", "it", "again"])
        let far = places[2].moved(by: CGVector(dx: 25, dy: 0))
        let pull = try XCTUnwrap(places[1].pull(on: far))
        XCTAssertEqual(InkMath.distance(places[1].end, far.moved(by: pull).start), InkMath.distance(places[1].end, places[2].start), accuracy: 0.5)
        XCTAssertLessThan(places[2].shift.dx, -10)
        XCTAssertNil(places[1].pull(on: places[2].moved(by: CGVector(dx: -9, dy: 0))), "It was pushed to the right")

        let middle = (places[1].end.x + far.start.x) / 2
        let arrow = MadeUpWriting.line((middle, 385), (middle, 402))
        let stopped = try XCTUnwrap(places[1].pull(on: far, around: [arrow]))
        XCTAssertGreaterThan(far.moved(by: stopped).start.x, middle)
        XCTAssertLessThan(stopped.dx, 0)
        let ring = MadeUpWriting.arc((far.start.x + far.end.x) / 2, 394, 30, 14, 0, 350)
        XCTAssertNil(places[1].pull(on: far, around: [ring]), "A word left the ring drawn around it")
        let below = MadeUpWriting.line((middle, 430), (middle, 445))
        XCTAssertEqual(places[1].pull(on: far, around: [below]), pull)
    }

    func testSizesSettleOnWhatIsUsual() {
        var sizes = LetterSizes()
        XCTAssertEqual(sizes.size(for: 12, isShort: false, line: nil, last: nil), 12)
        [10.0, 11, 10, 14].forEach { sizes.learn($0) }
        XCTAssertEqual(sizes.size(for: 13, isShort: false, line: nil, last: nil), 11)
        XCTAssertEqual(sizes.size(for: 13, isShort: false, line: 9.5, last: nil), 9.5)
        XCTAssertEqual(sizes.size(for: 13, isShort: false, line: nil, last: 10.8), 10.8)
        XCTAssertEqual(sizes.size(for: 24, isShort: false, line: 10, last: nil), 24)
        XCTAssertEqual(sizes.size(for: 24, isShort: true, line: 10, last: nil), 10)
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
        XCTAssertLessThan(fitted.letterHeight, 8)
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
        XCTAssertEqual(fitted.letterHeight, 9.5, accuracy: 2.5)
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
