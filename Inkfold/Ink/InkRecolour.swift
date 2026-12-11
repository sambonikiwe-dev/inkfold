import InkfoldCore
import PencilKit
import UIKit

/// Recolours the strokes a lasso loop selects. Pens take the chosen pen colour
/// and highlighter strokes take the highlighter colour in the same slot.
enum InkRecolour {
    static func strokePoints(_ stroke: PKStroke) -> [CGPoint] {
        stroke.path.interpolatedPoints(by: .distance(4)).map { $0.location.applying(stroke.transform) }
    }

    static func recolour(_ drawing: PKDrawing, inside loop: [CGPoint], colourIndex: Int) -> (drawing: PKDrawing, changed: Int) {
        let picked = LassoGeometry.selectedIndices(of: drawing.strokes.map(strokePoints), loop: loop)
        guard !picked.isEmpty else { return (drawing, 0) }
        var strokes = drawing.strokes
        for index in picked {
            let type = strokes[index].ink.inkType
            strokes[index].ink = PKInk(type, color: colour(for: type, index: colourIndex))
        }
        return (PKDrawing(strokes: strokes), picked.count)
    }

    static func colour(for type: PKInk.InkType, index: Int) -> UIColor {
        let list = type == .marker ? ToolPalette.highlighterColours : ToolPalette.penColours
        return list[min(max(index, 0), list.count - 1)].uiColor
    }
}
