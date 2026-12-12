import CoreGraphics
import Foundation

/// The three ways a stroke across printed text can mark it.
public enum TextLineMark: String, Codable, CaseIterable, Identifiable {
    case highlight
    case underline
    case strikeOut

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .highlight: return "Highlight"
        case .underline: return "Underline"
        case .strikeOut: return "Strike out"
        }
    }
}

/// Decides which printed lines a Pencil stroke marks. Every rectangle is in PDF
/// space, where y grows upwards, and describes the points the stroke passed through.
public enum TextSnap {
    /// True for a mostly flat, sideways stroke: the shape people draw to mark text.
    public static func isMarkingStroke(_ stroke: CGRect) -> Bool {
        stroke.width >= 12 && stroke.height <= max(stroke.width * 0.35, 6)
    }

    /// Where to look for text. An underline sits below its line, so it looks further up.
    public static func searchArea(for stroke: CGRect, mark: TextLineMark) -> CGRect {
        switch mark {
        case .underline:
            return CGRect(x: stroke.minX, y: stroke.minY - 4, width: stroke.width, height: stroke.height + 22)
        case .highlight, .strikeOut:
            return CGRect(x: stroke.minX, y: stroke.minY - 6, width: stroke.width, height: stroke.height + 12)
        }
    }

    /// The index of the line in `lines` that the stroke marks, or nil when it marks none.
    public static func markedLine(in lines: [CGRect], stroke: CGRect, mark: TextLineMark) -> Int? {
        let y = stroke.midY
        var best: (index: Int, distance: CGFloat)?
        for (index, line) in lines.enumerated() {
            guard line.height > 0, line.maxX > stroke.minX, line.minX < stroke.maxX else { continue }
            let distance: CGFloat
            switch mark {
            case .underline:
                let reach = max(8, line.height * 0.6)
                guard y <= line.midY, y >= line.minY - reach else { continue }
                distance = abs(line.minY - y)
            case .highlight, .strikeOut:
                guard y >= line.minY - 3, y <= line.maxY + 3 else { continue }
                distance = abs(line.midY - y)
            }
            if best == nil || distance < best!.distance {
                best = (index, distance)
            }
        }
        return best?.index
    }
}
