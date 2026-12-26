import Foundation
import CoreGraphics

/// Small measuring helpers shared by the handwriting code. Angles are in
/// radians, clockwise on screen, since y runs down.
enum InkMath {
    static func distance(_ a: CGPoint, _ b: CGPoint) -> Double {
        let dx = Double(a.x - b.x)
        let dy = Double(a.y - b.y)
        return (dx * dx + dy * dy).squareRoot()
    }

    static func length(of points: [CGPoint]) -> Double {
        guard points.count > 1 else { return 0 }
        var total = 0.0
        for index in 1..<points.count {
            total += distance(points[index - 1], points[index])
        }
        return total
    }

    /// Points along the path no further than `step` apart, corners kept.
    static func resample(_ points: [CGPoint], step: Double) -> [CGPoint] {
        guard let first = points.first, step > 0 else { return points }
        var result = [first]
        for index in 1..<max(points.count, 1) {
            let a = points[index - 1]
            let b = points[index]
            let parts = Int((distance(a, b) / step).rounded(.up))
            guard parts > 0 else { continue }
            for part in 1...parts {
                let t = CGFloat(part) / CGFloat(parts)
                result.append(CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t))
            }
        }
        return result
    }

    /// How wide the points are when measured along `angle`.
    static func extent(_ points: [CGPoint], along angle: Double) -> Double {
        let c = cos(angle)
        let s = sin(angle)
        var low = Double.infinity
        var high = -Double.infinity
        for point in points {
            let value = Double(point.x) * c + Double(point.y) * s
            low = min(low, value)
            high = max(high, value)
        }
        return high > low ? high - low : 0
    }

    /// The point in axes turned by `angle`: x along the writing, y down from it.
    static func turned(_ point: CGPoint, by angle: Double) -> CGPoint {
        let c = CGFloat(cos(angle))
        let s = CGFloat(sin(angle))
        return CGPoint(x: point.x * c + point.y * s, y: point.y * c - point.x * s)
    }

    static func median(_ values: [Double]) -> Double {
        guard !values.isEmpty else { return 0 }
        let sorted = values.sorted()
        let middle = sorted.count / 2
        return sorted.count % 2 == 1 ? sorted[middle] : (sorted[middle - 1] + sorted[middle]) / 2
    }

    static func mean(_ values: [Double]) -> Double {
        values.isEmpty ? 0 : values.reduce(0, +) / Double(values.count)
    }

    static func clamp(_ value: Double, _ low: Double, _ high: Double) -> Double {
        min(max(value, low), high)
    }

    /// The value the list crowds around most between two limits, or nil if
    /// nothing lies there.
    static func crowdedValue(_ values: [Double], width: Double, from low: Double, to high: Double) -> Double? {
        var best = 0.0
        var centre: Double?
        for candidate in values where candidate >= low && candidate <= high {
            var weight = 0.0
            for value in values {
                let gap = (candidate - value) / width
                weight += exp(-gap * gap / 2)
            }
            if weight > best {
                best = weight
                centre = candidate
            }
        }
        guard let centre else { return nil }
        var total = 0.0
        var sum = 0.0
        for value in values {
            let gap = (centre - value) / width
            let weight = exp(-gap * gap / 2)
            total += weight
            sum += weight * value
        }
        return sum / total
    }

    /// A slope through the points that a few stray ones can't pull away.
    static func steadySlope(_ points: [CGPoint], minimumRun: Double) -> Double {
        var slopes: [Double] = []
        for (index, a) in points.enumerated() {
            for b in points[(index + 1)...] {
                let run = Double(b.x - a.x)
                if abs(run) > minimumRun {
                    slopes.append(Double(b.y - a.y) / run)
                }
            }
        }
        return median(slopes)
    }
}

/// Where a stroke lies in the turned axes of its line.
struct InkSpan {
    var minX = 0.0
    var maxX = 0.0
    var minY = 0.0
    var maxY = 0.0

    var midX: Double { (minX + maxX) / 2 }
    var midY: Double { (minY + maxY) / 2 }
    var width: Double { maxX - minX }
    var height: Double { maxY - minY }

    init() {}

    init(_ points: [CGPoint]) {
        guard let first = points.first else { return }
        minX = Double(first.x)
        maxX = minX
        minY = Double(first.y)
        maxY = minY
        for point in points {
            minX = min(minX, Double(point.x))
            maxX = max(maxX, Double(point.x))
            minY = min(minY, Double(point.y))
            maxY = max(maxY, Double(point.y))
        }
    }
}

/// A spot where a stroke turns from going down to going up, or back.
struct InkTurn {
    let x: Double
    let y: Double
    let isFoot: Bool

    /// The highs and lows of `heights` that stand out by at least `minimum`.
    static func find(in path: [CGPoint], heights: [Double], minimum: Double) -> [InkTurn] {
        guard !heights.isEmpty else { return [] }
        var found: [(index: Int, isFoot: Bool)] = []
        var lowest = 0
        var highest = 0
        var direction = 0
        for (index, height) in heights.enumerated() {
            if height > heights[highest] { highest = index }
            if height < heights[lowest] { lowest = index }
            if direction >= 0 && heights[highest] - height >= minimum {
                found.append((highest, true))
                direction = -1
                lowest = index
            } else if direction <= 0 && height - heights[lowest] >= minimum {
                found.append((lowest, false))
                direction = 1
                highest = index
            }
        }
        if direction == 0 {
            found = [(lowest, false), (highest, true)]
        } else {
            found.append(direction > 0 ? (highest, true) : (lowest, false))
        }
        return found.map { InkTurn(x: Double(path[$0.index].x), y: heights[$0.index], isFoot: $0.isFoot) }
    }
}

/// One stroke with the measurements the handwriting code keeps reusing.
final class InkPiece {
    let index: Int
    let points: [CGPoint]
    let length: Double
    let reach: Double
    let thickness: Double
    let centre: CGPoint
    private let bounds: InkSpan
    var samples: [CGPoint] = []
    var localSize = 0.0
    var headingX = 0.0
    var headingY = 0.0
    var angle = 0.0
    var span = InkSpan()
    var path: [CGPoint] = []
    var heights: [Double] = []
    var turns: [InkTurn] = []

    init(index: Int, points: [CGPoint]) {
        self.index = index
        self.points = points
        length = InkMath.length(of: points)
        bounds = InkSpan(points)
        let extents = (0..<12).map { InkMath.extent(points, along: Double($0) * .pi / 12) }
        reach = extents.max() ?? 0
        thickness = extents.min() ?? 0
        let count = CGFloat(max(points.count, 1))
        let sumX = points.reduce(CGFloat(0)) { $0 + $1.x }
        let sumY = points.reduce(CGFloat(0)) { $0 + $1.y }
        centre = CGPoint(x: sumX / count, y: sumY / count)
    }

    /// Letter size suggested by this stroke. A whole joined-up word is long, so
    /// its height counts instead of its length.
    var letterSize: Double {
        reach > 2 * thickness && length > 2 * reach ? thickness : reach
    }

    func turn(to angle: Double) {
        path = samples.map { InkMath.turned($0, by: angle) }
        span = InkSpan(path)
    }

    func distance(to point: CGPoint) -> Double {
        samples.reduce(Double.infinity) { min($0, InkMath.distance($1, point)) }
    }

    /// Closest approach to another stroke, checked at every second sample, or
    /// infinity when they can't be nearer than `limit`.
    func distance(to other: InkPiece, within limit: Double = .infinity) -> Double {
        let across = max(bounds.minX - other.bounds.maxX, other.bounds.minX - bounds.maxX)
        let down = max(bounds.minY - other.bounds.maxY, other.bounds.minY - bounds.maxY)
        guard max(across, down) <= limit else { return .infinity }
        var best = Double.infinity
        for a in stride(from: 0, to: samples.count, by: 2) {
            for b in stride(from: 0, to: other.samples.count, by: 2) {
                best = min(best, InkMath.distance(samples[a], other.samples[b]))
            }
        }
        return best
    }

    static func letterSize(of pieces: [InkPiece]) -> Double {
        let sizes = pieces.map(\.letterSize).filter { $0 > 0 }
        let middle = InkMath.median(sizes)
        return InkMath.median(sizes.filter { $0 > 0.4 * middle })
    }
}
