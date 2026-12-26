import CoreText
import InkfoldCore
import PDFKit
import XCTest
@testable import Inkfold

final class ProbeTests: XCTestCase {
    private func count(_ data: Data, _ words: String) -> Int {
        PDFDocument(data: data)!.findString(words, withOptions: []).count
    }

    private func base() -> Data {
        UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 612, height: 792)).pdfData { c in
            c.beginPage()
            for i in 0..<20 { ("Row number \(i) of the text" as NSString).draw(at: CGPoint(x: 72, y: 60 + CGFloat(i) * 20), withAttributes: [.font: UIFont.systemFont(ofSize: 12)]) }
        }
    }

    private func draw(_ body: (CGContext) -> Void) -> Data {
        UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 612, height: 912)).pdfData { c in
            c.beginPage()
            c.cgContext.translateBy(x: 0, y: 912)
            c.cgContext.scaleBy(x: 1, y: -1)
            body(c.cgContext)
        }
    }

    func testProbe() throws {
        continueAfterFailure = true
        let low = CGRect(x: 0, y: 0, width: 612, height: 392)
        for box in [PDFDisplayBox.mediaBox, .cropBox] {
            let copy = PDFDocument(data: base())!
            copy.page(at: 0)!.setBounds(low, for: box)
            let cutData = copy.dataRepresentation()!
            let cut = PDFDocument(data: cutData)!
            let out = draw { $0.drawPDFPage(cut.page(at: 0)!.pageRef!) }
            let before = count(cutData, "Row number 1 of"), top = count(out, "Row number 1 of"), bottom = count(out, "Row number 19 of")
            XCTFail("PROBE box \(box.rawValue) cutPage=\(before) drawn=\(top) low=\(bottom)")
        }
        let engine = try PDFKitEngine(data: base())
        XCTAssertTrue(engine.insertGap(atPage: 0, displayY: 318, height: 120, style: .lined))
        let gappedDocument = PDFDocument(data: engine.serialized()!)!
        let gapped = gappedDocument.page(at: 0)!
        let sel = gapped.selection(for: gapped.inkfoldMapper.toPDF(CGRect(x: 60, y: 200, width: 300, height: 16)))
        let picked: [String] = (sel?.selectionsByLine() ?? []).map { line in
            let words: String = line.string ?? ""
            return words + " " + String(describing: line.bounds(for: gapped))
        }
        XCTFail("PROBE select \(picked) string=\(gapped.string ?? "")")
        func content(_ p: PDFPage) -> Int {
            var s: CGPDFStreamRef?
            guard let d = p.pageRef?.dictionary, CGPDFDictionaryGetStream(d, "Contents", &s), let s else { return -1 }
            var f = CGPDFDataFormat.raw
            return (CGPDFStreamCopyData(s, &f) as Data?)?.hashValue ?? -2
        }
        let twice = PDFDocument(data: gappedDocument.dataRepresentation()!)!
        let live = content(engine.document.page(at: 0)!), once = content(gapped), again = content(twice.page(at: 0)!)
        XCTFail("PROBE content live=\(live) saved=\(once) twice=\(again)")
        let big = PDFAnnotation(bounds: CGRect(x: 1, y: 1, width: 1, height: 1), forType: .square, withProperties: nil)
        big.setValue(String(repeating: "Ab3/", count: 750_000), forAnnotationKey: PDFAnnotationKey(rawValue: "/InkfoldBig"))
        gapped.addAnnotation(big)
        let start = Date()
        let saved = gappedDocument.dataRepresentation()!
        let readDocument = PDFDocument(data: saved)!
        let read = readDocument.page(at: 0)!.annotations.compactMap { $0.value(forAnnotationKey: PDFAnnotationKey(rawValue: "/InkfoldBig")) as? String }.first
        XCTFail("PROBE big saved=\(saved.count) read=\(read?.count ?? -1) time=\(Date().timeIntervalSince(start)) alone=\(engine.serialized()!.count)")
    }
}
