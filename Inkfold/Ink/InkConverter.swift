import InkfoldCore
import PDFKit
import PencilKit
import UIKit

enum InkKeys {
    static let author = "Inkfold"
    static let stroke = PDFAnnotationKey(rawValue: "/InkfoldStroke")
    static let fontLetter = PDFAnnotationKey(rawValue: "/InkfoldFontLetter")
}

/// Turns PencilKit strokes into standard PDF ink annotations and back. Each
/// annotation also carries its stroke, relative to the annotation's origin in
/// PDF space, so it stays editable after the page is moved, split or rotated.
enum InkConverter {
    static func annotations(for drawing: PKDrawing, mapper: PageSpaceMapper) -> [PDFAnnotation] {
        drawing.strokes.compactMap { annotation(for: $0, mapper: mapper) }
    }

    static func annotation(for stroke: PKStroke, mapper: PageSpaceMapper) -> PDFAnnotation? {
        let displayToPDF = mapper.displayToPDF.affine
        let toPDF = stroke.transform.concatenating(displayToPDF)
        let samples = Array(stroke.path.interpolatedPoints(by: .distance(1)))
        let points = StrokeGeometry.simplify(samples.map { $0.location.applying(toPDF) }, minimumDistance: 0.6)
        guard !points.isEmpty else { return nil }
        let scale = Double(hypot(toPDF.a, toPDF.b))
        let isFontLetter = stroke.ink.inkType == PenFontWriter.inkType
        let width = StrokeGeometry.averageWidth(samples.map { point in
            let size = Double(point.size.width)
            return (isFontLetter ? PenInk.width(drawnAt: size) : size) * scale
        })
        let bounds = StrokeGeometry.annotationBounds(for: points, lineWidth: width)
        let local = StrokeGeometry.relative(points, to: bounds.origin)
        let path = UIBezierPath()
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        path.move(to: local[0])
        if local.count == 1 {
            path.addLine(to: CGPoint(x: local[0].x + 0.01, y: local[0].y))
        }
        for point in local.dropFirst() {
            path.addLine(to: point)
        }
        let annotation = PDFAnnotation(bounds: bounds, forType: .ink, withProperties: nil)
        annotation.add(path)
        let border = PDFBorder()
        border.lineWidth = CGFloat(width)
        annotation.border = border
        annotation.color = stroke.ink.inkType == .marker ? stroke.ink.color.withAlphaComponent(0.35) : stroke.ink.color
        annotation.userName = InkKeys.author
        if isFontLetter {
            annotation.setValue("1", forAnnotationKey: InkKeys.fontLetter)
        }
        let stored = PKDrawing(strokes: [stroke]).transformed(
            using: displayToPDF.concatenating(CGAffineTransform(translationX: -bounds.minX, y: -bounds.minY))
        )
        annotation.setValue(stored.dataRepresentation().base64EncodedString(), forAnnotationKey: InkKeys.stroke)
        return annotation
    }

    static func isInkfoldInk(_ annotation: PDFAnnotation) -> Bool {
        annotation.type == "Ink" && annotation.userName == InkKeys.author
    }

    /// Editable strokes for one of Inkfold's ink annotations, in display space.
    /// Falls back to the annotation's paths if the stored stroke is missing.
    static func strokes(from annotation: PDFAnnotation, mapper: PageSpaceMapper) -> [PKStroke] {
        let toDisplay = CGAffineTransform(translationX: annotation.bounds.minX, y: annotation.bounds.minY)
            .concatenating(mapper.pdfToDisplay.affine)
        if let text = annotation.value(forAnnotationKey: InkKeys.stroke) as? String,
           let data = Data(base64Encoded: text),
           let drawing = try? PKDrawing(data: data),
           !drawing.strokes.isEmpty {
            return drawing.transformed(using: toDisplay).strokes
        }
        return rebuiltStrokes(from: annotation, toDisplay: toDisplay)
    }

    /// Lines saved thinner than this give the width drawn, not PencilKit's point
    /// size, which would draw next to nothing.
    private static let thinnestPointSize: CGFloat = 2.3

    private static func rebuiltStrokes(from annotation: PDFAnnotation, toDisplay: CGAffineTransform) -> [PKStroke] {
        let width = max(annotation.border?.lineWidth ?? 2, 0.5)
        var alpha: CGFloat = 1
        annotation.color.getRed(nil, green: nil, blue: nil, alpha: &alpha)
        let isFontLetter = annotation.value(forAnnotationKey: InkKeys.fontLetter) != nil
        let isDrawnWidth = isFontLetter || alpha >= 0.9 && width < thinnestPointSize
        let size = isDrawnWidth ? CGFloat(PenInk.size(drawing: Double(width))) : width
        let type: PKInk.InkType = alpha < 0.9 ? .marker : isFontLetter ? PenFontWriter.inkType : .pen
        let ink = PKInk(type, color: annotation.color.withAlphaComponent(1))
        return (annotation.paths ?? []).compactMap { path in
            let points = pathPoints(path.cgPath).map { $0.applying(toDisplay) }
            guard !points.isEmpty else { return nil }
            let strokePoints = points.enumerated().map { offset, location in
                PKStrokePoint(
                    location: location,
                    timeOffset: TimeInterval(offset) * 0.01,
                    size: CGSize(width: size, height: size),
                    opacity: 1,
                    force: 1,
                    azimuth: 0,
                    altitude: .pi / 2
                )
            }
            return PKStroke(ink: ink, path: PKStrokePath(controlPoints: strokePoints, creationDate: Date()))
        }
    }

    private static func pathPoints(_ path: CGPath) -> [CGPoint] {
        var result: [CGPoint] = []
        path.applyWithBlock { pointer in
            let element = pointer.pointee
            switch element.type {
            case .moveToPoint, .addLineToPoint:
                result.append(element.points[0])
            case .addQuadCurveToPoint:
                result.append(element.points[1])
            case .addCurveToPoint:
                result.append(element.points[2])
            default:
                break
            }
        }
        return result
    }
}
