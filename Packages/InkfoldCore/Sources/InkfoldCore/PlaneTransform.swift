import Foundation
import CoreGraphics

/// A 2D affine transform in the CoreGraphics row-vector convention, kept free of
/// CoreGraphics so the page math builds and tests on any platform.
public struct PlaneTransform: Equatable {
    public var a: Double
    public var b: Double
    public var c: Double
    public var d: Double
    public var tx: Double
    public var ty: Double

    public init(a: Double, b: Double, c: Double, d: Double, tx: Double, ty: Double) {
        self.a = a
        self.b = b
        self.c = c
        self.d = d
        self.tx = tx
        self.ty = ty
    }

    public static let identity = PlaneTransform(a: 1, b: 0, c: 0, d: 1, tx: 0, ty: 0)

    public static func translation(x: Double, y: Double) -> PlaneTransform {
        PlaneTransform(a: 1, b: 0, c: 0, d: 1, tx: x, ty: y)
    }

    public func apply(_ point: CGPoint) -> CGPoint {
        let x = Double(point.x)
        let y = Double(point.y)
        return CGPoint(x: a * x + c * y + tx, y: b * x + d * y + ty)
    }

    /// Bounding box of the transformed rectangle. Exact for the right-angle
    /// rotations and translations that page math uses.
    public func apply(_ rect: CGRect) -> CGRect {
        let corners = [
            CGPoint(x: rect.minX, y: rect.minY),
            CGPoint(x: rect.maxX, y: rect.minY),
            CGPoint(x: rect.minX, y: rect.maxY),
            CGPoint(x: rect.maxX, y: rect.maxY)
        ].map { apply($0) }
        let xs = corners.map { Double($0.x) }
        let ys = corners.map { Double($0.y) }
        let minX = xs.min() ?? 0
        let minY = ys.min() ?? 0
        return CGRect(x: minX, y: minY, width: (xs.max() ?? 0) - minX, height: (ys.max() ?? 0) - minY)
    }

    /// Applies `self` first, then `other`.
    public func concatenating(_ other: PlaneTransform) -> PlaneTransform {
        PlaneTransform(
            a: a * other.a + b * other.c,
            b: a * other.b + b * other.d,
            c: c * other.a + d * other.c,
            d: c * other.b + d * other.d,
            tx: tx * other.a + ty * other.c + other.tx,
            ty: tx * other.b + ty * other.d + other.ty
        )
    }

    public var inverted: PlaneTransform? {
        let det = a * d - b * c
        guard abs(det) > 1e-12 else { return nil }
        return PlaneTransform(
            a: d / det,
            b: -b / det,
            c: -c / det,
            d: a / det,
            tx: (c * ty - d * tx) / det,
            ty: (b * tx - a * ty) / det
        )
    }

    public var isPureTranslation: Bool {
        abs(a - 1) < 1e-9 && abs(b) < 1e-9 && abs(c) < 1e-9 && abs(d - 1) < 1e-9
    }

    public func isApproximatelyEqual(to other: PlaneTransform, tolerance: Double = 1e-6) -> Bool {
        abs(a - other.a) < tolerance && abs(b - other.b) < tolerance &&
            abs(c - other.c) < tolerance && abs(d - other.d) < tolerance &&
            abs(tx - other.tx) < tolerance && abs(ty - other.ty) < tolerance
    }
}
