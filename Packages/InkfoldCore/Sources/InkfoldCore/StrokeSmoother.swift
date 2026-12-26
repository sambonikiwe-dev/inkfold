import Foundation
import CoreGraphics

/// Takes the shake out of a stroke without shrinking its loops, moving its ends
/// or rounding its corners. The number of points stays the same.
enum StrokeSmoother {
    static func smooth(_ points: [CGPoint], reach: Double) -> [CGPoint] {
        guard points.count >= 4, reach > 0 else { return points }
        var distances = [0.0]
        for index in 1..<points.count {
            distances.append(distances[index - 1] + InkMath.distance(points[index - 1], points[index]))
        }
        let once = blur(points, distances: distances, reach: reach)
        let twice = blur(once, distances: distances, reach: reach)
        return points.indices.map { index in
            let share = CGFloat(smoothness(at: index, points: points, distances: distances, reach: 4 * reach))
            let x = 2 * once[index].x - twice[index].x
            let y = 2 * once[index].y - twice[index].y
            let point = points[index]
            return CGPoint(x: point.x + share * (x - point.x), y: point.y + share * (y - point.y))
        }
    }

    /// Averages each point with its neighbours along the stroke. Near an end the
    /// average narrows, so both ends stay where they were.
    private static func blur(_ points: [CGPoint], distances: [Double], reach: Double) -> [CGPoint] {
        let last = points.count - 1
        return points.indices.map { index in
            let here = distances[index]
            let limit = min(3 * reach, min(here, distances[last] - here)) + 1e-9
            var total = 0.0
            var x = 0.0
            var y = 0.0
            func include(_ other: Int) {
                let gap = (distances[other] - here) / reach
                let share = (distances[min(other + 1, last)] - distances[max(other - 1, 0)]) / 2 + 1e-6
                let weight = share * exp(-gap * gap / 2)
                total += weight
                x += weight * Double(points[other].x)
                y += weight * Double(points[other].y)
            }
            var other = index
            while other <= last && distances[other] - here <= limit {
                include(other)
                other += 1
            }
            other = index - 1
            while other >= 0 && here - distances[other] <= limit {
                include(other)
                other -= 1
            }
            return CGPoint(x: x / total, y: y / total)
        }
    }

    /// 1 where the stroke runs on, falling to 0 at a sharp corner.
    private static func smoothness(at index: Int, points: [CGPoint], distances: [Double], reach: Double) -> Double {
        var before = index
        while before > 0 && distances[index] - distances[before] < reach {
            before -= 1
        }
        var after = index
        while after < points.count - 1 && distances[after] - distances[index] < reach {
            after += 1
        }
        let inX = Double(points[index].x - points[before].x)
        let inY = Double(points[index].y - points[before].y)
        let outX = Double(points[after].x - points[index].x)
        let outY = Double(points[after].y - points[index].y)
        let lengths = ((inX * inX + inY * inY) * (outX * outX + outY * outY)).squareRoot()
        guard lengths > 0 else { return 1 }
        let turn = (inX * outX + inY * outY) / lengths
        return InkMath.clamp((turn + 0.2) / 0.9, 0, 1)
    }
}
