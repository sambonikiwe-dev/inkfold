import Foundation
import CoreGraphics

public enum SplitMode: String, CaseIterable, Identifiable, Codable {
    case twoPages
    case extendDown
    case notesPageAfter

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .twoPages: return "Split into two pages"
        case .extendDown: return "Add space below"
        case .notesPageAfter: return "Add notes page after"
        }
    }
}

/// One page produced by a split. Coordinates are PDF user space; the old page's
/// content at `sourceRegion` moves by `translation` onto a page of `pageBox`.
public struct SplitOutput: Equatable {
    public var pageBox: CGRect
    public var rotation: Int
    public var sourceRegion: CGRect
    public var translation: CGPoint
    public var writingArea: CGRect

    public var mapper: PageSpaceMapper { PageSpaceMapper(pageBox: pageBox, rotation: rotation) }
}

public enum SplitPlanner {
    /// Plans the pages that replace one page. Halves and writing space follow the
    /// page as it is displayed, so a rotated page still splits top and bottom.
    /// `notesPageAfter` leaves the page alone and returns no outputs.
    public static func plan(mode: SplitMode, pageBox: CGRect, rotation: Int, writingSpaceRatio: Double = 1) -> [SplitOutput] {
        let old = PageSpaceMapper(pageBox: pageBox, rotation: rotation)
        let size = old.displaySize
        let dw = Double(size.width)
        let dh = Double(size.height)
        let ratio = max(writingSpaceRatio, 0)
        switch mode {
        case .notesPageAfter:
            return []
        case .twoPages:
            let half = dh / 2
            let space = half * ratio
            return (0..<2).map { index in
                output(old: old, displayRegion: CGRect(x: 0, y: Double(index) * half, width: dw, height: half), space: space)
            }
        case .extendDown:
            let space = dh * ratio
            return [output(old: old, displayRegion: CGRect(x: 0, y: 0, width: dw, height: dh), space: space)]
        }
    }

    private static func output(old: PageSpaceMapper, displayRegion: CGRect, space: Double) -> SplitOutput {
        let newDisplay = CGSize(width: Double(displayRegion.width), height: Double(displayRegion.height) + space)
        let newBox = CGRect(origin: .zero, size: old.pdfSize(forDisplaySize: newDisplay))
        let new = PageSpaceMapper(pageBox: newBox, rotation: old.rotation)
        let shift = PlaneTransform.translation(x: -Double(displayRegion.minX), y: -Double(displayRegion.minY))
        let move = old.pdfToDisplay.concatenating(shift).concatenating(new.displayToPDF)
        return SplitOutput(
            pageBox: newBox,
            rotation: old.rotation,
            sourceRegion: old.toPDF(displayRegion),
            translation: CGPoint(x: move.tx, y: move.ty),
            writingArea: CGRect(x: 0, y: displayRegion.height, width: displayRegion.width, height: space)
        )
    }

    /// The output an annotation belongs to: the one whose source region holds the
    /// annotation's centre, or the nearest one when the centre is outside them all.
    public static func outputIndex(for annotationBounds: CGRect, in outputs: [SplitOutput]) -> Int? {
        guard !outputs.isEmpty else { return nil }
        let center = CGPoint(x: annotationBounds.midX, y: annotationBounds.midY)
        if let hit = outputs.firstIndex(where: { $0.sourceRegion.contains(center) }) {
            return hit
        }
        let distances = outputs.map { distance(from: center, to: $0.sourceRegion) }
        return distances.indices.min { distances[$0] < distances[$1] }
    }

    private static func distance(from point: CGPoint, to rect: CGRect) -> Double {
        let dx = max(Double(rect.minX - point.x), 0, Double(point.x - rect.maxX))
        let dy = max(Double(rect.minY - point.y), 0, Double(point.y - rect.maxY))
        return (dx * dx + dy * dy).squareRoot()
    }
}

/// A band of writing space opened inside one page. Content above the band stays
/// where it is, content below moves down by the band's height, and the page grows
/// to fit. Pieces use the same coordinates as `SplitOutput`.
public struct GapPlan: Equatable {
    public var pageBox: CGRect
    public var rotation: Int
    public var pieces: [SplitOutput]
    public var writingArea: CGRect

    public var mapper: PageSpaceMapper { PageSpaceMapper(pageBox: pageBox, rotation: rotation) }
}

public enum GapPlanner {
    public static let lineSpacing: Double = 24
    public static let linesPerStep = 5

    public static func height(forLines lines: Int) -> Double {
        Double(max(lines, 1)) * lineSpacing
    }

    /// Plans a band `height` points tall starting at `y` in display space, which
    /// is clamped to the page. With a `column`, a display-space x range, only that
    /// column moves down as far as `columnEnd`; everything below `columnEnd`
    /// moves down as one piece, and the rest of the columns stay put.
    public static func plan(pageBox: CGRect, rotation: Int, atDisplayY y: Double, height: Double, column: ClosedRange<Double>? = nil, columnEnd: Double? = nil) -> GapPlan {
        let old = PageSpaceMapper(pageBox: pageBox, rotation: rotation)
        let width = Double(old.displaySize.width)
        let oldHeight = Double(old.displaySize.height)
        let cut = min(max(y, 0), oldHeight)
        let band = max(height, 0)
        let left = min(max(column?.lowerBound ?? 0, 0), width)
        let right = max(min(column?.upperBound ?? width, width), left)
        let end = column == nil ? cut : min(max(columnEnd ?? oldHeight, cut), oldHeight)
        let newDisplay = CGSize(width: width, height: oldHeight + band)
        let new = PageSpaceMapper(pageBox: CGRect(origin: .zero, size: old.pdfSize(forDisplaySize: newDisplay)), rotation: old.rotation)
        let writingArea = CGRect(x: left, y: cut, width: right - left, height: band)
        var pieces: [SplitOutput] = []
        func add(_ region: CGRect, shift: Double) {
            guard region.width > 0, region.height > 0 else { return }
            pieces.append(piece(old: old, new: new, region: region, shift: shift, writingArea: writingArea))
        }
        add(CGRect(x: 0, y: 0, width: width, height: cut), shift: 0)
        add(CGRect(x: left, y: cut, width: right - left, height: end - cut), shift: band)
        add(CGRect(x: 0, y: cut, width: left, height: end - cut), shift: 0)
        add(CGRect(x: right, y: cut, width: width - right, height: end - cut), shift: 0)
        add(CGRect(x: 0, y: end, width: width, height: oldHeight - end), shift: band)
        return GapPlan(pageBox: new.pageBox, rotation: old.rotation, pieces: pieces, writingArea: writingArea)
    }

    /// Where a column's block of text ends below `y`: just above the first
    /// printed line that crosses the column's edge, such as a heading or a
    /// centred page number, or just below the last line set in columns.
    public static func columnEnd(below y: Double, column: ClosedRange<Double>, lines: [CGRect], pageWidth: Double, pageHeight: Double) -> Double {
        func crosses(_ line: CGRect, _ edge: Double) -> Bool {
            edge > 0 && edge < pageWidth && Double(line.minX) < edge - 1 && Double(line.maxX) > edge + 1
        }
        let below = lines.filter { $0.height > 0 && Double($0.minY) >= y - 0.5 }
        let crossing = below.filter { crosses($0, column.lowerBound) || crosses($0, column.upperBound) }
        let stop = crossing.map { Double($0.minY) }.min() ?? pageHeight
        let lastLine = below.filter { Double($0.maxY) <= stop }.map { Double($0.maxY) }.max()
        guard let lastLine else { return y }
        return min(max(min(lastLine + 4, stop - 1), y), pageHeight)
    }

    /// The column a tap at (`x`, `y`) falls in, as a display-space x range that
    /// runs to the middle of each gutter, or nil when the text near the tap is a
    /// single column. `lines` are display-space rectangles of printed lines;
    /// lines wider than most of the page, such as headings, are left out.
    public static func column(atX x: Double, y: Double, lines: [CGRect], pageWidth: Double, reach: Double = 150) -> ClosedRange<Double>? {
        let near = lines.indices.filter { index in
            let line = lines[index]
            return line.height > 0 && Double(line.width) <= pageWidth * 0.6
                && Double(line.maxY) >= y - reach && Double(line.minY) <= y + reach
        }
        let columns = TextSnap.columns(of: near, in: lines).filter { $0.members.count >= 2 }
        guard columns.count >= 2 else { return nil }
        let spans = columns.map { Double($0.span.lowerBound)...Double($0.span.upperBound) }
        func distance(_ span: ClosedRange<Double>) -> Double {
            max(0, span.lowerBound - x, x - span.upperBound)
        }
        guard let chosen = spans.indices.min(by: { distance(spans[$0]) < distance(spans[$1]) }) else { return nil }
        let left = chosen == 0 ? 0 : (spans[chosen - 1].upperBound + spans[chosen].lowerBound) / 2
        let right = chosen == spans.count - 1 ? pageWidth : (spans[chosen].upperBound + spans[chosen + 1].lowerBound) / 2
        return left...right
    }

    /// Moves a tapped point out of a line of printed text to just below it, so a
    /// band never cuts through words. `textLines` are display-space y ranges.
    public static func snap(_ y: Double, pageHeight: Double, avoiding textLines: [ClosedRange<Double>]) -> Double {
        var result = min(max(y, 0), pageHeight)
        var moved = true
        while moved {
            moved = false
            for line in textLines where line.lowerBound < result && result < line.upperBound {
                let below = min(line.upperBound + 2, pageHeight)
                if below > result {
                    result = below
                    moved = true
                }
            }
        }
        return result
    }

    private static func piece(old: PageSpaceMapper, new: PageSpaceMapper, region: CGRect, shift: Double, writingArea: CGRect) -> SplitOutput {
        let move = old.pdfToDisplay
            .concatenating(PlaneTransform.translation(x: 0, y: shift))
            .concatenating(new.displayToPDF)
        return SplitOutput(
            pageBox: new.pageBox,
            rotation: old.rotation,
            sourceRegion: old.toPDF(region),
            translation: CGPoint(x: move.tx, y: move.ty),
            writingArea: writingArea
        )
    }
}
