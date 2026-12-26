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
        let marker = invisible(at: middle)
        marker.setValue(space.record, forAnnotationKey: key)
        return marker
    }

    /// A one-point annotation that neither Inkfold nor other PDF apps show or print.
    static func invisible(at middle: CGPoint) -> PDFAnnotation {
        let annotation = PDFAnnotation(bounds: CGRect(x: middle.x - 0.5, y: middle.y - 0.5, width: 1, height: 1), forType: .square, withProperties: nil)
        let border = PDFBorder()
        border.lineWidth = 0
        annotation.border = border
        annotation.color = .clear
        annotation.shouldDisplay = false
        annotation.shouldPrint = false
        annotation.userName = InkKeys.author
        return annotation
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

extension PDFAnnotation {
    /// True for the notes Inkfold keeps for itself, which are never shown or listed.
    var isInkfoldRecord: Bool { SpaceMarker.isMarker(self) || PageComposer.isRecord(self) }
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
            rules: found.rules, windows: found.windows, recorded: turned, rotation: rotation, pageSize: size
        )
    }

    /// The boxes of the printed lines that show on this page, in display space.
    var printedLines: [CGRect] {
        let mapper = inkfoldMapper
        let boxes: [CGRect]
        if let shown = ShownText.lines(on: self) {
            boxes = shown.map(\.box)
        } else {
            guard let text = string, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  let all = selection(for: bounds(for: .cropBox)) else { return [] }
            boxes = all.selectionsByLine().map { $0.bounds(for: self) }
        }
        return boxes.map { mapper.toDisplay($0) }.filter { $0.height > 0.5 }
    }
}
