import PDFKit
import PencilKit

/// Tracks which pages are being drawn on. A live page's Inkfold ink is lifted off
/// the page into a PencilKit drawing and written back as annotations when the
/// page leaves the screen, before page edits, and around every save.
final class InkStore {
    private final class LivePage {
        let page: PDFPage
        var drawing: PKDrawing

        init(page: PDFPage, drawing: PKDrawing) {
            self.page = page
            self.drawing = drawing
        }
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

    func update(_ page: PDFPage, drawing: PKDrawing) {
        live[ObjectIdentifier(page)]?.drawing = drawing
    }

    func isLive(_ page: PDFPage) -> Bool {
        live[ObjectIdentifier(page)] != nil
    }

    func settle(_ page: PDFPage) {
        guard let entry = live.removeValue(forKey: ObjectIdentifier(page)) else { return }
        write(entry)
    }

    func settleAll() {
        for entry in live.values {
            write(entry)
        }
        live.removeAll()
    }

    /// Runs `body` with every live drawing written into the PDF, then lifts it off
    /// again so the canvases stay the only copy on screen.
    func withInkWritten<T>(_ body: () -> T) -> T {
        let written = live.values.map { ($0.page, write($0)) }
        defer {
            for (page, annotations) in written {
                annotations.forEach(page.removeAnnotation)
            }
        }
        return body()
    }

    @discardableResult
    private func write(_ entry: LivePage) -> [PDFAnnotation] {
        let annotations = InkConverter.annotations(for: entry.drawing, mapper: entry.page.inkfoldMapper)
        annotations.forEach(entry.page.addAnnotation)
        return annotations
    }
}
