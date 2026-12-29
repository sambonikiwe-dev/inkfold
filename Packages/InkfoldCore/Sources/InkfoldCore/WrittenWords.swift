import CoreGraphics
import Foundation

/// Tells words apart while they are being written, going by the gaps between
/// strokes. It learns how wide this hand's gaps are as it goes.
public struct WrittenWords {
    /// Where the latest stroke belongs. A mark is a dot or bar that lands on an
    /// earlier word after the pen has moved on.
    public enum Place: Equatable {
        case startsWord(continuesLine: Bool)
        case joinsLast
        case marks(Int)
    }

    private static let usualGap = 0.8
    private static let cautiousGap = 0.9
    private static let widestGap = 2.9
    private var words: [[InkPiece]] = []
    private var shown: [Int: [InkPiece]] = [:]
    private var recent: [InkPiece] = []
    private var gaps: [Double] = []
    private var count = 0

    public init() {}

    /// Forgets the words but not how wide this hand's gaps are.
    public mutating func startOver() {
        words = []
        shown = [:]
        recent = []
        count = 0
    }

    /// Places the next stroke, given in the page's space.
    public mutating func add(_ points: [CGPoint]) -> Place {
        let piece = InkPiece(index: count, points: points)
        count += 1
        recent = recent.suffix(24) + [piece]
        let size = InkPiece.letterSize(of: recent)
        piece.samples = InkMath.resample(points, step: max(size / 10, 0.2))
        guard let ink = words.last else { return start(with: piece, continuesLine: false) }
        guard size > 0 else { return join(piece) }

        let last = shown[words.count - 1] ?? ink
        let limit = gapLimit(for: size)
        let gap = Self.distance(from: piece, to: last, within: 5 * size)
        let isPastInk = piece.bounds.minX > (ink.map(\.bounds.maxX).max() ?? 0)
        let written = shown[words.count - 1] == nil || !isPastInk ? gap : Self.distance(from: piece, to: ink, within: 5 * size)
        let drop = Double(piece.centre.y) - (last.map { Double($0.centre.y) }.max() ?? 0)
        let isOnLine = drop < 1.4 * size
        if isOnLine, written < 3 * size {
            gaps = gaps.suffix(39) + [written / size]
        }
        if isOnLine, gap < limit { return join(piece) }
        if let word = markedWord(by: piece, size: size, limit: limit) {
            add(piece, to: word)
            return .marks(word)
        }
        let isAhead = piece.centre.x > (last.map(\.centre.x).min() ?? 0)
        return start(with: piece, continuesLine: isOnLine && isAhead && min(gap, written) < sentenceGap(for: size))
    }

    /// Notes how a word looks on the page now, because that is what the pen goes by
    /// from here on.
    public mutating func show(_ word: Int, as strokes: [[CGPoint]]) {
        guard words.indices.contains(word) else { return }
        let step = max(InkPiece.letterSize(of: recent) / 10, 0.2)
        shown[word] = strokes.filter { !$0.isEmpty }.map { points in
            let piece = InkPiece(index: -1, points: points)
            piece.samples = InkMath.resample(points, step: step)
            return piece
        }
    }

    /// Takes the stroke just added out of its word, to start one of its own.
    public mutating func startWordWithLastStroke() {
        guard let word = words.indices.last(where: { words[$0].last?.index == count - 1 }) else { return }
        shown[word]?.removeAll { $0.index == count - 1 }
        words.append([words[word].removeLast()])
    }

    private mutating func start(with piece: InkPiece, continuesLine: Bool) -> Place {
        words.append([piece])
        return .startsWord(continuesLine: continuesLine)
    }

    private mutating func join(_ piece: InkPiece) -> Place {
        add(piece, to: words.count - 1)
        return .joinsLast
    }

    private mutating func add(_ piece: InkPiece, to word: Int) {
        words[word].append(piece)
        shown[word]?.append(piece)
    }

    private static func distance(from piece: InkPiece, to word: [InkPiece], within limit: Double) -> Double {
        word.reduce(Double.infinity) { min($0, $1.distance(to: piece, within: limit)) }
    }

    /// The gap that ends a word: the widest jump among this hand's gaps, close to
    /// what is usual, once enough of them have been seen.
    private func gapLimit(for size: Double) -> Double {
        let sorted = gaps.filter { $0 < 2.5 }.sorted()
        guard sorted.count >= 12 else { return Self.cautiousGap * size }
        var best = (weight: 0.08, limit: Self.usualGap)
        for (low, high) in zip(sorted, sorted.dropFirst()) {
            let middle = (low + high) / 2
            guard middle > 0.35, middle < 1.6 else { continue }
            let off = (middle - Self.usualGap) / 0.2
            let weight = (high - low) * exp(-off * off / 2)
            if weight > best.weight {
                best = (weight, middle)
            }
        }
        return best.limit * size
    }

    /// The widest gap inside a sentence. Anything further is another column or a note in
    /// the margin. It is twice what this hand usually leaves, once that is known.
    private func sentenceGap(for size: Double) -> Double {
        let between = gaps.filter { $0 >= gapLimit(for: 1) && $0 < Self.widestGap }
        guard between.count >= 4 else { return Self.widestGap * size }
        return InkMath.clamp(2 * InkMath.median(between), 1.8, Self.widestGap) * size
    }

    private func markedWord(by piece: InkPiece, size: Double, limit: Double) -> Int? {
        let mark = InkSpan(piece.points)
        let isBar = mark.height < 0.35 * mark.width && piece.reach < 1.4 * size
        guard isBar || piece.reach < 0.45 * size else { return nil }
        var nearest = (word: -1, distance: limit)
        for word in words.indices.dropLast().suffix(5) {
            let distance = Self.distance(from: piece, to: shown[word] ?? words[word], within: limit)
            if distance < nearest.distance {
                nearest = (word, distance)
            }
        }
        guard nearest.word >= 0 else { return nil }
        let area = InkSpan((shown[nearest.word] ?? words[nearest.word]).flatMap(\.points))
        let isWithin = mark.minX > area.minX - 0.3 * size && mark.maxX < area.maxX + 0.3 * size && mark.midY < area.maxY
        return isWithin ? nearest.word : nil
    }
}
