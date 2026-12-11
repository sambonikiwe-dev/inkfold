import XCTest
@testable import InkfoldCore

final class NotesSummaryTests: XCTestCase {
    func testGroupsByPageAndCountsHandwriting() {
        let items = [
            SummaryItem(pageIndex: 2, order: 0, kind: .highlight, text: "Planning is\ninteractive"),
            SummaryItem(pageIndex: 0, order: 1, kind: .note, text: "Check the sample size"),
            SummaryItem(pageIndex: 0, order: 0, kind: .ink, text: ""),
            SummaryItem(pageIndex: 0, order: 2, kind: .ink, text: "")
        ]
        let text = NotesSummary.markdown(title: "Paper.pdf", items: items)
        XCTAssertEqual(text, """
        # Notes and highlights: Paper.pdf

        ## Page 1

        - Note: Check the sample size
        - Handwriting: 2 strokes

        ## Page 3

        - Highlight: "Planning is interactive"

        """)
    }

    func testEmptyDocumentSaysSo() {
        XCTAssertTrue(NotesSummary.markdown(title: "A.pdf", items: []).contains("No notes or highlights yet."))
    }

    func testFileNameDropsThePDFExtension() {
        XCTAssertEqual(NotesSummary.fileName(for: "Reading week 3.pdf"), "Reading week 3 notes.md")
    }
}
