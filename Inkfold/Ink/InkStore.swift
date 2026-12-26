import PDFKit
import PencilKit

/// Holds every page's Inkfold ink as PencilKit drawings while a document is open.
/// The ink is lifted off the pages once, before the reader shows them, so the
/// pages PDFKit displays never change while you write, scroll or zoom. Saving
/// writes the ink into a separate copy of the PDF instead.
final class InkStore {
    private final class LivePage {
        let page: PDFPage
        var drawing: PKDrawing

        init(page: PDFPage, drawing: PKDrawing) {
            self.page = page
            self.drawing = drawing
        }
    }

    /// One page's ink as it stands, by page index, ready to write into a copy.
    struct PendingInk {
        let pageIndex: Int
        let drawing: PKDrawing
    }

    private var live: [ObjectIdentifier: LivePage] = [:]

    func lift(_ page: PDFPage) -> PKDrawing {
        let key = ObjectIdentifier(page)
        if let existing = live[key] {
            return existing.drawing
        }
        let mapper = page.inkfoldMapper
        var strokes: [PKStroke] = []
        for annotation in page.annotations where InkConverter.isInkfoldInk(annotation) {
            let lifted = InkConverter.strokes(from: annotation, mapper: mapper)
            guard !lifted.isEmpty else { continue }
            strokes += lifted
            page.removeAnnotation(annotation)
        }
        let drawing = PKDrawing(strokes: strokes)
        live[key] = LivePage(page: page, drawing: drawing)
        return drawing
    }

    func liftAll(in document: PDFDocument) {
        for index in 0..<document.pageCount {
            if let page = document.page(at: index) {
                _ = lift(page)
            }
        }
    }

    func update(_ page: PDFPage, drawing: PKDrawing) {
        live[ObjectIdentifier(page)]?.drawing = drawing
    }

    /// One page's handwriting as annotations, without putting them on the page.
    func annotations(for page: PDFPage) -> [PDFAnnotation] {
        InkConverter.annotations(for: lift(page), mapper: page.inkfoldMapper)
    }

    func isLive(_ page: PDFPage) -> Bool {
        live[ObjectIdentifier(page)] != nil
    }

    func settleAll() {
        for entry in live.values {
            write(entry)
        }
        live.removeAll()
    }

    /// Runs `body` with every live drawing written into the PDF, then lifts it off
    /// again. This changes the shown pages, so it is kept for rare actions.
    func withInkWritten<T>(_ body: () -> T) -> T {
        let written = live.values.map { ($0.page, write($0)) }
        defer {
            for (page, annotations) in written {
                annotations.forEach(page.removeAnnotation)
            }
        }
        return body()
    }

    func pending(in document: PDFDocument) -> [PendingInk] {
        live.values.compactMap { entry in
            let index = document.index(for: entry.page)
            guard index != NSNotFound, !entry.drawing.strokes.isEmpty else { return nil }
            return PendingInk(pageIndex: index, drawing: entry.drawing)
        }
    }

    /// A copy of the serialized PDF `base` with `ink` written onto its pages. Safe
    /// to run off the main thread, since it never touches the shown document.
    static func copy(of base: Data, adding ink: [PendingInk]) -> PDFDocument? {
        guard let copy = PDFDocument(data: base) else { return nil }
        for item in ink {
            guard let page = copy.page(at: item.pageIndex) else { continue }
            InkConverter.annotations(for: item.drawing, mapper: page.inkfoldMapper).forEach(page.addAnnotation)
        }
        return copy
    }

    static func data(_ base: Data, adding ink: [PendingInk]) -> Data? {
        guard !ink.isEmpty else { return base }
        return copy(of: base, adding: ink)?.dataRepresentation()
    }

    @discardableResult
    private func write(_ entry: LivePage) -> [PDFAnnotation] {
        let annotations = InkConverter.annotations(for: entry.drawing, mapper: entry.page.inkfoldMapper)
        annotations.forEach(entry.page.addAnnotation)
        return annotations
    }
}
