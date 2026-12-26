import InkfoldCore
import PDFKit
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// Watches touches on the reader without taking them from anyone. While a tool
/// that writes is on and the Pencil or a resting hand touches the screen, the
/// page can't slide away under the writing hand. Two fingers can always zoom.
final class WritingTouchGuard: UIGestureRecognizer, UIGestureRecognizerDelegate {
    static let releaseDelay: TimeInterval = 0.35

    var isWriting: () -> Bool = { false }
    var scrollingFingers: () -> Int = { 1 }
    private weak var scrollView: UIScrollView?

    private var pencils: Set<UITouch> = []
    private var radii: [UITouch: Double] = [:]
    private var hold: ScrollLock.Hold = .nothing
    private var release: DispatchWorkItem?

    init() {
        super.init(target: nil, action: nil)
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
        delegate = self
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        if scrollView?.window == nil {
            scrollView = (view as? PDFView)?.inkfoldScrollView
        }
        for touch in touches {
            if touch.type == .pencil {
                pencils.insert(touch)
            } else {
                radii[touch] = Double(touch.majorRadius)
            }
        }
        Probe.shared.add("began[" + touches.map { "\($0.type.rawValue):\($0.majorRadius)" }.joined(separator: ",") + "]")
        update()
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        for touch in touches {
            if let widest = radii[touch] {
                radii[touch] = max(widest, Double(touch.majorRadius))
            }
        }
        update()
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        finish(touches)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        finish(touches)
    }

    override func reset() {
        super.reset()
        pencils.removeAll()
        radii.removeAll()
        update()
    }

    private func finish(_ touches: Set<UITouch>) {
        for touch in touches {
            pencils.remove(touch)
            radii[touch] = nil
        }
        update()
        if pencils.isEmpty && radii.isEmpty {
            state = .failed
        }
    }

    private var isZooming: Bool {
        guard let pinch = scrollView?.pinchGestureRecognizer else { return false }
        return pinch.state == .began || pinch.state == .changed
    }

    private func update() {
        let wanted = isWriting()
            ? ScrollLock.hold(pencilTouches: pencils.count, touchRadii: Array(radii.values), isZooming: isZooming)
            : .nothing
        guard wanted != hold else { return }
        hold = wanted
        release?.cancel()
        release = nil
        if wanted == .nothing {
            let work = DispatchWorkItem { [weak self] in self?.apply(.nothing) }
            release = work
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.releaseDelay, execute: work)
        } else {
            apply(wanted)
        }
    }

    /// Asking for two fingers, rather than turning scrolling off, keeps a wide
    /// first finger counted, so a pinch it starts still works.
    private func apply(_ hold: ScrollLock.Hold) {
        guard let scrollView else { return }
        let pan = scrollView.panGestureRecognizer
        let fingers = hold == .oneFingerScrolling ? 2 : scrollingFingers()
        if pan.minimumNumberOfTouches != fingers {
            pan.minimumNumberOfTouches = fingers
        }
        let isFree = hold != .everything
        if pan.isEnabled != isFree {
            pan.isEnabled = isFree
        }
        if let pinch = scrollView.pinchGestureRecognizer, pinch.isEnabled != isFree {
            pinch.isEnabled = isFree
        }
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        true
    }
}

extension PDFView {
    /// The scroll view PDFKit keeps inside the view, which does the scrolling and zooming.
    var inkfoldScrollView: UIScrollView? {
        var queue: [UIView] = subviews
        while !queue.isEmpty {
            let view = queue.removeFirst()
            if let scroll = view as? UIScrollView {
                return scroll
            }
            queue += view.subviews
        }
        return nil
    }
}
