import PDFKit
import PencilKit
import UIKit

/// The PencilKit canvas laid over one PDF page. The canvas works in the page's
/// display space and is scaled to whatever size PDFKit gives the overlay, so
/// strokes stay pinned to the page while zooming and scrolling.
final class PageCanvasView: UIView, PKCanvasViewDelegate {
    let canvas = PKCanvasView()
    let page: PDFPage
    var onDrawingChange: ((PDFPage, PKDrawing) -> Void)?

    private let displaySize: CGSize
    private var isApplyingDrawing = false

    init(page: PDFPage, drawing: PKDrawing) {
        self.page = page
        displaySize = page.inkfoldMapper.displaySize
        super.init(frame: .zero)
        backgroundColor = .clear
        isOpaque = false
        canvas.backgroundColor = .clear
        canvas.isOpaque = false
        canvas.isScrollEnabled = false
        canvas.contentInsetAdjustmentBehavior = .never
        canvas.overrideUserInterfaceStyle = .light
        canvas.bounds = CGRect(origin: .zero, size: displaySize)
        canvas.delegate = self
        addSubview(canvas)
        setDrawing(drawing)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard displaySize.width > 0, bounds.width > 0 else { return }
        let scale = bounds.width / displaySize.width
        canvas.transform = .identity
        canvas.bounds = CGRect(origin: .zero, size: displaySize)
        canvas.center = CGPoint(x: bounds.midX, y: bounds.midY)
        canvas.transform = CGAffineTransform(scaleX: scale, y: scale)
    }

    func setDrawing(_ drawing: PKDrawing) {
        isApplyingDrawing = true
        canvas.drawing = drawing
        isApplyingDrawing = false
    }

    func apply(tool: PKTool?, drawingPolicy: PKCanvasViewDrawingPolicy, isEnabled: Bool) {
        if let tool {
            canvas.tool = tool
        }
        canvas.drawingPolicy = drawingPolicy
        canvas.isUserInteractionEnabled = isEnabled
        isUserInteractionEnabled = isEnabled
    }

    func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
        guard !isApplyingDrawing else { return }
        onDrawingChange?(page, canvasView.drawing)
    }
}
