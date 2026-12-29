import CoreGraphics
import Foundation

/// A word read from handwriting, how far along the writing it reaches, and
/// whether the reading can be trusted.
public struct ReadWord: Equatable {
    public let text: String
    public let start: Double
    public let end: Double
    public let isClear: Bool

    public init(text: String, start: Double, end: Double, isClear: Bool) {
        self.text = text
        self.start = start
        self.end = end
        self.isClear = isClear
    }
}

/// A stretch of new handwriting on one line, with nothing else in between, and
/// where it sits. Distances run along the writing, turned by `angle`. `inkHeight` is the
/// letter height that its ink shows by itself, once it is known what it says.
public struct WritingRun {
    struct Extent {
        let stroke: Int
        let start: Double
        let end: Double
        let top: Double
        let bottom: Double
    }

    public let angle: Double
    public let letterHeight: Double
    public var inkHeight: Double?
    let extents: [Extent]
    let base: (Double) -> Double
    let limit: Double
    var isRough = false
    var obstacles: [Extent] = []
    var printed: PrintedPage?

    public var strokes: [Int] { extents.map(\.stroke) }
    public var start: Double { extents.map(\.start).min() ?? 0 }
    public var end: Double { extents.map(\.end).max() ?? 0 }

    /// Finds the runs written with the strokes in `new`. The other strokes show
    /// how each line runs and how much room there is, but aren't part of a run.
    public static func find(in strokes: [[CGPoint]], new: Set<Int>, page: CGRect) -> [WritingRun] {
        let pieces = strokes.enumerated().compactMap { index, points -> InkPiece? in
            points.isEmpty ? nil : InkPiece(index: index, points: points)
        }
        let found = HandwritingTidy.writingLines(among: pieces, takesShortWords: true)
        let lines = found.filter { line in
            line.pieces.count > 3 || !found.contains { other in
                other.pieces.count > line.pieces.count && parts(from: line.pieces, of: other).count == line.pieces.count
            }
        }
        var placed = Set(lines.flatMap { $0.pieces.map(\.index) })
        return lines.flatMap { line -> [WritingRun] in
            let left = pieces.filter { new.contains($0.index) && !placed.contains($0.index) }
            let letters = parts(from: left, of: line)
            placed.formUnion(letters.map(\.index))
            let written = line.pieces.filter { new.contains($0.index) } + letters
            return runs(of: written, on: line, among: pieces, page: page)
        }
    }

    private static func place(of piece: InkPiece, on line: WritingLine) -> InkSpan {
        InkSpan(piece.samples.map { InkMath.turned($0, by: line.angle) })
    }

    /// The strokes among `loose` that belong to letters of this line, like the stem
    /// and bar of a T, found from the line outwards.
    private static func parts(from loose: [InkPiece], of line: WritingLine) -> [InkPiece] {
        var waiting = loose.filter { couldBePart($0, of: line) }
        var known = line.pieces
        var found: [InkPiece] = []
        while let next = waiting.firstIndex(where: { piece in
            known.contains { $0.distance(to: piece, within: line.letterHeight) < line.letterHeight }
        }) {
            let piece = waiting.remove(at: next)
            known.append(piece)
            found.append(piece)
        }
        return found
    }

    /// Whether a stroke has the size and height of a letter or part of one.
    /// Underlines, arrows and boxes don't.
    private static func couldBePart(_ piece: InkPiece, of line: WritingLine) -> Bool {
        let height = line.letterHeight
        guard height > 0, piece.reach < 2.6 * height else { return false }
        let span = place(of: piece, on: line)
        let rise = line.middle(at: span.midX) + line.baseline - span.midY
        guard rise > -0.4 * height, rise < 2.4 * height else { return false }
        let isFlat = span.height < 0.35 * span.width
        return !(isFlat && (rise < 0.05 * height || span.width > 1.3 * height && rise < 1.1 * height))
    }

    private static func runs(of written: [InkPiece], on line: WritingLine, among all: [InkPiece], page: CGRect) -> [WritingRun] {
        let height = line.letterHeight
        guard !written.isEmpty, height > 0 else { return [] }
        let isWritten = Set(written.map(\.index))
        let obstacles = all.filter { !isWritten.contains($0.index) }.map { place(of: $0, on: line) }.filter { span in
            let rise = line.middle(at: span.midX) - span.midY
            return span.maxX > line.minX && rise < 1.2 * height && rise > -0.6 * height
        }
        let extents = written.map { piece -> Extent in
            let span = place(of: piece, on: line)
            return Extent(stroke: piece.index, start: span.minX, end: span.maxX, top: span.minY, bottom: span.maxY)
        }.sorted { $0.start < $1.start }
        var groups: [[Extent]] = []
        var reached = -Double.infinity
        for extent in extents {
            let isBlocked = obstacles.contains { $0.midX > reached && $0.midX < extent.start }
            if groups.isEmpty || extent.start - reached > 4.5 * height || isBlocked {
                groups.append([])
            }
            groups[groups.count - 1].append(extent)
            reached = max(reached, extent.end)
        }
        let base = { (x: Double) in line.straightenedMiddle(at: x) + line.baseline }
        return groups.map { group in
            let start = group.map(\.start).min() ?? 0
            let end = group.map(\.end).max() ?? 0
            let next = obstacles.map(\.minX).filter { $0 > end - 0.2 * height }.min() ?? .infinity
            let origin = InkMath.turned(CGPoint(x: start, y: base(start)), by: -line.angle)
            let edge = start + room(from: origin, along: line.angle, in: page)
            return WritingRun(angle: line.angle, letterHeight: height, extents: group, base: base, limit: min(next - 0.4 * height, edge))
        }
    }

    /// How far it is from `point` to the edge of the page in a direction.
    static func room(from point: CGPoint, along angle: Double, in page: CGRect) -> Double {
        var room = Double.infinity
        let directions = [(cos(angle), Double(point.x - page.minX), Double(page.maxX - point.x)),
                          (sin(angle), Double(point.y - page.minY), Double(page.maxY - point.y))]
        for (step, before, after) in directions {
            if step > 0.01 { room = min(room, after / step) }
            if step < -0.01 { room = min(room, before / -step) }
        }
        return max(room - 4, 0)
    }

    /// The stretches of this run whose words can be trusted, each with its words.
    /// The other words keep their own ink. If most of a run is unclear, the rest
    /// is likely wrong too, so nothing is kept.
    public func parts(reading words: [ReadWord]) -> [(run: WritingRun, words: [String])] {
        let words = words.sorted { $0.start < $1.start }
        guard !words.isEmpty, 2 * words.filter(\.isClear).count > words.count else { return [] }
        var owned = [[Extent]](repeating: [], count: words.count)
        for extent in extents {
            let middle = (extent.start + extent.end) / 2
            let distances = words.map { max($0.start - middle, middle - $0.end, 0) + 0.01 * abs(($0.start + $0.end) / 2 - middle) }
            if let nearest = distances.indices.min(by: { distances[$0] < distances[$1] }) {
                owned[nearest].append(extent)
            }
        }
        var result: [(run: WritingRun, words: [String])] = []
        var index = 0
        while index < words.count {
            guard words[index].isClear else {
                index += 1
                continue
            }
            let first = index
            while index < words.count, words[index].isClear {
                index += 1
            }
            let extents = owned[first..<index].flatMap { $0 }
            guard !extents.isEmpty else { continue }
            let next = owned[index...].joined().map(\.start).min().map { $0 - 0.4 * letterHeight } ?? limit
            let run = WritingRun(angle: angle, letterHeight: letterHeight, extents: extents, base: base, limit: min(next, limit), isRough: isRough, obstacles: obstacles, printed: printed)
            result.append((run, words[first..<index].map(\.text)))
        }
        return result
    }

    /// The letter height to write this run at. Handwriting swells and shrinks from
    /// line to line, so the `last` size is kept until the writing clearly changes.
    public func size(after last: Double?) -> Double {
        guard let last, abs(log(letterHeight / last)) < 0.3 else { return letterHeight }
        return last
    }

    /// The words written along this run with letters of `size`, in the page's
    /// space, or nil if they don't fit or are too unlike the writing in length to
    /// be what it says.
    public func setting(_ words: [PenWord], xHeight: Double, size: Double) -> [[CGPoint]]? {
        guard !words.isEmpty, xHeight > 0 else { return nil }
        let scale = size / xHeight
        let text = words.reduce(0) { $0 + $1.width * scale }
        let start = self.start
        let written = end - start
        let spaces = Double(words.count - 1)
        guard text + 0.6 * size * spaces > 0.4 * written, text < 2.2 * written + size else { return nil }
        var space = spaces > 0 ? InkMath.clamp((written - text) / spaces, 0.6 * size, 1.1 * size) : 0
        var squeeze = InkMath.clamp((written - spaces * space) / text, 0.85, 1)
        if start + text * squeeze + spaces * space > limit {
            space = min(space, 0.6 * size)
            squeeze = min(squeeze, (limit - start - spaces * space) / text)
            guard squeeze >= 0.7 else { return nil }
        }
        let startBase = base(start)
        let slope = written > 0 ? (base(end) - startBase) / written : 0
        return Self.row(of: words, scale: scale, squeeze: squeeze, space: space).map { stroke in
            stroke.map { point in
                let x = Double(point.x)
                let place = CGPoint(x: start + x, y: startBase + slope * x + Double(point.y))
                return InkMath.turned(place, by: -angle)
            }
        }
    }

    /// Words side by side from zero, on a level baseline at zero, for a sample.
    public static func sample(of words: [PenWord], xHeight: Double, letterHeight: Double) -> [[CGPoint]] {
        row(of: words, scale: letterHeight / xHeight, squeeze: 1, space: 0.8 * letterHeight)
    }

    private static func row(of words: [PenWord], scale: Double, squeeze: Double, space: Double) -> [[CGPoint]] {
        var result: [[CGPoint]] = []
        var x = 0.0
        for word in words {
            result += word.strokes.map { stroke in
                stroke.map { CGPoint(x: x + Double($0.x) * scale * squeeze, y: -Double($0.y) * scale) }
            }
            x += word.width * scale * squeeze + space
        }
        return result
    }
}
