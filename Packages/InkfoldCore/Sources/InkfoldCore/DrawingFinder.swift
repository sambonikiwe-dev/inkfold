import Foundation
import CoreGraphics

/// Picks out strokes that aren't writing: rules, underlines, arrows, boxes and
/// rings. When in doubt a stroke counts as a drawing, so it stays as drawn.
enum DrawingFinder {
    static func drawings(in pieces: [InkPiece], letterSize size: Double) -> Set<Int> {
        var found = Set<Int>()
        for piece in pieces where isShape(piece, among: pieces, size: size) {
            found.insert(piece.index)
        }
        for _ in 0..<3 {
            let known = pieces.filter { found.contains($0.index) }
            guard !known.isEmpty else { break }
            for piece in pieces where !found.contains(piece.index) {
                if isConnector(piece, between: known, size: size) || isArrowhead(piece, on: known, size: size) {
                    found.insert(piece.index)
                }
            }
        }
        return found
    }

    private static func isShape(_ piece: InkPiece, among pieces: [InkPiece], size: Double) -> Bool {
        if piece.reach > 3 * size && piece.length < 1.5 * piece.reach { return true }
        if piece.thickness > 2.6 * size { return true }
        guard let first = piece.points.first, let last = piece.points.last,
              InkMath.distance(first, last) < 0.3 * piece.reach,
              piece.length < 4 * piece.reach,
              piece.thickness > 0.3 * piece.reach else { return false }
        if piece.thickness > 0.5 * size && boxiness(of: piece.points) > 0.87 { return true }
        guard piece.reach > 1.3 * size else { return false }
        let inside = pieces.filter { $0 !== piece && LassoGeometry.contains(piece.points, $0.centre) }
        return inside.count >= 2
    }

    /// The share of its tightest rectangle that a closed stroke covers. A round
    /// letter covers about 0.79 of it, and a drawn box nearly all.
    private static func boxiness(of points: [CGPoint]) -> Double {
        var narrowest = Double.infinity
        var angle = 0.0
        for step in 0..<36 {
            let candidate = Double(step) * .pi / 36
            let width = InkMath.extent(points, along: candidate)
            if width < narrowest {
                narrowest = width
                angle = candidate
            }
        }
        let rectangle = narrowest * InkMath.extent(points, along: angle + .pi / 2)
        guard rectangle > 0 else { return 0 }
        var doubled = 0.0
        for index in points.indices {
            let a = points[index]
            let b = points[(index + 1) % points.count]
            doubled += Double(a.x * b.y - b.x * a.y)
        }
        return abs(doubled) / 2 / rectangle
    }

    /// A straight stroke that runs from one drawing to another.
    private static func isConnector(_ piece: InkPiece, between known: [InkPiece], size: Double) -> Bool {
        guard piece.reach > 0.4 * size, piece.length < 1.15 * piece.reach,
              let first = piece.points.first, let last = piece.points.last else { return false }
        return [first, last].allSatisfy { end in
            known.contains { $0.distance(to: end) < 0.35 * size }
        }
    }

    /// A short stroke at the end of a drawn line.
    static func isArrowhead(_ piece: InkPiece, on known: [InkPiece], size: Double) -> Bool {
        guard piece.reach > 0.3 * size, piece.reach < 1.3 * size, piece.length < 2.2 * piece.reach else { return false }
        return known.contains { line in
            guard line.length < 1.5 * line.reach, let first = line.points.first, let last = line.points.last else { return false }
            return min(piece.distance(to: first), piece.distance(to: last)) < 0.3 * size
        }
    }
}
