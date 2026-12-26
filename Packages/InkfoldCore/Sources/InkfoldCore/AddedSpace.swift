import Foundation
import CoreGraphics

/// Writing lines opened earlier inside a page, in the page's display space at
/// `rotation`. The content they pushed down runs from the bottom of `area` to
/// `blockEnd` in their own column, and across the whole page below that.
public struct AddedSpace: Equatable {
    public var rotation: Int
    public var area: CGRect
    public var blockEnd: Double

    public init(rotation: Int, area: CGRect, blockEnd: Double) {
        self.rotation = PageSpaceMapper.normalize(rotation)
        self.area = area
        self.blockEnd = max(blockEnd, Double(area.maxY))
    }

    public var top: Double { Double(area.minY) }
    public var bottom: Double { Double(area.maxY) }
    public var height: Double { Double(area.height) }
    public var column: ClosedRange<Double> { Double(area.minX)...Double(area.maxX) }
    public var lines: Int { max(Int((height / GapPlanner.lineSpacing).rounded()), 1) }

    public func spansPage(width: Double) -> Bool {
        column.lowerBound < 1 && column.upperBound > width - 1
    }

    /// The numbers to keep with the PDF, relative to the middle of the lines so
    /// they stay right when the page's content moves.
    public var record: String {
        ([1, Double(rotation), Double(area.width), height, blockEnd - bottom]).map { String($0) }.joined(separator: " ")
    }

    /// Reads a `record` back, given where the middle of the lines is now. The
    /// record's own rotation says which display space `middle` returns.
    public init?(record: String, middle: (Int) -> CGPoint) {
        let numbers = record.split(separator: " ").compactMap { Double($0) }
        guard numbers.count == 5, numbers[0] == 1, numbers.allSatisfy(\.isFinite), numbers[2] > 0, numbers[3] > 0,
              abs(numbers[1]) <= 360 else { return nil }
        let turn = Int(numbers[1])
        let centre = middle(turn)
        let area = CGRect(x: Double(centre.x) - numbers[2] / 2, y: Double(centre.y) - numbers[3] / 2, width: numbers[2], height: numbers[3])
        self.init(rotation: turn, area: area, blockEnd: Double(area.maxY) + max(numbers[4], 0))
    }
}

extension GapPlanner {
    static let slack = 0.5

    static func sameColumn(_ first: ClosedRange<Double>, _ second: ClosedRange<Double>) -> Bool {
        abs(first.lowerBound - second.lowerBound) < 1 && abs(first.upperBound - second.upperBound) < 1
    }

    static func overlaps(_ first: ClosedRange<Double>, _ second: ClosedRange<Double>) -> Bool {
        min(first.upperBound, second.upperBound) - max(first.lowerBound, second.lowerBound) > 1
    }

    /// Uses the exact column of lines added nearby when a tap means the same one,
    /// since the edges worked out from the text shift a little from tap to tap.
    public static func settle(_ column: ClosedRange<Double>, near y: Double, among spaces: [AddedSpace]) -> ClosedRange<Double> {
        let match = spaces.first { space in
            let shared = min(space.column.upperBound, column.upperBound) - max(space.column.lowerBound, column.lowerBound)
            let widest = max(space.column.upperBound - space.column.lowerBound, column.upperBound - column.lowerBound)
            return y >= space.top - 150 && y <= space.blockEnd && shared > widest * 0.8
        }
        return match?.column ?? column
    }

    /// The y ranges new lines must open below so they never cut through lines
    /// added earlier, or through the room those left at the end of their columns.
    /// Lines in the same column aren't avoided, because they simply grow.
    public static func ranges(ofSpaces spaces: [AddedSpace], column: ClosedRange<Double>?, pageWidth: Double) -> [ClosedRange<Double>] {
        let wanted = column ?? 0...pageWidth
        return spaces.flatMap { space -> [ClosedRange<Double>] in
            guard !sameColumn(space.column, wanted) else { return [] }
            var ranges: [ClosedRange<Double>] = []
            if overlaps(space.column, wanted) {
                ranges.append(space.top...space.bottom)
            }
            if column == nil {
                ranges.append((space.blockEnd - space.height)...space.blockEnd)
            }
            return ranges
        }
    }

    /// Lines in one set of columns share the end of their block, so each can be
    /// taken out again whichever went in first.
    public static func sharedEnd(_ end: Double, below y: Double, among spaces: [AddedSpace], pageWidth: Double) -> Double {
        spaces.filter { !$0.spansPage(width: pageWidth) && $0.blockEnd > y && $0.top < end }
            .map(\.blockEnd).reduce(end, max)
    }

    /// The added lines on a page after a band `height` tall opens at `y`. Lines
    /// the band touches in the same column grow instead of becoming a second set.
    public static func spaces(
        _ spaces: [AddedSpace], afterOpeningAt y: Double, height: Double,
        column: ClosedRange<Double>?, columnEnd: Double?, rotation: Int, pageWidth: Double
    ) -> [AddedSpace] {
        let wanted = column ?? 0...pageWidth
        let end = column == nil ? y : max(columnEnd ?? y, y)
        var grew = false
        var result = spaces.map { space -> AddedSpace in
            var next = space
            if !grew, sameColumn(space.column, wanted), y >= space.top - slack, y <= space.bottom + slack {
                grew = true
                next.area.size.height += CGFloat(height)
                next.blockEnd += height
                return next
            }
            let moves = space.top >= end - slack || (overlaps(space.column, wanted) && space.top >= y - slack)
            if moves {
                next.area.origin.y += CGFloat(height)
            }
            if space.spansPage(width: pageWidth) {
                next.blockEnd = next.bottom
            } else if column == nil ? space.blockEnd > y + slack : space.blockEnd >= end - slack {
                next.blockEnd += height
            }
            return next
        }
        if !grew {
            let area = CGRect(x: wanted.lowerBound, y: y, width: wanted.upperBound - wanted.lowerBound, height: height)
            result.append(AddedSpace(rotation: rotation, area: area, blockEnd: end + height))
        }
        return result
    }

    /// The strips beside a column that adding lines left empty at the end of its
    /// block. They close up when the lines go, so nothing may be in them.
    public static func emptyStrips(beside space: AddedSpace, pageWidth: Double) -> [CGRect] {
        guard !space.spansPage(width: pageWidth) else { return [] }
        let top = max(space.blockEnd - space.height, space.top)
        return [0...max(space.column.lowerBound, 0), min(space.column.upperBound, pageWidth)...pageWidth]
            .filter { $0.upperBound - $0.lowerBound > 1 }
            .map { CGRect(x: $0.lowerBound, y: top, width: $0.upperBound - $0.lowerBound, height: space.blockEnd - top) }
    }

    /// Plans the page without `space`: what the lines pushed down goes back up.
    /// With `closingBelow` false, content below the column's block stays where it
    /// is and the page keeps its height, for when something sits in the strips.
    public static func plan(removing space: AddedSpace, pageBox: CGRect, closingBelow: Bool = true) -> GapPlan {
        let old = PageSpaceMapper(pageBox: pageBox, rotation: space.rotation)
        let width = Double(old.displaySize.width)
        let oldHeight = Double(old.displaySize.height)
        let top = min(max(space.top, 0), oldHeight)
        let bottom = min(max(space.bottom, top), oldHeight)
        let band = bottom - top
        let left = space.spansPage(width: width) ? 0 : max(space.column.lowerBound, 0)
        let right = space.spansPage(width: width) ? width : min(space.column.upperBound, width)
        let end = space.spansPage(width: width) ? bottom : min(max(space.blockEnd, bottom), oldHeight)
        let lift = closingBelow ? band : 0
        let newDisplay = CGSize(width: width, height: oldHeight - lift)
        let new = PageSpaceMapper(pageBox: CGRect(origin: .zero, size: old.pdfSize(forDisplaySize: newDisplay)), rotation: old.rotation)
        var pieces: [SplitOutput] = []
        func add(_ region: CGRect, shift: Double) {
            guard region.width > 0, region.height > 0 else { return }
            pieces.append(piece(old: old, new: new, region: region, shift: shift, writingArea: .zero))
        }
        add(CGRect(x: 0, y: 0, width: width, height: top), shift: 0)
        add(CGRect(x: left, y: bottom, width: right - left, height: end - bottom), shift: -band)
        add(CGRect(x: 0, y: top, width: left, height: max(end - lift - top, 0)), shift: 0)
        add(CGRect(x: right, y: top, width: width - right, height: max(end - lift - top, 0)), shift: 0)
        add(CGRect(x: 0, y: end, width: width, height: oldHeight - end), shift: -lift)
        let removed = old.toPDF(CGRect(x: left, y: top, width: right - left, height: band))
        return GapPlan(pageBox: new.pageBox, rotation: old.rotation, pieces: pieces, writingArea: .zero, removedArea: removed)
    }

    /// The other added lines on a page once `gone` has been taken out.
    public static func spaces(_ spaces: [AddedSpace], afterRemoving gone: AddedSpace, closingBelow: Bool = true, pageWidth: Double) -> [AddedSpace] {
        let isFull = gone.spansPage(width: pageWidth)
        return spaces.filter { $0 != gone }.map { space in
            var next = space
            let inBlock = overlaps(space.column, gone.column) && space.top >= gone.bottom - slack && (isFull || space.top < gone.blockEnd - slack)
            let below = space.top >= gone.blockEnd - slack
            if inBlock || (below && closingBelow) {
                next.area.origin.y -= CGFloat(gone.height)
            }
            if space.spansPage(width: pageWidth) {
                next.blockEnd = next.bottom
            } else if closingBelow, space.blockEnd >= gone.blockEnd - slack {
                next.blockEnd -= gone.height
            }
            return next
        }
    }

    /// Finds lines added before Inkfold kept a record of them, from the rules it
    /// drew: sets of exactly four, `lineSpacing` apart, for every five lines. A
    /// ruled page has more in a row, so it is never mistaken for added lines.
    public static func unrecordedSpaces(
        rules: [CGRect], lines: [CGRect], pictures: [CGRect], recorded: [AddedSpace], rotation: Int, pageSize: CGSize
    ) -> [AddedSpace] {
        let width = Double(pageSize.width)
        let free = rules.filter { rule in
            Double(rule.height) <= 1.5 && Double(rule.width) > lineSpacing
                && !recorded.contains { $0.area.insetBy(dx: -1, dy: -1).contains(CGPoint(x: rule.midX, y: rule.midY)) }
        }
        var groups: [[CGRect]] = []
        for rule in free.sorted(by: { $0.midY < $1.midY }) {
            if let index = groups.firstIndex(where: { abs($0[0].minX - rule.minX) < 1 && abs($0[0].maxX - rule.maxX) < 1 }) {
                if let last = groups[index].last, abs(last.midY - rule.midY) < 1 { continue }
                groups[index].append(rule)
            } else {
                groups.append([rule])
            }
        }
        var found: [AddedSpace] = []
        for group in groups {
            for band in bands(in: group.map { Double($0.midY) }) {
                let inner = Double(group[0].minX) - lineSpacing + 0.25
                let outer = Double(group[0].maxX) + lineSpacing - 0.25
                let left = inner < 1.5 ? 0 : inner
                let right = outer > width - 1.5 ? width : outer
                let area = CGRect(x: left, y: band.lowerBound, width: right - left, height: band.upperBound - band.lowerBound)
                var space = AddedSpace(rotation: rotation, area: area, blockEnd: band.upperBound)
                if !space.spansPage(width: width) {
                    space.blockEnd = blockEnd(of: space, lines: lines, pictures: pictures, pageSize: pageSize)
                }
                found.append(space)
            }
        }
        return found
    }

    /// Each stretch of rules that only adding five lines, once or more, draws.
    static func bands(in rules: [Double]) -> [ClosedRange<Double>] {
        var runs: [[Double]] = []
        for y in rules {
            if let last = runs.last?.last, abs(y - last - lineSpacing) < 0.6 {
                runs[runs.count - 1].append(y)
            } else {
                runs.append([y])
            }
        }
        let step = height(forLines: linesPerStep)
        var result: [ClosedRange<Double>] = []
        for run in runs where run.count == linesPerStep - 1 {
            let top = run[0] - lineSpacing
            if let last = result.last, abs(last.upperBound - top) < 1 {
                result[result.count - 1] = last.lowerBound...(top + step)
            } else {
                result.append(top...(top + step))
            }
        }
        return result
    }

    /// Where the block below unrecorded lines ends, worked out the way it was when
    /// they went in: with everything they pushed down put back up.
    static func blockEnd(of space: AddedSpace, lines: [CGRect], pictures: [CGRect], pageSize: CGSize) -> Double {
        func before(_ box: CGRect) -> CGRect {
            let beside = Double(box.maxX) <= space.column.lowerBound + 1 || Double(box.minX) >= space.column.upperBound - 1
            return beside || Double(box.minY) < space.bottom - 1 ? box : box.offsetBy(dx: 0, dy: CGFloat(-space.height))
        }
        let end = columnEnd(
            below: space.top, column: space.column, lines: lines.map(before), pictures: pictures.map(before),
            pageWidth: Double(pageSize.width), pageHeight: Double(pageSize.height) - space.height
        )
        return end + space.height
    }
}
