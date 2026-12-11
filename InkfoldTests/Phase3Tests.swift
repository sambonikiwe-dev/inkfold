import InkfoldCore
import XCTest
@testable import Inkfold

final class Phase3Tests: XCTestCase {
    private func temporaryFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        return folder
    }

    private func excerpt(in project: ResearchProject, text: String, constructs: [UUID]) -> Excerpt {
        Excerpt(documentID: UUID(), documentName: "Paper.pdf", pageIndex: 2, text: text, constructIDs: constructs)
    }

    func testProjectsAndTagsSurviveARestart() throws {
        let folder = try temporaryFolder()
        let store = ResearchStore(folder: folder)
        let project = store.addProject(named: "Interactive planning")
        var constructID: UUID?
        store.updateProject(project.id) { constructID = $0.addConstruct(named: "Usage depth")?.id }
        let id = try XCTUnwrap(constructID)
        store.updateProject(project.id) { $0.save(self.excerpt(in: $0, text: "Teams that plan together adopt more.", constructs: [id])) }

        let reopened = ResearchStore(folder: folder)
        let saved = try XCTUnwrap(reopened.library.projects.first { $0.id == project.id })
        XCTAssertEqual(saved.name, "Interactive planning")
        XCTAssertEqual(saved.excerpts(for: id).map(\.text), ["Teams that plan together adopt more."])
        XCTAssertEqual(saved.excerpts(for: id).first?.source, "Paper, page 3")
    }

    func testTaggingWithoutAProjectMakesOne() throws {
        let store = ResearchStore(folder: try temporaryFolder())
        XCTAssertNil(store.currentProject)
        let project = store.projectForTagging()
        XCTAssertEqual(project.name, "My research")
        XCTAssertEqual(store.currentProjectID, project.id)
        XCTAssertEqual(store.projectForTagging().id, project.id)
    }

    func testRenamingAndDeletingProjects() throws {
        let store = ResearchStore(folder: try temporaryFolder())
        let first = store.addProject(named: "First")
        let second = store.addProject(named: "Second")
        store.renameProject(first.id, to: "  ")
        XCTAssertEqual(store.library.projects.first { $0.id == first.id }?.name, "First")
        store.renameProject(first.id, to: "Renamed")
        XCTAssertEqual(store.library.projects.first { $0.id == first.id }?.name, "Renamed")
        XCTAssertEqual(store.currentProjectID, second.id)
        store.deleteProject(second.id)
        XCTAssertEqual(store.currentProjectID, first.id)
        XCTAssertEqual(store.library.projects.count, 1)
    }

    func testExportWritesWordAndMarkdown() throws {
        let store = ResearchStore(folder: try temporaryFolder())
        let project = store.addProject(named: "Thesis: chapter 2")
        var constructID: UUID?
        store.updateProject(project.id) { constructID = $0.addConstruct(named: "Trust")?.id }
        let id = try XCTUnwrap(constructID)
        store.updateProject(project.id) { $0.save(self.excerpt(in: $0, text: "Trust grows with use.", constructs: [id])) }

        let files = try XCTUnwrap(store.exportFiles(projectID: project.id, constructID: id))
        XCTAssertEqual(files.word.lastPathComponent, "Thesis- chapter 2 - Trust.docx")
        let markdown = try String(contentsOf: files.markdown, encoding: .utf8)
        XCTAssertTrue(markdown.contains("Trust grows with use."))
        let word = try Data(contentsOf: files.word)
        XCTAssertEqual(Array(word.prefix(2)), [0x50, 0x4B])
        XCTAssertNotNil(word.range(of: Data("word/document.xml".utf8)))
    }

    func testSessionDraftsCarryTheDocumentAndPage() throws {
        let url = try temporaryFolder().appendingPathComponent("Paper.pdf")
        try TestPDFs.data(pages: 3).write(to: url)
        let file = DocumentFile(url: url)
        let session = try DocumentSession(file: file, data: file.read(), recordID: UUID(), startPage: 0)
        let draft = session.draft(text: "A quote", pageIndex: 1)
        XCTAssertTrue(draft.isNew)
        XCTAssertEqual(draft.excerpt.documentID, session.recordID)
        XCTAssertEqual(draft.excerpt.pageIndex, 1)
        XCTAssertTrue(draft.excerpt.constructIDs.isEmpty)
    }
}
