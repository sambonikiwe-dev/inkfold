import CoreGraphics
import Foundation

/// Gives a stroke the look of a ballpoint: a little heavier going down, lighter
/// going up, with a line that swells and thins along the way.
public enum PenInk {
    public struct Point: Equatable {
        public let location: CGPoint
        public let width: Double
    }

    /// The point size that makes PencilKit's pens draw a line `width` wide.
    /// Measured: they draw nothing at size 2, then 2 points more for each point.
    public static func size(drawing width: Double) -> Double { 2 + width / 2 }

    /// The width of the line PencilKit's pens draw for a point `size`.
    public static func width(drawnAt size: Double) -> Double { max(2 * (size - 2), 0) }

    /// Points along `stroke` for a pen of `width`. The same `seed` always gives
    /// the same ink.
    public static func points(along stroke: [CGPoint], width: Double, seed: UInt64) -> [Point] {
        let path = InkMath.resample(stroke, step: max(0.35 * width, 0.4))
        guard path.count > 1 else {
            return path.map { Point(location: $0, width: 1.2 * width) }
        }
        let length = InkMath.length(of: path)
        let isDot = length < 2 * width
        let flow = Flow(seed: seed)
        var travelled = 0.0
        return path.indices.map { index in
            let before = path[max(index - 1, 0)]
            let after = path[min(index + 1, path.count - 1)]
            if index > 0 { travelled += InkMath.distance(before, path[index]) }
            let step = InkMath.distance(before, after)
            let down = step > 0 ? Double(after.y - before.y) / step : 0
            let end = min(min(travelled, length - travelled) / (1.6 * width), 1)
            let taper = isDot ? 1.2 : 0.7 + 0.3 * end
            let swell = 1 + 0.12 * down + 0.1 * flow.level(at: travelled / (3 * width))
            return Point(location: path[index], width: width * taper * swell)
        }
    }

    /// Smooth, repeatable unevenness between -1 and 1.
    private struct Flow {
        let seed: UInt64

        func level(at place: Double) -> Double {
            let floor = place.rounded(.down)
            let share = place - floor
            let ease = share * share * (3 - 2 * share)
            return value(Int(floor)) * (1 - ease) + value(Int(floor) + 1) * ease
        }

        private func value(_ index: Int) -> Double {
            var mixed = (seed &+ UInt64(truncatingIfNeeded: index)) &* 0x9E37_79B9_7F4A_7C15
            mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
            mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
            return Double((mixed ^ (mixed >> 31)) >> 33) / Double(UInt32.max >> 1) * 2 - 1
        }
    }
}
