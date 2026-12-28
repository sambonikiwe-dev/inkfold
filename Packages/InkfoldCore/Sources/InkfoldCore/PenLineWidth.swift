import Foundation

/// The width of the line PencilKit's pens draw, which isn't the point size it
/// stores. Measured: they draw nothing at size 2, then 2 points more per point.
public enum PenLineWidth {
    /// The thinnest line worth saving, so faint ink still shows in other apps.
    public static let thinnest = 0.25

    public static func drawn(atSize size: Double) -> Double { max(2 * (size - 2), 0) }

    /// The point size that makes the pen draw a line `width` wide.
    public static func size(drawing width: Double) -> Double { 2 + max(width, thinnest) / 2 }
}
