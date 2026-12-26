import Foundation
import CoreGraphics

/// Makes handwriting neater along the angle it was written at. Letters keep
/// their own shapes. Drawings, and anything that isn't clearly writing, are
/// left out of the result.
public enum HandwritingTidy {
    /// New points for each stroke that changed, by its place in the input and as
    /// many as went in, and the angle of each tidied line in radians, clockwise.
    public struct Result {
        public let strokes: [Int: [CGPoint]]
        public let lineAngles: [Double]

        public static let unchanged = Result(strokes: [:], lineAngles: [])
    }

    /// Tidies `strokes`, given in the order they were written, in a space where
    /// y runs down.
    public static func tidy(_ strokes: [[CGPoint]]) -> Result {
        let all = strokes.enumerated().compactMap { index, points -> InkPiece? in
            points.isEmpty ? nil : InkPiece(index: index, points: points)
        }
        let roughSize = InkPiece.letterSize(of: all)
        guard roughSize > 0 else { return .unchanged }
        for piece in all {
            piece.samples = InkMath.resample(piece.points, step: roughSize / 3)
        }
        let writing = withoutDrawings(all, roughSize: roughSize)
        let size = InkPiece.letterSize(of: writing)
        guard size > 0 else { return .unchanged }

        var rules = Set<Int>()
        var lines: [WritingLine] = []
        for block in LineFinder.lines(in: writing, letterSize: size) {
            lines += readable(block, rules: &rules)
        }
        adopt(writing.filter { !rules.contains($0.index) }, into: lines)

        var result: [Int: [CGPoint]] = [:]
        for line in lines {
            tidy(line, into: &result)
        }
        return Result(strokes: result, lineAngles: lines.map(\.angle))
    }

    /// Large drawings throw off the first guess at the letter size, so the search
    /// for drawings runs again once they are out of the way.
    private static func withoutDrawings(_ pieces: [InkPiece], roughSize: Double) -> [InkPiece] {
        let first = DrawingFinder.drawings(in: pieces, letterSize: roughSize)
        let size = InkPiece.letterSize(of: pieces.filter { !first.contains($0.index) })
        guard size > 0 else { return [] }
        let second = DrawingFinder.drawings(in: pieces, letterSize: size)
        return pieces.filter { !second.contains($0.index) }
    }

    /// The lines of a block that are clearly writing. A line too short to show its
    /// own angle takes the angle of the nearest long one, or is left alone.
    private static func readable(_ block: [WritingLine], rules: inout Set<Int>) -> [WritingLine] {
        var candidates: [WritingLine] = []
        for line in block {
            line.settle()
            let found = Set(line.rules().map(\.index))
            if !found.isEmpty {
                line.pieces.removeAll { found.contains($0.index) }
                guard !line.pieces.isEmpty else { continue }
                line.settle()
            }
            if line.looksLikeWriting {
                rules.formUnion(found)
                candidates.append(line)
            }
        }
        let long = candidates.filter { $0.width >= 6 * $0.letterHeight }
        return candidates.filter { line in
            if line.width >= 6 * line.letterHeight { return true }
            let start = line.pieces[0].centre
            let guide = long.min {
                InkMath.distance($0.pieces[0].centre, start) < InkMath.distance($1.pieces[0].centre, start)
            }
            guard let guide else { return line.width >= 4 * line.letterHeight }
            line.settle(at: guide.angle)
            return line.looksLikeWriting
        }
    }

    /// Adds letters left over beside a line they fit, then loose dots near a letter,
    /// so no word is half tidied.
    private static func adopt(_ pieces: [InkPiece], into lines: [WritingLine]) {
        var placed = Set(lines.flatMap { $0.pieces.map(\.index) })
        var grown: [WritingLine] = []
        let isTiny = { (piece: InkPiece) in piece.reach <= 0.45 * piece.localSize }
        for piece in pieces.filter({ !isTiny($0) }) + pieces.filter(isTiny) where !placed.contains(piece.index) {
            var host: WritingLine?
            var nearest = Double.infinity
            for line in lines where piece.reach < 2.6 * line.size {
                piece.turn(to: line.angle)
                let height = line.middle(at: piece.span.midX)
                let margin = 0.2 * line.size
                let isOnLine = piece.span.minY - margin <= height && height <= piece.span.maxY + margin
                guard isOnLine || isTiny(piece) else { continue }
                let distance = line.pieces.reduce(Double.infinity) { min($0, piece.distance(to: $1)) }
                if distance < (isTiny(piece) ? 1.6 : 3) * line.size && distance < nearest {
                    nearest = distance
                    host = line
                }
            }
            if let host {
                host.pieces.append(piece)
                placed.insert(piece.index)
                if !grown.contains(where: { $0 === host }) {
                    grown.append(host)
                }
            }
        }
        grown.forEach { $0.settle(at: $0.angle) }
    }

    private static func tidy(_ line: WritingLine, into result: inout [Int: [CGPoint]]) {
        let height = line.letterHeight
        let groups = LetterGroup.groups(in: line)
        let tall = line.tops.filter { $0 < line.topline - 0.5 * height }
        let deep = line.feet.filter { $0 > line.baseline + 0.5 * height }
        let ascender = tall.count > 1 ? InkMath.median(tall) : nil
        let tail = deep.count > 1 ? InkMath.median(deep) - line.baseline : nil
        groups.forEach { $0.measure(against: line, ascender: ascender) }
        LetterGroup.finish(groups, on: line, tail: tail)

        var runs: [[LetterGroup]] = [[]]
        for group in groups {
            if group.isArrow(letterHeight: height) {
                runs.append([])
            } else {
                runs[runs.count - 1].append(group)
            }
        }
        for run in runs {
            LetterGroup.space(run, letterHeight: height)
            for group in run {
                for piece in group.pieces {
                    let smoothed = StrokeSmoother.smooth(piece.points, reach: 0.11 * line.size)
                    result[piece.index] = smoothed.map { point in
                        let moved = group.moved(InkMath.turned(point, by: line.angle), on: line)
                        return InkMath.turned(moved, by: -line.angle)
                    }
                }
            }
        }
    }
}
