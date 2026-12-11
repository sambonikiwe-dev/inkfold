import Foundation
import CoreGraphics

/// Point-in-loop tests for the lasso. Uses the even-odd rule, so a loop that
/// crosses itself still behaves the way it looks on screen.
public enum LassoGeometry {
    public static func contains(_ loop: [CGPoint], _ point: CGPoint) -> Bool {
        guard loop.count >= 3 else { return false }
        var inside = false
        var previous = loop[loop.count - 1]
        for current in loop {
            if (current.y > point.y) != (previous.y > point.y) {
                let crossing = (previous.x - current.x) * (point.y - current.y) / (previous.y - current.y) + current.x
                if point.x < crossing {
                    inside.toggle()
                }
            }
            previous = current
        }
        return inside
    }

    /// True when at least `share` of the points fall inside the loop.
    public static func selects(_ points: [CGPoint], loop: [CGPoint], share: Double = 0.5) -> Bool {
        guard !points.isEmpty else { return false }
        let inside = points.filter { contains(loop, $0) }.count
        return Double(inside) / Double(points.count) >= share
    }

    public static func selectedIndices(of strokes: [[CGPoint]], loop: [CGPoint], share: Double = 0.5) -> [Int] {
        strokes.indices.filter { selects(strokes[$0], loop: loop, share: share) }
    }
}
