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
    /// y runs down. With `moving` only those strokes may change: the rest guide
    /// the line they sit on and stay exactly where they are.
    public static func tidy(_ strokes: [[CGPoint]], moving: Set<Int>? = nil) -> Result {
        let all = strokes.enumerated().compactMap { index, points -> InkPiece? in
            points.isEmpty ? nil : InkPiece(index: index, points: points)
        }
        let lines = writingLines(among: all)
        var result: [Int: [CGPoint]] = [:]
        var angles: [Double] = []
        for line in lines {
            let before = result.count
            tidy(line, moving: moving, into: &result)
            if result.count > before {
                angles.append(line.angle)
            }
        }
        return Result(strokes: result, lineAngles: angles)
    }

    /// The lines of writing among `pieces`. With `takesShortWords`, a short word
    /// with no longer line to guide it counts as written level.
    static func writingLines(among pieces: [InkPiece], takesShortWords: Bool = false) -> [WritingLine] {
        let roughSize = InkPiece.letterSize(of: pieces)
        guard roughSize > 0 else { return [] }
        for piece in pieces {
            piece.samples = InkMath.resample(piece.points, step: roughSize / 3)
        }
        let writing = withoutDrawings(pieces, roughSize: roughSize)
        let size = InkPiece.letterSize(of: writing)
        guard size > 0 else { return [] }

        var rules = Set<Int>()
        var lines: [WritingLine] = []
        for block in LineFinder.lines(in: writing, letterSize: size) {
            lines += readable(block, rules: &rules, takesShortWords: takesShortWords)
        }
        adopt(writing.filter { !rules.contains($0.index) }, into: lines)
        return lines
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
    private static func readable(_ block: [WritingLine], rules: inout Set<Int>, takesShortWords: Bool) -> [WritingLine] {
        var candidates: [(line: WritingLine, rules: Set<Int>)] = []
        for line in block {
            line.settle()
            let found = Set(line.rules().map(\.index))
            if !found.isEmpty {
                line.pieces.removeAll { found.contains($0.index) }
                guard !line.pieces.isEmpty else { continue }
                line.settle()
            }
            if line.looksLikeWriting {
                candidates.append((line, found))
            }
        }
        let long = candidates.map(\.line).filter { $0.width >= 6 * $0.letterHeight }
        var kept: [WritingLine] = []
        for (line, found) in candidates where isReadable(line, besides: long, takesShortWords: takesShortWords) {
            kept.append(line)
            rules.formUnion(found)
        }
        return kept
    }

    private static func isReadable(_ line: WritingLine, besides long: [WritingLine], takesShortWords: Bool) -> Bool {
        if line.width >= 6 * line.letterHeight { return true }
        let start = line.pieces[0].centre
        let closest = long.min {
            InkMath.distance($0.pieces[0].centre, start) < InkMath.distance($1.pieces[0].centre, start)
        }
        if closest == nil, line.width >= 4 * line.letterHeight { return true }
        guard closest != nil || takesShortWords else { return false }
        line.settle(at: closest?.angle ?? 0)
        return line.looksLikeWriting
    }

    /// Adds letters left over beside a line they fit, then loose dots near a letter,
    /// so no word is half tidied. It repeats while lines grow, because a word's
    /// first letter often reaches the line only through the letter after it.
    private static func adopt(_ pieces: [InkPiece], into lines: [WritingLine]) {
        let placed = Set(lines.flatMap { $0.pieces.map(\.index) })
        let loose = pieces.filter { !placed.contains($0.index) }
        var grown: [WritingLine] = []
        for areTiny in [false, true] {
            var waiting = loose.filter { isTiny($0) == areTiny }
            var count = Int.max
            while !waiting.isEmpty, waiting.count < count {
                count = waiting.count
                waiting.removeAll { piece in
                    guard let host = nearestLine(for: piece, among: lines) else { return false }
                    host.pieces.append(piece)
                    if !grown.contains(where: { $0 === host }) {
                        grown.append(host)
                    }
                    return true
                }
            }
        }
        grown.forEach { $0.settle(at: $0.angle) }
    }

    private static func isTiny(_ piece: InkPiece) -> Bool {
        piece.reach <= 0.45 * piece.localSize
    }

    /// The nearest line a stroke belongs to. One off the middle of the line, like
    /// the bar of a t, has to touch a letter already there.
    private static func nearestLine(for piece: InkPiece, among lines: [WritingLine]) -> WritingLine? {
        var host: WritingLine?
        var nearest = Double.infinity
        for line in lines where piece.reach < 2.6 * line.size {
            piece.turn(to: line.angle)
            let height = line.middle(at: piece.span.midX)
            let margin = 0.2 * line.size
            let isOnLine = piece.span.minY - margin <= height && height <= piece.span.maxY + margin
            var limit = isOnLine ? 3 * line.size : 0.3 * line.size
            if isTiny(piece) {
                limit = 1.6 * line.size
            } else if !isOnLine && piece.reach > line.size {
                continue
            }
            let distance = line.pieces.reduce(Double.infinity) { min($0, piece.distance(to: $1, within: limit)) }
            if distance < limit && distance < nearest {
                nearest = distance
                host = line
            }
        }
        return host
    }

    /// Letters that must stay put split the line into runs, like an arrow does.
    private static func tidy(_ line: WritingLine, moving: Set<Int>?, into result: inout [Int: [CGPoint]]) {
        if let moving, !line.pieces.contains(where: { moving.contains($0.index) }) { return }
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
            let isFixed = moving.map { allowed in group.pieces.contains { !allowed.contains($0.index) } } ?? false
            if isFixed || group.isArrow(letterHeight: height) {
                runs.append([])
            } else {
                runs[runs.count - 1].append(group)
            }
        }
        for run in runs {
            LetterGroup.space(run, letterHeight: height, keepsEnd: moving != nil)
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
