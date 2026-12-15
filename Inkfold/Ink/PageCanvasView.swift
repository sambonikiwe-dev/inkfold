import PDFKit
import PencilKit
import UIKit

enum OverlayMode {
    case off
    case draw
    case lasso
}

/// The PencilKit canvas laid over one PDF page. The canvas works in the page's
/// display space and is scaled to whatever size PDFKit gives the overlay, so
/// strokes stay pinned to the page while zooming and scrolling.
final class PageCanvasView: UIView, PKCanvasViewDelegate {
    let canvas = PKCanvasView()
    let page: PDFPage
    var onDrawingChange: ((PDFPage, PKDrawing) -> Void)?
    var onLassoFinished: ((PDFPage, [CGPoint]) -> Void)?
    var onStrokeAdded: ((PDFPage, PKStroke) -> (() -> Void)?)?

    private let displaySize: CGSize
    private var isApplyingDrawing = false
    private let lassoGesture = UIPanGestureRecognizer()
    private let lassoLayer = CAShapeLayer()
    private var lassoPoints: [CGPoint] = []
    private var strokeCount = 0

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
        lassoLayer.fillColor = UIColor.systemBlue.withAlphaComponent(0.08).cgColor
        lassoLayer.strokeColor = UIColor.systemBlue.cgColor
        lassoLayer.lineDashPattern = [6, 4]
        canvas.layer.addSublayer(lassoLayer)
        lassoGesture.addTarget(self, action: #selector(handleLasso(_:)))
        lassoGesture.maximumNumberOfTouches = 1
        lassoGesture.isEnabled = false
        addGestureRecognizer(lassoGesture)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard displaySize.width > 0, bounds.width > 0 else { return }
        let scale = bounds.width / displaySize.width
        let centre = CGPoint(x: bounds.midX, y: bounds.midY)
        guard abs(canvas.transform.a - scale) > 0.0001 || canvas.center != centre else { return }
        canvas.transform = .identity
        canvas.bounds = CGRect(origin: .zero, size: displaySize)
        canvas.center = centre
        canvas.transform = CGAffineTransform(scaleX: scale, y: scale)
    }

    func setDrawing(_ drawing: PKDrawing) {
        isApplyingDrawing = true
        canvas.drawing = drawing
        strokeCount = drawing.strokes.count
        isApplyingDrawing = false
    }

    func apply(tool: PKTool?, drawingPolicy: PKCanvasViewDrawingPolicy, mode: OverlayMode) {
        if let tool {
            canvas.tool = tool
        }
        canvas.drawingPolicy = drawingPolicy
        canvas.isUserInteractionEnabled = mode == .draw
        lassoGesture.isEnabled = mode == .lasso
        lassoGesture.allowedTouchTypes = drawingPolicy == .anyInput
            ? [UITouch.TouchType.direct, .pencil].map { NSNumber(value: $0.rawValue) }
            : [NSNumber(value: UITouch.TouchType.pencil.rawValue)]
        isUserInteractionEnabled = mode != .off
        if mode != .lasso {
            clearLasso()
        }
    }

    @objc private func handleLasso(_ gesture: UIPanGestureRecognizer) {
        let point = gesture.location(in: canvas)
        switch gesture.state {
        case .began:
            lassoPoints = [point]
        case .changed:
            lassoPoints.append(point)
        case .ended:
            lassoPoints.append(point)
            let loop = lassoPoints
            clearLasso()
            onLassoFinished?(page, loop)
            return
        default:
            clearLasso()
            return
        }
        let path = UIBezierPath()
        path.move(to: lassoPoints[0])
        lassoPoints.dropFirst().forEach(path.addLine(to:))
        path.close()
        lassoLayer.lineWidth = 1.5 / max(canvas.transform.a, 0.01)
        lassoLayer.path = path.cgPath
    }

    private func clearLasso() {
        lassoPoints.removeAll()
        lassoLayer.path = nil
    }

    func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
        guard !isApplyingDrawing else { return }
        let drawing = canvasView.drawing
        let previousCount = strokeCount
        strokeCount = drawing.strokes.count
        if drawing.strokes.count == previousCount + 1, let stroke = drawing.strokes.last,
           let addMarkup = onStrokeAdded?(page, stroke) {
            DispatchQueue.main.async { [weak self] in
                self?.replaceStrokeWithMarkup(expectedCount: previousCount, addMarkup: addMarkup)
            }
            return
        }
        onDrawingChange?(page, drawing)
    }

    /// Takes the stroke back off the canvas through its own undo, so the user's
    /// next undo removes the text markup rather than an invisible stroke.
    private func replaceStrokeWithMarkup(expectedCount: Int, addMarkup: () -> Void) {
        if let undo = canvas.undoManager, undo.canUndo {
            undo.undo()
            if canvas.drawing.strokes.count != expectedCount, undo.canRedo {
                undo.redo()
            }
        }
        if canvas.drawing.strokes.count != expectedCount {
            let kept = PKDrawing(strokes: Array(canvas.drawing.strokes.prefix(expectedCount)))
            setDrawing(kept)
            onDrawingChange?(page, kept)
        }
        addMarkup()
    }
}
