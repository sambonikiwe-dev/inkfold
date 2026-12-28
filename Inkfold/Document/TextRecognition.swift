import CoreText
import PDFKit
import UIKit
import Vision

/// A line of text found on a page, placed in the page's unrotated PDF space.
struct RecognizedLine: Equatable {
    let text: String
    let bounds: CGRect
}

/// Finds printed text on scanned pages with Vision. Works on the page's own
/// content without its annotations, so handwritten ink isn't read as text.
enum TextRecognizer {
    static func hasTextLayer(_ page: PDFPage) -> Bool {
        !(page.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    static func image(of page: PDFPage, longestSide: CGFloat = 2400) -> CGImage? {
        guard let content = page.pageRef else { return nil }
        let media = page.bounds(for: .mediaBox)
        guard media.width > 0, media.height > 0 else { return nil }
        let scale = longestSide / max(media.width, media.height)
        let size = CGSize(width: (media.width * scale).rounded(), height: (media.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            let cg = context.cgContext
            UIColor.white.setFill()
            cg.fill(CGRect(origin: .zero, size: size))
            cg.translateBy(x: 0, y: size.height)
            cg.scaleBy(x: scale, y: -scale)
            cg.translateBy(x: -media.minX, y: -media.minY)
            cg.drawPDFPage(content)
        }
        return image.cgImage
    }

    /// Runs Vision on an image of the page. Call off the main thread.
    static func recognize(_ image: CGImage, mediaBox media: CGRect) throws -> [RecognizedLine] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.automaticallyDetectsLanguage = true
        try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
        return (request.results ?? []).compactMap { observation in
            guard let best = observation.topCandidates(1).first else { return nil }
            let text = best.string.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return nil }
            let box = observation.boundingBox
            let bounds = CGRect(
                x: media.minX + box.minX * media.width,
                y: media.minY + box.minY * media.height,
                width: box.width * media.width,
                height: box.height * media.height
            )
            return RecognizedLine(text: text, bounds: bounds)
        }
    }
}

/// Rebuilds a page with an invisible text layer over its original content, so
/// recognised text can be searched and selected. The page content stays vector.
enum TextLayerWriter {
    static func page(addingText lines: [RecognizedLine], to page: PDFPage) -> (page: PDFPage, source: PDFDocument)? {
        guard let content = page.pageRef else { return nil }
        var media = page.bounds(for: .mediaBox)
        let data = NSMutableData()
        guard let consumer = CGDataConsumer(data: data as CFMutableData),
              let context = CGContext(consumer: consumer, mediaBox: &media, nil) else { return nil }
        context.beginPDFPage(nil)
        context.drawPDFPage(content)
        for line in lines {
            draw(line, in: context)
        }
        context.endPDFPage()
        context.closePDF()
        guard let source = PDFDocument(data: data as Data), let rebuilt = source.page(at: 0) else { return nil }
        rebuilt.setBounds(page.bounds(for: .cropBox), for: .cropBox)
        rebuilt.rotation = page.rotation
        for annotation in page.annotations {
            page.removeAnnotation(annotation)
            if !PageComposer.isRecord(annotation) {
                rebuilt.addAnnotation(annotation)
            }
        }
        return (rebuilt, source)
    }

    private static func draw(_ line: RecognizedLine, in context: CGContext) {
        let box = line.bounds
        guard box.width > 1, box.height > 1 else { return }
        let font = CTFontCreateWithName("Helvetica" as CFString, box.height * 0.8, nil)
        let text = NSAttributedString(string: line.text, attributes: [.font: font])
        let ctLine = CTLineCreateWithAttributedString(text)
        let width = CGFloat(CTLineGetTypographicBounds(ctLine, nil, nil, nil))
        guard width > 0 else { return }
        context.saveGState()
        context.setTextDrawingMode(.invisible)
        context.textMatrix = .identity
        context.translateBy(x: box.minX, y: box.minY + box.height * 0.2)
        context.scaleBy(x: box.width / width, y: 1)
        context.textPosition = .zero
        CTLineDraw(ctLine, context)
        context.restoreGState()
    }
}
