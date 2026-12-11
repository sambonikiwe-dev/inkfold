import Foundation
import CoreGraphics

public enum PaperStyle: String, CaseIterable, Identifiable, Codable {
    case blank
    case lined
    case grid
    case dotted
    case cornell

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .blank: return "Blank"
        case .lined: return "Lined"
        case .grid: return "Grid"
        case .dotted: return "Dotted"
        case .cornell: return "Cornell"
        }
    }
}

public struct PaperSegment: Equatable {
    public var start: CGPoint
    public var end: CGPoint
    public var isStrong: Bool

    public init(start: CGPoint, end: CGPoint, isStrong: Bool = false) {
        self.start = start
        self.end = end
        self.isStrong = isStrong
    }
}

public struct PaperMarks: Equatable {
    public var segments: [PaperSegment] = []
    public var dots: [CGPoint] = []
}

/// Ruling for paper styles, in display space (top-left origin, y down).
public enum PaperTemplate {
    public static func marks(for style: PaperStyle, in rect: CGRect, spacing: Double = 24) -> PaperMarks {
        guard rect.width > 0, rect.height > 0, spacing > 0 else { return PaperMarks() }
        switch style {
        case .blank:
            return PaperMarks()
        case .lined:
            return PaperMarks(segments: horizontalRules(in: rect, spacing: spacing))
        case .grid:
            return PaperMarks(segments: horizontalRules(in: rect, spacing: spacing, inset: 0) + verticalRules(in: rect, spacing: spacing))
        case .dotted:
            return PaperMarks(dots: dotGrid(in: rect, spacing: spacing))
        case .cornell:
            return cornell(in: rect, spacing: spacing)
        }
    }

    static func horizontalRules(in rect: CGRect, spacing: Double, inset: Double? = nil) -> [PaperSegment] {
        let side = inset ?? spacing
        var result: [PaperSegment] = []
        var y = Double(rect.minY) + spacing
        while y <= Double(rect.maxY) - spacing / 2 {
            result.append(PaperSegment(
                start: CGPoint(x: Double(rect.minX) + side, y: y),
                end: CGPoint(x: Double(rect.maxX) - side, y: y)
            ))
            y += spacing
        }
        return result
    }

    static func verticalRules(in rect: CGRect, spacing: Double) -> [PaperSegment] {
        var result: [PaperSegment] = []
        var x = Double(rect.minX) + spacing
        while x <= Double(rect.maxX) - spacing / 2 {
            result.append(PaperSegment(
                start: CGPoint(x: x, y: Double(rect.minY)),
                end: CGPoint(x: x, y: Double(rect.maxY))
            ))
            x += spacing
        }
        return result
    }

    static func dotGrid(in rect: CGRect, spacing: Double) -> [CGPoint] {
        var result: [CGPoint] = []
        var y = Double(rect.minY) + spacing
        while y <= Double(rect.maxY) - spacing / 2 {
            var x = Double(rect.minX) + spacing
            while x <= Double(rect.maxX) - spacing / 2 {
                result.append(CGPoint(x: x, y: y))
                x += spacing
            }
            y += spacing
        }
        return result
    }

    /// Cornell layout: a header band, a cue column on the left, and a summary band
    /// at the bottom, with faint rules in the notes column.
    static func cornell(in rect: CGRect, spacing: Double) -> PaperMarks {
        let minX = Double(rect.minX)
        let maxX = Double(rect.maxX)
        let headerY = Double(rect.minY) + spacing * 2.5
        let summaryY = Double(rect.maxY) - Double(rect.height) * 0.2
        let cueX = minX + Double(rect.width) * 0.3
        var segments = [
            PaperSegment(start: CGPoint(x: minX, y: headerY), end: CGPoint(x: maxX, y: headerY), isStrong: true),
            PaperSegment(start: CGPoint(x: cueX, y: headerY), end: CGPoint(x: cueX, y: summaryY), isStrong: true),
            PaperSegment(start: CGPoint(x: minX, y: summaryY), end: CGPoint(x: maxX, y: summaryY), isStrong: true)
        ]
        let notes = CGRect(x: cueX, y: headerY, width: maxX - cueX, height: summaryY - headerY)
        segments += horizontalRules(in: notes, spacing: spacing, inset: spacing / 2)
        return PaperMarks(segments: segments)
    }
}
