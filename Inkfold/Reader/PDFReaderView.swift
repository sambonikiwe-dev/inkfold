import PDFKit
import SwiftUI
import UIKit

/// Hosts the PDF view and its thumbnails rail, and owns the undo manager that the
/// page canvases find through the responder chain.
final class ReaderContainerView: UIView {
    let pdfView = PDFView()
    let thumbnails = PDFThumbnailView()
    private let sessionUndoManager: UndoManager
    private var thumbnailWidth: NSLayoutConstraint?

    init(undoManager: UndoManager) {
        sessionUndoManager = undoManager
        super.init(frame: .zero)
        backgroundColor = .secondarySystemBackground
        thumbnails.layoutMode = .vertical
        thumbnails.thumbnailSize = CGSize(width: 60, height: 80)
        thumbnails.backgroundColor = .systemGroupedBackground
        thumbnails.translatesAutoresizingMaskIntoConstraints = false
        pdfView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(thumbnails)
        addSubview(pdfView)
        let width = thumbnails.widthAnchor.constraint(equalToConstant: 92)
        thumbnailWidth = width
        NSLayoutConstraint.activate([
            thumbnails.leadingAnchor.constraint(equalTo: leadingAnchor),
            thumbnails.topAnchor.constraint(equalTo: topAnchor),
            thumbnails.bottomAnchor.constraint(equalTo: bottomAnchor),
            width,
            pdfView.leadingAnchor.constraint(equalTo: thumbnails.trailingAnchor),
            pdfView.trailingAnchor.constraint(equalTo: trailingAnchor),
            pdfView.topAnchor.constraint(equalTo: topAnchor),
            pdfView.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override var undoManager: UndoManager? { sessionUndoManager }

    func setThumbnailsVisible(_ visible: Bool) {
        let target: CGFloat = visible ? 92 : 0
        guard thumbnailWidth?.constant != target else { return }
        thumbnailWidth?.constant = target
        thumbnails.isHidden = !visible
    }
}

struct PDFReaderView: UIViewRepresentable {
    @ObservedObject var session: DocumentSession
    var showsThumbnails: Bool

    func makeCoordinator() -> Coordinator {
        Coordinator(session: session)
    }

    func makeUIView(context: Context) -> ReaderContainerView {
        let container = ReaderContainerView(undoManager: session.undoManager)
        let pdfView = container.pdfView
        pdfView.pageOverlayViewProvider = session.overlayProvider
        pdfView.displayMode = .singlePageContinuous
        pdfView.displayDirection = .vertical
        pdfView.pageShadowsEnabled = true
        pdfView.autoScales = true
        pdfView.backgroundColor = .secondarySystemBackground
        pdfView.document = session.engine.document
        container.thumbnails.pdfView = pdfView
        session.pdfView = pdfView

        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTap(_:)))
        tap.delegate = context.coordinator
        tap.isEnabled = session.tool == .note
        pdfView.addGestureRecognizer(tap)
        context.coordinator.tapGesture = tap

        let place = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handlePlaceSpace(_:)))
        place.allowedTouchTypes = [UITouch.TouchType.direct, .pencil].map { NSNumber(value: $0.rawValue) }
        place.delegate = context.coordinator
        place.isEnabled = session.spacePlacement == .choosing
        pdfView.addGestureRecognizer(place)
        context.coordinator.placeGesture = place

        let guardGesture = WritingTouchGuard()
        guardGesture.isWriting = { [weak session] in session?.tool.drawsInk ?? false }
        pdfView.addGestureRecognizer(guardGesture)

        let pencil = UIPencilInteraction()
        pencil.delegate = context.coordinator
        container.addInteraction(pencil)

        context.coordinator.observe(pdfView)
        session.applyToolToOverlays()
        let startIndex = session.currentPageIndex
        DispatchQueue.main.async {
            if let page = session.engine.document.page(at: startIndex) {
                pdfView.go(to: page)
            }
        }
        return container
    }

    func updateUIView(_ view: ReaderContainerView, context: Context) {
        view.setThumbnailsVisible(showsThumbnails)
        context.coordinator.tapGesture?.isEnabled = session.tool == .note
        context.coordinator.placeGesture?.isEnabled = session.spacePlacement == .choosing
    }

    static func dismantleUIView(_ view: ReaderContainerView, coordinator: Coordinator) {
        coordinator.stopObserving()
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate, UIPencilInteractionDelegate {
        let session: DocumentSession
        weak var tapGesture: UITapGestureRecognizer?
        weak var placeGesture: UITapGestureRecognizer?
        private var tokens: [NSObjectProtocol] = []

        init(session: DocumentSession) {
            self.session = session
        }

        func observe(_ pdfView: PDFView) {
            let center = NotificationCenter.default
            tokens.append(center.addObserver(forName: .PDFViewPageChanged, object: pdfView, queue: .main) { [weak self] _ in
                self?.session.syncCurrentPage()
            })
            tokens.append(center.addObserver(forName: .PDFViewSelectionChanged, object: pdfView, queue: .main) { [weak self, weak pdfView] _ in
                let text = pdfView?.currentSelection?.string ?? ""
                self?.session.hasTextSelection = !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            })
        }

        func stopObserving() {
            tokens.forEach { NotificationCenter.default.removeObserver($0) }
            tokens.removeAll()
        }

        @objc func handleTap(_ gesture: UITapGestureRecognizer) {
            guard session.tool == .note, gesture.state == .ended else { return }
            session.beginNote(at: gesture.location(in: gesture.view))
        }

        @objc func handlePlaceSpace(_ gesture: UITapGestureRecognizer) {
            guard session.spacePlacement == .choosing, gesture.state == .ended else { return }
            session.addSpace(atViewPoint: gesture.location(in: gesture.view))
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            true
        }

        func pencilInteractionDidTap(_ interaction: UIPencilInteraction) {
            session.handlePencilGesture(isSqueeze: false)
        }

        @available(iOS 17.5, *)
        func pencilInteraction(_ interaction: UIPencilInteraction, didReceiveTap tap: UIPencilInteraction.Tap) {
            session.handlePencilGesture(isSqueeze: false)
        }

        @available(iOS 17.5, *)
        func pencilInteraction(_ interaction: UIPencilInteraction, didReceiveSqueeze squeeze: UIPencilInteraction.Squeeze) {
            guard squeeze.phase == .ended else { return }
            session.handlePencilGesture(isSqueeze: true)
        }
    }
}
