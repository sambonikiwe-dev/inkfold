import InkfoldCore
import PDFKit
import PencilKit
import SwiftUI
import UIKit

/// Draws page thumbnails with the handwriting on them. Ink lives on a canvas over
/// the page while a document is open, so PDFKit's own thumbnails leave it out.
actor PageThumbnailer {
    static let shared = PageThumbnailer()

    /// Draws one thumbnail at a time, and skips it if the row that asked has gone.
    func image(of page: PDFPage, drawing: PKDrawing, fitting size: CGSize, scale: CGFloat) -> UIImage? {
        guard !Task.isCancelled else { return nil }
        return Self.render(page, drawing: drawing, fitting: size, scale: scale)
    }

    /// The page as it is shown, turned and cropped, with `drawing` over it in the
    /// colours it was written in, whatever the app's appearance.
    static func render(_ page: PDFPage, drawing: PKDrawing, fitting size: CGSize, scale: CGFloat) -> UIImage? {
        let shown = page.inkfoldMapper.displaySize
        guard shown.width > 0, shown.height > 0 else { return nil }
        let fit = min(size.width / shown.width, size.height / shown.height)
        let frame = CGRect(x: 0, y: 0, width: shown.width * fit, height: shown.height * fit)
        let printed = page.thumbnail(of: CGSize(width: frame.width * scale, height: frame.height * scale), for: .cropBox)
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = true
        return UIGraphicsImageRenderer(size: frame.size, format: format).image { context in
            UIColor.white.setFill()
            context.fill(frame)
            printed.draw(in: frame)
            guard !drawing.strokes.isEmpty else { return }
            UITraitCollection(userInterfaceStyle: .light).performAsCurrent {
                drawing.image(from: CGRect(origin: .zero, size: shown), scale: fit * scale).draw(in: frame)
            }
        }
    }
}

/// What a thumbnail was drawn from. A new key means it is out of date.
struct ThumbnailKey: Hashable {
    let pageIndex: Int
    let structureVersion: Int
    let contentVersion: Int
}

/// Counts the changes to each page, so its thumbnail knows when to redraw.
/// Changes are passed on once they pause, never in the middle of a word.
final class ThumbnailChanges: ObservableObject {
    @Published private var versions: [ObjectIdentifier: Int] = [:]
    private var waiting: Set<ObjectIdentifier> = []
    private var work: DispatchWorkItem?
    private let delay: TimeInterval

    init(delay: TimeInterval = 0.8) {
        self.delay = delay
    }

    func version(of page: PDFPage) -> Int {
        versions[ObjectIdentifier(page)] ?? 0
    }

    func pageChanged(_ page: PDFPage) {
        waiting.insert(ObjectIdentifier(page))
        work?.cancel()
        let next = DispatchWorkItem { [weak self] in self?.passOn() }
        work = next
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: next)
    }

    private func passOn() {
        var updated = versions
        for page in waiting {
            updated[page, default: 0] += 1
        }
        waiting.removeAll()
        versions = updated
    }
}

/// One page's thumbnail, redrawn when its page changes.
struct PageThumbnailView: View {
    let session: DocumentSession
    let index: Int
    private let structureVersion: Int
    @ObservedObject private var changes: ThumbnailChanges
    @Environment(\.displayScale) private var displayScale
    @State private var image: UIImage?

    static let size = CGSize(width: 60, height: 80)

    init(session: DocumentSession, index: Int) {
        self.session = session
        self.index = index
        structureVersion = session.structureVersion
        changes = session.thumbnailChanges
    }

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
            } else {
                Color.white
            }
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .overlay(RoundedRectangle(cornerRadius: 3).stroke(Color.secondary.opacity(0.3)))
        .task(id: session.thumbnailKey(forPageAt: index)) {
            if let drawn = await session.thumbnail(ofPageAt: index, fitting: Self.size, scale: displayScale) {
                image = drawn
            }
        }
    }
}

/// The strip of pages beside the reader. A tap goes to that page.
struct ThumbnailRail: View {
    @ObservedObject var session: DocumentSession

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 12) {
                    ForEach(0..<session.pageCount, id: \.self) { index in
                        row(index)
                    }
                }
                .padding(.vertical, 12)
            }
            .onAppear {
                proxy.scrollTo(session.currentPageIndex, anchor: .center)
            }
            .onChange(of: session.currentPageIndex) { _, index in
                proxy.scrollTo(index)
            }
        }
        .frame(width: 92)
        .background(Color(uiColor: .systemGroupedBackground))
    }

    private func row(_ index: Int) -> some View {
        let isCurrent = index == session.currentPageIndex
        return Button {
            session.go(toPage: index)
        } label: {
            PageThumbnailView(session: session, index: index)
                .padding(3)
                .overlay {
                    if isCurrent {
                        RoundedRectangle(cornerRadius: 5).stroke(Color.accentColor, lineWidth: 2)
                    }
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Show page \(index + 1)")
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }
}
