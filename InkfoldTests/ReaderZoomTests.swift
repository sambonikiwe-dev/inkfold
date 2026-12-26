import InkfoldCore
import PDFKit
import XCTest
@testable import Inkfold

/// Zooming the reader with two fingers in the writing tools and with the zoom menu.
final class ReaderZoomTests: XCTestCase {
    private var window: UIWindow!

    private func makeReader() -> (view: PDFView, zoom: ReaderZoom) {
        let view = PDFView(frame: CGRect(x: 0, y: 0, width: 820, height: 1000))
        view.displayMode = .singlePageContinuous
        view.document = TestPDFs.document(pages: 3)
        window = UIWindow(frame: view.frame)
        window.addSubview(view)
        window.isHidden = false
        let zoom = ReaderZoom()
        zoom.attach(to: view)
        view.layoutIfNeeded()
        zoom.refresh()
        return (view, zoom)
    }

    override func tearDown() {
        window?.isHidden = true
        window = nil
    }

    func testThePageStartsAtFullWidthAndCanZoomBothWays() {
        let (view, zoom) = makeReader()
        let fit = view.scaleFactorForSizeToFit
        XCTAssertEqual(zoom.percent, 100)
        XCTAssertEqual(view.scaleFactor, fit, accuracy: 0.001)
        zoom.zoomIn()
        XCTAssertEqual(zoom.percent, 125)
        XCTAssertEqual(view.scaleFactor, fit * 1.25, accuracy: 0.001)
        zoom.fitWidth()
        zoom.zoomOut()
        XCTAssertEqual(zoom.percent, 75)
        XCTAssertEqual(view.scaleFactor, fit * 0.75, accuracy: 0.001)
        for _ in 0..<12 { zoom.zoomIn() }
        XCTAssertFalse(zoom.canZoomIn)
        XCTAssertEqual(view.scaleFactor, 4, accuracy: 0.01)
        XCTAssertGreaterThanOrEqual(view.inkfoldScrollView?.maximumZoomScale ?? 0, 1)
    }

    func testZoomingKeepsTheMiddleOfTheScreenInPlace() throws {
        let (view, zoom) = makeReader()
        let page = try XCTUnwrap(view.document?.page(at: 1))
        view.go(to: page)
        let middle = CGPoint(x: view.bounds.midX, y: view.bounds.midY)
        let shown = try XCTUnwrap(view.page(for: middle, nearest: true))
        let before = view.convert(middle, to: shown)
        zoom.zoom(to: 2)
        let after = view.convert(middle, to: shown)
        XCTAssertEqual(before.x, after.x, accuracy: 2)
        XCTAssertEqual(before.y, after.y, accuracy: 2)
    }

    func testTurningTheIPadRefitsOnlyAPageThatFilledTheWidth() {
        let (view, zoom) = makeReader()
        view.frame.size = CGSize(width: 1180, height: 700)
        view.layoutIfNeeded()
        zoom.refresh()
        XCTAssertEqual(zoom.percent, 100)
        XCTAssertEqual(view.scaleFactor, view.scaleFactorForSizeToFit, accuracy: 0.001)
        zoom.zoom(to: 1.5)
        let scale = view.scaleFactor
        view.frame.size = CGSize(width: 820, height: 1000)
        view.layoutIfNeeded()
        zoom.refresh()
        XCTAssertEqual(view.scaleFactor, scale, accuracy: 0.001)
    }

    func testReloadingThePagesKeepsTheZoom() {
        let (view, zoom) = makeReader()
        zoom.zoom(to: 2)
        let scale = view.scaleFactor
        let document = view.document
        zoom.keepZoom {
            view.document = nil
            view.document = document
        }
        XCTAssertEqual(view.scaleFactor, scale, accuracy: 0.001)
        XCTAssertEqual(zoom.percent, 200)
    }

    private func guardedReader() throws -> (touches: WritingTouchGuard, scroll: UIScrollView) {
        let (view, _) = makeReader()
        let touchGuard = WritingTouchGuard()
        touchGuard.isWriting = { true }
        view.addGestureRecognizer(touchGuard)
        return (touchGuard, try XCTUnwrap(view.inkfoldScrollView))
    }

    func testAThumbAndFingerZoomWhileAPenIsOn() throws {
        let (touches, scroll) = try guardedReader()
        let thumb = FakeTouch(radius: 41.6)
        touches.touchesBegan([thumb], with: UIEvent())
        XCTAssertEqual(scroll.pinchGestureRecognizer?.isEnabled, true)
        XCTAssertEqual(scroll.panGestureRecognizer.minimumNumberOfTouches, 2, "A lone wide touch shouldn't scroll")
        touches.touchesBegan([FakeTouch(radius: 20.8)], with: UIEvent())
        XCTAssertEqual(scroll.pinchGestureRecognizer?.isEnabled, true)
        XCTAssertTrue(scroll.panGestureRecognizer.isEnabled)
    }

    func testThePencilAndARestingHandStillHoldThePage() throws {
        let (touches, scroll) = try guardedReader()
        let pencil = FakeTouch(radius: 1, type: .pencil)
        touches.touchesBegan([pencil], with: UIEvent())
        XCTAssertFalse(scroll.panGestureRecognizer.isEnabled)
        XCTAssertEqual(scroll.pinchGestureRecognizer?.isEnabled, false)
        touches.touchesEnded([pencil], with: UIEvent())
        let released = expectation(description: "released")
        DispatchQueue.main.asyncAfter(deadline: .now() + WritingTouchGuard.releaseDelay + 0.2) { released.fulfill() }
        wait(for: [released], timeout: 3)
        XCTAssertTrue(scroll.panGestureRecognizer.isEnabled)
        XCTAssertEqual(scroll.pinchGestureRecognizer?.isEnabled, true)
        XCTAssertEqual(scroll.panGestureRecognizer.minimumNumberOfTouches, 1)
        touches.touchesBegan([FakeTouch(radius: 72.9)], with: UIEvent())
        XCTAssertFalse(scroll.panGestureRecognizer.isEnabled)
    }
}

/// A touch with a chosen width, which the simulator can't make itself.
private final class FakeTouch: UITouch {
    private let radius: CGFloat
    private let kind: UITouch.TouchType

    init(radius: CGFloat, type: UITouch.TouchType = .direct) {
        self.radius = radius
        kind = type
        super.init()
    }

    override var majorRadius: CGFloat { radius }
    override var type: UITouch.TouchType { kind }
}
