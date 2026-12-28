import InkfoldCore
import PDFKit
import PencilKit

/// What circling strokes with the lasso does.
enum LassoAction: CaseIterable, Identifiable {
    case move
    case recolour
    case tidy

    var id: Self { self }

    var title: String {
        switch self {
        case .move: return "Move"
        case .recolour: return "Recolour"
        case .tidy: return "Tidy"
        }
    }
}

/// Tidies handwriting picked with the lasso or just written. Colour, pen, width and pressure
/// stay with each stroke, and strokes that aren't writing stay as they were.
enum InkTidy {
    private static let spacing: CGFloat = 0.8

    /// The ink after tidying, how many lines changed, and the strokes that did.
    struct Outcome {
        let drawing: PKDrawing
        let lines: Int
        let changed: [PKStroke]
    }

    static func tidy(_ drawing: PKDrawing, inside loop: [CGPoint]) -> Outcome {
        let strokes = drawing.strokes
        let picked = LassoGeometry.selectedIndices(of: strokes.map(InkRecolour.strokePoints), loop: loop)
        return tidy(strokes, using: picked, moving: nil, in: drawing)
    }

    /// Tidies only the strokes written at `dates`. Ink nearby shows how the line
    /// runs but doesn't move.
    static func tidy(_ drawing: PKDrawing, writtenAt dates: Set<Date>) -> Outcome {
        let strokes = drawing.strokes
        let near = Self.strokes(in: drawing, near: dates)
        let new = near.filter { dates.contains(strokes[$0].path.creationDate) }
        guard !new.isEmpty else { return Outcome(drawing: drawing, lines: 0, changed: []) }
        return tidy(strokes, using: near, moving: Set(new), in: drawing)
    }

    /// The strokes written at `dates` and those close enough to share a line.
    static func strokes(in drawing: PKDrawing, near dates: Set<Date>) -> [Int] {
        let strokes = drawing.strokes
        let new = strokes.filter { dates.contains($0.path.creationDate) }
        guard let first = new.first else { return [] }
        let area = new.dropFirst()
            .reduce(first.renderBounds) { $0.union($1.renderBounds) }
            .insetBy(dx: -AutoTidy.reach, dy: -AutoTidy.reach)
        return strokes.indices.filter { strokes[$0].renderBounds.intersects(area) }
    }

    /// Whether a stroke can be treated as writing: not highlighter or partly erased.
    static func canRewrite(_ stroke: PKStroke) -> Bool {
        stroke.ink.inkType != .marker && stroke.mask == nil && stroke.transform.determinant != 0
    }

    /// Tidies the strokes at `indices` as one piece of writing. Highlighter and
    /// partly erased strokes are left out.
    private static func tidy(_ original: [PKStroke], using indices: [Int], moving: Set<Int>?, in drawing: PKDrawing) -> Outcome {
        var strokes = original
        let pens = indices.filter { canRewrite(original[$0]) }
        let points = pens.map { densePoints(of: original[$0]) }
        let locations = zip(pens, points).map { index, strokePoints -> [CGPoint] in
            let toPage = original[index].transform
            return strokePoints.map { $0.location.applying(toPage) }
        }
        let places = moving.map { allowed in Set(pens.indices.filter { allowed.contains(pens[$0]) }) }
        let result = HandwritingTidy.tidy(locations, moving: places)
        for (place, moved) in result.strokes {
            let index = pens[place]
            strokes[index] = rebuilt(original[index], from: points[place], movedTo: moved)
        }
        guard !result.strokes.isEmpty else { return Outcome(drawing: drawing, lines: 0, changed: []) }
        let changed = result.strokes.keys.map { strokes[pens[$0]] }
        return Outcome(drawing: PKDrawing(strokes: strokes), lines: result.lineAngles.count, changed: changed)
    }

    /// Points close enough together for smoothing to work on a fast stroke.
    private static func densePoints(of stroke: PKStroke) -> [PKStrokePoint] {
        let path = stroke.path
        guard path.count > 1 else { return Array(path) }
        var points = Array(path.interpolatedPoints(by: .distance(spacing)))
        let end = path.interpolatedPoint(at: CGFloat(path.count - 1))
        if let last = points.last, hypot(last.location.x - end.location.x, last.location.y - end.location.y) > 0.05 {
            points.append(end)
        }
        return points
    }

    private static func rebuilt(_ stroke: PKStroke, from points: [PKStrokePoint], movedTo locations: [CGPoint]) -> PKStroke {
        let toStroke = stroke.transform.inverted()
        let moved = zip(points, locations).map { point, location in
            PKStrokePoint(
                location: location.applying(toStroke),
                timeOffset: point.timeOffset,
                size: point.size,
                opacity: point.opacity,
                force: point.force,
                azimuth: point.azimuth,
                altitude: point.altitude
            )
        }
        let path = PKStrokePath(controlPoints: moved, creationDate: stroke.path.creationDate)
        return PKStroke(ink: stroke.ink, path: path, transform: stroke.transform, mask: nil, randomSeed: stroke.randomSeed)
    }
}

private extension CGAffineTransform {
    var determinant: CGFloat { a * d - b * c }
}

extension DocumentSession {
    /// Acts on a finished lasso loop when Inkfold, not PencilKit, handles it.
    func finishLasso(on page: PDFPage, inside loop: [CGPoint]) {
        switch lassoAction {
        case .move: break
        case .recolour: recolourStrokes(on: page, inside: loop)
        case .tidy: tidyStrokes(on: page, inside: loop)
        }
    }

    /// Tidies the writing inside a lasso loop drawn on `page`, in canvas space.
    func tidyStrokes(on page: PDFPage, inside loop: [CGPoint]) {
        tidyMessage = "Tidying…"
        tidy(page, using: { InkTidy.tidy($0, inside: loop) }, canApply: { true }) { [weak self] lines in
            self?.tidyMessage = Self.message(forTidiedLines: lines)
        }
    }

    private static func message(forTidiedLines lines: Int?) -> String {
        guard let lines else { return "The page changed. Circle the writing again" }
        switch lines {
        case 0: return "Nothing to tidy there. Circle a line you've written, or pick the pen to write"
        case 1: return "Tidied 1 line. Undo brings your original back"
        default: return "Tidied \(lines) lines. Undo brings your original back"
        }
    }

    /// Tidies strokes just written on `page`, picked out by when they were written.
    func tidyNewStrokes(_ dates: Set<Date>, on page: PDFPage) {
        let watcher = autoTidy
        tidy(page, using: { InkTidy.tidy($0, writtenAt: dates) }, canApply: { !watcher.isPenDown }) { _ in }
    }

    /// Works out the tidied ink away from the main thread, so the screen never
    /// waits for it. If the ink changed, tidying was cancelled or `canApply` says no
    /// by then, the result is dropped and `completion` gets nil.
    private func tidy(
        _ page: PDFPage,
        using work: @escaping (PKDrawing) -> InkTidy.Outcome,
        canApply: @escaping () -> Bool,
        completion: @escaping (Int?) -> Void
    ) {
        guard let ticket = autoTidy.ticket(for: page) else { return completion(nil) }
        let before = ink.lift(page)
        let structure = structureVersion
        DispatchQueue.global(qos: .userInitiated).async {
            let outcome = work(before)
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                guard canApply(), self.autoTidy.ticket(for: page) == ticket, self.structureVersion == structure else {
                    completion(nil)
                    return
                }
                if outcome.lines > 0 {
                    self.autoTidy.settle(outcome.changed, on: page)
                    self.replaceDrawing(on: page, with: outcome.drawing, undoingTo: before)
                }
                completion(outcome.lines)
            }
        }
    }
}
