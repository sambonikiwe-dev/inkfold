import XCTest
@testable import InkfoldCore

final class ThemesPageTests: XCTestCase {
    private let paper = UUID()
    private let sentence = "Teams that plan together adopt new tools faster than teams that don't."

    private func line(_ y: CGFloat, x: CGFloat = 72, width: CGFloat = 200, group: String? = nil, colour: String = "yellow") -> HighlightLine {
        HighlightLine(rect: CGRect(x: x, y: y, width: width, height: 14), group: group, colour: colour)
    }

    func testLayoutFollowsTheRoomThereIs() {
        XCTAssertEqual(BoardLayout.fitting(width: 1194, largeText: false), .threeColumns)
        XCTAssertEqual(BoardLayout.fitting(width: 834, largeText: false), .twoColumns)
        XCTAssertEqual(BoardLayout.fitting(width: 507, largeText: false), .oneColumn)
        XCTAssertEqual(BoardLayout.fitting(width: 1194, largeText: true), .twoColumns)
        XCTAssertEqual(BoardLayout.fitting(width: 834, largeText: true), .oneColumn)
    }

    func testSummaryCountsExcerptsAndPDFs() {
        let other = UUID()
        let excerpts = [(paper, 0), (paper, 1), (other, 0)].map {
            Excerpt(documentID: $0.0, documentName: "A.pdf", pageIndex: $0.1, text: "Text", constructIDs: [])
        }
        XCTAssertEqual(BoardText.summary(of: excerpts, noun: "excerpt"), "3 excerpts from 2 PDFs")
        XCTAssertEqual(BoardText.summary(of: [excerpts[0]], noun: "highlight"), "1 highlight from 1 PDF")
        XCTAssertEqual(BoardText.summary(of: [], noun: "excerpt"), "No excerpts yet")
    }

    func testCoverageNamesThePDFsLeftOut() {
        let offline = UncheckedPDF(id: UUID(), name: "Offline.pdf", reason: .notDownloaded, hasEarlierHighlights: false)
        let gone = UncheckedPDF(id: UUID(), name: "Gone.pdf", reason: .missing, hasEarlierHighlights: true)
        let text = BoardText.coverage(covered: 4, total: 5, unchecked: [offline, gone])
        XCTAssertTrue(text.contains("4 of the 5 PDFs in your Library"), text)
        XCTAssertTrue(text.contains("Offline.pdf isn't downloaded to this iPad"), text)
        XCTAssertTrue(text.contains("Gone.pdf can't be found"), text)
        XCTAssertTrue(text.contains("from the last time Inkfold read it"), text)
        XCTAssertTrue(BoardText.coverage(covered: 3, total: 3, unchecked: []).contains("all 3 PDFs"))
    }

    func testLinesWithAGroupStayTogetherAndApart() {
        let lines = [line(700, group: "a"), line(684, group: "a"), line(668, group: "b")]
        XCTAssertEqual(HighlightGrouping.passages(in: lines), [[0, 1], [2]])
    }

    func testOlderLinesJoinByPlaceAndColour() {
        let lines = [
            line(700), line(700, x: 340), line(684), line(684, x: 340),
            line(600), line(584, colour: "green")
        ]
        XCTAssertEqual(HighlightGrouping.passages(in: lines), [[0, 2], [1, 3], [4], [5]])
    }

    func testJoiningLinesKeepsHyphens() {
        XCTAssertEqual(PassageText.joined(["Long-", "term plans ", "", " change"]), "Long-term plans change")
    }

    func testATaggedHighlightIsNotListedAsUntagged() {
        var project = ResearchProject(name: "P")
        let theme = project.addConstruct(named: "Adoption")!
        project.save(Excerpt(documentID: paper, documentName: "A.pdf", pageIndex: 2, text: "Teams that plan together adopt\nnew tools faster than teams that don't.", constructIDs: [theme.id]))
        var index = HighlightIndex()
        index.set([
            FoundHighlight(pageIndex: 2, text: String(sentence.dropFirst())),
            FoundHighlight(pageIndex: 3, text: "Another point entirely, on the next page.")
        ], for: paper, name: "A.pdf", modified: nil)
        XCTAssertEqual(index.untagged(in: project).map(\.pageIndex), [3])
        XCTAssertEqual(index.untagged(in: nil).count, 2)
    }

    func testEditingTheTextKeepsTheHighlightTagged() {
        var project = ResearchProject(name: "P")
        let theme = project.addConstruct(named: "Adoption")!
        var excerpt = Excerpt(documentID: paper, documentName: "A.pdf", pageIndex: 0, text: sentence, constructIDs: [theme.id])
        excerpt.text = "Planning together helps."
        project.save(excerpt)
        var index = HighlightIndex()
        index.set([FoundHighlight(pageIndex: 0, text: sentence)], for: paper, name: "A.pdf", modified: nil)
        XCTAssertTrue(index.untagged(in: project).isEmpty)
    }

    func testAWordInsideATaggedPassageStillCountsAsUntagged() {
        var project = ResearchProject(name: "P")
        let theme = project.addConstruct(named: "Adoption")!
        project.save(Excerpt(documentID: paper, documentName: "A.pdf", pageIndex: 0, text: sentence, constructIDs: [theme.id]))
        var index = HighlightIndex()
        index.set([FoundHighlight(pageIndex: 0, text: "tools")], for: paper, name: "A.pdf", modified: nil)
        XCTAssertEqual(index.untagged(in: project).map(\.text), ["tools"])
    }

    func testReadingAPDFAgainKeepsHighlightIDs() throws {
        var index = HighlightIndex()
        index.set([FoundHighlight(pageIndex: 1, text: "First"), FoundHighlight(pageIndex: 2, text: "Second")], for: paper, name: "A.pdf", modified: nil)
        let second = try XCTUnwrap(index.highlights(in: paper)?.highlights.last?.id)
        index.set([FoundHighlight(pageIndex: 3, text: "Second"), FoundHighlight(pageIndex: 3, text: "Second")], for: paper, name: "A.pdf", modified: nil)
        XCTAssertEqual(index.highlights(in: paper)?.highlights.map(\.id), [second])
        index.keep(only: [])
        XCTAssertTrue(index.documents.isEmpty)
    }

    func testSubtopicsInUseFollowTheCodebook() {
        var project = ResearchProject(name: "P")
        let theme = project.addConstruct(named: "Adoption")!
        ["Cost", "Skills", "Trust"].forEach { project.addSubtopic($0, to: theme.id) }
        for subtopic in ["Trust", "Another", "", "Cost"] {
            project.save(Excerpt(documentID: paper, documentName: "A.pdf", pageIndex: 0, text: subtopic, constructIDs: [theme.id], subtopic: subtopic))
        }
        XCTAssertEqual(project.subtopicsInUse(for: theme.id), ["Cost", "Trust", "Another"])
    }

    func testExcerptsSavedByEarlierVersionsStillOpen() throws {
        let old = """
        {"id":"\(UUID().uuidString)","documentID":"\(paper.uuidString)","documentName":"A.pdf","pageIndex":4,"text":"Old","constructIDs":[],"subtopic":"","note":"Kept","createdAt":0}
        """
        let excerpt = try JSONDecoder().decode(Excerpt.self, from: Data(old.utf8))
        XCTAssertNil(excerpt.markedText)
        XCTAssertEqual(excerpt.note, "Kept")
        XCTAssertEqual(excerpt.shortSource, "A.pdf · p. 5")
    }

    func testAnExcerptFindsItsPDFAgainByName() {
        var index = LibraryIndex()
        let record = index.recordOpen(displayName: "A.pdf", pathKey: "/a", bookmark: Data(), source: .files)
        let excerpt = Excerpt(documentID: UUID(), documentName: "A.pdf", pageIndex: 0, text: "Text", constructIDs: [])
        XCTAssertEqual(index.record(for: excerpt)?.id, record.id)
        _ = index.recordOpen(displayName: "A.pdf", pathKey: "/b", bookmark: Data(), source: .files)
        XCTAssertNil(index.record(for: excerpt))
    }
}
