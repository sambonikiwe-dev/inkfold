import PDFKit
import PencilKit

/// Tidies handwriting, or rewrites it in the pen font, by itself once the pen
/// rests. It only ever changes strokes written while that is on, each of them
/// once, so ink that was changed, undone or already on the page stays as it is.
/// When words change one by one, it hands the strokes on to `WordChanger`.
final class AutoTidy {
    static let memory: TimeInterval = 60
    static let reach: CGFloat = 150

    private struct Waiting {
        weak var page: PDFPage?
        var strokes: Set<Date>
    }

    /// Permission to change a page's ink, good until the ink changes or tidying
    /// is cancelled.
    struct Ticket: Equatable {
        fileprivate let edits: Int
        fileprivate let round: Int
    }

    weak var session: DocumentSession? {
        didSet { words.session = session }
    }
    let words = WordChanger()
    var pause: TimeInterval = 1
    private(set) var isPenDown = false
    private var waiting: [ObjectIdentifier: Waiting] = [:]
    private var settled: Set<Date> = []
    private var edits: [ObjectIdentifier: Int] = [:]
    private var round = 0
    private var isStopped = false
    private var timer: DispatchWorkItem?

    func penDown() {
        isPenDown = true
        timer?.cancel()
        words.penDown()
    }

    func penUp() {
        isPenDown = false
        waitForPause()
        words.penUp()
    }

    func strokesAdded(_ strokes: [PKStroke], on page: PDFPage) {
        guard !isStopped, let session, session.changesWriting, session.tool == .pen else { return }
        guard !session.changesWordByWord else { return words.strokesAdded(strokes, on: page) }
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

    /// A result may only be used while the ticket taken before the work still
    /// matches a new one. There are none once the document is closing.
    func ticket(for page: PDFPage) -> Ticket? {
        isStopped ? nil : Ticket(edits: edits[ObjectIdentifier(page)] ?? 0, round: round)
    }

    /// Leaves waiting strokes as written and drops any result still being worked out.
    func cancel() {
        timer?.cancel()
        waiting.removeAll()
        words.reset()
        round += 1
    }

    /// Cancels for good, because the document is closing.
    func stop() {
        cancel()
        isStopped = true
    }

    /// Starts again, because the document stays open after all.
    func resume() {
        isStopped = false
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
            if let font = session.activePenFont {
                session.writeInPenFont(font, fresh, on: page)
            } else {
                session.tidyNewStrokes(fresh, on: page)
            }
        }
    }
}
