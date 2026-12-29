import XCTest
@testable import InkfoldCore

final class SavedFileTests: XCTestCase {
    private var folder: URL!
    private var url: URL { folder.appendingPathComponent("list.json") }

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
    }

    private func names() throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
    }

    func testAMissingFileIsNotUnreadable() throws {
        let file = SavedFile<[String]>(url: url)
        XCTAssertNil(file.load())
        XCTAssertFalse(file.isUnreadable)
        XCTAssertTrue(file.save(["a"]))
        XCTAssertEqual(try names(), ["list.json"])
        XCTAssertEqual(SavedFile<[String]>(url: url).load(), ["a"])
    }

    func testAnUnreadableFileIsSetAsideOnceAndKeepsItsContents() throws {
        let broken = Data("[\"a\", ".utf8)
        try broken.write(to: url)
        let file = SavedFile<[String]>(url: url)
        XCTAssertNil(file.load())
        XCTAssertTrue(file.isUnreadable)
        XCTAssertEqual(try names(), ["list.json"])

        XCTAssertTrue(file.save(["b"]))
        XCTAssertTrue(file.save(["b", "c"]))
        let kept = try names().filter { $0.hasPrefix("list-kept-") }
        XCTAssertEqual(kept.count, 1)
        XCTAssertEqual(try Data(contentsOf: folder.appendingPathComponent(XCTUnwrap(kept.first))), broken)
        XCTAssertEqual(SavedFile<[String]>(url: url).load(), ["b", "c"])
        XCTAssertTrue(file.readableAgain().isEmpty)
    }

    func testAFileSetAsideIsReturnedOnceItCanBeRead() throws {
        let aside = folder.appendingPathComponent("list-kept-1.json")
        try JSONEncoder().encode(["old"]).write(to: aside)
        let found = SavedFile<[String]>(url: url).readableAgain()
        XCTAssertEqual(found.map { $0.value }, [["old"]])
        XCTAssertEqual(found.map { $0.url.lastPathComponent }, ["list-kept-1.json"])
    }

    func testRestoringAddsOnlyMissingProjects() {
        let shared = ResearchProject(name: "Both")
        let old = ResearchProject(name: "Old")
        var library = ResearchLibrary(projects: [shared])
        library.restore(ResearchLibrary(projects: [shared, old]))
        XCTAssertEqual(library.projects.map(\.id), [shared.id, old.id])
    }
}
