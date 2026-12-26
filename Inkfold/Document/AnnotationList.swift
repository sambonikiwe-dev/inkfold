import InkfoldCore
import PDFKit

/// Reads every note, highlight and stroke in a document for the notes and
/// highlights list, including ones made in other PDF apps.
enum AnnotationList {
    static func items(in document: PDFDocument) -> [SummaryItem] {
        var items: [SummaryItem] = []
        let shownText = ShownText()
        for pageIndex in 0..<document.pageCount {
            guard let page = document.page(at: pageIndex) else { continue }
            let sorted = page.annotations.sorted { first, second in
                if abs(first.bounds.maxY - second.bounds.maxY) > 2 {
                    return first.bounds.maxY > second.bounds.maxY
                }
                return first.bounds.minX < second.bounds.minX
            }
            for (order, annotation) in sorted.enumerated() {
                guard let kind = kind(of: annotation) else { continue }
                items.append(SummaryItem(pageIndex: pageIndex, order: order, kind: kind, text: text(of: annotation, kind: kind, on: page, shownText)))
            }
        }
        return items
    }

    static func kind(of annotation: PDFAnnotation) -> AnnotationKind? {
        switch annotation.type {
        case "Highlight": return .highlight
        case "Underline": return .underline
        case "StrikeOut": return .strikeOut
        case "Text", "FreeText": return .note
        case "Ink": return .ink
        default: return nil
        }
    }

    private static func text(of annotation: PDFAnnotation, kind: AnnotationKind, on page: PDFPage, _ shownText: ShownText) -> String {
        switch kind {
        case .note:
            return annotation.contents ?? ""
        case .ink:
            return ""
        case .highlight, .underline, .strikeOut:
            let area = annotation.bounds.insetBy(dx: 0, dy: annotation.bounds.height * 0.25)
            return (shownText.words(in: area, on: page) ?? annotation.contents ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }
}

/// Page templates the user saved from their own pages, kept as one-page PDFs.
final class TemplateStore {
    struct Template: Codable, Identifiable, Equatable {
        var id: UUID
        var name: String
        var createdAt: Date
    }

    static let shared = TemplateStore()

    private let folder: URL
    private let indexURL: URL

    init(folder: URL? = nil) {
        let base = folder ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Templates", isDirectory: true)
        self.folder = base
        indexURL = base.appendingPathComponent("index.json")
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
    }

    func templates() -> [Template] {
        guard let data = try? Data(contentsOf: indexURL),
              let list = try? JSONDecoder().decode([Template].self, from: data) else { return [] }
        return list.filter { FileManager.default.fileExists(atPath: url(for: $0).path) }
    }

    @discardableResult
    func save(_ page: PDFPage, name: String) -> Template? {
        guard let copy = page.copy() as? PDFPage else { return nil }
        let document = PDFDocument()
        document.insert(copy, at: 0)
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let template = Template(id: UUID(), name: trimmed.isEmpty ? "My template" : trimmed, createdAt: Date())
        guard let data = document.dataRepresentation(), (try? data.write(to: url(for: template), options: .atomic)) != nil else {
            return nil
        }
        write(templates() + [template])
        return template
    }

    func remove(_ template: Template) {
        try? FileManager.default.removeItem(at: url(for: template))
        write(templates().filter { $0.id != template.id })
    }

    func document(for template: Template) -> PDFDocument? {
        PDFDocument(url: url(for: template))
    }

    private func url(for template: Template) -> URL {
        folder.appendingPathComponent("\(template.id.uuidString).pdf")
    }

    private func write(_ list: [Template]) {
        guard let data = try? JSONEncoder().encode(list) else { return }
        try? data.write(to: indexURL, options: .atomic)
    }
}
