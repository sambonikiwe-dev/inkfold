import Foundation
import CoreGraphics

/// Strokes that move as one: a letter with its dot and crossbar, or a run of
/// joined letters. Keeping them together keeps joined writing joined.
final class LetterGroup {
    let pieces: [InkPiece]
    let minX: Double
    let maxX: Double
    private var anchor: Double?
    private var shift = 0.0
    private var tilt = 0.0
    private var scale = 1.0
    private var tailScale = 1.0
    private var foot = 0.0
    var newCentre: Double

    var centre: Double { (minX + maxX) / 2 }
    var newWidth: Double { (maxX - minX) * scale }

    init(_ pieces: [InkPiece]) {
        self.pieces = pieces
        minX = pieces.map(\.span.minX).min() ?? 0
        maxX = pieces.map(\.span.maxX).max() ?? 0
        newCentre = (minX + maxX) / 2
    }

    /// The groups of a line, in writing order.
    static func groups(in line: WritingLine) -> [LetterGroup] {
        let size = line.size
        let pieces = line.pieces.sorted { $0.span.minX < $1.span.minX }
        let isSmall = pieces.map { max($0.span.width, $0.span.height) <= 0.45 * size }
        var owner = Array(pieces.indices)
        func root(_ index: Int) -> Int {
            var current = index
            while owner[current] != current {
                current = owner[current]
            }
            return current
        }
        for a in pieces.indices where !isSmall[a] {
            for b in pieces.indices where b > a && !isSmall[b] {
                if belongTogether(pieces[a], pieces[b], size: size) {
                    let from = root(a)
                    owner[from] = root(b)
                }
            }
        }
        for a in pieces.indices where isSmall[a] {
            var nearest = Double.infinity
            for b in pieces.indices where !isSmall[b] {
                let distance = pieces[a].distance(to: pieces[b]) + 0.3 * abs(pieces[a].span.midX - pieces[b].span.midX)
                if distance < nearest {
                    nearest = distance
                    owner[a] = root(b)
                }
            }
        }
        let grouped = Dictionary(grouping: pieces.indices, by: root)
        return grouped.values
            .map { indices in LetterGroup(indices.map { pieces[$0] }) }
            .sorted { $0.centre < $1.centre }
    }

    private static func belongTogether(_ a: InkPiece, _ b: InkPiece, size: Double) -> Bool {
        let overlap = min(a.span.maxX, b.span.maxX) - max(a.span.minX, b.span.minX)
        if overlap > 0 && overlap > 0.5 * min(a.span.width, b.span.width) { return true }
        return overlap > -0.14 * size && a.distance(to: b, within: 0.14 * size) < 0.14 * size
    }

    /// A dash or arrow drawn within the line. It stays where it is.
    func isArrow(letterHeight: Double) -> Bool {
        let width = maxX - minX
        let heights = pieces.flatMap(\.heights)
        let rise = (heights.max() ?? 0) - (heights.min() ?? 0)
        let length = pieces.reduce(0.0) { $0 + $1.length }
        return width > 1.6 * letterHeight && rise < 0.9 * letterHeight && length < 1.9 * width
    }

    /// Works out how far to move and resize the group so its feet meet the
    /// baseline and its small letters reach the topline. `ascender` is how high
    /// tall letters usually reach, if the line has any.
    func measure(against line: WritingLine, ascender: Double?) {
        let height = line.letterHeight
        let turns = pieces.flatMap(\.turns)
        let feet = turns.filter { $0.isFoot && abs($0.y - line.baseline) < 0.5 * height }
        let tops = turns.filter { !$0.isFoot && abs($0.y - line.topline) < 0.5 * height }
        let tall = turns.filter { !$0.isFoot && $0.y < line.topline - 0.5 * height }.map(\.y).min()
        if maxX - minX > 2.5 * height && feet.count >= 2 && feet.count + tops.count >= 5 {
            let rail = feet.map { CGPoint(x: $0.x, y: $0.y) } + tops.map { CGPoint(x: $0.x, y: $0.y + height) }
            tilt = 0.7 * InkMath.clamp(InkMath.steadySlope(rail, minimumRun: 0.8 * height), -0.15, 0.15)
        }
        let bottom = feet.isEmpty ? nil : InkMath.mean(feet.map { $0.y - tilt * ($0.x - centre) })
        let top = tops.isEmpty ? nil : InkMath.mean(tops.map { $0.y - tilt * ($0.x - centre) })
        var target = line.baseline
        if let bottom {
            anchor = bottom
            if let top, bottom - top > 0.3 * height {
                scale = height / (bottom - top)
            } else if let tall, let ascender, bottom > tall {
                scale = pow((line.baseline - ascender) / (bottom - tall), 0.6)
            }
        } else if let top {
            anchor = top
            target = line.topline
        }
        scale = InkMath.clamp(pow(scale, 0.8), 0.8, 1.25)
        if let anchor {
            shift = InkMath.clamp(0.85 * (target - anchor), -0.5 * height, 0.5 * height)
        }
    }

    /// Groups with nothing to measure, like a comma, move with their neighbours.
    /// Then sets how long tails should be, given the line's usual `tail`.
    static func finish(_ groups: [LetterGroup], on line: WritingLine, tail: Double?) {
        let measured = groups.filter { $0.anchor != nil }
        for group in groups where group.anchor == nil {
            let near = measured.sorted { abs($0.centre - group.centre) < abs($1.centre - group.centre) }.prefix(4)
            group.shift = InkMath.mean(near.map(\.shift))
        }
        for group in groups {
            let anchor = group.anchor ?? line.baseline
            group.anchor = anchor
            group.foot = anchor + (line.baseline - anchor - group.shift) / group.scale
            group.tailScale = group.scale
            let deepest = group.pieces.flatMap(\.turns).filter(\.isFoot).map { $0.y - group.foot }.max() ?? 0
            if let tail, deepest > 0.5 * line.letterHeight {
                group.tailScale = InkMath.clamp(pow(tail / deepest, 0.6), 0.75, 1.2)
            }
        }
    }

    /// Evens out the gaps between letters and between words, keeping the start
    /// and, where there are several words, the end of the run in place. While
    /// someone is still writing, `keepsEnd` holds the end for a single word too.
    static func space(_ groups: [LetterGroup], letterHeight height: Double, keepsEnd: Bool) {
        guard groups.count > 1, let first = groups.first, let last = groups.last else { return }
        let gaps = zip(groups, groups.dropFirst()).map { $1.minX - $0.maxX }
        let limit = wordGapLimit(gaps, letterHeight: height)
        let letterGap = InkMath.median(gaps.filter { $0 <= limit })
        let wordGaps = gaps.filter { $0 > limit }
        let wordGap = InkMath.median(wordGaps)
        var newGaps = gaps.map { gap -> Double in
            gap <= limit
                ? gap + InkMath.clamp(0.5 * (letterGap - gap), -0.25 * height, 0.25 * height)
                : gap + InkMath.clamp(0.6 * (wordGap - gap), -1.5 * height, 1.5 * height)
        }
        let widths = groups.reduce(0.0) { $0 + $1.newWidth }
        let spare = last.maxX - first.minX - widths - newGaps.reduce(0, +)
        if wordGaps.isEmpty && keepsEnd {
            newGaps = newGaps.map { $0 + spare / Double(gaps.count) }
        } else if !wordGaps.isEmpty {
            let share = InkMath.clamp(spare / Double(wordGaps.count), -0.4 * wordGap, 0.4 * wordGap)
            for index in gaps.indices where gaps[index] > limit {
                newGaps[index] += share
            }
        }
        var x = first.minX
        for (index, group) in groups.enumerated() {
            group.newCentre = x + group.newWidth / 2
            x += group.newWidth + (index < newGaps.count ? newGaps[index] : 0)
        }
    }

    /// The gap that separates words, set at the widest jump in gap sizes.
    private static func wordGapLimit(_ gaps: [Double], letterHeight height: Double) -> Double {
        var limit = 0.8 * height
        var widest = 0.0
        let sorted = gaps.sorted()
        for (a, b) in zip(sorted, sorted.dropFirst()) {
            let middle = (a + b) / 2
            if middle > 0.45 * height && middle < 1.5 * height && b - a > widest {
                widest = b - a
                limit = middle
            }
        }
        return limit
    }

    /// Where a point of this group ends up, both in the line's turned axes.
    func moved(_ point: CGPoint, on line: WritingLine) -> CGPoint {
        let anchor = self.anchor ?? line.baseline
        let x = Double(point.x)
        let height = Double(point.y) - line.middle(at: x) - tilt * (x - centre)
        let body = anchor + shift + scale * (min(height, foot) - anchor)
        let tail = tailScale * max(0, height - foot)
        let newX = newCentre + scale * (x - centre)
        return CGPoint(x: newX, y: line.straightenedMiddle(at: newX) + body + tail)
    }
}
