import InkfoldCore
import PDFKit
import XCTest
@testable import Inkfold

final class Phase2Tests: XCTestCase {
    private func temporaryFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        return folder
    }

    private func annotatedDocument() -> PDFDocument {
        let document = TestPDFs.document(pages: 2)
        let page = document.page(at: 0)!
        let found = document.findString("Page 1", withOptions: []).first!
        let highlight = PDFAnnotation(bounds: found.bounds(for: page), forType: .highlight, withProperties: nil)
        page.addAnnotation(highlight)
        let note = PDFAnnotation(bounds: CGRect(x: 300, y: 300, width: 20, height: 20), forType: .text, withProperties: nil)
        note.contents = "Check this"
        document.page(at: 1)!.addAnnotation(note)
        let mapper = page.inkfoldMapper
        let ink = InkConverter.annotation(for: TestPDFs.stroke(from: CGPoint(x: 100, y: 400), to: CGPoint(x: 300, y: 420)), mapper: mapper)!
        page.addAnnotation(ink)
        return document
    }

    func testNotesListReadsHighlightsNotesAndInk() {
        let items = AnnotationList.items(in: annotatedDocument())
        XCTAssertEqual(items.filter { $0.kind == .highlight }.count, 1)
        XCTAssertEqual(items.first { $0.kind == .highlight }?.text, "Page 1")
        XCTAssertEqual(items.first { $0.kind == .note }?.text, "Check this")
        XCTAssertEqual(items.first { $0.kind == .note }?.pageIndex, 1)
        XCTAssertEqual(items.filter { $0.kind == .ink }.count, 1)
    }

    func testFlattenedCopyHasNoAnnotationsLeft() throws {
        let engine = try PDFKitEngine(data: annotatedDocument().dataRepresentation()!)
        let flattened = try XCTUnwrap(PDFDocument(data: XCTUnwrap(engine.flattenedData())))
        XCTAssertEqual(flattened.pageCount, 2)
        XCTAssertEqual(flattened.page(at: 0)!.annotations.count, 0)
        XCTAssertEqual(flattened.page(at: 1)!.annotations.count, 0)
        XCTAssertEqual(engine.document.page(at: 0)!.annotations.count, 2, "The open document keeps its annotations")
    }

    func testSavedTemplatesCanBeInsertedAndRemoved() throws {
        let store = TemplateStore(folder: try temporaryFolder())
        let source = TestPDFs.document(pages: 1, size: CGSize(width: 400, height: 600))
        let template = try XCTUnwrap(store.save(source.page(at: 0)!, name: "  Weekly review  "))
        XCTAssertEqual(template.name, "Weekly review")
        XCTAssertEqual(store.templates(), [template])
        let engine = try PDFKitEngine(data: TestPDFs.data(pages: 2))
        XCTAssertTrue(engine.insertTemplate(try XCTUnwrap(store.document(for: template)), at: 1))
        XCTAssertEqual(engine.pageCount, 3)
        assertRect(engine.document.page(at: 1)!.bounds(for: .cropBox), CGRect(x: 0, y: 0, width: 400, height: 600), tolerance: 0.5)
        store.remove(template)
        XCTAssertTrue(store.templates().isEmpty)
    }

    func testLibraryIsSharedAndBlocksOpeningAFileTwice() throws {
        let folder = try temporaryFolder()
        let store = LibraryStore(folder: folder)
        store.change { $0.recordOpen(displayName: "A.pdf", pathKey: "/a.pdf", bookmark: Data(), source: .files) }
        XCTAssertEqual(LibraryStore(folder: folder).index.records.count, 1, "Changes are written for other windows")
        XCTAssertFalse(store.isOpen("/a.pdf"))
        store.didOpen("/a.pdf", backup: nil)
        XCTAssertTrue(store.isOpen("/a.pdf"))
        store.didClose("/a.pdf", backup: nil)
        XCTAssertFalse(store.isOpen("/a.pdf"))
    }

    func testAppAllowsSeveralWindows() {
        let manifest = Bundle.main.object(forInfoDictionaryKey: "UIApplicationSceneManifest") as? [String: Any]
        XCTAssertEqual(manifest?["UIApplicationSupportsMultipleScenes"] as? Bool, true)
    }

    private func openSession(at url: URL) throws -> DocumentSession {
        let file = DocumentFile(url: url)
        return try DocumentSession(file: file, data: file.read(), recordID: UUID(), startPage: 0)
    }

    private func save(_ session: DocumentSession) {
        let done = expectation(description: "saved")
        session.saveNow { done.fulfill() }
        wait(for: [done], timeout: 10)
    }

    func testOwnSavesDoNotLookLikeChangesElsewhere() throws {
        let url = try temporaryFolder().appendingPathComponent("Mine.pdf")
        try TestPDFs.data(pages: 2).write(to: url)
        let session = try openSession(at: url)
        session.insertPage(style: .lined, at: 0, sizedLike: 0)
        save(session)
        XCTAssertEqual(session.saveState, .saved)
        session.insertPage(style: .lined, at: 0, sizedLike: 0)
        save(session)
        XCTAssertEqual(session.saveState, .saved)
        XCTAssertEqual(PDFDocument(url: url)?.pageCount, 4)
    }

    func testChangeElsewhereStopsTheSaveUntilChosen() throws {
        let url = try temporaryFolder().appendingPathComponent("Shared.pdf")
        try TestPDFs.data(pages: 2).write(to: url)
        let session = try openSession(at: url)
        let theirs = TestPDFs.data(pages: 5)
        try theirs.write(to: url)
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(30)], ofItemAtPath: url.path)
        session.insertPage(style: .lined, at: 0, sizedLike: 0)
        save(session)
        XCTAssertEqual(session.saveState, .conflict)
        XCTAssertEqual(PDFDocument(url: url)?.pageCount, 5, "Their version is left alone")
        session.saveMineOverConflict()
        let done = expectation(description: "overwritten")
        session.saveNow { done.fulfill() }
        wait(for: [done], timeout: 10)
        XCTAssertEqual(session.saveState, .saved)
        XCTAssertEqual(PDFDocument(url: url)?.pageCount, 3)
    }
}
