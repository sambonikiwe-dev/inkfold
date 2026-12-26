import CryptoKit
import InkfoldCore
import PDFKit
import UIKit

/// Builds pages with added lines from the original page, which is kept inside
/// the PDF in an invisible annotation. Working from the original means taking
/// every line out gives the page back exactly as it was.
enum PageComposer {
    static let key = PDFAnnotationKey(rawValue: "/InkfoldOriginal")

    /// Originals larger than this aren't stored, so files don't balloon. Lines on
    /// such pages still come out, working from the page as it is.
    static let largestStored = 12_000_000

    struct Original {
        let document: PDFDocument
        let page: PDFPage
        let recipe: PageRecipe
        let data: Data
    }

    private struct Record: Codable {
        var recipe: PageRecipe
        var original: Data
        var stamp: String
    }

    static func isRecord(_ annotation: PDFAnnotation) -> Bool {
        annotation.value(forAnnotationKey: key) is String
    }

    /// The original stored with a page, unless the page's content was changed since.
    static func stored(for page: PDFPage) -> Original? {
        for annotation in page.annotations {
            guard let text = annotation.value(forAnnotationKey: key) as? String,
                  let record = try? JSONDecoder().decode(Record.self, from: Data(text.utf8)),
                  record.stamp == stamp(of: page) else { continue }
            return open(record.original, recipe: record.recipe)
        }
        return nil
    }

    private static func open(_ data: Data, recipe: PageRecipe?) -> Original? {
        guard let document = PDFDocument(data: data), let page = document.page(at: 0) else { return nil }
        return Original(document: document, page: page, recipe: recipe ?? .whole(page.bounds(for: .cropBox)), data: data)
    }

    /// The page itself as an original, for a page with nothing stored.
    private static func original(from page: PDFPage) -> Original? {
        guard let copy = page.copy() as? PDFPage else { return nil }
        copy.annotations.forEach(copy.removeAnnotation)
        let document = PDFDocument()
        document.insert(copy, at: 0)
        return document.dataRepresentation().flatMap { open($0, recipe: nil) }
    }

    /// The page after `plan`, with its annotations moved to match. `ink` is the
    /// handwriting kept off the page while it is open. Anything centred in the
    /// area taken out goes with it. Records of added lines that turn with the
    /// plan are left out, for the caller to write again.
    static func page(
        applying plan: GapPlan,
        to page: PDFPage,
        ink: [PDFAnnotation],
        style: PaperStyle,
        keepingSourceIn sources: inout [PDFDocument]
    ) -> PDFPage? {
        guard !plan.pieces.isEmpty, let original = stored(for: page) ?? original(from: page) else { return nil }
        let recipe = original.recipe.applying(plan, style: style)
        let box = original.page.bounds(for: .cropBox)
        let isSameSize = abs(plan.pageBox.width - box.width) < 0.05 && abs(plan.pageBox.height - box.height) < 0.05
        let result: PDFPage
        var offset = CGPoint.zero
        if isSameSize, let shift = recipe.wholeShift(of: box) {
            result = original.page
            offset = CGPoint(x: -shift.x, y: -shift.y)
            sources.append(original.document)
        } else {
            guard let drawn = draw(recipe, from: original.page, pageBox: plan.pageBox), let first = drawn.page(at: 0) else { return nil }
            result = first
            sources.append(drawn)
            if let record = record(of: recipe, original: original, for: first) {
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

    private static func record(of recipe: PageRecipe, original: Original, for page: PDFPage) -> PDFAnnotation? {
        guard original.data.count <= largestStored, let stamp = stamp(of: page),
              let data = try? JSONEncoder().encode(Record(recipe: recipe, original: original.data, stamp: stamp)) else { return nil }
        let box = page.bounds(for: .cropBox)
        let annotation = SpaceMarker.invisible(at: CGPoint(x: box.minX + 0.5, y: box.minY + 0.5))
        annotation.setValue(String(decoding: data, as: UTF8.self), forAnnotationKey: key)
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
/// text outside the window, so searches and highlights have to leave that out.
final class ShownText {
    private var known: [ObjectIdentifier: PageComposer.Original?] = [:]

    func reset() {
        known.removeAll()
    }

    /// The boxes of the lines that show on a page, or nil when nothing on it is hidden.
    static func lines(on page: PDFPage) -> [CGRect]? {
        guard let original = PageComposer.stored(for: page),
              let all = original.page.selection(for: original.page.bounds(for: .cropBox)) else { return nil }
        return all.selectionsByLine().compactMap { line in
            let box = line.bounds(for: original.page)
            let middle = CGPoint(x: box.midX, y: box.midY)
            let part = original.recipe.parts.first { $0.source.contains(middle) }
            return part.map { box.offsetBy(dx: $0.shift.x, dy: $0.shift.y) }
        }
    }

    private func original(of page: PDFPage) -> PageComposer.Original? {
        let key = ObjectIdentifier(page)
        if let original = known[key] {
            return original
        }
        let original = PageComposer.stored(for: page)
        known[key] = .some(original)
        return original
    }

    /// `selection` without the text that doesn't show, or nil if none of it does.
    /// A hidden copy can lie exactly under the text it copies, so repeats go too.
    func shown(_ selection: PDFSelection, in document: PDFDocument) -> PDFSelection? {
        guard selection.pages.contains(where: { original(of: $0) != nil }) else { return selection }
        let all = selection.selectionsByLine()
        var places: Set<String> = []
        let kept = all.filter { line in
            places.insert(place(of: line)).inserted && line.pages.allSatisfy { shows(line, on: $0) }
        }
        guard !kept.isEmpty else { return nil }
        guard kept.count < all.count else { return selection }
        let result = PDFSelection(document: document)
        result.add(kept)
        return result
    }

    /// True when the original has the same words at the spot that shows there.
    private func shows(_ line: PDFSelection, on page: PDFPage) -> Bool {
        guard let original = original(of: page) else { return true }
        let box = line.bounds(for: page)
        let middle = CGPoint(x: box.midX, y: box.midY)
        guard let part = original.recipe.parts.first(where: { $0.shown.contains(middle) }) else { return false }
        let source = box.offsetBy(dx: -part.shift.x, dy: -part.shift.y).insetBy(dx: -3, dy: box.height * 0.2)
        let words = Self.letters(of: line.string)
        return words.isEmpty || Self.letters(of: original.page.selection(for: source)?.string).contains(words)
    }

    private static func letters(of text: String?) -> String {
        (text ?? "").filter { !$0.isWhitespace }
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
