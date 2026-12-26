import InkfoldCore
import PDFKit
import XCTest
@testable import Inkfold

/// The themes page: reading highlights out of PDFs, and tagging from the page.
final class ThemesPageTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
    }

    private static let lines = ["Hybrid work changes ties", "between colleagues who", "rarely meet in person", "A separate thought here"]

    private func engine() throws -> PDFKitEngine {
        let data = UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: TestPDFs.letter)).pdfData { context in
            context.beginPage()
            for (index, line) in Self.lines.enumerated() {
                (line as NSString).draw(at: CGPoint(x: 72, y: 100 + CGFloat(index) * 24), withAttributes: [.font: UIFont.systemFont(ofSize: 18)])
            }
        }
        return try PDFKitEngine(data: data)
    }

    private func highlight(_ range: ClosedRange<Int>, in engine: PDFKitEngine) throws {
        let page = try XCTUnwrap(engine.document.page(at: 0))
        let top = 792 - (100 + CGFloat(range.lowerBound) * 24) - 4
        let bottom = 792 - (100 + CGFloat(range.upperBound) * 24) - 16
        let selection = try XCTUnwrap(page.selection(for: CGRect(x: 60, y: bottom, width: 490, height: top - bottom)))
        XCTAssertFalse(engine.addTextMarkup(.highlight, selection: selection, color: .yellow).isEmpty)
    }

    private func savedPDF(named name: String) throws -> (url: URL, record: DocumentRecord) {
        let engine = try engine()
        try highlight(0...2, in: engine)
        try highlight(3...3, in: engine)
        let url = folder.appendingPathComponent(name)
        try XCTUnwrap(engine.serialized()).write(to: url)
        let bookmark = try XCTUnwrap(DocumentFile(url: url).makeBookmark())
        return (url, DocumentRecord(displayName: name, pathKey: url.path, bookmark: bookmark, source: .files))
    }

    private func check(_ store: HighlightStore, _ records: [DocumentRecord]) {
        let done = expectation(description: "Checked")
        store.check(records) { done.fulfill() }
        wait(for: [done], timeout: 20)
    }

    func testTwoHighlightsOnTouchingLinesStaySeparateAfterSaving() throws {
        let engine = try engine()
        try highlight(0...2, in: engine)
        try highlight(3...3, in: engine)
        let reopened = try XCTUnwrap(PDFDocument(data: try XCTUnwrap(engine.serialized())))
        let found = HighlightReader.highlights(in: reopened).map(\.text)
        XCTAssertEqual(found, ["Hybrid work changes ties between colleagues who rarely meet in person", "A separate thought here"])
    }

    func testAHighlightFromAnotherAppReadsEveryLine() throws {
        let engine = try engine()
        let page = try XCTUnwrap(engine.document.page(at: 0))
        let bounds = CGRect(x: 70, y: 792 - 146, width: 300, height: 46)
        let annotation = PDFAnnotation(bounds: bounds, forType: .highlight, withProperties: nil)
        let rows: [CGFloat] = [24, 0]
        annotation.quadrilateralPoints = rows.flatMap { y -> [NSValue] in
            let corners: [CGPoint] = [
                CGPoint(x: 0, y: y + 22), CGPoint(x: 300, y: y + 22),
                CGPoint(x: 0, y: y), CGPoint(x: 300, y: y)
            ]
            return corners.map { NSValue(cgPoint: $0) }
        }
        page.addAnnotation(annotation)
        XCTAssertEqual(HighlightReader.highlights(in: engine.document).map(\.text), ["Hybrid work changes ties between colleagues who"])
    }

    func testHighlightsAreReadFromLibraryPDFsAndKeptWhenAFileGoes() throws {
        let first = try savedPDF(named: "First.pdf")
        let second = try savedPDF(named: "Second.pdf")
        let store = HighlightStore(folder: folder)
        check(store, [first.record, second.record])
        XCTAssertEqual(store.index.untagged(in: nil).count, 4)
        XCTAssertTrue(store.unchecked.isEmpty)

        try FileManager.default.removeItem(at: first.url)
        let reopened = HighlightStore(folder: folder)
        check(reopened, [first.record, second.record])
        XCTAssertEqual(reopened.index.untagged(in: nil).count, 4)
        XCTAssertEqual(reopened.unchecked.map(\.name), ["First.pdf"])
        XCTAssertEqual(reopened.unchecked.first?.hasEarlierHighlights, true)

        reopened.forget(first.record.id)
        XCTAssertEqual(reopened.index.untagged(in: nil).count, 2)
    }

    private func page() throws -> (model: ThemesPageModel, research: ResearchStore) {
        let research = ResearchStore(folder: folder)
        let highlights = HighlightStore(folder: folder)
        check(highlights, [try savedPDF(named: "Paper.pdf").record])
        return (ThemesPageModel(research: research, highlights: highlights), research)
    }

    func testTaggingAnUntaggedHighlightMovesOnToTheNext() throws {
        let (model, research) = try page()
        XCTAssertEqual(model.selection, .untagged)
        XCTAssertEqual(model.visible.count, 2)
        let first = try XCTUnwrap(model.current)
        let theme = try XCTUnwrap(model.addTheme(named: "Remote ties"))
        model.setTheme(theme.id, isOn: true)
        model.edit { $0.subtopic = " Distance "; $0.note = "Use in chapter 3" }
        XCTAssertTrue(model.currentHasChanges)
        model.save()

        XCTAssertEqual(model.visible.count, 1)
        XCTAssertNotEqual(model.current?.id, first.id)
        XCTAssertEqual(model.savedMessage, "Saved to Remote ties")
        let saved = try XCTUnwrap(research.currentProject?.excerpts(for: theme.id).first)
        XCTAssertEqual(saved.text, first.text)
        XCTAssertEqual(saved.subtopic, "Distance")
        XCTAssertEqual(saved.note, "Use in chapter 3")
        XCTAssertGreaterThan(saved.createdAt, .distantPast)

        model.select(.theme(theme.id))
        XCTAssertEqual(model.subtopics, ["Distance"])
        model.removeCurrent()
        XCTAssertEqual(model.untagged.count, 2)
    }

    func testEditsSurviveMovingToAnotherCard() throws {
        let (model, _) = try page()
        let first = model.visible[0]
        model.edit { $0.note = "Half written" }
        model.pick(model.visible[1])
        XCTAssertEqual(model.current?.note, "")
        model.pick(first)
        XCTAssertEqual(model.current?.note, "Half written")
        model.edit { $0.note = "" }
        XCTAssertTrue(model.drafts.isEmpty)
    }

    func testFilteringBySubtopic() throws {
        let (model, research) = try page()
        let theme = try XCTUnwrap(model.addTheme(named: "Ties"))
        let project = try XCTUnwrap(research.currentProject)
        for (text, subtopic) in [("One", "Cost"), ("Two", "Trust"), ("Three", "")] {
            research.save(Excerpt(documentID: UUID(), documentName: "A.pdf", pageIndex: 0, text: text, constructIDs: [theme.id], subtopic: subtopic), in: project.id)
        }
        model.select(.theme(theme.id))
        XCTAssertEqual(model.subtopics, ["Cost", "Trust"])
        model.filter(by: "Trust")
        XCTAssertEqual(model.visible.map(\.text), ["Two"])
        XCTAssertEqual(model.current?.text, "Two")
        model.edit { $0.subtopic = "Cost" }
        model.save()
        XCTAssertNil(model.subtopic, "The filter stayed on a subtopic nothing uses any more")
        XCTAssertEqual(model.visible.count, 3)
    }

    func testProbe() throws {
        continueAfterFailure = true
        var report = ["cores \(ProcessInfo.processInfo.activeProcessorCount)"]
        for (name, qos, load) in [("utility idle", DispatchQoS.utility, 0), ("utility busy", .utility, 24), ("initiated busy", .userInitiated, 24)] {
            HighlightStore.probeQoS = qos
            let stop = ProbeFlag()
            for _ in 0..<load {
                let thread = Thread { while !stop.isSet { _ = sin(Double.random(in: 0...1)) } }
                thread.qualityOfService = .userInitiated
                thread.start()
            }
            var times: [TimeInterval] = []
            var odd: [String] = []
            for round in 0..<(load == 0 ? 40 : 12) {
                let saved = try savedPDF(named: "Round \(name) \(round).pdf")
                let store = HighlightStore(folder: folder.appendingPathComponent(UUID().uuidString))
                let done = expectation(description: "Checked")
                let start = Date()
                store.check([saved.record]) { done.fulfill() }
                let result = XCTWaiter().wait(for: [done], timeout: 60)
                times.append(Date().timeIntervalSince(start))
                let model = ThemesPageModel(research: ResearchStore(folder: folder.appendingPathComponent(UUID().uuidString)), highlights: store)
                if model.visible.count != 2 || result != .completed {
                    odd.append("round \(round): \(model.visible.map(\.text)) \(store.unchecked) \(result.rawValue) selection \(model.selection) project \(model.project?.name ?? "none")")
                }
            }
            stop.isSet = true
            times.sort()
            report.append("\(name): median \(times[times.count / 2]) max \(times.last ?? 0) odd \(odd.count) \(odd.prefix(3))")
        }
        XCTFail("PROBE " + report.joined(separator: " | "))
    }
}

private final class ProbeFlag: @unchecked Sendable {
    var isSet = false
}
