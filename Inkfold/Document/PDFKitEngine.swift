import InkfoldCore
import PDFKit
import UIKit

enum TextMarkupKind: String, CaseIterable, Identifiable {
    case highlight
    case underline
    case strikeOut

    var id: String { rawValue }

    var title: String {
        switch self {
        case .highlight: return "Highlight"
        case .underline: return "Underline"
        case .strikeOut: return "Strikethrough"
        }
    }

    var systemImage: String {
        switch self {
        case .highlight: return "highlighter"
        case .underline: return "underline"
        case .strikeOut: return "strikethrough"
        }
    }

    var subtype: PDFAnnotationSubtype {
        switch self {
        case .highlight: return .highlight
        case .underline: return .underline
        case .strikeOut: return .strikeOut
        }
    }
}

final class PDFKitEngine: PDFEngine {
    let document: PDFDocument
    private var sourceDocuments: [PDFDocument] = []

    init(data: Data) throws {
        guard let document = PDFDocument(data: data) else {
            throw DocumentFileError.notAPDF
        }
        guard !document.isLocked else {
            throw DocumentFileError.passwordProtected
        }
        self.document = document
    }

    var pageCount: Int { document.pageCount }

    @discardableResult
    func insertBlankPage(style: PaperStyle, at index: Int, sizedLike referenceIndex: Int?) -> Bool {
        let reference = referenceIndex.flatMap { document.page(at: $0) }
        let size = reference?.inkfoldMapper.displaySize ?? CGSize(width: 612, height: 792)
        guard let page = PageFactory.templatePage(style: style, displaySize: size, keepingSourceIn: &sourceDocuments) else {
            return false
        }
        document.insert(page, at: min(max(index, 0), pageCount))
        return true
    }

    func splitPage(at index: Int, mode: SplitMode, style: PaperStyle) -> Bool {
        guard let page = document.page(at: index) else { return false }
        if mode == .notesPageAfter {
            return insertBlankPage(style: style, at: index + 1, sizedLike: index)
        }
        if mode == .extendDown {
            let height = page.inkfoldMapper.displaySize.height
            return insertGap(atPage: index, displayY: height, height: height, style: style)
        }
        let outputs = SplitPlanner.plan(mode: mode, pageBox: page.bounds(for: .cropBox), rotation: page.rotation)
        let pages = PageFactory.pages(splitting: page, into: outputs, style: style, keepingSourceIn: &sourceDocuments)
        guard !pages.isEmpty, pages.count == outputs.count else { return false }
        document.removePage(at: index)
        for (offset, newPage) in pages.enumerated() {
            document.insert(newPage, at: index + offset)
        }
        return true
    }

    /// Opens a band of writing space `height` points tall at `displayY` on the
    /// page, pushing what is below it down, across the page or in one column
    /// as far as `columnEnd`. `ink` is the handwriting to move with the page.
    func insertGap(atPage index: Int, displayY: CGFloat, height: CGFloat, column: ClosedRange<Double>? = nil, columnEnd: Double? = nil, style: PaperStyle, ink: [PDFAnnotation] = []) -> Bool {
        guard let page = document.page(at: index), height > 0 else { return false }
        let plan = GapPlanner.plan(pageBox: page.bounds(for: .cropBox), rotation: page.rotation, atDisplayY: Double(displayY), height: Double(height), column: column, columnEnd: columnEnd)
        guard let newPage = PageComposer.page(applying: plan, to: page, ink: ink, style: style, keepingSourceIn: &sourceDocuments) else { return false }
        let spaces = page.addedSpaces.filter { $0.rotation == plan.rotation }
        mark(newPage, with: GapPlanner.spaces(
            spaces, afterOpeningAt: Double(plan.writingArea.minY), height: Double(height),
            column: column, columnEnd: columnEnd, rotation: plan.rotation, pageWidth: Double(plan.mapper.displaySize.width)
        ))
        replacePage(at: index, with: newPage)
        return true
    }

    /// Takes added lines out of a page, so what they pushed down goes back up.
    /// Content below their columns stays put if something was written in the
    /// room they left there.
    func removeSpace(_ space: AddedSpace, atPage index: Int, ink: [PDFAnnotation]) -> Bool {
        guard let page = document.page(at: index) else { return false }
        let box = page.bounds(for: .cropBox)
        let mapper = PageSpaceMapper(pageBox: box, rotation: space.rotation)
        let width = Double(mapper.displaySize.width)
        let strips = GapPlanner.emptyStrips(beside: space, pageWidth: width).map { $0.insetBy(dx: 1, dy: 1) }
        let closes = strips.isEmpty || !contents(of: page, ink: ink, mapper: mapper).contains { item in
            strips.contains { $0.intersects(item) }
        }
        let plan = GapPlanner.plan(removing: space, pageBox: box, closingBelow: closes)
        guard let newPage = PageComposer.page(applying: plan, to: page, ink: ink, style: .blank, keepingSourceIn: &sourceDocuments) else { return false }
        let spaces = page.addedSpaces.filter { $0.rotation == space.rotation }
        mark(newPage, with: GapPlanner.spaces(spaces, afterRemoving: space, closingBelow: closes, pageWidth: width))
        replacePage(at: index, with: newPage)
        return true
    }

    /// The handwriting, notes and highlights that taking `space` out would remove.
    func markup(in space: AddedSpace, atPage index: Int, ink: [PDFAnnotation]) -> [PDFAnnotation] {
        guard let page = document.page(at: index) else { return [] }
        let plan = GapPlanner.plan(removing: space, pageBox: page.bounds(for: .cropBox))
        return (page.annotations + ink).filter { annotation in
            annotation.type != "Popup" && !annotation.isInkfoldRecord && PageComposer.isRemoved(annotation, by: plan)
        }
    }

    @discardableResult
    func replacePage(at index: Int, with page: PDFPage) -> Bool {
        guard index >= 0, index < pageCount else { return false }
        document.removePage(at: index)
        document.insert(page, at: index)
        return true
    }

    private func mark(_ page: PDFPage, with spaces: [AddedSpace]) {
        let box = page.bounds(for: .cropBox)
        spaces.forEach { page.addAnnotation(SpaceMarker.annotation(for: $0, pageBox: box)) }
    }

    /// The boxes of everything printed, drawn or written on a page, as `mapper` shows it.
    private func contents(of page: PDFPage, ink: [PDFAnnotation], mapper: PageSpaceMapper) -> [CGRect] {
        let markup = (page.annotations + ink).filter { $0.type != "Popup" && !$0.isInkfoldRecord }.map(\.bounds)
        let shown = page.inkfoldMapper
        let found = PictureFinder.find(on: page)
        let printed = GapPlanner.pictures(in: found.images + found.shapes, pageHeight: Double(shown.displaySize.height))
            + found.texts.map { CGRect(x: $0.x, y: $0.y - 1, width: 1, height: 1) }
        return (markup + printed.map { shown.toPDF($0) }).map { mapper.toDisplay($0) }
    }

    func duplicatePage(at index: Int) -> Bool {
        guard let page = document.page(at: index), let copy = page.copy() as? PDFPage else { return false }
        document.insert(copy, at: index + 1)
        return true
    }

    func rotatePage(at index: Int, clockwise: Bool) -> Bool {
        guard let page = document.page(at: index) else { return false }
        page.rotation = PageSpaceMapper.normalize(page.rotation + (clockwise ? 90 : -90))
        return true
    }

    func deletePage(at index: Int) -> Bool {
        guard pageCount > 1, index >= 0, index < pageCount else { return false }
        document.removePage(at: index)
        return true
    }

    func movePage(from source: Int, to destination: Int) -> Bool {
        guard source != destination, let page = document.page(at: source), destination >= 0, destination < pageCount else {
            return false
        }
        document.removePage(at: source)
        document.insert(page, at: destination)
        return true
    }

    func pagesWithoutText() -> [Int] {
        (0..<pageCount).filter { index in
            document.page(at: index).map { !TextRecognizer.hasTextLayer($0) } ?? false
        }
    }

    func addTextLayer(_ lines: [RecognizedLine], toPageAt index: Int) -> Bool {
        guard !lines.isEmpty, let page = document.page(at: index),
              let rebuilt = TextLayerWriter.page(addingText: lines, to: page) else { return false }
        sourceDocuments.append(rebuilt.source)
        document.removePage(at: index)
        document.insert(rebuilt.page, at: index)
        return true
    }

    func serialized() -> Data? {
        document.dataRepresentation()
    }

    /// A copy with every annotation drawn into the page content, for sharing
    /// with apps that show annotations badly or let others edit them.
    func flattenedData() -> Data? {
        document.dataRepresentation(options: [PDFDocumentWriteOption.burnInAnnotationsOption: true])
    }

    func insertTemplate(_ template: PDFDocument, at index: Int) -> Bool {
        guard let page = template.page(at: 0)?.copy() as? PDFPage else { return false }
        sourceDocuments.append(template)
        document.insert(page, at: min(max(index, 0), pageCount))
        return true
    }

    func addTextMarkup(_ kind: TextMarkupKind, selection: PDFSelection, color: UIColor) -> [PlacedAnnotation] {
        var added: [PlacedAnnotation] = []
        let group = UUID().uuidString
        for line in selection.selectionsByLine() {
            for page in line.pages {
                let bounds = line.bounds(for: page)
                guard bounds.width > 0.5, bounds.height > 0.5 else { continue }
                let annotation = PDFAnnotation(bounds: bounds, forType: kind.subtype, withProperties: nil)
                annotation.color = kind == .highlight ? color.withAlphaComponent(0.5) : color
                annotation.quadrilateralPoints = [
                    NSValue(cgPoint: CGPoint(x: 0, y: bounds.height)),
                    NSValue(cgPoint: CGPoint(x: bounds.width, y: bounds.height)),
                    NSValue(cgPoint: CGPoint(x: 0, y: 0)),
                    NSValue(cgPoint: CGPoint(x: bounds.width, y: 0))
                ]
                annotation.userName = InkKeys.author
                annotation.setValue(group, forAnnotationKey: HighlightReader.groupKey)
                page.addAnnotation(annotation)
                added.append(PlacedAnnotation(page: page, annotation: annotation))
            }
        }
        return added
    }

    func addNote(text: String, at point: CGPoint, on page: PDFPage) -> PlacedAnnotation {
        let side: CGFloat = 22
        let bounds = CGRect(x: point.x - side / 2, y: point.y - side / 2, width: side, height: side)
        let note = PDFAnnotation(bounds: bounds, forType: .text, withProperties: nil)
        note.contents = text
        note.iconType = .comment
        note.color = UIColor(red: 1, green: 0.84, blue: 0.04, alpha: 1)
        note.userName = InkKeys.author
        page.addAnnotation(note)
        return PlacedAnnotation(page: page, annotation: note)
    }
}

struct PlacedAnnotation {
    let page: PDFPage
    let annotation: PDFAnnotation
}
