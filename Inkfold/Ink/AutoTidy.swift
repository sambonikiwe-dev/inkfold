import PDFKit
import PencilKit

/// Tidies handwriting by itself once the pen rests. It only ever changes strokes
/// written while the switch is on, each of them once, so ink that was tidied,
/// undone or already on the page stays where it is.
final class AutoTidy {
    static let memory: TimeInterval = 60
    static let reach: CGFloat = 150

    private struct Waiting {
        weak var page: PDFPage?
        var strokes: Set<Date>
    }

    weak var session: DocumentSession?
    var pause: TimeInterval = 1
    private(set) var isPenDown = false
    private var waiting: [ObjectIdentifier: Waiting] = [:]
    private var settled: Set<Date> = []
    private var edits: [ObjectIdentifier: Int] = [:]
    private var timer: DispatchWorkItem?

    func penDown() {
        isPenDown = true
        timer?.cancel()
    }

    func penUp() {
        isPenDown = false
        waitForPause()
    }

    func strokesAdded(_ strokes: [PKStroke], on page: PDFPage) {
        guard let session, session.tidiesAsYouWrite, session.tool == .pen else { return }
        let new = strokes.map(\.path.creationDate).filter { !settled.contains($0) }
        guard !new.isEmpty else { return }
        waiting[ObjectIdentifier(page), default: Waiting(page: page, strokes: [])].strokes.formUnion(new)
        waitForPause()
    }

    /// Leaves these strokes alone from now on, even if they are undone and redone.
    func settle(_ strokes: [PKStroke], on page: PDFPage) {
        let dates = strokes.map(\.path.creationDate)
        settled.formUnion(dates)
        waiting[ObjectIdentifier(page)]?.strokes.subtract(dates)
    }

    func inkChanged(on page: PDFPage) {
        edits[ObjectIdentifier(page), default: 0] += 1
    }

    /// Goes up whenever the ink on `page` changes, to spot results that come late.
    func version(of page: PDFPage) -> Int {
        edits[ObjectIdentifier(page)] ?? 0
    }

    func forgetWaiting() {
        timer?.cancel()
        waiting.removeAll()
    }

    private func waitForPause() {
        timer?.cancel()
        guard !isPenDown, !waiting.isEmpty else { return }
        let work = DispatchWorkItem { [weak self] in self?.tidyWaiting() }
        timer = work
        DispatchQueue.main.asyncAfter(deadline: .now() + pause, execute: work)
    }

    /// Words too short to show their angle keep waiting for the rest of the line,
    /// for as long as `memory` allows.
    private func tidyWaiting() {
        guard let session else { return }
        let oldest = Date(timeIntervalSinceNow: -Self.memory)
        for (key, entry) in waiting {
            let fresh = entry.strokes.filter { $0 > oldest }
            guard let page = entry.page, !fresh.isEmpty, session.engine.document.index(for: page) != NSNotFound else {
                waiting[key] = nil
                continue
            }
            waiting[key]?.strokes = fresh
            session.tidyNewStrokes(fresh, on: page)
        }
    }
}
