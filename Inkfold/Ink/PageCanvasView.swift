import PDFKit
import PencilKit
import UIKit

enum OverlayMode {
    case off
    case draw
    case lasso
}

/// The PencilKit canvas laid over one PDF page. Strokes are kept in the page's
/// display space, and the canvas zooms itself to the page's size on screen, so
/// ink is drawn sharp at every zoom and stays pinned to the page.
final class PageCanvasView: UIView, PKCanvasViewDelegate {
    let canvas = PKCanvasView()
    let page: PDFPage
    var onDrawingChange: ((PDFPage, PKDrawing) -> Void)?
    var onLassoFinished: ((PDFPage, [CGPoint]) -> Void)?
    var onStrokeAdded: ((PDFPage, PKStroke) -> (() -> Void)?)?
    var onInkAdded: ((PDFPage, [PKStroke]) -> Void)?
    var onPenChange: ((Bool) -> Void)?

    private let displaySize: CGSize
    private var isApplyingDrawing = false
    private let lassoGesture = UIPanGestureRecognizer()
    private let lassoLayer = CAShapeLayer()
    private var lassoPoints: [CGPoint] = []
    private let spaceLayer = CAShapeLayer()
    private var outlined: [CGRect] = []
    private var strokeCount = 0
    private var scaleObserver: NSObjectProtocol?
    private var pendingRescale: DispatchWorkItem?
    private static let largestZoom: CGFloat = 4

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
        canvas.bouncesZoom = false
        canvas.showsVerticalScrollIndicator = false
        canvas.showsHorizontalScrollIndicator = false
        canvas.bounds = CGRect(origin: .zero, size: displaySize)
        canvas.delegate = self
        addSubview(canvas)
        setDrawing(drawing)
        lassoLayer.fillColor = UIColor.systemBlue.withAlphaComponent(0.08).cgColor
        lassoLayer.strokeColor = UIColor.systemBlue.cgColor
        lassoLayer.lineDashPattern = [6, 4]
        lassoLayer.lineWidth = 1.5
        layer.addSublayer(lassoLayer)
        spaceLayer.strokeColor = UIColor.systemBlue.cgColor
        spaceLayer.lineDashPattern = [6, 4]
        layer.addSublayer(spaceLayer)
        scaleObserver = NotificationCenter.default.addObserver(forName: .PDFViewScaleChanged, object: nil, queue: .main) { [weak self] _ in
            self?.rescaleSoon()
        }
        lassoGesture.addTarget(self, action: #selector(handleLasso(_:)))
        lassoGesture.maximumNumberOfTouches = 1
        lassoGesture.isEnabled = false
        addGestureRecognizer(lassoGesture)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    deinit {
        scaleObserver.map(NotificationCenter.default.removeObserver)
        pendingRescale?.cancel()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        setNeedsLayout()
    }

    /// How much the page is enlarged by the views above, such as PDFKit's zoom.
    private var magnification: CGFloat {
        guard let window else { return 1 }
        let unit = convert(CGRect(x: 0, y: 0, width: 1, height: 1), to: window)
        return unit.width > 0 ? unit.width : 1
    }

    /// The canvas zooms to the page's full size on screen and is shrunk back to
    /// fit the overlay, so PencilKit draws ink at screen resolution instead of
    /// drawing it small and having it enlarged, which blurs and flickers.
    override func layoutSubviews() {
        super.layoutSubviews()
        guard displaySize.width > 0, bounds.width > 0 else { return }
        drawOutline()
        let fit = bounds.width / displaySize.width
        let current = canvas.zoomScale
        let wanted = min(max(fit * magnification, fit, 0.25), Self.largestZoom)
        let zoom = abs(wanted - current) / current > 0.05 ? wanted : current
        let shrink = fit / zoom
        let centre = CGPoint(x: bounds.midX, y: bounds.midY)
        guard zoom != current || abs(canvas.transform.a - shrink) > 0.0001 || canvas.center != centre else { return }
        canvas.transform = .identity
        if zoom != current {
            canvas.minimumZoomScale = min(canvas.minimumZoomScale, zoom)
            canvas.maximumZoomScale = max(canvas.maximumZoomScale, zoom)
            canvas.zoomScale = zoom
            canvas.minimumZoomScale = zoom
            canvas.maximumZoomScale = zoom
        }
        canvas.bounds = CGRect(origin: .zero, size: CGSize(width: displaySize.width * zoom, height: displaySize.height * zoom))
        canvas.contentSize = canvas.bounds.size
        canvas.contentOffset = .zero
        canvas.center = centre
        canvas.transform = CGAffineTransform(scaleX: shrink, y: shrink)
        canvas.pinchGestureRecognizer?.isEnabled = false
    }

    /// Points out added lines on the page, in its display space, so it's clear
    /// which ones can be picked or are about to change.
    func outline(_ areas: [CGRect], filled: Bool) {
        spaceLayer.fillColor = filled ? UIColor.systemBlue.withAlphaComponent(0.12).cgColor : nil
        guard areas != outlined else { return }
        outlined = areas
        drawOutline()
    }

    private func drawOutline() {
        guard !outlined.isEmpty, displaySize.width > 0 else {
            spaceLayer.path = nil
            return
        }
        let fit = bounds.width / displaySize.width
        let path = UIBezierPath()
        for area in outlined {
            let shown = area.applying(CGAffineTransform(scaleX: fit, y: fit)).insetBy(dx: 2, dy: 1)
            path.append(UIBezierPath(roundedRect: shown, cornerRadius: 4))
        }
        spaceLayer.lineWidth = 1.5 / max(magnification, 0.01)
        spaceLayer.path = path.cgPath
    }

    private func rescaleSoon() {
        pendingRescale?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.setNeedsLayout() }
        pendingRescale = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2, execute: work)
    }

    /// Whether the Pencil or a finger is on the page to draw, even if no line shows yet.
    var isTouched: Bool { canvas.drawingGestureRecognizer.numberOfTouches > 0 }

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
        let point = gesture.location(in: self)
        switch gesture.state {
        case .began:
            lassoPoints = [point]
        case .changed:
            lassoPoints.append(point)
        case .ended:
            lassoPoints.append(point)
            let fit = bounds.width > 0 ? displaySize.width / bounds.width : 1
            let loop = lassoPoints.map { CGPoint(x: $0.x * fit, y: $0.y * fit) }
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
        lassoLayer.lineWidth = 1.5 / max(magnification, 0.01)
        lassoLayer.path = path.cgPath
    }

    private func clearLasso() {
        lassoPoints.removeAll()
        lassoLayer.path = nil
    }

    func canvasViewDidBeginUsingTool(_ canvasView: PKCanvasView) {
        onPenChange?(true)
    }

    func canvasViewDidEndUsingTool(_ canvasView: PKCanvasView) {
        onPenChange?(false)
    }

    func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
        guard !isApplyingDrawing else { return }
        let drawing = canvasView.drawing
        let previousCount = strokeCount
        strokeCount = drawing.strokes.count
        if strokeCount > previousCount {
            onInkAdded?(page, Array(drawing.strokes.suffix(strokeCount - previousCount)))
        }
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
