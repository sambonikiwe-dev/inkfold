import CryptoKit
import InkfoldCore
import PDFKit
import UIKit

/// Builds pages with added lines from the original page, kept inside the PDF if
/// it is small, and otherwise rebuilt from what the page shows. An original's
/// `lines` are set only if it already holds text that doesn't show.
enum PageComposer {
    static let key = PDFAnnotationKey(rawValue: "/InkfoldOriginal")
    static let recipeKey = PDFAnnotationKey(rawValue: "/InkfoldRecipe")
    static let largestStored = 750_000

    struct Original {
        let document: PDFDocument
        let page: PDFPage
        let recipe: PageRecipe
        let data: Data
        let lines: [ShownText.Line]?
    }

    private struct Record: Codable {
        var recipe: PageRecipe
        var lines: [ShownText.Line]
        var stamp: String
    }

    private final class Kept {
        let original: Original

        init(_ original: Original) {
            self.original = original
        }
    }

    private static let kept = NSMapTable<PDFPage, Kept>.weakToStrongObjects()

    static func isRecord(_ annotation: PDFAnnotation) -> Bool {
        annotation.value(forAnnotationKey: recipeKey) is String || annotation.value(forAnnotationKey: key) is String
    }

    private static func record(for page: PDFPage) -> (record: Record, annotation: PDFAnnotation)? {
        for annotation in page.annotations {
            guard let text = annotation.value(forAnnotationKey: recipeKey) as? String,
                  let record = try? JSONDecoder().decode(Record.self, from: Data(text.utf8)),
                  record.stamp == stamp(of: page) else { continue }
            return (record, annotation)
        }
        return nil
    }

    /// The lines of text that show on a page with added lines, or nil when the
    /// page has none or its content was changed since.
    static func shownLines(on page: PDFPage) -> [ShownText.Line]? {
        record(for: page)?.record.lines
    }

    /// The original stored with a page, if it was small enough to keep.
    static func stored(for page: PDFPage) -> Original? {
        guard let (record, annotation) = record(for: page),
              let text = annotation.value(forAnnotationKey: key) as? String, let data = Data(base64Encoded: text) else { return nil }
        return open(data, recipe: record.recipe, lines: nil)
    }

    private static func open(_ data: Data, recipe: PageRecipe?, lines: [ShownText.Line]?) -> Original? {
        guard let document = PDFDocument(data: data), let page = document.page(at: 0) else { return nil }
        let whole = PageRecipe.whole(page.bounds(for: .cropBox))
        return Original(document: document, page: page, recipe: recipe ?? whole, data: data, lines: lines)
    }

    /// The page itself as an original, for a page with nothing stored.
    private static func original(from page: PDFPage) -> Original? {
        guard let copy = page.copy() as? PDFPage else { return nil }
        copy.annotations.forEach(copy.removeAnnotation)
        let document = PDFDocument()
        document.insert(copy, at: 0)
        return document.dataRepresentation().flatMap { open($0, recipe: nil, lines: shownLines(on: page)) }
    }

    /// The page after `plan`, with its annotations and `ink`, the handwriting kept
    /// off an open page, moved to match or taken out. The caller writes the
    /// records of added lines at the plan's rotation again.
    static func page(
        applying plan: GapPlan,
        to page: PDFPage,
        ink: [PDFAnnotation],
        style: PaperStyle,
        keepingSourceIn sources: inout [PDFDocument]
    ) -> PDFPage? {
        guard !plan.pieces.isEmpty,
              let original = kept.object(forKey: page)?.original ?? stored(for: page) ?? original(from: page) else { return nil }
        let recipe = original.recipe.applying(plan, style: style)
        let box = original.page.bounds(for: .cropBox)
        let isSameSize = abs(plan.pageBox.width - box.width) < 0.05 && abs(plan.pageBox.height - box.height) < 0.05
        let result: PDFPage
        var offset = CGPoint.zero
        if isSameSize, let shift = recipe.wholeShift(of: box) {
            guard let fresh = PDFDocument(data: original.data), let first = fresh.page(at: 0) else { return nil }
            result = first
            offset = CGPoint(x: -shift.x, y: -shift.y)
            sources.append(fresh)
            if let lines = original.lines, let record = makeRecord(recipe: .whole(box), lines: lines, for: first) {
                first.addAnnotation(record)
            }
        } else {
            guard let drawn = draw(recipe, from: original.page, pageBox: plan.pageBox), let first = drawn.page(at: 0) else { return nil }
            result = first
            sources.append(drawn)
            let next = Original(document: original.document, page: original.page, recipe: recipe, data: original.data, lines: original.lines)
            kept.setObject(Kept(next), forKey: first)
            if let record = makeRecord(of: next, for: first) {
                first.addAnnotation(record)
            }
        }
        result.rotation = page.rotation
        let oldBox = page.bounds(for: .cropBox)
        for annotation in page.annotations + ink where annotation.type != "Popup" && annotation.type != "Widget" {
            guard !isRecord(annotation), SpaceMarker.space(from: annotation, pageBox: oldBox)?.rotation != plan.rotation,
                  !isRemoved(annotation, by: plan),
                  let index = SplitPlanner.outputIndex(for: annotation.bounds, in: plan.pieces) else { continue }
            let move = plan.pieces[index].translation
            PageFactory.place(annotation, movedBy: CGPoint(x: move.x + offset.x, y: move.y + offset.y), on: result)
        }
        return result
    }

    static func isRemoved(_ annotation: PDFAnnotation, by plan: GapPlan) -> Bool {
        plan.removedArea?.contains(CGPoint(x: annotation.bounds.midX, y: annotation.bounds.midY)) ?? false
    }

    /// Draws the page and opens it again the way a saved file reads, since PDFKit
    /// rewrites a new page's content once when it saves it.
    private static func draw(_ recipe: PageRecipe, from original: PDFPage, pageBox: CGRect) -> PDFDocument? {
        guard let source = original.pageRef else { return nil }
        let size = pageBox.size
        let data = UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: size)).pdfData { context in
            context.beginPage()
            let cg = context.cgContext
            cg.saveGState()
            cg.translateBy(x: 0, y: size.height)
            cg.scaleBy(x: 1, y: -1)
            for part in recipe.parts {
                cg.saveGState()
                cg.clip(to: part.shown)
                cg.translateBy(x: part.shift.x, y: part.shift.y)
                cg.drawPDFPage(source)
                cg.restoreGState()
            }
            for ruling in recipe.rulings {
                let mapper = PageSpaceMapper(pageBox: pageBox, rotation: ruling.rotation)
                PageFactory.draw(PaperTemplate.marks(for: ruling.style, in: mapper.toDisplay(ruling.area)), in: cg, transform: mapper.displayToPDF.affine)
            }
            cg.restoreGState()
        }
        return PDFDocument(data: data)?.dataRepresentation().flatMap { PDFDocument(data: $0) }
    }

    /// The record of a page drawn from `original`, with the original itself if it
    /// is small and has text. A page without text loses nothing by being rebuilt
    /// from what it shows.
    private static func makeRecord(of original: Original, for page: PDFPage) -> PDFAnnotation? {
        let lines = original.recipe.parts.flatMap { ShownText.lines(in: $0, of: original) }
        guard let annotation = makeRecord(recipe: original.recipe, lines: lines, for: page) else { return nil }
        if original.lines == nil, !lines.isEmpty, original.data.count <= largestStored {
            annotation.setValue(original.data.base64EncodedString(), forAnnotationKey: key)
        }
        return annotation
    }

    private static func makeRecord(recipe: PageRecipe, lines: [ShownText.Line], for page: PDFPage) -> PDFAnnotation? {
        guard let stamp = stamp(of: page),
              let data = try? JSONEncoder().encode(Record(recipe: recipe, lines: lines, stamp: stamp)) else { return nil }
        let box = page.bounds(for: .cropBox)
        let annotation = SpaceMarker.invisible(at: CGPoint(x: box.minX + 0.5, y: box.minY + 0.5))
        annotation.setValue(String(decoding: data, as: UTF8.self), forAnnotationKey: recipeKey)
        return annotation
    }

    /// Changes whenever the page's own content does, whoever changes it.
    private static func stamp(of page: PDFPage) -> String? {
        guard let dictionary = page.pageRef?.dictionary else { return nil }
        var hash = SHA256()
        var single: CGPDFStreamRef?
        var several: CGPDFArrayRef?
        if CGPDFDictionaryGetStream(dictionary, "Contents", &single), let single {
            add(single, to: &hash)
        } else if CGPDFDictionaryGetArray(dictionary, "Contents", &several), let several {
            for index in 0..<CGPDFArrayGetCount(several) {
                var stream: CGPDFStreamRef?
                if CGPDFArrayGetStream(several, index, &stream), let stream {
                    add(stream, to: &hash)
                }
            }
        } else {
            return nil
        }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private static func add(_ stream: CGPDFStreamRef, to hash: inout SHA256) {
        var format = CGPDFDataFormat.raw
        if let data = CGPDFStreamCopyData(stream, &format) {
            hash.update(data: data as Data)
        }
    }
}

/// The text that really shows on pages with added lines. Each part of such a
/// page is the whole original seen through a window, and PDFKit also finds the
/// text outside the window, so everything that reads text has to leave that out.
final class ShownText {
    struct Line: Codable, Equatable {
        let text: String
        let box: CGRect
    }

    private var known: [ObjectIdentifier: [Line]?] = [:]

    func reset() {
        known.removeAll()
    }

    /// Every line PDFKit finds on a page, whether it shows or not.
    static func lines(readFrom page: PDFPage) -> [Line] {
        let lines = page.selection(for: page.bounds(for: .cropBox))?.selectionsByLine() ?? []
        return lines.map { Line(text: $0.string ?? "", box: $0.bounds(for: page)) }
    }

    /// The lines of the original seen through one part, where they show now. Read
    /// part by part, so text in two columns isn't taken for one long line.
    static func lines(in part: PageRecipe.Part, of original: PageComposer.Original) -> [Line] {
        let found = original.page.selection(for: part.source)?.selectionsByLine() ?? []
        var result: [Line] = []
        for selection in found {
            let box = selection.bounds(for: original.page)
            let text = selection.string ?? ""
            guard part.source.contains(CGPoint(x: box.midX, y: box.midY)) else { continue }
            if let shown = original.lines, !shows(text, in: box, among: shown) { continue }
            let line = Line(text: text, box: box.offsetBy(dx: part.shift.x, dy: part.shift.y))
            if !result.contains(line) {
                result.append(line)
            }
        }
        return result
    }

    private func lines(on page: PDFPage) -> [Line]? {
        let key = ObjectIdentifier(page)
        if let lines = known[key] {
            return lines
        }
        let lines = PageComposer.shownLines(on: page)
        known[key] = .some(lines)
        return lines
    }

    /// The words that show inside a box on the page.
    func words(in box: CGRect, on page: PDFPage) -> String? {
        guard let selection = page.selection(for: box) else { return nil }
        guard lines(on: page) != nil else { return selection.string }
        let words = visibleLines(of: selection).compactMap(\.string).joined(separator: "\n")
        return words.isEmpty ? nil : words
    }

    /// `selection` without the text that doesn't show, or nil if none of it does.
    func shown(_ selection: PDFSelection, in document: PDFDocument) -> PDFSelection? {
        guard selection.pages.contains(where: { lines(on: $0) != nil }) else { return selection }
        let kept = visibleLines(of: selection)
        guard !kept.isEmpty else { return nil }
        guard kept.count < selection.selectionsByLine().count else { return selection }
        let result = PDFSelection(document: document)
        result.add(kept)
        return result
    }

    /// A hidden copy can lie exactly under the text it copies, so repeats go too.
    private func visibleLines(of selection: PDFSelection) -> [PDFSelection] {
        var places: Set<String> = []
        return selection.selectionsByLine().filter { line in
            line.pages.allSatisfy { shows(line, on: $0) } && places.insert(place(of: line)).inserted
        }
    }

    private func shows(_ part: PDFSelection, on page: PDFPage) -> Bool {
        guard let lines = lines(on: page) else { return true }
        return Self.shows(part.string ?? "", in: part.bounds(for: page), among: lines)
    }

    /// True when a line that shows has the same words at the same spot.
    static func shows(_ text: String, in box: CGRect, among lines: [Line]) -> Bool {
        let words = letters(of: text)
        return words.isEmpty || lines.contains { line in
            abs(line.box.midY - box.midY) < max(2, box.height * 0.3)
                && line.box.minX <= box.minX + 3 && line.box.maxX >= box.maxX - 3
                && letters(of: line.text).contains(words)
        }
    }

    private static func letters(of text: String) -> String {
        text.filter { !$0.isWhitespace }
    }

    /// Names a selection by its words and where they are, to spot repeats.
    func place(of selection: PDFSelection) -> String {
        let boxes = selection.pages.map { page -> String in
            let box = selection.bounds(for: page)
            return "\(ObjectIdentifier(page).hashValue) \(Int(box.minX.rounded())) \(Int(box.midY.rounded()))"
        }
        return boxes.joined(separator: " ") + (selection.string ?? "")
    }
}
