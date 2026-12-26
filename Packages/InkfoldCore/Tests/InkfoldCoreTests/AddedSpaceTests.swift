import XCTest
import CoreGraphics
@testable import InkfoldCore

final class AddedSpaceTests: XCTestCase {
    private let letter = CGRect(x: 0, y: 0, width: 612, height: 792)

    /// A page as points of content that planned changes move or remove, with the
    /// record of the lines added to it.
    private struct Page {
        var box: CGRect
        var rotation = 0
        var spaces: [AddedSpace] = []
        var content: [String: CGPoint]

        var size: CGSize { PageSpaceMapper(pageBox: box, rotation: rotation).displaySize }

        mutating func apply(_ plan: GapPlan) {
            let old = PageSpaceMapper(pageBox: box, rotation: rotation)
            content = content.compactMapValues { point in
                let pdf = old.toPDF(point)
                guard plan.removedArea?.contains(pdf) != true,
                      let index = SplitPlanner.outputIndex(for: CGRect(origin: pdf, size: .zero), in: plan.pieces) else { return nil }
                let move = plan.pieces[index].translation
                return plan.mapper.toDisplay(CGPoint(x: pdf.x + move.x, y: pdf.y + move.y))
            }
            box = plan.pageBox
        }

        mutating func add(at y: Double, column: ClosedRange<Double>? = nil, end: Double? = nil, height: Double = 120) {
            let width = Double(size.width)
            let shared = end.map { GapPlanner.sharedEnd($0, below: y, among: spaces, pageWidth: width) }
            apply(GapPlanner.plan(pageBox: box, rotation: rotation, atDisplayY: y, height: height, column: column, columnEnd: shared))
            spaces = GapPlanner.spaces(spaces, afterOpeningAt: y, height: height, column: column, columnEnd: shared, rotation: rotation, pageWidth: width)
        }

        mutating func remove(_ space: AddedSpace, closingBelow: Bool = true) {
            let width = Double(size.width)
            apply(GapPlanner.plan(removing: space, pageBox: box, closingBelow: closingBelow))
            spaces = GapPlanner.spaces(spaces, afterRemoving: space, closingBelow: closingBelow, pageWidth: width)
        }
    }

    private func assertSame(_ page: Page, _ start: Page, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(Double(page.size.height), Double(start.size.height), accuracy: 1e-6, "page height", file: file, line: line)
        XCTAssertEqual(page.content.count, start.content.count, file: file, line: line)
        for (name, point) in start.content {
            guard let now = page.content[name] else {
                XCTFail("\(name) is gone", file: file, line: line)
                continue
            }
            XCTAssertEqual(Double(now.x), Double(point.x), accuracy: 1e-6, name, file: file, line: line)
            XCTAssertEqual(Double(now.y), Double(point.y), accuracy: 1e-6, name, file: file, line: line)
        }
    }

    private var columnPage: Page {
        Page(box: letter, content: [
            "title": CGPoint(x: 300, y: 60),
            "left top": CGPoint(x: 100, y: 150), "left end": CGPoint(x: 100, y: 480),
            "right top": CGPoint(x: 450, y: 150), "right middle": CGPoint(x: 450, y: 350), "right end": CGPoint(x: 450, y: 440),
            "footer": CGPoint(x: 300, y: 700)
        ])
    }

    func testRemovingLinesPutsEverythingBackAtEveryRotation() {
        for rotation in [0, 90, 180, 270] {
            let start = Page(box: CGRect(x: 10, y: 20, width: 600, height: 800), rotation: rotation, content: [
                "above": CGPoint(x: 40, y: 100), "below": CGPoint(x: 200, y: 400), "end": CGPoint(x: 90, y: 580)
            ])
            var page = start
            page.add(at: 250)
            XCTAssertEqual(page.spaces.count, 1)
            XCTAssertEqual(page.spaces[0].lines, 5)
            page.remove(page.spaces[0])
            assertSame(page, start)
            XCTAssertEqual(page.spaces, [])
        }
    }

    func testMoreLinesInTheSamePlaceAreOneSet() {
        var page = columnPage
        page.add(at: 200, column: 306...612, end: 500)
        page.add(at: 320, column: 306...612, end: page.spaces[0].blockEnd)
        XCTAssertEqual(page.spaces.count, 1)
        XCTAssertEqual(page.spaces[0].lines, 10)
        page.remove(page.spaces[0])
        assertSame(page, columnPage)
    }

    func testLinesInTwoColumnsComeOutInEitherOrder() throws {
        for removesRightFirst in [true, false] {
            var page = columnPage
            page.add(at: 200, column: 306...612, end: 500)
            page.add(at: 250, column: 0...306, end: 620)
            XCTAssertEqual(page.spaces.count, 2)
            XCTAssertEqual(try XCTUnwrap(page.content["right end"]).y, 560, accuracy: 1e-6)
            XCTAssertEqual(try XCTUnwrap(page.content["left end"]).y, 600, accuracy: 1e-6)
            for space in page.spaces {
                for strip in GapPlanner.emptyStrips(beside: space, pageWidth: 612) {
                    XCTAssertFalse(page.content.values.contains(where: strip.contains), "\(strip) isn't empty: \(page.content)")
                }
            }
            let right = try XCTUnwrap(page.spaces.first { $0.column.lowerBound > 300 })
            let left = try XCTUnwrap(page.spaces.first { $0.column.lowerBound < 300 })
            page.remove(removesRightFirst ? right : left)
            XCTAssertEqual(page.spaces.count, 1)
            page.remove(try XCTUnwrap(page.spaces.first))
            assertSame(page, columnPage)
        }
    }

    func testTwoSetsInOneColumnComeOutInEitherOrder() throws {
        for removesLowerFirst in [true, false] {
            var page = columnPage
            page.add(at: 200, column: 306...612, end: 500)
            page.add(at: 500, column: 306...612, end: 600)
            XCTAssertEqual(page.spaces.count, 2)
            let sorted = page.spaces.sorted { $0.top < $1.top }
            page.remove(removesLowerFirst ? sorted[1] : sorted[0])
            page.remove(try XCTUnwrap(page.spaces.first))
            assertSame(page, columnPage)
        }
    }

    func testLinesAcrossThePageAndInAColumnComeOutInEitherOrder() throws {
        for removesFullFirst in [true, false] {
            var page = columnPage
            page.add(at: 200, column: 306...612, end: 500)
            page.add(at: 90)
            page.add(at: 780)
            XCTAssertEqual(page.spaces.count, 3)
            for space in page.spaces.sorted(by: { ($0.spansPage(width: 612) ? 0 : 1) < ($1.spansPage(width: 612) ? 0 : 1) }) where removesFullFirst {
                if let current = page.spaces.first(where: { $0.spansPage(width: 612) == space.spansPage(width: 612) }) {
                    page.remove(current)
                }
            }
            while let next = page.spaces.first {
                page.remove(next)
            }
            assertSame(page, columnPage)
        }
    }

    func testWritingInsideTheLinesGoesWithThem() {
        var page = columnPage
        page.add(at: 200, column: 306...612, end: 500)
        page.content["note"] = CGPoint(x: 450, y: 260)
        page.content["beside"] = CGPoint(x: 100, y: 260)
        page.remove(page.spaces[0])
        XCTAssertNil(page.content["note"])
        XCTAssertEqual(page.content["beside"], CGPoint(x: 100, y: 260))
    }

    func testContentBelowCanStayWhenTheEmptyStripIsUsed() throws {
        var page = columnPage
        page.add(at: 200, column: 306...612, end: 500)
        let strip = try XCTUnwrap(GapPlanner.emptyStrips(beside: page.spaces[0], pageWidth: 612).first)
        XCTAssertEqual(strip, CGRect(x: 0, y: 500, width: 306, height: 120))
        page.content["beside"] = CGPoint(x: 100, y: 550)
        page.remove(page.spaces[0], closingBelow: false)
        XCTAssertEqual(page.content["beside"], CGPoint(x: 100, y: 550))
        XCTAssertEqual(try XCTUnwrap(page.content["right end"]).y, 440, accuracy: 1e-6)
        XCTAssertEqual(try XCTUnwrap(page.content["footer"]).y, 820, accuracy: 1e-6)
        XCTAssertEqual(page.size.height, 912)
    }

    func testTheRecordReadsBack() throws {
        let space = AddedSpace(rotation: 90, area: CGRect(x: 306, y: 200, width: 306, height: 240), blockEnd: 700)
        let read = try XCTUnwrap(AddedSpace(record: space.record) { rotation in
            XCTAssertEqual(rotation, 90)
            return CGPoint(x: 459, y: 420)
        })
        XCTAssertEqual(read.area, CGRect(x: 306, y: 300, width: 306, height: 240))
        XCTAssertEqual(read.blockEnd, 800, accuracy: 1e-6)
        for broken in ["", "1 0 612", "2 0 612 120 0", "1 0 -5 120 0", "1 0 nan 120 0", "1 1e300 612 120 0"] {
            XCTAssertNil(AddedSpace(record: broken) { _ in .zero }, broken)
        }
    }

    private func rules(at ys: [CGFloat], from left: CGFloat = 23.75, to right: CGFloat = 588.25) -> [CGRect] {
        ys.map { CGRect(x: left, y: $0 - 0.25, width: right - left, height: 0.5) }
    }

    private func unrecorded(_ rules: [CGRect], lines: [CGRect] = [], height: CGFloat = 912) -> [AddedSpace] {
        GapPlanner.unrecordedSpaces(rules: rules, lines: lines, pictures: [], recorded: [], rotation: 0, pageSize: CGSize(width: 612, height: height))
    }

    func testOlderLinesAreRecognisedByTheirRules() {
        let five = unrecorded(rules(at: [324, 348, 372, 396]))
        XCTAssertEqual(five, [AddedSpace(rotation: 0, area: CGRect(x: 0, y: 300, width: 612, height: 120), blockEnd: 420)])
        let ten = unrecorded(rules(at: [324, 348, 372, 396, 444, 468, 492, 516]))
        XCTAssertEqual(ten.map(\.lines), [10])
        let twoPlaces = unrecorded(rules(at: [124, 148, 172, 196, 444, 468, 492, 516]))
        XCTAssertEqual(twoPlaces.map(\.lines), [5, 5])
    }

    func testRuledPagesAndTablesAreNotAddedLines() {
        XCTAssertEqual(unrecorded(rules(at: stride(from: 72, through: 744, by: 24).map { $0 })), [])
        XCTAssertEqual(unrecorded(rules(at: [324, 348, 372])), [])
        XCTAssertEqual(unrecorded(rules(at: [320, 338, 356, 374])), [])
    }

    func testOlderLinesInAColumnFindWhereTheirBlockEnded() throws {
        var lines: [CGRect] = []
        for row in 0..<10 {
            let y = CGFloat(100 + row * 20)
            lines.append(CGRect(x: 50, y: y, width: 240, height: 12))
            lines.append(CGRect(x: 322, y: y < 200 ? y : y + 120, width: 240, height: 12))
        }
        let footer = CGRect(x: 200, y: 820, width: 220, height: 12)
        let found = unrecorded(rules(at: [222, 246, 270, 294], from: 329.75, to: 588.25), lines: lines + [footer])
        let space = try XCTUnwrap(found.first)
        XCTAssertEqual(space.area, CGRect(x: 306, y: 198, width: 306, height: 120))
        XCTAssertEqual(space.blockEnd, 292 + 4 + 120, accuracy: 1e-6)
    }
}
