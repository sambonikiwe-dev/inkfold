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

    /// True for a stroke that runs down the page, such as a line in the margin
    /// beside a paragraph or a drag from a passage's first line to its last.
    public static func isPassageStroke(_ stroke: CGRect) -> Bool {
        stroke.height >= 24
    }

    /// The indexes of the lines a passage stroke covers: every line in the column
    /// nearest the stroke whose middle lies within the stroke's height. A wide,
    /// shallow stroke needs three lines, so a slanted highlight over one line of
    /// dense text stays one line.
    public static func passageLines(in lines: [CGRect], stroke: CGRect) -> [Int]? {
        guard isPassageStroke(stroke) else { return nil }
        let covered = lines.indices.filter { index in
            let line = lines[index]
            return line.height > 0 && line.midY >= stroke.minY - 3 && line.midY <= stroke.maxY + 3
        }
        let column = nearestColumn(of: covered, in: lines, to: stroke)
        let needed = isMarkingStroke(stroke) ? 3 : 2
        return column.count >= needed ? column : nil
    }

    /// Groups lines into columns, where lines that overlap side to side share a
    /// column. Each column lists its lines' indexes, left to right.
    public static func columns(of indexes: [Int], in lines: [CGRect]) -> [(span: ClosedRange<CGFloat>, members: [Int])] {
        var columns: [(span: ClosedRange<CGFloat>, members: [Int])] = []
        for index in indexes.sorted(by: { lines[$0].minX < lines[$1].minX }) {
            let line = lines[index]
            if let last = columns.indices.last, line.minX <= columns[last].span.upperBound {
                columns[last].span = columns[last].span.lowerBound...max(columns[last].span.upperBound, line.maxX)
                columns[last].members.append(index)
            } else {
                columns.append((line.minX...line.maxX, [index]))
            }
        }
        return columns
    }

    /// The column of lines closest to the stroke, in the given order.
    static func nearestColumn(of indexes: [Int], in lines: [CGRect], to stroke: CGRect) -> [Int] {
        func distance(_ span: ClosedRange<CGFloat>) -> CGFloat {
            max(0, span.lowerBound - stroke.maxX, stroke.minX - span.upperBound)
        }
        guard let nearest = columns(of: indexes, in: lines).min(by: { distance($0.span) < distance($1.span) }) else { return [] }
        return indexes.filter { nearest.members.contains($0) }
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
