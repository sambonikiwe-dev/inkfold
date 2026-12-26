import Foundation
import CoreGraphics

/// A line of handwriting: its strokes, the angle it was written at, and a
/// gentle curve through the middle of its letters.
final class WritingLine {
    var pieces: [InkPiece]
    let size: Double
    private(set) var angle: Double
    private(set) var minX = 0.0
    private(set) var maxX = 0.0
    private(set) var middleX = 0.0
    private(set) var offset: Double
    private(set) var slope = 0.0
    private(set) var bend = 0.0
    private(set) var baseline = 0.0
    private(set) var topline = 0.0
    private(set) var feet: [Double] = []
    private(set) var tops: [Double] = []

    var width: Double { maxX - minX }
    var letterHeight: Double { baseline - topline }

    init(pieces: [InkPiece], size: Double, angle: Double) {
        self.pieces = pieces
        self.size = size
        self.angle = angle
        offset = pieces.first?.span.midY ?? 0
        maxX = pieces.first?.span.maxX ?? 0
    }

    /// Height of the line's middle at `x`, in its turned axes.
    func middle(at x: Double) -> Double {
        let run = x - middleX
        return offset + slope * run + bend * run * run
    }

    /// The middle with most of the wander taken out, which tidied letters follow.
    func straightenedMiddle(at x: Double) -> Double {
        let run = x - middleX
        let half = width / 2
        return offset + slope * run + 0.3 * bend * run * run + 0.7 * bend * half * half / 3
    }

    func add(_ piece: InkPiece) {
        pieces.append(piece)
        maxX = max(maxX, piece.span.maxX)
        offset += 0.25 * (core(of: piece, near: offset) - offset)
    }

    /// Where a stroke sits, going only by its ink near the middle of the line,
    /// so tails and tall stems don't count.
    private func core(of piece: InkPiece, near height: Double) -> Double {
        var total = 0.0
        var count = 0
        for point in piece.path where abs(Double(point.y) - height) < 0.6 * size {
            total += Double(point.y)
            count += 1
        }
        return count > 0 ? total / Double(count) : piece.span.midY
    }

    func updateExtent() {
        minX = pieces.map(\.span.minX).min() ?? 0
        maxX = pieces.map(\.span.maxX).max() ?? 0
    }

    /// Fits the middle through the strokes. `fromCurrent` refines the present
    /// fit, and `keepsAngle` moves the line up or down without turning it.
    func fit(fromCurrent: Bool, keepsAngle: Bool = false) {
        updateExtent()
        let centre = (minX + maxX) / 2
        let points = pieces.map { piece -> CGPoint in
            let x = piece.span.midX
            let y = fromCurrent ? core(of: piece, near: middle(at: x)) : piece.span.midY
            return CGPoint(x: x - centre, y: y)
        }
        var newSlope = 0.0
        if width > 4 * size && !keepsAngle {
            newSlope = InkMath.clamp(InkMath.steadySlope(points, minimumRun: 1.5 * size), -0.3, 0.3)
        }
        let level = InkMath.median(points.map { Double($0.y) - newSlope * Double($0.x) })
        middleX = centre
        slope = newSlope
        offset = level
        bend = 0
        if !keepsAngle && width > 12 * size && points.count >= 10 {
            fitBend(points)
        }
    }

    private func fitBend(_ points: [CGPoint]) {
        var weights: [Double] = []
        var squares: [Double] = []
        var rests: [Double] = []
        for point in points {
            let x = Double(point.x)
            let rest = Double(point.y) - slope * x - offset
            let ratio = rest / (0.5 * size)
            weights.append(1 / (1 + ratio * ratio))
            squares.append(x * x)
            rests.append(rest)
        }
        let total = weights.reduce(0, +)
        let meanSquare = zip(weights, squares).reduce(0.0) { $0 + $1.0 * $1.1 } / total
        let meanRest = zip(weights, rests).reduce(0.0) { $0 + $1.0 * $1.1 } / total
        var top = 0.0
        var bottom = 0.0
        for index in weights.indices {
            let spread = squares[index] - meanSquare
            top += weights[index] * spread * (rests[index] - meanRest)
            bottom += weights[index] * spread * spread
        }
        guard bottom > 0 else { return }
        let half = width / 2
        let limit = 1.2 * size / (half * half)
        bend = InkMath.clamp(top / bottom, -limit, limit)
        offset += meanRest - bend * meanSquare
    }

    /// How far a stroke is from sitting on this line. Zero means the line's
    /// middle passes through the stroke's centre.
    func misfit(_ piece: InkPiece) -> Double {
        let height = middle(at: piece.span.midX)
        let outside = max(0, max(piece.span.minY - height, height - piece.span.maxY))
        return outside + 0.3 * abs(piece.span.midY - height)
    }

    /// Settles the angle, then measures the baseline and the top of the small
    /// letters. The order the strokes were written in tells which way is up.
    func settle(at fixedAngle: Double? = nil) {
        if let fixedAngle {
            angle = fixedAngle
        } else {
            angle += atan(slope)
            let written = pieces.sorted { $0.index < $1.index }
            written.forEach { $0.turn(to: angle) }
            if forwardness(of: written.map(\.span.midX)) < -0.3 {
                angle += .pi
            }
        }
        for piece in pieces {
            piece.turn(to: angle)
        }
        let keepsAngle = fixedAngle != nil
        fit(fromCurrent: false, keepsAngle: keepsAngle)
        for _ in 0..<3 {
            fit(fromCurrent: true, keepsAngle: keepsAngle)
        }
        measureHeights()
    }

    /// From -1 to 1: whether later strokes lie further along the line.
    private func forwardness(of positions: [Double]) -> Double {
        let middleRank = Double(positions.count - 1) / 2
        let middlePosition = InkMath.mean(positions)
        var product = 0.0
        var ranks = 0.0
        var spread = 0.0
        for (index, position) in positions.enumerated() {
            let rank = Double(index) - middleRank
            let place = position - middlePosition
            product += rank * place
            ranks += rank * rank
            spread += place * place
        }
        let scale = (ranks * spread).squareRoot()
        return scale > 0 ? product / scale : 0
    }

    private func measureHeights() {
        feet = []
        tops = []
        for piece in pieces {
            piece.heights = piece.path.map { Double($0.y) - middle(at: Double($0.x)) }
            let low = piece.heights.min() ?? 0
            let high = piece.heights.max() ?? 0
            guard high - low >= 0.35 * size else {
                piece.turns = []
                continue
            }
            piece.turns = InkTurn.find(in: piece.path, heights: piece.heights, minimum: 0.3 * size)
            for turn in piece.turns {
                if turn.isFoot {
                    feet.append(turn.y)
                } else {
                    tops.append(turn.y)
                }
            }
        }
        let width = 0.12 * size
        baseline = InkMath.crowdedValue(feet, width: width, from: 0, to: 0.9 * size) ?? 0.5 * size
        topline = InkMath.crowdedValue(tops, width: width, from: baseline - 1.1 * size, to: baseline - 0.3 * size) ?? baseline - 0.6 * size
    }

    /// Underlines, strikes and dashes that lie along the writing, with any
    /// arrowheads on the ones drawn at letter height.
    func rules() -> [InkPiece] {
        let height = letterHeight
        let rules = pieces.filter { piece in
            let rise = (piece.heights.max() ?? 0) - (piece.heights.min() ?? 0)
            guard rise < 0.35 * piece.span.width, piece.length < 1.25 * piece.reach else { return false }
            if piece.span.width > 2.2 * height { return true }
            return piece.span.width > 1.2 * height && InkMath.mean(piece.heights) > baseline - 0.05 * height
        }
        let shafts = rules.filter { rule in
            let height = InkMath.mean(rule.heights)
            return height > topline && height < baseline - 0.1 * letterHeight
        }
        let heads = pieces.filter { piece in
            !rules.contains { $0 === piece } && DrawingFinder.isArrowhead(piece, on: shafts, size: size)
        }
        return rules + heads
    }

    /// Whether this has the density, turns and proportions of handwriting.
    var looksLikeWriting: Bool {
        let height = letterHeight
        let large = pieces.filter { $0.reach > 0.45 * size }
        guard !large.isEmpty, width > 0, height > 0 else { return false }
        let density = pieces.reduce(0.0) { $0 + $1.length } / width
        let straight = Double(large.filter { $0.length < 1.12 * $0.reach }.count) / Double(large.count)
        let turns = Double(pieces.reduce(0) { $0 + $1.turns.count }) * height / width
        let samples = pieces.flatMap(\.heights)
        let inBand = samples.filter { $0 > baseline - 2.6 * height && $0 < baseline + 1.8 * height }
        guard density > 1.4, density < 7, straight <= 0.85, turns > 1.4, turns < 5.5,
              Double(inBand.count) > 0.8 * Double(samples.count) else { return false }
        return pieces.count >= 3 || hasUnevenTurns
    }

    /// Tells a word written in one stroke from a zigzag or coil, whose turns are
    /// evenly spaced.
    private var hasUnevenTurns: Bool {
        let places = pieces.flatMap(\.turns).filter(\.isFoot).map(\.x).sorted()
        let gaps = zip(places, places.dropFirst()).map { $1 - $0 }
        guard gaps.count >= 3 else { return false }
        let average = InkMath.mean(gaps)
        let variance = InkMath.mean(gaps.map { ($0 - average) * ($0 - average) })
        return variance.squareRoot() >= 0.2 * average
    }
}
