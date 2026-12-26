import PDFKit
import UIKit

/// Hands PDFKit a canvas for each page it shows. Canvases for recently shown
/// pages are kept, so scrolling back or zooming out doesn't rebuild them.
final class InkOverlayProvider: NSObject, PDFPageOverlayViewProvider {
    static let keptCanvases = 12

    weak var session: DocumentSession?
    private var views: [ObjectIdentifier: PageCanvasView] = [:]
    private var kept: [ObjectIdentifier: PageCanvasView] = [:]
    private var keptOrder: [ObjectIdentifier] = []

    var visibleOverlays: [PageCanvasView] { Array(views.values) }

    func pdfView(_ view: PDFView, overlayViewFor page: PDFPage) -> UIView? {
        guard let session else { return nil }
        let key = ObjectIdentifier(page)
        let overlay: PageCanvasView
        if let existing = views[key] ?? kept.removeValue(forKey: key) {
            keptOrder.removeAll { $0 == key }
            overlay = existing
        } else {
            overlay = PageCanvasView(page: page, drawing: session.ink.lift(page))
            overlay.onDrawingChange = { [weak session] page, drawing in
                session?.inkDidChange(on: page, drawing: drawing)
            }
            overlay.onLassoFinished = { [weak session] page, loop in
                session?.finishLasso(on: page, inside: loop)
            }
            overlay.onStrokeAdded = { [weak session] page, stroke in
                session?.textSnap(for: stroke, on: page)
            }
            overlay.onInkAdded = { [weak session] page, strokes in
                session?.autoTidy.strokesAdded(strokes, on: page)
            }
            overlay.onPenChange = { [weak session] isDown in
                if isDown {
                    session?.autoTidy.penDown()
                } else {
                    session?.autoTidy.penUp()
                }
            }
        }
        session.configure(overlay)
        views[key] = overlay
        return overlay
    }

    func pdfView(_ pdfView: PDFView, willEndDisplayingOverlayView overlayView: UIView, for page: PDFPage) {
        let key = ObjectIdentifier(page)
        guard let overlay = views.removeValue(forKey: key) ?? (overlayView as? PageCanvasView) else { return }
        session?.ink.update(page, drawing: overlay.canvas.drawing)
        kept[key] = overlay
        keptOrder.removeAll { $0 == key }
        keptOrder.append(key)
        while keptOrder.count > Self.keptCanvases {
            kept.removeValue(forKey: keptOrder.removeFirst())
        }
    }

    func overlay(for page: PDFPage) -> PageCanvasView? {
        let key = ObjectIdentifier(page)
        return views[key] ?? kept[key]
    }

    func reset() {
        views.removeAll()
        kept.removeAll()
        keptOrder.removeAll()
    }
}
