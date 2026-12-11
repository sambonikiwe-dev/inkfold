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
        case .extendDown: return "Extend page down"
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
