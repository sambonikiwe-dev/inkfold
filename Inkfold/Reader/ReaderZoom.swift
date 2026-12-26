import InkfoldCore
import PDFKit
import SwiftUI
import UIKit

final class Probe {
    static let shared = Probe()
    var log: [String] = []
    static func has(_ name: String) -> Bool { ProcessInfo.processInfo.arguments.contains("-probe" + name) }
    func add(_ text: String) { if log.last != text { log.append(text) } }
    @objc func pinched(_ g: UIPinchGestureRecognizer) { add("p\(g.state.rawValue):\(String(format: "%.2f", g.scale))") }
    @objc func panned(_ g: UIPanGestureRecognizer) { add("pan\(g.state.rawValue)/\(g.numberOfTouches)") }
}

/// Keeps the reader's zoom: the limits, whether the page fills the width, and
/// the level shown in the bar. It replaces PDFKit's automatic scaling, which
/// sets its own limits and fits the page again on its own.
final class ReaderZoom: ObservableObject {
    @Published private(set) var level: Double = 1
    @Published private(set) var largestLevel: Double = 3

    private weak var pdfView: PDFView?
    private(set) var isFitting = true
    private var fit: Double = 0
    private var observer: NSObjectProtocol?
    private var isReloading = false

    var percent: Int { ZoomLevels.percent(level) }
    var canZoomIn: Bool { level < largestLevel - 0.01 }
    var canZoomOut: Bool { level > ZoomLevels.smallest + 0.01 }

    deinit {
        observer.map(NotificationCenter.default.removeObserver)
    }

    func attach(to view: PDFView) {
        observer.map(NotificationCenter.default.removeObserver)
        pdfView = view
        view.autoScales = Probe.has("AutoScales")
        observer = NotificationCenter.default.addObserver(forName: .PDFViewScaleChanged, object: view, queue: .main) { [weak self] _ in
            self?.scaleChanged()
        }
    }

    /// Works out the limits again after the reader changes size or shows other
    /// pages. A page that filled the width still does; any other zoom is kept.
    func refresh() {
        if let s = pdfView?.inkfoldScrollView {
            s.pinchGestureRecognizer?.removeTarget(Probe.shared, action: nil)
            s.pinchGestureRecognizer?.addTarget(Probe.shared, action: #selector(Probe.pinched(_:)))
            s.panGestureRecognizer.removeTarget(Probe.shared, action: nil)
            s.panGestureRecognizer.addTarget(Probe.shared, action: #selector(Probe.panned(_:)))
            Probe.shared.add("z\(s.minimumZoomScale)..\(s.maximumZoomScale)@\(s.zoomScale) pinch=\(String(describing: s.pinchGestureRecognizer?.isEnabled)) \(type(of: s)) sf=\(pdfView!.minScaleFactor)..\(pdfView!.maxScaleFactor)@\(pdfView!.scaleFactor)")
        }
        if Probe.has("AutoScales") {
            fit = Double(pdfView?.scaleFactorForSizeToFit ?? 1)
            return
        }
        guard let pdfView, pdfView.document != nil, pdfView.bounds.width > 0 else { return }
        let newFit = Double(pdfView.scaleFactorForSizeToFit)
        guard newFit > 0 else { return }
        let fitsAlready = abs(Double(pdfView.scaleFactor) - newFit) < 0.0001
        guard abs(newFit - fit) > 0.0001 || (isFitting && !fitsAlready) else { return }
        let keepsFitting = isFitting
        let isFirst = fit == 0
        fit = newFit
        let range = ZoomLevels.scaleRange(fit: newFit)
        pdfView.minScaleFactor = CGFloat(range.lowerBound)
        pdfView.maxScaleFactor = CGFloat(range.upperBound)
        if keepsFitting {
            let top = CGPoint(x: pdfView.bounds.midX, y: pdfView.bounds.minY + 1)
            setScale(newFit, keeping: isFirst ? nil : top)
            isFitting = true
        }
        largestLevel = range.upperBound / newFit
        scaleChanged()
    }

    func zoomIn() {
        zoom(to: ZoomLevels.up(from: level, largest: largestLevel))
    }

    func zoomOut() {
        zoom(to: ZoomLevels.down(from: level))
    }

    func fitWidth() {
        zoom(to: 1)
    }

    /// Zooms around the middle of the reader, so what you were looking at stays there.
    func zoom(to wanted: Double) {
        guard let pdfView, fit > 0 else { return }
        let level = min(max(wanted, ZoomLevels.smallest), largestLevel)
        setScale(level * fit, keeping: CGPoint(x: pdfView.bounds.midX, y: pdfView.bounds.midY))
        scaleChanged()
    }

    /// Runs `reload`, which swaps the shown document, and puts the zoom back after it.
    func keepZoom(during reload: () -> Void) {
        let scale = pdfView?.scaleFactor
        let wasFitting = isFitting
        isReloading = true
        reload()
        isReloading = false
        isFitting = wasFitting
        if !wasFitting, let scale {
            pdfView?.scaleFactor = scale
        }
        refresh()
    }

    /// Changes the scale and scrolls so the spot under `point` stays under it.
    private func setScale(_ scale: Double, keeping point: CGPoint?) {
        guard let pdfView else { return }
        let page = point.flatMap { pdfView.page(for: $0, nearest: true) }
        let spot = point.flatMap { point in page.map { pdfView.convert(point, to: $0) } }
        pdfView.scaleFactor = CGFloat(scale)
        guard let point, let page, let spot else { return }
        pdfView.layoutDocumentView()
        pdfView.layoutIfNeeded()
        let moved = pdfView.convert(spot, from: page)
        pdfView.inkfoldScrollView?.scroll(by: CGPoint(x: moved.x - point.x, y: moved.y - point.y))
    }

    private func scaleChanged() {
        guard let pdfView, fit > 0, !isReloading else { return }
        let current = Double(pdfView.scaleFactor) / fit
        isFitting = ZoomLevels.isFit(current)
        if abs(current - level) > 0.001 {
            level = current
        }
    }
}

extension UIScrollView {
    /// Moves the content by `distance`, stopping at its edges.
    func scroll(by distance: CGPoint) {
        let inset = adjustedContentInset
        let furthest = CGPoint(
            x: max(contentSize.width + inset.right - bounds.width, -inset.left),
            y: max(contentSize.height + inset.bottom - bounds.height, -inset.top)
        )
        contentOffset = CGPoint(
            x: min(max(contentOffset.x + distance.x, -inset.left), furthest.x),
            y: min(max(contentOffset.y + distance.y, -inset.top), furthest.y)
        )
    }
}

/// Zoom in, zoom out and fit, for the reader's menus.
struct ZoomButtons: View {
    @ObservedObject var zoom: ReaderZoom

    var body: some View {
        Button {
            zoom.zoomIn()
        } label: {
            Label("Zoom in", systemImage: "plus.magnifyingglass")
        }
        .disabled(!zoom.canZoomIn)
        Button {
            zoom.zoomOut()
        } label: {
            Label("Zoom out", systemImage: "minus.magnifyingglass")
        }
        .disabled(!zoom.canZoomOut)
        Button {
            zoom.fitWidth()
        } label: {
            Label("Fit page width", systemImage: "arrow.left.and.right")
        }
    }
}

/// The zoom level in the top bar. Its menu stays open so you can step through
/// several levels in a row.
struct ZoomMenu: View {
    @ObservedObject var zoom: ReaderZoom

    var body: some View {
        Menu {
            ZoomButtons(zoom: zoom)
                .menuActionDismissBehavior(.disabled)
        } label: {
            Text("\(zoom.percent)%")
                .monospacedDigit()
        }
        .accessibilityLabel("Zoom")
        .accessibilityValue("\(zoom.percent)% ||\(Probe.shared.log.suffix(40).joined(separator: " "))")
    }
}
