import InkfoldCore
import PDFKit
import SwiftUI
import UIKit

final class Probe: ObservableObject {
    static let shared = Probe()
    @Published var tick = 0
    var log: [String] = []
    private var timer: Timer?
    private var last = ""
    private weak var view: PDFView?
    static func has(_ name: String) -> Bool { ProcessInfo.processInfo.arguments.contains("-probe" + name) }
    func add(_ text: String) {
        if log.last != text { log.append(text) }
        DispatchQueue.main.async { self.tick += 1 }
    }
    private var wanted: CGFloat = 0
    private var count = 0
    @objc func pinched(_ g: UIPinchGestureRecognizer) {
        guard let v = view, let s = v.inkfoldScrollView else { return }
        func now(_ tag: String) {
            add(tag + String(format: "[g%.2f,z%.2f,sf%.2f,min%.2f,max%.2f,cw%.0f,zooming%d,bounce%d,v%.2f,n%d]", g.scale, s.zoomScale, v.scaleFactor, s.minimumZoomScale, s.maximumZoomScale, s.contentSize.width, s.isZooming ? 1 : 0, s.isZoomBouncing ? 1 : 0, g.velocity, g.numberOfTouches))
        }
        count += 1
        if g.state != .changed || count % 5 == 0 { now("P\(g.state.rawValue)") }
        if g.state == .ended || g.state == .cancelled {
            wanted = g.scale
            for delay in [0.02, 0.1, 0.4] { DispatchQueue.main.asyncAfter(deadline: .now() + delay) { now("+\(delay)") } }
            if Probe.has("Fix") {
                let to = self.wanted
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { v.scaleFactor = min(max(to, v.minScaleFactor), v.maxScaleFactor); now("fixed") }
            }
        }
    }
    func watch(_ pdf: PDFView) {
        view = pdf
        Self.swizzle(UIScrollView.self, #selector(setter: UIScrollView.zoomScale), #selector(UIScrollView.probe_setZoomScale(_:)))
        Self.swizzle(UIScrollView.self, #selector(UIScrollView.setZoomScale(_:animated:)), #selector(UIScrollView.probe_setZoomScale(_:animated:)))
        Self.swizzle(PDFView.self, #selector(setter: PDFView.scaleFactor), #selector(PDFView.probe_setScaleFactor(_:)))
        timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { _ in
            guard let v = self.view, let s = v.inkfoldScrollView else { return }
            let now = String(format: "%.2f/%.2f", s.zoomScale, v.scaleFactor)
            if now != self.last { self.last = now; self.add(now) }
        }
        NotificationCenter.default.addObserver(forName: .PDFViewScaleChanged, object: pdf, queue: .main) { _ in self.add("N") }
    }
    static func stack() -> String {
        Thread.callStackSymbols.dropFirst(2).prefix(9).map { line in
            let parts = line.split(separator: " ", omittingEmptySubsequences: true)
            return parts.dropFirst(3).joined(separator: "").prefix(60).description
        }.joined(separator: "<")
    }
    static func swizzle(_ c: AnyClass, _ a: Selector, _ b: Selector) {
        guard let x = class_getInstanceMethod(c, a), let y = class_getInstanceMethod(c, b) else { return }
        method_exchangeImplementations(x, y)
    }
}
extension UIScrollView {
    @objc func probe_setZoomScale(_ z: CGFloat) {
        if String(describing: type(of: self)).contains("PDF") { Probe.shared.add("setZ(\(String(format: "%.2f", z)))\(Probe.stack())") }
        probe_setZoomScale(z)
    }
    @objc func probe_setZoomScale(_ z: CGFloat, animated: Bool) {
        if String(describing: type(of: self)).contains("PDF") { Probe.shared.add("setZA(\(String(format: "%.2f", z)))\(Probe.stack())") }
        probe_setZoomScale(z, animated: animated)
    }
}
extension PDFView {
    @objc func probe_setScaleFactor(_ z: CGFloat) {
        Probe.shared.add("setSF(\(String(format: "%.2f", z)))\(Probe.stack())")
        probe_setScaleFactor(z)
    }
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
        view.autoScales = Probe.has("Plain")
        Probe.shared.watch(view)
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
        }
        if Probe.has("Plain") { return }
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
    @ObservedObject var probe = Probe.shared

    var body: some View {
        Menu {
            ZoomButtons(zoom: zoom)
                .menuActionDismissBehavior(.disabled)
        } label: {
            Text("\(zoom.percent)%")
                .monospacedDigit()
        }
        .accessibilityLabel("Zoom")
        .accessibilityValue("\(zoom.percent)% ||\(Probe.shared.log.suffix(60).joined(separator: " "))")
    }
}
