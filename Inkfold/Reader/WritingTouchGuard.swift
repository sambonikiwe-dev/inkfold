import InkfoldCore
import PDFKit
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// Watches touches on the reader without taking them from anyone. While a tool
/// that writes is on and the Pencil or a resting palm touches the screen, the
/// page can't scroll or zoom, so it doesn't slide away under the writing hand.
final class WritingTouchGuard: UIGestureRecognizer, UIGestureRecognizerDelegate {
    static let releaseDelay: TimeInterval = 0.35

    var isWriting: () -> Bool = { false }
    private weak var scrollView: UIScrollView?

    private var lock = ScrollLock()
    private var pencils: Set<UITouch> = []
    private var palms: Set<UITouch> = []
    private var active: Set<UITouch> = []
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
            active.insert(touch)
            if touch.type == .pencil {
                pencils.insert(touch)
                lock.pencilDown()
            } else if ScrollLock.isPalm(majorRadius: Double(touch.majorRadius)) {
                palms.insert(touch)
                lock.palmDown()
            }
        }
        apply()
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        var changed = false
        for touch in touches where touch.type != .pencil && !palms.contains(touch) {
            if ScrollLock.isPalm(majorRadius: Double(touch.majorRadius)) {
                palms.insert(touch)
                lock.palmDown()
                changed = true
            }
        }
        if changed {
            apply()
        }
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
        palms.removeAll()
        active.removeAll()
        lock.reset()
        apply()
    }

    private func finish(_ touches: Set<UITouch>) {
        for touch in touches {
            active.remove(touch)
            if pencils.remove(touch) != nil {
                lock.pencilUp()
            }
            if palms.remove(touch) != nil {
                lock.palmUp()
            }
        }
        apply()
        if active.isEmpty {
            state = .failed
        }
    }

    private func apply() {
        if lock.isLocked && isWriting() {
            release?.cancel()
            release = nil
            setScrolling(enabled: false)
        } else if release == nil, scrollView?.panGestureRecognizer.isEnabled == false {
            let work = DispatchWorkItem { [weak self] in
                self?.release = nil
                self?.setScrolling(enabled: true)
            }
            release = work
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.releaseDelay, execute: work)
        }
    }

    private func setScrolling(enabled: Bool) {
        guard let scrollView, scrollView.panGestureRecognizer.isEnabled != enabled else { return }
        scrollView.panGestureRecognizer.isEnabled = enabled
        scrollView.pinchGestureRecognizer?.isEnabled = enabled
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
