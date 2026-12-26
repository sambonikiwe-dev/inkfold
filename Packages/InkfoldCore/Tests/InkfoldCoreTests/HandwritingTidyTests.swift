import CoreGraphics
import XCTest
@testable import InkfoldCore

final class HandwritingTidyTests: XCTestCase {
    private let sentence = "the lion is on a tall hill"

    /// Difference between two directions in degrees, from 0 to 180.
    private func turn(_ radians: Double, from degrees: Double) -> Double {
        abs((radians * 180 / .pi - degrees).remainder(dividingBy: 360))
    }

    /// How unevenly the strokes sit, measured across the writing.
    private func unevenness(of strokes: [[CGPoint]], degrees: Double) -> Double {
        var feet: [Double] = []
        for stroke in strokes {
            let heights = stroke.map { Double(InkMath.turned($0, by: degrees * .pi / 180).y) }
            if let low = heights.max(), let high = heights.min(), low - high > 6 {
                feet.append(low)
            }
        }
        let average = InkMath.mean(feet)
        return InkMath.mean(feet.map { ($0 - average) * ($0 - average) }).squareRoot()
    }

    private func applied(_ result: HandwritingTidy.Result, to strokes: [[CGPoint]]) -> [[CGPoint]] {
        strokes.enumerated().map { result.strokes[$0.offset] ?? $0.element }
    }

    func testWritingStaysAtTheAngleItWasWritten() {
        for degrees in [0.0, 12, -35, 60, 85, 135, 180, -110] {
            let strokes = MadeUpWriting().strokes(sentence, at: CGPoint(x: 300, y: 300), degrees: degrees)
            let result = HandwritingTidy.tidy(strokes)
            XCTAssertEqual(result.lineAngles.count, 1, "at \(degrees) degrees")
            XCTAssertEqual(result.strokes.count, strokes.count, "at \(degrees) degrees")
            XCTAssertLessThan(turn(result.lineAngles.first ?? 9, from: degrees), 2, "at \(degrees) degrees")
            let again = HandwritingTidy.tidy(applied(result, to: strokes))
            XCTAssertLessThan(turn(again.lineAngles.first ?? 9, from: degrees), 2, "after tidying at \(degrees) degrees")
        }
    }

    func testLettersSitMoreEvenlyAtEveryAngle() {
        let seeds: [UInt64] = [1, 2, 3]
        for degrees in [0.0, -30, 75, 180] {
            for seed in seeds {
                let strokes = MadeUpWriting(seed: seed).strokes(sentence, at: CGPoint(x: 300, y: 300), degrees: degrees)
                let tidied = applied(HandwritingTidy.tidy(strokes), to: strokes)
                let before = unevenness(of: strokes, degrees: degrees)
                let after = unevenness(of: tidied, degrees: degrees)
                XCTAssertLessThan(after, before * 0.6, "seed \(seed) at \(degrees) degrees")
            }
        }
    }

    func testEveryStrokeKeepsItsPointsAndStaysClose() {
        let strokes = MadeUpWriting(shake: 0.2).strokes(sentence, at: CGPoint(x: 100, y: 100), degrees: 20)
        let result = HandwritingTidy.tidy(strokes)
        XCTAssertEqual(result.strokes.count, strokes.count)
        for (index, moved) in result.strokes {
            let size = InkSpan(strokes[index])
            let newSize = InkSpan(moved)
            XCTAssertEqual(moved.count, strokes[index].count)
            XCTAssertEqual(newSize.width, size.width, accuracy: 0.35 * size.width + 1)
            XCTAssertEqual(newSize.height, size.height, accuracy: 0.35 * size.height + 1)
            XCTAssertLessThan(InkMath.distance(moved[0], strokes[index][0]), 12)
        }
    }

    func testSeveralLinesAtDifferentAnglesAreTidiedSeparately() {
        let steep = MadeUpWriting(seed: 2).strokes("a tall pine in the sun", at: CGPoint(x: 420, y: 40), degrees: 80)
        let first = MadeUpWriting(seed: 3).strokes("nine ants on the path", at: CGPoint(x: 40, y: 200))
        let second = MadeUpWriting(seed: 4).strokes("the lion is not late", at: CGPoint(x: 40, y: 240))
        let upsideDown = MadeUpWriting(seed: 5).strokes("up on the high hill", at: CGPoint(x: 330, y: 420), degrees: 180)
        let all = steep + first + second + upsideDown
        let result = HandwritingTidy.tidy(all)
        XCTAssertEqual(result.lineAngles.count, 4)
        XCTAssertEqual(result.strokes.count, all.count)
        for degrees in [80.0, 0, 180] {
            XCTAssertTrue(result.lineAngles.contains { turn($0, from: degrees) < 3 }, "no line at \(degrees) degrees in \(result.lineAngles)")
        }
    }

    func testDrawingsAroundWritingStayExactlyAsDrawn() {
        let writing = MadeUpWriting(seed: 3).strokes("nine ants on the path", at: CGPoint(x: 40, y: 200))
        let drawings = [
            MadeUpWriting.line((38, 207), (255, 209)),
            MadeUpWriting.line((20, 170), (290, 168), (292, 222), (21, 224), (20, 170)),
            MadeUpWriting.line((292, 195), (340, 150)),
            MadeUpWriting.line((330, 149), (340, 150), (336, 160)),
            MadeUpWriting.arc(420, 100, 34, 34, 0, 360)
        ]
        let result = HandwritingTidy.tidy(writing + drawings)
        XCTAssertEqual(result.lineAngles.count, 1)
        XCTAssertEqual(result.strokes.count, writing.count)
        for index in drawings.indices {
            XCTAssertNil(result.strokes[writing.count + index], "drawing \(index) moved")
        }
    }

    private func assertLeftAlone(_ strokes: [[CGPoint]], _ name: String, line: UInt = #line) {
        for degrees in [0.0, 25] {
            let turned = strokes.map { MadeUpWriting.place($0, at: CGPoint(x: 200, y: 200), degrees: degrees) }
            XCTAssertTrue(HandwritingTidy.tidy(turned).strokes.isEmpty, "\(name) at \(degrees) degrees", line: line)
        }
    }

    func testDrawingsOnTheirOwnAreLeftAlone() {
        assertLeftAlone([MadeUpWriting.line((0, 0), (80, 0), (80, 50), (0, 50), (0, 0))], "box")
        assertLeftAlone([MadeUpWriting.line((0, 0), (90, 20)), MadeUpWriting.line((80, 10), (90, 20), (78, 24))], "arrow")
        assertLeftAlone([
            MadeUpWriting.arc(0, 0, 40, 40, 0, 360), MadeUpWriting.arc(-14, -12, 4, 4, 0, 360),
            MadeUpWriting.arc(14, -12, 4, 4, 0, 360), MadeUpWriting.arc(0, 5, 20, 18, 20, 160)
        ], "face")
        assertLeftAlone([(0..<80).map { CGPoint(x: Double($0) * 2, y: -10 * sin(Double($0) / 4)) }], "wave")
        var hatching: [[CGPoint]] = []
        var dashes: [[CGPoint]] = []
        for place in 0..<12 {
            let x = Double(place)
            hatching.append(MadeUpWriting.line((x * 8, 0), (x * 8 + 10, -25)))
            dashes.append(MadeUpWriting.line((x * 14, 0), (x * 14 + 8, 0)))
        }
        assertLeftAlone(hatching, "hatching")
        assertLeftAlone(dashes, "dashes")
        var boxes: [[CGPoint]] = []
        for place in 0..<7 {
            let x = Double(place) * 20
            boxes.append(MadeUpWriting.line((x, 0), (x + 12, 0), (x + 12, 12), (x, 12), (x, 0)))
        }
        assertLeftAlone(boxes, "row of boxes")
    }

    func testAnArrowBetweenTwoPhrasesDoesNotMove() {
        let left = MadeUpWriting(seed: 6).strokes("late tests", at: CGPoint(x: 40, y: 100))
        let start = InkSpan(left.flatMap { $0 }).maxX + 14
        let arrow = [
            MadeUpWriting.line((start, 95), (start + 24, 95)),
            MadeUpWriting.line((start + 19, 92), (start + 24, 95), (start + 19, 98))
        ]
        let right = MadeUpWriting(seed: 7).strokes("less sleep", at: CGPoint(x: start + 40, y: 100))
        let result = HandwritingTidy.tidy(left + arrow + right)
        XCTAssertEqual(result.lineAngles.count, 1)
        XCTAssertNil(result.strokes[left.count])
        XCTAssertNil(result.strokes[left.count + 1])
        XCTAssertEqual(result.strokes.count, left.count + right.count)
    }

    func testAShortWordAloneIsLeftAlone() {
        XCTAssertTrue(HandwritingTidy.tidy(MadeUpWriting().strokes("on", at: CGPoint(x: 50, y: 50))).strokes.isEmpty)
        XCTAssertTrue(HandwritingTidy.tidy([]).strokes.isEmpty)
        XCTAssertTrue(HandwritingTidy.tidy([[CGPoint(x: 5, y: 5)], []]).strokes.isEmpty)
    }

    func testAShortLineTakesTheAngleOfTheLineAboveIt() {
        let start = CGPoint(x: 60, y: 60)
        let long = MadeUpWriting(seed: 8).strokes(sentence, at: start, degrees: 20)
        let below = MadeUpWriting.place([CGPoint(x: 0, y: 40)], at: start, degrees: 20)[0]
        let short = MadeUpWriting(seed: 9).strokes("again", at: below, degrees: 20)
        let result = HandwritingTidy.tidy(long + short)
        XCTAssertEqual(result.lineAngles.count, 2)
        XCTAssertTrue(result.lineAngles.allSatisfy { turn($0, from: 20) < 2 }, "\(result.lineAngles)")
    }

    func testOnlyMovingStrokesChangeWhenALineIsCarriedOn() {
        for degrees in [0.0, -30, 80] {
            let strokes = MadeUpWriting(seed: 2).strokes(sentence, at: CGPoint(x: 300, y: 300), degrees: degrees)
            let half = strokes.count / 2
            let start = Array(strokes[..<half])
            let tidied = applied(HandwritingTidy.tidy(start, moving: Set(0..<half)), to: start)
            let rest = Set(half..<strokes.count)
            let result = HandwritingTidy.tidy(tidied + strokes[half...], moving: rest)
            XCTAssertTrue(Set(result.strokes.keys).isSubset(of: rest), "at \(degrees) degrees")
            XCTAssertGreaterThan(result.strokes.count, rest.count - 4, "at \(degrees) degrees")
            let whole = applied(result, to: tidied + strokes[half...])
            XCTAssertLessThan(unevenness(of: whole, degrees: degrees), 0.7 * unevenness(of: strokes, degrees: degrees), "at \(degrees) degrees")
        }
    }

    func testNothingChangesWhenNoStrokeMayMove() {
        let strokes = MadeUpWriting().strokes(sentence, at: CGPoint(x: 100, y: 100))
        let result = HandwritingTidy.tidy(strokes, moving: [])
        XCTAssertTrue(result.strokes.isEmpty)
        XCTAssertTrue(result.lineAngles.isEmpty)
    }

    /// Unoptimised test builds are many times slower than the released app, so
    /// this only guards against the work growing out of hand.
    func testAFullPageOfWritingIsTidiedInGoodTime() {
        var page: [[CGPoint]] = []
        for line in 0..<20 {
            let start = CGPoint(x: 40, y: 40 + Double(line) * 36)
            page += MadeUpWriting(seed: UInt64(line + 1)).strokes("the lion is on a tall hill in the hot sun", at: start)
        }
        let started = Date()
        let result = HandwritingTidy.tidy(page)
        let seconds = Date().timeIntervalSince(started)
        print("Tidied \(page.count) strokes on a full page in \(seconds) seconds")
        XCTAssertEqual(result.lineAngles.count, 20)
        XCTAssertGreaterThan(result.strokes.count, page.count * 95 / 100)
        XCTAssertLessThan(seconds, 15)
    }

    func testDotsStayWithTheirLetters() {
        let strokes = MadeUpWriting(seed: 4).strokes("it is still in it", at: CGPoint(x: 40, y: 80), degrees: -25)
        let result = HandwritingTidy.tidy(strokes)
        XCTAssertEqual(result.strokes.count, strokes.count)
        let tidied = applied(result, to: strokes)
        var dots = 0
        for index in strokes.indices.dropFirst() where InkMath.length(of: strokes[index]) < 1 {
            let before = InkMath.distance(strokes[index][0], strokes[index - 1][0])
            let after = InkMath.distance(tidied[index][0], tidied[index - 1][0])
            XCTAssertEqual(after, before, accuracy: 1)
            dots += 1
        }
        XCTAssertEqual(dots, 5)
    }

    func testJoinedLettersStayJoined() {
        let left = MadeUpWriting.arc(4, -5, 4, 5, -90, -450) + MadeUpWriting.line((4, -10), (12, -8))
        let stem = MadeUpWriting.line((12, -8), (12, 0), (12, -7))
        let right = stem + MadeUpWriting.arc(15.5, -6.5, 3.5, 3.5, 180, 360) + MadeUpWriting.line((19, -6), (19, 0))
        let word = [left, right].map { MadeUpWriting.place($0, at: CGPoint(x: 40, y: 80), degrees: 0) }
        let rest = MadeUpWriting(seed: 5).strokes("a tall hill", at: CGPoint(x: 78, y: 80))
        let result = HandwritingTidy.tidy(word + rest)
        guard let end = result.strokes[0]?.last, let start = result.strokes[1]?.first else {
            return XCTFail("The joined word wasn't tidied")
        }
        XCTAssertLessThan(InkMath.distance(end, start), 0.3)
    }

    func testSmoothingTakesOutShakeAndKeepsTheEnds() {
        var shaky: [CGPoint] = []
        for step in 0...120 {
            let x = Double(step) * 0.5
            shaky.append(CGPoint(x: x, y: 6 * sin(x / 12) + (step % 4 < 2 ? 0.4 : -0.4)))
        }
        func error(_ points: [CGPoint]) -> Double {
            InkMath.mean(points[10..<110].map { abs(Double($0.y) - 6 * sin(Double($0.x) / 12)) })
        }
        let smooth = StrokeSmoother.smooth(shaky, reach: 1.4)
        XCTAssertLessThan(error(smooth), 0.2 * error(shaky))
        XCTAssertEqual(smooth.count, shaky.count)
        XCTAssertLessThan(InkMath.distance(smooth[0], shaky[0]), 0.01)
        XCTAssertLessThan(InkMath.distance(smooth[120], shaky[120]), 0.01)
    }

    func testSmoothingKeepsCornersAndSmallLoops() {
        let corner = MadeUpWriting.line((0, 0), (0, 20), (15, 0))
        let smoothCorner = StrokeSmoother.smooth(corner, reach: 1.2)
        XCTAssertLessThan(smoothCorner.map { InkMath.distance($0, CGPoint(x: 0, y: 20)) }.min() ?? 9, 0.2)
        let loop = InkMath.resample(MadeUpWriting.arc(0, 0, 3, 3, 0, 360), step: 0.6)
        let smoothLoop = InkSpan(StrokeSmoother.smooth(loop, reach: 1.2))
        XCTAssertEqual(smoothLoop.width, 6, accuracy: 0.3)
        XCTAssertEqual(smoothLoop.height, 6, accuracy: 0.3)
    }
}
