import XCTest
import PDFKit
import PencilKit
@testable import Inkfold

final class TextLayerTests: XCTestCase {
    /// A one-page PDF whose only content is a picture of text, like a scan.
    private func scannedDocument(text: String) -> PDFDocument {
        let size = TestPDFs.letter
        let picture = UIGraphicsImageRenderer(size: size).image { _ in
            UIColor.white.setFill()
            UIRectFill(CGRect(origin: .zero, size: size))
            (text as NSString).draw(at: CGPoint(x: 60, y: 120), withAttributes: [.font: UIFont.boldSystemFont(ofSize: 40), .foregroundColor: UIColor.black])
        }
        let data = UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: size)).pdfData { context in
            context.beginPage()
            picture.draw(in: CGRect(origin: .zero, size: size))
        }
        return PDFDocument(data: data)!
    }

    func testScannedPageStartsWithoutText() {
        let page = scannedDocument(text: "Inkfold reads scans").page(at: 0)!
        XCTAssertFalse(TextRecognizer.hasTextLayer(page))
        XCTAssertTrue(TextRecognizer.hasTextLayer(TestPDFs.document(pages: 1).page(at: 0)!))
    }

    func testWrittenTextCanBeFoundAndKeepsAnnotationsAndRotation() throws {
        let document = scannedDocument(text: "Quarterly results")
        let page = document.page(at: 0)!
        page.rotation = 90
        let note = PDFAnnotation(bounds: CGRect(x: 10, y: 10, width: 20, height: 20), forType: .text, withProperties: nil)
        page.addAnnotation(note)
        let engine = try PDFKitEngine(data: document.dataRepresentation()!)
        let annotationCount = engine.document.page(at: 0)!.annotations.count
        let line = RecognizedLine(text: "Quarterly results", bounds: CGRect(x: 60, y: 620, width: 340, height: 40))
        XCTAssertTrue(engine.addTextLayer([line], toPageAt: 0))
        let rebuilt = engine.document.page(at: 0)!
        XCTAssertEqual(rebuilt.rotation, 90)
        XCTAssertEqual(rebuilt.annotations.count, annotationCount)
        XCTAssertTrue(TextRecognizer.hasTextLayer(rebuilt))
        XCTAssertFalse(engine.document.findString("Quarterly", withOptions: .caseInsensitive).isEmpty)
        let reopened = PDFDocument(data: engine.serialized()!)!
        XCTAssertTrue((reopened.page(at: 0)!.string ?? "").contains("Quarterly results"))
    }

    func testEmptyResultsLeaveThePageAlone() throws {
        let engine = try PDFKitEngine(data: scannedDocument(text: "x").dataRepresentation()!)
        let before = engine.document.page(at: 0)
        XCTAssertFalse(engine.addTextLayer([], toPageAt: 0))
        XCTAssertTrue(engine.document.page(at: 0) === before)
    }

    func testVisionReadsAScannedPage() throws {
        let page = scannedDocument(text: "Inkfold reads scans").page(at: 0)!
        let image = try XCTUnwrap(TextRecognizer.image(of: page))
        let lines = try TextRecognizer.recognize(image, mediaBox: page.bounds(for: .mediaBox))
        let text = lines.map(\.text).joined(separator: " ").lowercased()
        XCTAssertTrue(text.contains("inkfold"), "Vision read: \(text)")
        let line = try XCTUnwrap(lines.first)
        XCTAssertGreaterThan(line.bounds.minY, 600, "The line should sit near the top of the page in PDF space")
    }
}
