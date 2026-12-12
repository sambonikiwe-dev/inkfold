import PDFKit
import UIKit

/// Hands PDFKit a canvas for each page it shows and settles the ink when the
/// page scrolls away.
final class InkOverlayProvider: NSObject, PDFPageOverlayViewProvider {
    weak var session: DocumentSession?
    private var views: [ObjectIdentifier: PageCanvasView] = [:]

    var visibleOverlays: [PageCanvasView] { Array(views.values) }

    func pdfView(_ view: PDFView, overlayViewFor page: PDFPage) -> UIView? {
        guard let session else { return nil }
        let key = ObjectIdentifier(page)
        let drawing = session.ink.lift(page)
        let overlay = views[key] ?? PageCanvasView(page: page, drawing: drawing)
        overlay.setDrawing(drawing)
        overlay.onDrawingChange = { [weak session] page, drawing in
            session?.inkDidChange(on: page, drawing: drawing)
        }
        overlay.onLassoFinished = { [weak session] page, loop in
            session?.recolourStrokes(on: page, inside: loop)
        }
        overlay.onStrokeAdded = { [weak session] page, stroke in
            session?.textSnap(for: stroke, on: page)
        }
        session.configure(overlay)
        views[key] = overlay
        return overlay
    }

    func pdfView(_ pdfView: PDFView, willEndDisplayingOverlayView overlayView: UIView, for page: PDFPage) {
        if let overlay = overlayView as? PageCanvasView {
            session?.ink.update(page, drawing: overlay.canvas.drawing)
        }
        session?.ink.settle(page)
        views.removeValue(forKey: ObjectIdentifier(page))
    }

    func overlay(for page: PDFPage) -> PageCanvasView? {
        views[ObjectIdentifier(page)]
    }

    func reset() {
        views.removeAll()
    }
}
