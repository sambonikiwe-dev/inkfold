import Foundation
import CoreGraphics

public enum StrokeGeometry {
    /// Annotation bounds for a stroke: the points' bounding box grown by half the
    /// line width plus a small margin, so round caps are never clipped.
    public static func annotationBounds(for points: [CGPoint], lineWidth: Double, margin: Double = 1) -> CGRect {
        guard let first = points.first else { return .zero }
        var minX = Double(first.x)
        var maxX = minX
        var minY = Double(first.y)
        var maxY = minY
        for point in points.dropFirst() {
            minX = min(minX, Double(point.x))
            maxX = max(maxX, Double(point.x))
            minY = min(minY, Double(point.y))
            maxY = max(maxY, Double(point.y))
        }
        let grow = max(lineWidth, 0) / 2 + margin
        return CGRect(x: minX - grow, y: minY - grow, width: maxX - minX + grow * 2, height: maxY - minY + grow * 2)
    }

    public static func relative(_ points: [CGPoint], to origin: CGPoint) -> [CGPoint] {
        points.map { CGPoint(x: $0.x - origin.x, y: $0.y - origin.y) }
    }

    public static func averageWidth(_ widths: [Double], fallback: Double = 2) -> Double {
        let valid = widths.filter { $0.isFinite && $0 > 0 }
        guard !valid.isEmpty else { return fallback }
        return valid.reduce(0, +) / Double(valid.count)
    }

    /// Drops points closer than `minimumDistance` to the previous kept point,
    /// always keeping the first and last, to keep annotation paths small.
    public static func simplify(_ points: [CGPoint], minimumDistance: Double) -> [CGPoint] {
        guard points.count > 2, let first = points.first, let last = points.last else { return points }
        var kept = [first]
        for point in points.dropFirst().dropLast() {
            let previous = kept[kept.count - 1]
            let dx = Double(point.x - previous.x)
            let dy = Double(point.y - previous.y)
            if (dx * dx + dy * dy).squareRoot() >= minimumDistance {
                kept.append(point)
            }
        }
        kept.append(last)
        return kept
    }
}
