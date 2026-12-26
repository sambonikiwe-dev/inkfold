import Foundation

/// Zoom levels for the reader, where 1 means the page fills the reader's width.
/// `sharpestScale` is the largest PDF scale at which ink is drawn fully sharp.
public enum ZoomLevels {
    public static let steps: [Double] = [0.5, 0.75, 1, 1.25, 1.5, 2, 2.5, 3, 4]
    public static let smallest = 0.5
    public static let sharpestScale = 4.0
    static let tolerance = 0.01

    /// The scales the page can be zoomed between, given the scale at which it
    /// fills the reader's width. There is always room to reach twice that.
    public static func scaleRange(fit: Double) -> ClosedRange<Double> {
        (fit * smallest)...max(sharpestScale, fit * 2)
    }

    /// The next step up from `level`, never past `largest`.
    public static func up(from level: Double, largest: Double) -> Double {
        min(steps.first { $0 > level + tolerance } ?? largest, largest)
    }

    public static func down(from level: Double) -> Double {
        steps.last { $0 < level - tolerance } ?? smallest
    }

    public static func isFit(_ level: Double) -> Bool {
        abs(level - 1) < tolerance
    }

    public static func percent(_ level: Double) -> Int {
        Int((level * 100).rounded())
    }
}
