import CoreGraphics
import XCTest
@testable import InkfoldCore

final class TextSnapTests: XCTestCase {
    private let lines = [
        CGRect(x: 72, y: 700, width: 300, height: 20),
        CGRect(x: 72, y: 672, width: 300, height: 20)
    ]

    func testFlatStrokesMarkTextAndScribblesDoNot() {
        XCTAssertTrue(TextSnap.isMarkingStroke(CGRect(x: 80, y: 698, width: 120, height: 4)))
        XCTAssertFalse(TextSnap.isMarkingStroke(CGRect(x: 80, y: 650, width: 60, height: 70)))
        XCTAssertFalse(TextSnap.isMarkingStroke(CGRect(x: 80, y: 698, width: 6, height: 1)))
    }

    func testUnderlineBelowALinePicksThatLine() {
        let stroke = CGRect(x: 80, y: 696, width: 120, height: 2)
        XCTAssertEqual(TextSnap.markedLine(in: lines, stroke: stroke, mark: .underline), 0)
    }

    func testHighlightThroughALinePicksThatLine() {
        let stroke = CGRect(x: 80, y: 680, width: 120, height: 3)
        XCTAssertEqual(TextSnap.markedLine(in: lines, stroke: stroke, mark: .highlight), 1)
        XCTAssertEqual(TextSnap.markedLine(in: lines, stroke: stroke, mark: .strikeOut), 1)
    }

    func testStrokeAwayFromTextMarksNothing() {
        let stroke = CGRect(x: 80, y: 500, width: 120, height: 2)
        XCTAssertNil(TextSnap.markedLine(in: lines, stroke: stroke, mark: .underline))
        XCTAssertNil(TextSnap.markedLine(in: lines, stroke: stroke, mark: .highlight))
    }

    func testStrokeBesideTheTextMarksNothing() {
        let stroke = CGRect(x: 400, y: 708, width: 80, height: 2)
        XCTAssertNil(TextSnap.markedLine(in: lines, stroke: stroke, mark: .highlight))
    }

    func testUnderlineSearchReachesAboveTheStroke() {
        let area = TextSnap.searchArea(for: CGRect(x: 80, y: 696, width: 120, height: 2), mark: .underline)
        XCTAssertGreaterThanOrEqual(area.maxY, 716)
        XCTAssertLessThanOrEqual(area.minY, 696)
    }

    func testCopiesInTheAppInboxOrTempFolderAreLocalCopies() {
        let home = "/private/var/mobile/Containers/Data/Application/ABC"
        XCTAssertTrue(FileSource.isLocalCopy(path: home + "/Documents/Inbox/Notes.pdf", appContainerPath: home))
        XCTAssertTrue(FileSource.isLocalCopy(path: home + "/tmp/com.example.inkfold-Inbox/Notes.pdf", appContainerPath: home))
        XCTAssertTrue(FileSource.isLocalCopy(path: "/var/mobile/Containers/Data/Application/ABC/tmp/Notes.pdf", appContainerPath: home))
        XCTAssertFalse(FileSource.isLocalCopy(path: home + "/Documents/Notes.pdf", appContainerPath: home))
        XCTAssertFalse(FileSource.isLocalCopy(path: "/private/var/mobile/Library/CloudStorage/GoogleDrive/Notes.pdf", appContainerPath: home))
    }

    func testUnderlineToolDefaultsToFineRed() {
        let palette = ToolPalette()
        XCTAssertEqual(ToolPalette.colourNames(for: .underline)[palette.setting(for: .underline).colourIndex], "Red")
        XCTAssertEqual(ToolPalette.widthNames[palette.setting(for: .underline).widthIndex], "Fine")
        XCTAssertEqual(ToolPalette.colourNames(for: .highlighter).count, ToolPalette.highlighterColours.count)
    }
}

final class PassageSnapTests: XCTestCase {
    private let lines = [
        CGRect(x: 72, y: 680, width: 400, height: 14),
        CGRect(x: 72, y: 660, width: 400, height: 14),
        CGRect(x: 72, y: 640, width: 400, height: 14),
        CGRect(x: 72, y: 600, width: 400, height: 14)
    ]

    func testAMarginLineCoversTheLinesBesideIt() {
        let margin = CGRect(x: 50, y: 636, width: 4, height: 60)
        XCTAssertEqual(TextSnap.passageLines(in: lines, stroke: margin), [0, 1, 2])
    }

    func testADragFromFirstLineToLastCoversThemAll() {
        let drag = CGRect(x: 90, y: 603, width: 300, height: 85)
        XCTAssertEqual(TextSnap.passageLines(in: lines, stroke: drag), [0, 1, 2, 3])
    }

    func testFlatOrShortStrokesAreNotPassages() {
        XCTAssertNil(TextSnap.passageLines(in: lines, stroke: CGRect(x: 72, y: 684, width: 200, height: 6)))
        XCTAssertNil(TextSnap.passageLines(in: lines, stroke: CGRect(x: 50, y: 676, width: 4, height: 18)))
        XCTAssertNil(TextSnap.passageLines(in: lines, stroke: CGRect(x: 50, y: 590, width: 4, height: 30)), "One line is not a passage")
        XCTAssertNil(TextSnap.passageLines(in: lines, stroke: CGRect(x: 72, y: 655, width: 300, height: 30)), "A slanted highlight over two lines stays a line highlight")
    }

    func testAMarginLineStaysInItsColumn() {
        let twoColumns = [
            CGRect(x: 50, y: 680, width: 240, height: 14),
            CGRect(x: 320, y: 680, width: 240, height: 14),
            CGRect(x: 50, y: 660, width: 240, height: 14),
            CGRect(x: 320, y: 660, width: 240, height: 14),
            CGRect(x: 50, y: 640, width: 120, height: 14),
            CGRect(x: 320, y: 640, width: 240, height: 14)
        ]
        let leftMargin = CGRect(x: 36, y: 636, width: 4, height: 60)
        XCTAssertEqual(TextSnap.passageLines(in: twoColumns, stroke: leftMargin), [0, 2, 4])
        let rightMargin = CGRect(x: 572, y: 636, width: 4, height: 60)
        XCTAssertEqual(TextSnap.passageLines(in: twoColumns, stroke: rightMargin), [1, 3, 5])
        let gutterBesideRight = CGRect(x: 306, y: 636, width: 4, height: 60)
        XCTAssertEqual(TextSnap.passageLines(in: twoColumns, stroke: gutterBesideRight), [1, 3, 5])
        let dragInLeft = CGRect(x: 80, y: 636, width: 180, height: 60)
        XCTAssertEqual(TextSnap.passageLines(in: twoColumns, stroke: dragInLeft), [0, 2, 4])
    }

    func testARaggedSingleColumnStaysTogether() {
        let ragged = [
            CGRect(x: 72, y: 680, width: 400, height: 14),
            CGRect(x: 72, y: 660, width: 180, height: 14),
            CGRect(x: 90, y: 640, width: 380, height: 14)
        ]
        let rightMargin = CGRect(x: 520, y: 636, width: 4, height: 60)
        XCTAssertEqual(TextSnap.passageLines(in: ragged, stroke: rightMargin), [0, 1, 2])
    }

    func testFinePenIsThinAndWidthsGrow() {
        XCTAssertLessThanOrEqual(ToolPalette.penWidths[0], 0.9)
        XCTAssertEqual(ToolPalette.penWidths, ToolPalette.penWidths.sorted())
        XCTAssertEqual(Set(ToolPalette.penWidths).count, ToolPalette.widthNames.count)
    }
}
