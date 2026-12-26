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
/// to fit. Pieces use the same coordinates as `SplitOutput`. Taking a band out
/// works the other way, and `removedArea` is the part of the old page that goes.
public struct GapPlan: Equatable {
    public var pageBox: CGRect
    public var rotation: Int
    public var pieces: [SplitOutput]
    public var writingArea: CGRect
    public var removedArea: CGRect?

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

    /// Where a column's block of content ends below `y`: just above the first
    /// printed line or picture that crosses the column's edge, such as a heading,
    /// a full-width chart or a centred page number, or just below the last line
    /// or picture set in columns.
    public static func columnEnd(below y: Double, column: ClosedRange<Double>, lines: [CGRect], pictures: [CGRect] = [], pageWidth: Double, pageHeight: Double) -> Double {
        let edges = [column.lowerBound, column.upperBound].filter { $0 > 0 && $0 < pageWidth }
        func crosses(_ box: CGRect) -> Bool {
            edges.contains { edge in Double(box.minX) < edge - 1 && Double(box.maxX) > edge + 1 }
        }
        func startsBelow(_ box: CGRect) -> Bool {
            Double(box.minY) >= y - 0.5
        }
        let printed = lines.filter { $0.height > 0 && startsBelow($0) }
        let wide = printed.filter(crosses) + pictures.filter { crosses($0) && startsBelow($0) }
        let stop = wide.map { Double($0.minY) }.min() ?? pageHeight
        let besideOrBelow = pictures.filter { !crosses($0) && Double($0.maxY) > y }
        let bottoms = (printed + besideOrBelow).map { Double($0.maxY) }.filter { $0 <= stop }
        guard let bottom = bottoms.max() else { return y }
        return min(max(min(bottom + 4, stop - 1), y), pageHeight)
    }

    /// Joins boxes that touch, so a chart drawn as many lines counts as one
    /// picture, and leaves out anything nearly as tall as the page, such as a
    /// scan or a background. Only the 5,000 largest boxes are looked at.
    public static func pictures(in boxes: [CGRect], pageHeight: Double) -> [CGRect] {
        let tallest = CGFloat(pageHeight * 0.8)
        let largestFirst = boxes.filter { $0.height < tallest }.sorted { $0.width * $0.height > $1.width * $1.height }
        var joined: [CGRect] = []
        for box in largestFirst.prefix(5000) {
            var whole = box
            while let touching = joined.firstIndex(where: { $0.insetBy(dx: -4, dy: -4).intersects(whole) }) {
                whole = whole.union(joined.remove(at: touching))
            }
            joined.append(whole)
        }
        return joined.filter { $0.height < tallest }
    }

    /// The display-space y ranges of images a band must open below rather than
    /// cut through. An image with three or more printed lines on it is a scan or
    /// a background, so it is left out, and so is one outside `column`.
    public static func ranges(ofImages images: [CGRect], lines: [CGRect], column: ClosedRange<Double>?) -> [ClosedRange<Double>] {
        let whole = images.filter { image in
            let printed = lines.filter { image.contains(CGPoint(x: $0.midX, y: $0.midY)) }
            guard printed.count < 3 else { return false }
            guard let column else { return true }
            return Double(image.maxX) > column.lowerBound && Double(image.minX) < column.upperBound
        }
        return whole.map { Double($0.minY)...Double($0.maxY) }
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

    /// Moves a tapped point out of a printed line or an image to just below it, so
    /// a band never cuts through either. `ranges` are display-space y ranges.
    public static func snap(_ y: Double, pageHeight: Double, avoiding ranges: [ClosedRange<Double>]) -> Double {
        var result = min(max(y, 0), pageHeight)
        var moved = true
        while moved {
            moved = false
            for range in ranges where range.lowerBound < result && result < range.upperBound {
                let below = min(range.upperBound + 2, pageHeight)
                if below > result {
                    result = below
                    moved = true
                }
            }
        }
        return result
    }

    static func piece(old: PageSpaceMapper, new: PageSpaceMapper, region: CGRect, shift: Double, writingArea: CGRect) -> SplitOutput {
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
