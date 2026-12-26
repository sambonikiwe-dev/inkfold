import InkfoldCore
import PDFKit
import UIKit

/// Renders new pages: paper templates, and the halves or extended page a split produces.
enum PageFactory {
    private static let ruleParts: [CGFloat] = [0.64, 0.73, 0.87]
    private static let ruleColour = UIColor(red: ruleParts[0], green: ruleParts[1], blue: ruleParts[2], alpha: 1)
    private static let strongColour = UIColor(red: 0.55, green: 0.57, blue: 0.62, alpha: 1)
    private static let dotColour = UIColor(red: 0.6, green: 0.62, blue: 0.68, alpha: 1)

    /// True for the red, green and blue that Inkfold draws its ruled lines in.
    static func isRuleColour(_ parts: [CGFloat]) -> Bool {
        parts.count == 3 && zip(parts, ruleParts).allSatisfy { abs($0 - $1) < 0.02 }
    }

    static func templatePage(style: PaperStyle, displaySize: CGSize, keepingSourceIn sources: inout [PDFDocument]) -> PDFPage? {
        let bounds = CGRect(origin: .zero, size: displaySize)
        let area = style == .cornell
            ? bounds.insetBy(dx: 24, dy: 24)
            : bounds.inset(by: UIEdgeInsets(top: 48, left: 0, bottom: 24, right: 0))
        let data = UIGraphicsPDFRenderer(bounds: bounds).pdfData { context in
            context.beginPage()
            draw(PaperTemplate.marks(for: style, in: area), in: context.cgContext, transform: .identity)
        }
        guard let document = PDFDocument(data: data), let page = document.page(at: 0) else { return nil }
        sources.append(document)
        return page
    }

    /// Draws each output page in PDF space: the source half moved into place and
    /// clipped, then ruling in the writing area. Annotations move with their half.
    static func pages(
        splitting page: PDFPage,
        into outputs: [SplitOutput],
        style: PaperStyle,
        keepingSourceIn sources: inout [PDFDocument]
    ) -> [PDFPage] {
        guard let source = page.pageRef else { return [] }
        let annotations = page.annotations.filter { $0.type != "Popup" && $0.type != "Widget" }
        var result: [PDFPage] = []
        for (index, output) in outputs.enumerated() {
            let size = output.pageBox.size
            let data = UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: size)).pdfData { context in
                context.beginPage()
                let cg = context.cgContext
                cg.saveGState()
                cg.translateBy(x: 0, y: size.height)
                cg.scaleBy(x: 1, y: -1)
                cg.saveGState()
                cg.clip(to: output.sourceRegion.offsetBy(dx: output.translation.x, dy: output.translation.y))
                cg.translateBy(x: output.translation.x, y: output.translation.y)
                cg.drawPDFPage(source)
                cg.restoreGState()
                draw(PaperTemplate.marks(for: style, in: output.writingArea), in: cg, transform: output.mapper.displayToPDF.affine)
                cg.restoreGState()
            }
            guard let document = PDFDocument(data: data), let newPage = document.page(at: 0) else { return [] }
            sources.append(document)
            newPage.rotation = output.rotation
            for annotation in annotations where SplitPlanner.outputIndex(for: annotation.bounds, in: outputs) == index {
                place(annotation, movedBy: output.translation, on: newPage)
            }
            result.append(newPage)
        }
        return result
    }

    /// Draws `page` with a band of writing space opened inside it or taken out.
    /// Annotations move with the content around them, and so does `ink`, the
    /// handwriting kept off the page while it is open. Anything centred in the
    /// area taken out goes with it. Records of added lines that turn with the
    /// plan are left out, for the caller to write again.
    static func page(
        applying plan: GapPlan,
        to page: PDFPage,
        ink: [PDFAnnotation],
        style: PaperStyle,
        keepingSourceIn sources: inout [PDFDocument]
    ) -> PDFPage? {
        guard let source = page.pageRef, !plan.pieces.isEmpty else { return nil }
        let size = plan.pageBox.size
        let data = UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: size)).pdfData { context in
            context.beginPage()
            let cg = context.cgContext
            cg.saveGState()
            cg.translateBy(x: 0, y: size.height)
            cg.scaleBy(x: 1, y: -1)
            for piece in plan.pieces {
                cg.saveGState()
                cg.clip(to: piece.sourceRegion.offsetBy(dx: piece.translation.x, dy: piece.translation.y))
                cg.translateBy(x: piece.translation.x, y: piece.translation.y)
                cg.drawPDFPage(source)
                cg.restoreGState()
            }
            draw(PaperTemplate.marks(for: style, in: plan.writingArea), in: cg, transform: plan.mapper.displayToPDF.affine)
            cg.restoreGState()
        }
        guard let document = PDFDocument(data: data), let newPage = document.page(at: 0) else { return nil }
        sources.append(document)
        newPage.rotation = page.rotation
        let box = page.bounds(for: .cropBox)
        for annotation in page.annotations + ink where annotation.type != "Popup" && annotation.type != "Widget" {
            guard SpaceMarker.space(from: annotation, pageBox: box)?.rotation != plan.rotation,
                  !isRemoved(annotation, by: plan) else { continue }
            guard let index = SplitPlanner.outputIndex(for: annotation.bounds, in: plan.pieces) else { continue }
            place(annotation, movedBy: plan.pieces[index].translation, on: newPage)
        }
        return newPage
    }

    static func isRemoved(_ annotation: PDFAnnotation, by plan: GapPlan) -> Bool {
        plan.removedArea?.contains(CGPoint(x: annotation.bounds.midX, y: annotation.bounds.midY)) ?? false
    }

    /// Copies an annotation onto `page`, moved by `offset`, and moves its pop-up
    /// with it so a note opens beside its highlight rather than where it used to be.
    private static func place(_ annotation: PDFAnnotation, movedBy offset: CGPoint, on page: PDFPage) {
        guard let copy = annotation.copy() as? PDFAnnotation else { return }
        copy.bounds = annotation.bounds.offsetBy(dx: offset.x, dy: offset.y)
        if let popup = annotation.popup, let movedPopup = popup.copy() as? PDFAnnotation {
            movedPopup.bounds = popup.bounds.offsetBy(dx: offset.x, dy: offset.y)
            copy.popup = movedPopup
            page.addAnnotation(copy)
            page.addAnnotation(movedPopup)
        } else {
            copy.popup = nil
            page.addAnnotation(copy)
        }
    }

    static func draw(_ marks: PaperMarks, in context: CGContext, transform: CGAffineTransform) {
        context.saveGState()
        context.setLineCap(.round)
        for segment in marks.segments {
            context.setStrokeColor((segment.isStrong ? strongColour : ruleColour).cgColor)
            context.setLineWidth(segment.isStrong ? 1 : 0.6)
            context.move(to: segment.start.applying(transform))
            context.addLine(to: segment.end.applying(transform))
            context.strokePath()
        }
        context.setFillColor(dotColour.cgColor)
        for dot in marks.dots {
            let centre = dot.applying(transform)
            context.fillEllipse(in: CGRect(x: centre.x - 0.9, y: centre.y - 0.9, width: 1.8, height: 1.8))
        }
        context.restoreGState()
    }
}
