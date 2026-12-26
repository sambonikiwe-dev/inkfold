import InkfoldCore
import PDFKit
import UIKit

/// Keeps a record of the writing lines added to a page inside the PDF, as an
/// invisible one-point annotation in the middle of the lines, so they can be
/// taken out again after the file is closed and reopened.
enum SpaceMarker {
    static let key = PDFAnnotationKey(rawValue: "/InkfoldSpace")

    static func annotation(for space: AddedSpace, pageBox: CGRect) -> PDFAnnotation {
        let mapper = PageSpaceMapper(pageBox: pageBox, rotation: space.rotation)
        let middle = mapper.toPDF(CGPoint(x: space.area.midX, y: space.area.midY))
        let marker = PDFAnnotation(bounds: CGRect(x: middle.x - 0.5, y: middle.y - 0.5, width: 1, height: 1), forType: .square, withProperties: nil)
        let border = PDFBorder()
        border.lineWidth = 0
        marker.border = border
        marker.color = .clear
        marker.shouldDisplay = false
        marker.shouldPrint = false
        marker.userName = InkKeys.author
        marker.setValue(space.record, forAnnotationKey: key)
        return marker
    }

    static func isMarker(_ annotation: PDFAnnotation) -> Bool {
        annotation.value(forAnnotationKey: key) is String
    }

    static func space(from annotation: PDFAnnotation, pageBox: CGRect) -> AddedSpace? {
        guard let record = annotation.value(forAnnotationKey: key) as? String else { return nil }
        let middle = CGPoint(x: annotation.bounds.midX, y: annotation.bounds.midY)
        return AddedSpace(record: record) { rotation in
            PageSpaceMapper(pageBox: pageBox, rotation: rotation).toDisplay(middle)
        }
    }
}

extension PDFPage {
    /// The writing lines added to this page, with a record or recognised from
    /// the rules Inkfold drew before it kept one.
    var addedSpaces: [AddedSpace] {
        let box = bounds(for: .cropBox)
        let recorded = annotations.compactMap { SpaceMarker.space(from: $0, pageBox: box) }
        let found = PictureFinder.find(on: self)
        guard found.rules.count >= GapPlanner.linesPerStep - 1 else { return recorded }
        let size = inkfoldMapper.displaySize
        let turned = recorded.filter { $0.rotation == PageSpaceMapper.normalize(rotation) }
        return recorded + GapPlanner.unrecordedSpaces(
            rules: found.rules,
            lines: printedLines,
            pictures: GapPlanner.pictures(in: found.images + found.shapes, pageHeight: Double(size.height)),
            recorded: turned,
            rotation: rotation,
            pageSize: size
        )
    }

    /// The boxes of the printed lines on this page, in display space.
    var printedLines: [CGRect] {
        guard let text = string, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let all = selection(for: bounds(for: .cropBox)) else { return [] }
        let mapper = inkfoldMapper
        return all.selectionsByLine().compactMap { line in
            let rect = mapper.toDisplay(line.bounds(for: self))
            return rect.height > 0.5 ? rect : nil
        }
    }
}
