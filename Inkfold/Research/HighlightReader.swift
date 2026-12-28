import InkfoldCore
import PDFKit

/// Reads the whole highlights in a PDF, joining the lines of each into one passage.
enum HighlightReader {
    /// Ties the lines of one highlight together, since each line is its own annotation.
    static let groupKey = PDFAnnotationKey(rawValue: "/InkfoldGroup")

    static func highlights(in document: PDFDocument) -> [FoundHighlight] {
        (0..<document.pageCount).flatMap { index -> [FoundHighlight] in
            autoreleasepool {
                document.page(at: index).map { highlights(on: $0, pageIndex: index) } ?? []
            }
        }
    }

    private static func highlights(on page: PDFPage, pageIndex: Int) -> [FoundHighlight] {
        let lines = page.annotations
            .filter { $0.type == "Highlight" }
            .enumerated()
            .flatMap { self.lines(of: $0.element, order: $0.offset) }
        guard !lines.isEmpty else { return [] }
        let shownText = ShownText()
        return HighlightGrouping.passages(in: lines).compactMap { passage in
            let text = PassageText.joined(passage.map { self.text(in: lines[$0].rect, on: page, shownText) })
            return text.isEmpty ? nil : FoundHighlight(pageIndex: pageIndex, text: text)
        }
    }

    /// Other apps save a highlight as one annotation with a box per line, so each
    /// of those is already whole and never joins a neighbour.
    private static func lines(of annotation: PDFAnnotation, order: Int) -> [HighlightLine] {
        var group = annotation.value(forAnnotationKey: groupKey) as? String
        if group == nil, annotation.userName != InkKeys.author {
            group = "annotation \(order)"
        }
        let colour = annotation.color.cgColor.components?.map { String(format: "%.2f", $0) }.joined(separator: " ") ?? ""
        return boxes(of: annotation).map { HighlightLine(rect: $0, group: group, colour: colour) }
    }

    private static func boxes(of annotation: PDFAnnotation) -> [CGRect] {
        let points = (annotation.quadrilateralPoints ?? []).map(\.cgPointValue)
        guard points.count >= 4 else { return [annotation.bounds] }
        return stride(from: 0, to: points.count - 3, by: 4).map { start in
            let corners = points[start..<(start + 4)]
            let xs = corners.map(\.x)
            let ys = corners.map(\.y)
            let minX = xs.min() ?? 0
            let minY = ys.min() ?? 0
            return CGRect(x: minX, y: minY, width: (xs.max() ?? 0) - minX, height: (ys.max() ?? 0) - minY)
                .offsetBy(dx: annotation.bounds.minX, dy: annotation.bounds.minY)
        }
    }

    private static func text(in box: CGRect, on page: PDFPage, _ shownText: ShownText) -> String {
        shownText.words(in: box.insetBy(dx: 0, dy: box.height * 0.25), on: page) ?? ""
    }
}
