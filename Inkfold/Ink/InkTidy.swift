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

/// Tidies the handwriting a lasso loop selects. Colour, pen, width and pressure
/// stay with each stroke, and strokes that aren't writing stay as they were.
enum InkTidy {
    private static let spacing: CGFloat = 0.8

    static func tidy(_ drawing: PKDrawing, inside loop: [CGPoint]) -> (drawing: PKDrawing, lines: Int) {
        let picked = LassoGeometry.selectedIndices(of: drawing.strokes.map(InkRecolour.strokePoints), loop: loop)
        return tidy(drawing, strokes: picked)
    }

    /// Tidies the strokes at `indices` as one piece of writing. Highlighter and
    /// partly erased strokes are left out.
    static func tidy(_ drawing: PKDrawing, strokes indices: [Int]) -> (drawing: PKDrawing, lines: Int) {
        var strokes = drawing.strokes
        let pens = indices.filter { index in
            let stroke = strokes[index]
            return stroke.ink.inkType != .marker && stroke.mask == nil && stroke.transform.determinant != 0
        }
        let points = pens.map { densePoints(of: strokes[$0]) }
        let locations = zip(pens, points).map { index, strokePoints -> [CGPoint] in
            let toPage = strokes[index].transform
            return strokePoints.map { $0.location.applying(toPage) }
        }
        let result = HandwritingTidy.tidy(locations)
        guard !result.strokes.isEmpty else { return (drawing, 0) }
        for (place, moved) in result.strokes {
            let index = pens[place]
            strokes[index] = rebuilt(strokes[index], from: points[place], movedTo: moved)
        }
        return (PKDrawing(strokes: strokes), result.lineAngles.count)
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
        let before = ink.lift(page)
        let result = InkTidy.tidy(before, inside: loop)
        guard result.lines > 0 else {
            tidyMessage = "Nothing changed. Circle a whole line of writing"
            return
        }
        replaceDrawing(on: page, with: result.drawing, undoingTo: before)
        tidyMessage = result.lines == 1 ? "Tidied 1 line. Undo brings your original back" : "Tidied \(result.lines) lines. Undo brings your original back"
    }
}
