import Foundation
import CoreGraphics

/// How a page with added lines is put together: which parts of the original
/// page show where, and the ruled areas between them. Each change is worked out
/// from the original, so parts join up again when lines are taken out, and the
/// page never fills up with copies of itself.
public struct PageRecipe: Codable, Equatable {
    /// A part of the original page, in its PDF space, and how far it has moved.
    public struct Part: Codable, Equatable {
        public var source: CGRect
        public var shift: CGPoint

        public init(source: CGRect, shift: CGPoint) {
            self.source = source
            self.shift = shift
        }

        public var shown: CGRect { source.offsetBy(dx: shift.x, dy: shift.y) }
    }

    /// An area of ruling in the page's PDF space, drawn for the page turned by `rotation`.
    public struct Ruling: Codable, Equatable {
        public var area: CGRect
        public var rotation: Int
        public var style: PaperStyle

        public init(area: CGRect, rotation: Int, style: PaperStyle) {
            self.area = area
            self.rotation = rotation
            self.style = style
        }
    }

    public var parts: [Part]
    public var rulings: [Ruling]

    public init(parts: [Part], rulings: [Ruling] = []) {
        self.parts = parts
        self.rulings = rulings
    }

    /// The recipe of a page nothing has been added to.
    public static func whole(_ pageBox: CGRect) -> PageRecipe {
        PageRecipe(parts: [Part(source: pageBox, shift: .zero)])
    }

    /// How far the original page has moved when it is whole again, or nil while
    /// any of it is still apart, missing or ruled over.
    public func wholeShift(of pageBox: CGRect) -> CGPoint? {
        guard rulings.isEmpty, parts.count == 1, Self.matches(parts[0].source, pageBox) else { return nil }
        return parts[0].shift
    }

    /// The recipe after `plan` opens or closes a band on the page as it is now.
    public func applying(_ plan: GapPlan, style: PaperStyle) -> PageRecipe {
        var moved: [Part] = []
        for piece in plan.pieces {
            for part in parts {
                let shared = part.shown.intersection(piece.sourceRegion)
                guard !shared.isNull, shared.width > Self.sliver, shared.height > Self.sliver else { continue }
                moved.append(Part(
                    source: shared.offsetBy(dx: -part.shift.x, dy: -part.shift.y),
                    shift: CGPoint(x: part.shift.x + piece.translation.x, y: part.shift.y + piece.translation.y)
                ))
            }
        }
        var ruled = rulings.compactMap { ruling -> Ruling? in
            let middle = CGPoint(x: ruling.area.midX, y: ruling.area.midY)
            guard plan.removedArea?.contains(middle) != true,
                  let piece = plan.pieces.first(where: { $0.sourceRegion.contains(middle) }) else { return nil }
            var next = ruling
            next.area = ruling.area.offsetBy(dx: piece.translation.x, dy: piece.translation.y)
            return next
        }
        if plan.writingArea.width > 0, plan.writingArea.height > 0 {
            ruled.append(Ruling(area: plan.mapper.toPDF(plan.writingArea), rotation: plan.rotation, style: style))
        }
        return PageRecipe(parts: Self.joined(moved), rulings: ruled)
    }

    private static let sliver: CGFloat = 0.01

    private static func matches(_ first: CGRect, _ second: CGRect) -> Bool {
        abs(first.minX - second.minX) < 0.05 && abs(first.minY - second.minY) < 0.05
            && abs(first.maxX - second.maxX) < 0.05 && abs(first.maxY - second.maxY) < 0.05
    }

    /// Joins parts that moved together and share a whole edge, until none do.
    private static func joined(_ parts: [Part]) -> [Part] {
        var result = parts
        var changed = true
        while changed {
            changed = false
            search: for first in result.indices {
                for second in result.indices where second > first {
                    if let whole = join(result[first], result[second]) {
                        result[first] = whole
                        result.remove(at: second)
                        changed = true
                        break search
                    }
                }
            }
        }
        return result
    }

    private static func join(_ first: Part, _ second: Part) -> Part? {
        guard abs(first.shift.x - second.shift.x) < 0.01, abs(first.shift.y - second.shift.y) < 0.01 else { return nil }
        let a = first.source, b = second.source
        let sameRows = abs(a.minY - b.minY) < 0.01 && abs(a.maxY - b.maxY) < 0.01
        let sameColumns = abs(a.minX - b.minX) < 0.01 && abs(a.maxX - b.maxX) < 0.01
        let sideBySide = sameRows && (abs(a.maxX - b.minX) < 0.01 || abs(b.maxX - a.minX) < 0.01)
        let stacked = sameColumns && (abs(a.maxY - b.minY) < 0.01 || abs(b.maxY - a.minY) < 0.01)
        guard sideBySide || stacked else { return nil }
        return Part(source: a.union(b), shift: first.shift)
    }
}
