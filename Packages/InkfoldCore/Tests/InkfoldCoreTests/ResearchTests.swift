import XCTest
@testable import InkfoldCore

final class ResearchTests: XCTestCase {
    private let paper = UUID()

    private func project() -> (ResearchProject, Construct, Construct) {
        var project = ResearchProject(name: "MBA thesis")
        let planning = project.addConstruct(named: "Interactive planning")!
        let usage = project.addConstruct(named: "AI usage depth")!
        project.addSubtopic("Idealised design", to: planning.id)
        project.save(Excerpt(documentID: paper, documentName: "Ackoff 1981.pdf", pageIndex: 11, text: "Plan or be planned for.", constructIDs: [planning.id], subtopic: "Idealised design", note: "Core quote"))
        project.save(Excerpt(documentID: paper, documentName: "Ackoff 1981.pdf", pageIndex: 2, text: "Planning is participative.", constructIDs: [planning.id, usage.id]))
        return (project, planning, usage)
    }

    func testConstructNamesAreUniqueAndGetColours() {
        var project = ResearchProject(name: "P")
        let first = project.addConstruct(named: "Trust")!
        XCTAssertEqual(project.addConstruct(named: " trust "), first)
        XCTAssertNil(project.addConstruct(named: "   "))
        let second = project.addConstruct(named: "Adoption")!
        XCTAssertNotEqual(first.colourHex, second.colourHex)
        XCTAssertEqual(project.constructs.count, 2)
    }

    func testExcerptsForAConstructAreInReadingOrder() {
        let (project, planning, usage) = project()
        XCTAssertEqual(project.excerpts(for: planning.id).map(\.pageIndex), [2, 11])
        XCTAssertEqual(project.excerpts(for: usage.id).count, 1)
        XCTAssertEqual(project.excerpts(inDocument: paper).count, 2)
    }

    func testRemovingAConstructUntagsItsExcerpts() {
        var (project, planning, _) = project()
        project.removeConstruct(planning.id)
        XCTAssertEqual(project.untagged.count, 1)
        XCTAssertEqual(project.excerpts.count, 2)
    }

    func testUnknownConstructsAreDroppedWhenSaving() {
        var project = ResearchProject(name: "P")
        project.save(Excerpt(documentID: paper, documentName: "A.pdf", pageIndex: 0, text: "x", constructIDs: [UUID()]))
        XCTAssertEqual(project.untagged.count, 1)
    }

    func testMarkdownExportGroupsBySubtopicWithSources() {
        let (project, planning, _) = project()
        let text = ResearchExport.markdown(project: project, constructID: planning.id)
        XCTAssertEqual(text, """
        # Interactive planning

        Project: MBA thesis

        ## Idealised design

        > Plan or be planned for.

        Source: Ackoff 1981, page 12

        Note: Core quote

        ## Other excerpts

        > Planning is participative.

        Source: Ackoff 1981, page 3

        """)
        let styles = ResearchExport.paragraphs(project: project, constructID: planning.id).map(\.style)
        XCTAssertEqual(styles.first, "Heading1")
        XCTAssertTrue(styles.contains("Quote"))
        XCTAssertTrue(styles.contains("Heading2"))
    }

    func testCRC32MatchesTheStandardCheckValue() {
        XCTAssertEqual(CRC32.checksum(Data("123456789".utf8)), 0xCBF43926)
    }

    func testWordDocumentIsAZipWithTheRequiredParts() {
        let data = DocxWriter.document(title: "A & B", paragraphs: [("Heading1", "Trust <and> adoption"), ("Normal", "Text")])
        XCTAssertEqual(Array(data.prefix(4)), [0x50, 0x4B, 0x03, 0x04])
        let text = String(decoding: data, as: UTF8.self)
        for part in ["[Content_Types].xml", "_rels/.rels", "word/document.xml", "word/styles.xml"] {
            XCTAssertTrue(text.contains(part), "Missing \(part)")
        }
        XCTAssertTrue(text.contains("Trust &lt;and&gt; adoption"))
        XCTAssertTrue(text.contains("<dc:title>A &amp; B</dc:title>"))
        let end = Array(data.suffix(22).prefix(4))
        XCTAssertEqual(end, [0x50, 0x4B, 0x05, 0x06])
    }
}
