#if DEBUG
import InkfoldCore
import PDFKit
import UIKit

/// Four short PDFs with tagged and untagged highlights, for screen tests of the
/// themes page. The `-InkfoldThemesSample` launch argument swaps the app's lists
/// for these, in a folder made fresh on each launch.
enum ThemesFixture {
    static let launchArgument = "-InkfoldThemesSample"

    static let folder: URL? = ProcessInfo.processInfo.arguments.contains(launchArgument) ? make() : nil

    private struct Passage {
        let file: String
        let page: Int
        let text: String
        var themes: [String] = []
        var subtopic = ""
        var note = ""
    }

    private static let themes = ["Interactive planning", "Planning horizon", "AI usage depth", "Feedback and learning", "Adoption barriers"]

    private static let passages = [
        Passage(
            file: "AI usage depth survey items.pdf", page: 2,
            text: "Teams that used the assistant only for drafting rarely changed how they planned their work.",
            themes: ["AI usage depth", "Interactive planning"], subtopic: "Breadth of use",
            note: "Shallow use, no change to planning. Compare with the heavy users."
        ),
        Passage(
            file: "Interactive planning article.pdf", page: 6,
            text: "Planning is treated here as a continuous process in which the people affected design the future they want, rather than forecast one.",
            themes: ["Interactive planning", "AI usage depth"], note: "Core definition for chapter 2."
        ),
        Passage(
            file: "Interactive planning article.pdf", page: 11,
            text: "Depth was measured by how many distinct task types each person used the tool for in a typical week.",
            themes: ["AI usage depth"], subtopic: "Measurement", note: "Possible measure. Check the scale they used."
        ),
        Passage(
            file: "Adoption interviews.pdf", page: 5,
            text: "Harder tasks were handed to the assistant only after months of simple ones.",
            themes: ["AI usage depth"], subtopic: "Task complexity"
        ),
        Passage(
            file: "Adoption interviews.pdf", page: 2,
            text: "Several managers said they stopped after the first wrong answer.",
            themes: ["Adoption barriers"]
        ),
        Passage(
            file: "Planning horizon study.pdf", page: 3,
            text: "Most teams looked no further than the end of the current quarter.",
            themes: ["Planning horizon"]
        ),
        Passage(
            file: "Planning horizon study.pdf", page: 4,
            text: "Longer projects were planned in shorter steps once feedback arrived every week.",
            themes: ["Planning horizon", "Feedback and learning"]
        ),
        Passage(
            file: "Interactive planning article.pdf", page: 8,
            text: "The plan is never finished, because the world it describes keeps moving."
        ),
        Passage(
            file: "Adoption interviews.pdf", page: 3,
            text: "Nobody could say who was allowed to approve what it wrote."
        )
    ]

    private static func make() -> URL? {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("InkfoldThemesSample", isDirectory: true)
        try? FileManager.default.removeItem(at: folder)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            var library = LibraryIndex()
            var research = ResearchLibrary()
            var project = research.addProject(named: "Thesis")
            themes.forEach { project.addConstruct(named: $0) }
            for (file, group) in Dictionary(grouping: passages, by: \.file).sorted(by: { $0.key < $1.key }) {
                let url = folder.appendingPathComponent(file)
                try pdf(titled: file, passages: group)?.write(to: url)
                let bookmark = DocumentFile(url: url).makeBookmark() ?? Data()
                let record = library.recordOpen(displayName: file, pathKey: url.standardizedFileURL.path, bookmark: bookmark, source: .files)
                for passage in group where !passage.themes.isEmpty {
                    let ids = passage.themes.compactMap { name in project.constructs.first { $0.name == name }?.id }
                    ids.forEach { project.addSubtopic(passage.subtopic, to: $0) }
                    project.save(Excerpt(
                        documentID: record.id, documentName: file, pageIndex: passage.page - 1, text: passage.text,
                        constructIDs: ids, subtopic: passage.subtopic, note: passage.note
                    ))
                }
            }
            research.update(project.id) { $0 = project }
            try JSONEncoder().encode(library).write(to: folder.appendingPathComponent("library.json"))
            try JSONEncoder().encode(research).write(to: folder.appendingPathComponent("research.json"))
            return folder
        } catch {
            return nil
        }
    }

    private static func pdf(titled title: String, passages: [Passage]) -> Data? {
        let page = CGRect(x: 0, y: 0, width: 612, height: 792)
        let box = CGRect(x: 72, y: 160, width: 468, height: 120)
        let last = passages.map(\.page).max() ?? 1
        let data = UIGraphicsPDFRenderer(bounds: page).pdfData { context in
            for number in 1...last {
                context.beginPage()
                ("\(title), page \(number)" as NSString).draw(at: CGPoint(x: 72, y: 72), withAttributes: [.font: UIFont.systemFont(ofSize: 14)])
                for passage in passages where passage.page == number {
                    (passage.text as NSString).draw(in: box, withAttributes: [.font: UIFont.systemFont(ofSize: 18)])
                }
            }
        }
        guard let engine = try? PDFKitEngine(data: data) else { return nil }
        let area = CGRect(x: box.minX, y: page.height - box.maxY, width: box.width, height: box.height)
        for passage in passages {
            guard let selection = engine.document.page(at: passage.page - 1)?.selection(for: area) else { continue }
            _ = engine.addTextMarkup(.highlight, selection: selection, color: .systemYellow)
        }
        return engine.serialized()
    }
}
#endif
