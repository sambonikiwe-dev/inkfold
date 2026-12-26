import XCTest
import CoreGraphics
@testable import InkfoldCore

final class SplitPlannerTests: XCTestCase {
    private let letter = CGRect(x: 0, y: 0, width: 612, height: 792)

    func testTwoPagesKeepThePageSizeWithEqualWritingSpace() {
        let outputs = SplitPlanner.plan(mode: .twoPages, pageBox: letter, rotation: 0)
        XCTAssertEqual(outputs.count, 2)
        for output in outputs {
            XCTAssertEqual(output.pageBox, CGRect(x: 0, y: 0, width: 612, height: 792))
            XCTAssertEqual(output.writingArea, CGRect(x: 0, y: 396, width: 612, height: 396))
        }
        XCTAssertEqual(outputs[0].sourceRegion, CGRect(x: 0, y: 396, width: 612, height: 396))
        XCTAssertEqual(outputs[0].translation, CGPoint(x: 0, y: 0))
        XCTAssertEqual(outputs[1].sourceRegion, CGRect(x: 0, y: 0, width: 612, height: 396))
        XCTAssertEqual(outputs[1].translation, CGPoint(x: 0, y: 396))
    }

    func testHalvesLandAtTheTopOfEachNewPage() {
        let box = CGRect(x: 20, y: 30, width: 600, height: 800)
        for rotation in [0, 90, 180, 270] {
            let old = PageSpaceMapper(pageBox: box, rotation: rotation)
            let outputs = SplitPlanner.plan(mode: .twoPages, pageBox: box, rotation: rotation)
            let half = Double(old.displaySize.height) / 2
            for (index, output) in outputs.enumerated() {
                let displayPoint = CGPoint(x: 15, y: Double(index) * half + 10)
                let pdfPoint = old.toPDF(displayPoint)
                let moved = CGPoint(x: pdfPoint.x + output.translation.x, y: pdfPoint.y + output.translation.y)
                let shown = output.mapper.toDisplay(moved)
                XCTAssertEqual(Double(shown.x), 15, accuracy: 1e-6, "rotation \(rotation) half \(index)")
                XCTAssertEqual(Double(shown.y), 10, accuracy: 1e-6, "rotation \(rotation) half \(index)")
                XCTAssertEqual(output.rotation, rotation)
                XCTAssertEqual(Double(output.mapper.displaySize.width), Double(old.displaySize.width), accuracy: 1e-6)
            }
        }
    }

    func testExtendDownAddsHalfAPageBelow() {
        let outputs = SplitPlanner.plan(mode: .extendDown, pageBox: letter, rotation: 0, writingSpaceRatio: 0.5)
        XCTAssertEqual(outputs.count, 1)
        XCTAssertEqual(outputs[0].pageBox.size, CGSize(width: 612, height: 1188))
        XCTAssertEqual(outputs[0].translation, CGPoint(x: 0, y: 396))
        XCTAssertEqual(outputs[0].writingArea, CGRect(x: 0, y: 792, width: 612, height: 396))
    }

    func testNotesPageAfterLeavesThePageAlone() {
        XCTAssertTrue(SplitPlanner.plan(mode: .notesPageAfter, pageBox: letter, rotation: 0).isEmpty)
    }

    func testAnnotationsFollowTheHalfHoldingTheirCentre() {
        let outputs = SplitPlanner.plan(mode: .twoPages, pageBox: letter, rotation: 0)
        XCTAssertEqual(SplitPlanner.outputIndex(for: CGRect(x: 50, y: 700, width: 40, height: 20), in: outputs), 0)
        XCTAssertEqual(SplitPlanner.outputIndex(for: CGRect(x: 50, y: 100, width: 40, height: 20), in: outputs), 1)
        XCTAssertEqual(SplitPlanner.outputIndex(for: CGRect(x: 50, y: 380, width: 40, height: 40), in: outputs), 0)
        XCTAssertEqual(SplitPlanner.outputIndex(for: CGRect(x: 50, y: -60, width: 10, height: 10), in: outputs), 1)
        XCTAssertNil(SplitPlanner.outputIndex(for: .zero, in: []))
    }
}

final class GapPlannerTests: XCTestCase {
    private let letter = CGRect(x: 0, y: 0, width: 612, height: 792)

    func testFiveLinesAddOneHundredTwentyPoints() {
        XCTAssertEqual(GapPlanner.height(forLines: GapPlanner.linesPerStep), 120)
        let plan = GapPlanner.plan(pageBox: letter, rotation: 0, atDisplayY: 300, height: 120)
        XCTAssertEqual(plan.pageBox.size, CGSize(width: 612, height: 912))
        XCTAssertEqual(plan.writingArea, CGRect(x: 0, y: 300, width: 612, height: 120))
        XCTAssertEqual(plan.pieces.count, 2)
    }

    func testContentAboveStaysAndContentBelowMovesDown() throws {
        let box = CGRect(x: 10, y: 20, width: 600, height: 800)
        for rotation in [0, 90, 180, 270] {
            let old = PageSpaceMapper(pageBox: box, rotation: rotation)
            let plan = GapPlanner.plan(pageBox: box, rotation: rotation, atDisplayY: 250, height: 120)
            XCTAssertEqual(Double(plan.mapper.displaySize.width), Double(old.displaySize.width), accuracy: 1e-6)
            XCTAssertEqual(Double(plan.mapper.displaySize.height), Double(old.displaySize.height) + 120, accuracy: 1e-6)
            for (displayY, expected) in [(100.0, 100.0), (400.0, 520.0)] {
                let pdf = old.toPDF(CGPoint(x: 30, y: displayY))
                let index = try XCTUnwrap(SplitPlanner.outputIndex(for: CGRect(origin: pdf, size: .zero), in: plan.pieces))
                let moved = CGPoint(x: pdf.x + plan.pieces[index].translation.x, y: pdf.y + plan.pieces[index].translation.y)
                let shown = plan.mapper.toDisplay(moved)
                XCTAssertEqual(Double(shown.x), 30, accuracy: 1e-6, "rotation \(rotation)")
                XCTAssertEqual(Double(shown.y), expected, accuracy: 1e-6, "rotation \(rotation) y \(displayY)")
            }
        }
    }

    func testABandAtTheEdgeHasOnePiece() {
        XCTAssertEqual(GapPlanner.plan(pageBox: letter, rotation: 0, atDisplayY: 0, height: 120).pieces.count, 1)
        XCTAssertEqual(GapPlanner.plan(pageBox: letter, rotation: 0, atDisplayY: 900, height: 120).writingArea.minY, 792)
    }

    func testAColumnBandMovesOnlyThatColumn() throws {
        let plan = GapPlanner.plan(pageBox: letter, rotation: 0, atDisplayY: 300, height: 120, column: 306...612)
        XCTAssertEqual(plan.pageBox.size, CGSize(width: 612, height: 912))
        XCTAssertEqual(plan.writingArea, CGRect(x: 306, y: 300, width: 306, height: 120))
        XCTAssertEqual(plan.pieces.count, 3)
        let old = PageSpaceMapper(pageBox: letter, rotation: 0)
        for (point, expectedY) in [(CGPoint(x: 100, y: 100), 100.0), (CGPoint(x: 100, y: 500), 500.0), (CGPoint(x: 400, y: 500), 620.0)] {
            let pdf = old.toPDF(point)
            let index = try XCTUnwrap(SplitPlanner.outputIndex(for: CGRect(origin: pdf, size: .zero), in: plan.pieces))
            let moved = CGPoint(x: pdf.x + plan.pieces[index].translation.x, y: pdf.y + plan.pieces[index].translation.y)
            let shown = plan.mapper.toDisplay(moved)
            XCTAssertEqual(Double(shown.x), Double(point.x), accuracy: 1e-6)
            XCTAssertEqual(Double(shown.y), expectedY, accuracy: 1e-6, "point \(point)")
        }
    }

    func testAMiddleColumnLeavesBothSidesInPlace() throws {
        let plan = GapPlanner.plan(pageBox: letter, rotation: 0, atDisplayY: 300, height: 120, column: 200...400)
        XCTAssertEqual(plan.pieces.count, 4)
        let old = PageSpaceMapper(pageBox: letter, rotation: 0)
        for (point, expectedY) in [(CGPoint(x: 100, y: 500), 500.0), (CGPoint(x: 300, y: 500), 620.0), (CGPoint(x: 500, y: 500), 500.0)] {
            let pdf = old.toPDF(point)
            let index = try XCTUnwrap(SplitPlanner.outputIndex(for: CGRect(origin: pdf, size: .zero), in: plan.pieces))
            let moved = CGPoint(x: pdf.x + plan.pieces[index].translation.x, y: pdf.y + plan.pieces[index].translation.y)
            XCTAssertEqual(Double(plan.mapper.toDisplay(moved).y), expectedY, accuracy: 1e-6, "point \(point)")
        }
    }

    func testFullWidthContentBelowTheColumnsMovesAsOnePiece() throws {
        let plan = GapPlanner.plan(pageBox: letter, rotation: 0, atDisplayY: 300, height: 120, column: 306...612, columnEnd: 500)
        XCTAssertEqual(plan.pieces.count, 4)
        let old = PageSpaceMapper(pageBox: letter, rotation: 0)
        let cases: [(CGPoint, Double)] = [
            (CGPoint(x: 100, y: 400), 400),
            (CGPoint(x: 400, y: 400), 520),
            (CGPoint(x: 300, y: 700), 820),
            (CGPoint(x: 100, y: 700), 820)
        ]
        for (point, expectedY) in cases {
            let pdf = old.toPDF(point)
            let index = try XCTUnwrap(SplitPlanner.outputIndex(for: CGRect(origin: pdf, size: .zero), in: plan.pieces))
            let moved = CGPoint(x: pdf.x + plan.pieces[index].translation.x, y: pdf.y + plan.pieces[index].translation.y)
            XCTAssertEqual(Double(plan.mapper.toDisplay(moved).y), expectedY, accuracy: 1e-6, "point \(point)")
        }
    }

    func testTheColumnBlockEndsAtAFullWidthLine() {
        var lines: [CGRect] = []
        for row in 0..<10 {
            let y = CGFloat(100 + row * 14)
            lines.append(CGRect(x: 50, y: y, width: 240, height: 11))
            lines.append(CGRect(x: 322, y: y, width: 240, height: 11))
        }
        let pageNumber = CGRect(x: 296, y: 750, width: 20, height: 10)
        XCTAssertEqual(GapPlanner.columnEnd(below: 150, column: 306...612, lines: lines + [pageNumber], pageWidth: 612, pageHeight: 792), 237 + 4, accuracy: 1e-6)
        let heading = CGRect(x: 50, y: 200, width: 512, height: 16)
        XCTAssertEqual(GapPlanner.columnEnd(below: 150, column: 306...612, lines: lines + [heading], pageWidth: 612, pageHeight: 792), 199, accuracy: 1e-6)
        XCTAssertEqual(GapPlanner.columnEnd(below: 300, column: 306...612, lines: lines, pageWidth: 612, pageHeight: 792), 300)
    }

    private func columnLines(from top: CGFloat, rows: Int) -> [CGRect] {
        (0..<rows).flatMap { row -> [CGRect] in
            let y = top + CGFloat(row) * 14
            return [CGRect(x: 50, y: y, width: 240, height: 11), CGRect(x: 322, y: y, width: 240, height: 11)]
        }
    }

    func testTheColumnBlockEndsAtAFullWidthPicture() {
        let lines = columnLines(from: 100, rows: 10) + columnLines(from: 440, rows: 10)
        let picture = CGRect(x: 50, y: 300, width: 512, height: 120)
        let column: ClosedRange<Double> = 306...612
        let without = GapPlanner.columnEnd(below: 150, column: column, lines: lines, pageWidth: 612, pageHeight: 792)
        XCTAssertEqual(without, 577 + 4, accuracy: 1e-6, "Text alone can't see the picture")
        let end = GapPlanner.columnEnd(below: 150, column: column, lines: lines, pictures: [picture], pageWidth: 612, pageHeight: 792)
        XCTAssertEqual(end, 237 + 4, accuracy: 1e-6)
        let close = CGRect(x: 50, y: 239, width: 512, height: 120)
        let tight = GapPlanner.columnEnd(below: 150, column: column, lines: lines, pictures: [close], pageWidth: 612, pageHeight: 792)
        XCTAssertEqual(tight, 238, accuracy: 1e-6)
    }

    func testAPictureInTheOtherColumnStaysWhole() {
        let lines = columnLines(from: 100, rows: 10)
        let picture = CGRect(x: 50, y: 140, width: 240, height: 200)
        let end = GapPlanner.columnEnd(below: 180, column: 306...612, lines: lines, pictures: [picture], pageWidth: 612, pageHeight: 792)
        XCTAssertEqual(end, 340 + 4, accuracy: 1e-6)
    }

    func testAPictureAboveTheGapDoesNotEndTheColumn() {
        let lines = columnLines(from: 200, rows: 10)
        let banner = CGRect(x: 0, y: 0, width: 612, height: 120)
        let end = GapPlanner.columnEnd(below: 250, column: 306...612, lines: lines, pictures: [banner], pageWidth: 612, pageHeight: 792)
        XCTAssertEqual(end, 337 + 4, accuracy: 1e-6)
    }

    func testLinesOfAChartJoinIntoOnePicture() {
        let axis = CGRect(x: 60, y: 420, width: 480, height: 0.5)
        let bars = (0..<8).map { CGRect(x: 70 + CGFloat($0) * 58, y: 320, width: 57, height: 100) }
        let farAway = CGRect(x: 60, y: 700, width: 100, height: 20)
        let joined = GapPlanner.pictures(in: [axis, farAway] + bars, pageHeight: 792)
        XCTAssertEqual(joined.count, 2)
        XCTAssertTrue(joined.contains(CGRect(x: 60, y: 320, width: 480, height: 100.5)), "Joined: \(joined)")
    }

    func testPageSizedBoxesAreNotPictures() {
        let background = CGRect(x: 0, y: 0, width: 612, height: 792)
        XCTAssertEqual(GapPlanner.pictures(in: [background], pageHeight: 792), [])
        let strips = (0..<8).map { CGRect(x: 0, y: CGFloat($0) * 99, width: 612, height: 99) }
        XCTAssertEqual(GapPlanner.pictures(in: strips, pageHeight: 792), [], "A scan stored in strips is still a scan")
    }

    func testOnlyRealPicturesPushTheGapDown() {
        let photo = CGRect(x: 50, y: 300, width: 512, height: 120)
        let label = CGRect(x: 60, y: 310, width: 20, height: 10)
        XCTAssertEqual(GapPlanner.ranges(ofImages: [photo], lines: [label], column: nil), [300...420])
        let scanned = columnLines(from: 310, rows: 4)
        XCTAssertEqual(GapPlanner.ranges(ofImages: [photo], lines: scanned, column: nil), [])
        let left = CGRect(x: 50, y: 300, width: 200, height: 120)
        XCTAssertEqual(GapPlanner.ranges(ofImages: [left], lines: [], column: 306...612), [])
    }

    func testTwoColumnTextGivesTheTappedColumn() throws {
        var lines: [CGRect] = []
        for row in 0..<20 {
            let y = CGFloat(100 + row * 14)
            lines.append(CGRect(x: 50, y: y, width: 240, height: 11))
            lines.append(CGRect(x: 322, y: y, width: 240, height: 11))
        }
        lines.append(CGRect(x: 50, y: 70, width: 512, height: 16))
        let left = try XCTUnwrap(GapPlanner.column(atX: 120, y: 200, lines: lines, pageWidth: 612))
        XCTAssertEqual(left.lowerBound, 0)
        XCTAssertEqual(left.upperBound, 306, accuracy: 1e-6)
        let right = try XCTUnwrap(GapPlanner.column(atX: 500, y: 200, lines: lines, pageWidth: 612))
        XCTAssertEqual(right.lowerBound, 306, accuracy: 1e-6)
        XCTAssertEqual(right.upperBound, 612)
    }

    func testSingleColumnTextGivesNoColumn() {
        var lines: [CGRect] = []
        for row in 0..<20 {
            let width: CGFloat = row % 5 == 4 ? 200 : 468
            lines.append(CGRect(x: 72, y: CGFloat(100 + row * 14), width: width, height: 11))
        }
        XCTAssertNil(GapPlanner.column(atX: 120, y: 200, lines: lines, pageWidth: 612))
        XCTAssertNil(GapPlanner.column(atX: 120, y: 200, lines: [], pageWidth: 612))
    }

    func testSnapMovesOutOfPrintedLines() {
        let lines: [ClosedRange<Double>] = [100...112, 113...125, 300...312]
        XCTAssertEqual(GapPlanner.snap(105, pageHeight: 792, avoiding: lines), 127)
        XCTAssertEqual(GapPlanner.snap(200, pageHeight: 792, avoiding: lines), 200)
        XCTAssertEqual(GapPlanner.snap(311, pageHeight: 792, avoiding: [300...800]), 792)
        XCTAssertEqual(GapPlanner.snap(-5, pageHeight: 792, avoiding: lines), 0)
    }
}
