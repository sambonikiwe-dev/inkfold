import InkfoldCore
import PDFKit
import PencilKit
import XCTest
@testable import Inkfold

/// The PDF Inkfold saves has to show pen lines as thick as the app does.
final class SavedInkWidthTests: XCTestCase {
    private static let sizes: [CGFloat] = [2.4, 2.67, 3, 4, 5]

    func testSavedLinesAreAsWideAsTheInkOnScreen() throws {
        for rotation in [0, 90] {
            for size in Self.sizes {
                let stroke = Self.line(size: size)
                let page = try saved([stroke], rotation: rotation)
                let shown = try thickness(ofInk: stroke)
                XCTAssertEqual(try thickness(ofPage: page), shown, accuracy: 0.15 + shown * 0.05, "Size \(size), page turned \(rotation)")
            }
        }
    }

    func testAnEnlargedStrokeIsSavedAsWideAsItShows() throws {
        var stroke = Self.line(size: 2.67)
        stroke.transform = CGAffineTransform(translationX: 100, y: 200).scaledBy(x: 2, y: 2).translatedBy(x: -100, y: -200)
        let shown = try thickness(ofInk: stroke)
        XCTAssertEqual(try thickness(ofPage: saved([stroke])), shown, accuracy: 0.3)
    }

    func testFlattenedCopiesShowTheSameWidth() throws {
        let stroke = Self.line(size: 2.67)
        let engine = try PDFKitEngine(data: XCTUnwrap(document([stroke]).dataRepresentation()))
        let page = try XCTUnwrap(PDFDocument(data: XCTUnwrap(engine.flattenedData()))?.page(at: 0))
        XCTAssertTrue(page.annotations.isEmpty)
        XCTAssertEqual(try thickness(ofPage: page), try thickness(ofInk: stroke), accuracy: 0.25)
    }

    /// PDFs saved before the fix hold the point size as their line width.
    func testAnOlderPDFKeepsItsInkAndSavesItAtTheRightWidth() throws {
        let strokes = Self.sizes.enumerated().map { Self.line(size: $1, y: 200 + CGFloat($0) * 40) }
        let older = try olderDocument(strokes)
        let page = try XCTUnwrap(older.page(at: 0))
        XCTAssertGreaterThan(try thickness(ofPage: page, at: 240), try 1.8 * thickness(ofInk: strokes[1]))

        let store = InkStore()
        let opened = store.lift(page)
        XCTAssertEqual(opened.strokes.count, strokes.count)
        for (back, stroke) in zip(opened.strokes, strokes) {
            XCTAssertEqual(back.ink.inkType, stroke.ink.inkType)
            XCTAssertEqual(back.path.count, stroke.path.count)
            XCTAssertEqual(back.path.creationDate.timeIntervalSince(stroke.path.creationDate), 0, accuracy: 0.01)
            XCTAssertEqual(try thickness(ofInk: back), try thickness(ofInk: stroke), accuracy: 0.05)
            assertRect(back.renderBounds, stroke.renderBounds, tolerance: 0.5)
        }

        let base = try XCTUnwrap(older.dataRepresentation())
        let data = try XCTUnwrap(InkStore.data(base, adding: store.pending(in: older)))
        let again = try XCTUnwrap(PDFDocument(data: data)?.page(at: 0))
        XCTAssertEqual(again.annotations.filter(InkConverter.isInkfoldInk).count, strokes.count)
        for (index, stroke) in strokes.enumerated() {
            let shown = try thickness(ofInk: stroke)
            XCTAssertEqual(try thickness(ofPage: again, at: 200 + CGFloat(index) * 40), shown, accuracy: 0.15 + shown * 0.05)
        }
    }

    func testALineWithoutItsStoredStrokeOpensAsWideAsThePDFShowsIt() throws {
        for size in Self.sizes {
            let page = try saved([Self.line(size: size)])
            let annotation = try XCTUnwrap(page.annotations.first(where: InkConverter.isInkfoldInk))
            annotation.removeValue(forAnnotationKey: InkKeys.stroke)
            let shown = try thickness(ofPage: page)
            let stroke = try XCTUnwrap(InkConverter.strokes(from: annotation, mapper: page.inkfoldMapper).first)
            XCTAssertEqual(try thickness(ofInk: stroke), shown, accuracy: 0.15 + shown * 0.05, "Size \(size)")
        }
    }

    func testHighlighterWidthIsUnchanged() throws {
        let stroke = TestPDFs.stroke(from: CGPoint(x: 100, y: 200), to: CGPoint(x: 300, y: 200), width: 16, ink: .marker)
        let page = try saved([stroke])
        XCTAssertEqual(try XCTUnwrap(page.annotations.first?.border?.lineWidth), 16, accuracy: 0.01)
    }

    private static func line(size: CGFloat, y: CGFloat = 200) -> PKStroke {
        TestPDFs.stroke(from: CGPoint(x: 100, y: y), to: CGPoint(x: 300, y: y), width: size)
    }

    private func document(_ strokes: [PKStroke], rotation: Int = 0) throws -> PDFDocument {
        let document = TestPDFs.document(pages: 1)
        let page = try XCTUnwrap(document.page(at: 0))
        page.rotation = rotation
        InkConverter.annotations(for: PKDrawing(strokes: strokes), mapper: page.inkfoldMapper).forEach(page.addAnnotation)
        return document
    }

    private func saved(_ strokes: [PKStroke], rotation: Int = 0) throws -> PDFPage {
        let data = try XCTUnwrap(document(strokes, rotation: rotation).dataRepresentation())
        reopened = PDFDocument(data: data)
        return try XCTUnwrap(reopened?.page(at: 0))
    }

    private var reopened: PDFDocument?

    private func olderDocument(_ strokes: [PKStroke]) throws -> PDFDocument {
        let document = try document(strokes)
        let page = try XCTUnwrap(document.page(at: 0))
        for (annotation, stroke) in zip(page.annotations.filter(InkConverter.isInkfoldInk), strokes) {
            let border = PDFBorder()
            border.lineWidth = stroke.path[0].size.width
            annotation.border = border
        }
        return try XCTUnwrap(PDFDocument(data: XCTUnwrap(document.dataRepresentation())))
    }

    /// The mean height of a level line as PencilKit draws it.
    private func thickness(ofInk stroke: PKStroke) throws -> CGFloat {
        let bounds = stroke.renderBounds
        let strip = CGRect(x: bounds.midX - 20, y: bounds.midY - 15, width: 40, height: 30)
        var image = UIImage()
        UITraitCollection(userInterfaceStyle: .light).performAsCurrent {
            image = PKDrawing(strokes: [stroke]).image(from: strip, scale: 4)
        }
        return try coverage(of: image, size: strip.size)
    }

    /// The mean height of a level line around display height `y` on a page.
    private func thickness(ofPage page: PDFPage, at y: CGFloat = 200) throws -> CGFloat {
        let shown = page.inkfoldMapper.displaySize
        let strip = CGSize(width: 40, height: 30)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 4
        let image = UIGraphicsImageRenderer(size: strip, format: format).image { context in
            let canvas = context.cgContext
            canvas.translateBy(x: -180, y: shown.height - y + 15)
            canvas.scaleBy(x: 1, y: -1)
            page.draw(with: .cropBox, to: canvas)
        }
        return try coverage(of: image, size: strip)
    }

    /// How much ink an image of black lines holds, spread over its width.
    private func coverage(of image: UIImage, size: CGSize) throws -> CGFloat {
        let source = try XCTUnwrap(image.cgImage)
        let context = try XCTUnwrap(CGContext(
            data: nil, width: source.width, height: source.height, bitsPerComponent: 8, bytesPerRow: source.width,
            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
        ))
        let whole = CGRect(x: 0, y: 0, width: source.width, height: source.height)
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(whole)
        context.draw(source, in: whole)
        let count = source.width * source.height
        let pixels = UnsafeRawBufferPointer(start: try XCTUnwrap(context.data), count: count)
        let ink = pixels.reduce(CGFloat(0)) { $0 + 1 - CGFloat($1) / 255 }
        return ink / CGFloat(count) * size.height
    }
}
