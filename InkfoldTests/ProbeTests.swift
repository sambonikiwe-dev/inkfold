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
        let doc = PDFDocument(data: base())!
        let page = doc.page(at: 0)!
        let low = CGRect(x: 0, y: 0, width: 612, height: 392)
        for box in [PDFDisplayBox.mediaBox, .cropBox] {
            let copy = PDFDocument(data: base())!
            copy.page(at: 0)!.setBounds(low, for: box)
            let cut = PDFDocument(data: copy.dataRepresentation()!)!
            let out = draw { $0.drawPDFPage(cut.page(at: 0)!.pageRef!) }
            XCTFail("PROBE box \(box.rawValue) cutPage=\(count(copy.dataRepresentation()!, "Row number 1 of")) drawn=\(count(out, "Row number 1 of")) low=\(count(out, "Row number 19 of"))")
        }
        let tagged = draw { cg in
            CGPDFContextBeginTag(cg, .span, [kCGPDFTagPropertyActualText as String: ""] as CFDictionary)
            cg.drawPDFPage(page.pageRef!)
            CGPDFContextEndTag(cg)
        }
        XCTFail("PROBE actualText \(count(tagged, "Row number 1 of"))")
        let engine = try PDFKitEngine(data: base())
        XCTAssertTrue(engine.insertGap(atPage: 0, displayY: 318, height: 120, style: .lined))
        let gapped = PDFDocument(data: engine.serialized()!)!.page(at: 0)!
        let sel = gapped.selection(for: gapped.inkfoldMapper.toPDF(CGRect(x: 60, y: 200, width: 300, height: 16)))
        XCTFail("PROBE select \(sel?.selectionsByLine().map { "\($0.string ?? "") \($0.bounds(for: gapped))" } ?? []) string=\(gapped.string ?? "")")
        func content(_ p: PDFPage) -> Int {
            var s: CGPDFStreamRef?
            guard let d = p.pageRef?.dictionary, CGPDFDictionaryGetStream(d, "Contents", &s), let s else { return -1 }
            var f = CGPDFDataFormat.raw
            return (CGPDFStreamCopyData(s, &f) as Data?)?.hashValue ?? -2
        }
        XCTFail("PROBE content live=\(content(engine.document.page(at: 0)!)) saved=\(content(gapped)) twice=\(content(PDFDocument(data: gapped.document!.dataRepresentation()!)!.page(at: 0)!))")
        let big = PDFAnnotation(bounds: CGRect(x: 1, y: 1, width: 1, height: 1), forType: .square, withProperties: nil)
        big.setValue(String(repeating: "Ab3/", count: 750_000), forAnnotationKey: PDFAnnotationKey(rawValue: "/InkfoldBig"))
        gapped.addAnnotation(big)
        let start = Date()
        let saved = gapped.document!.dataRepresentation()!
        let read = PDFDocument(data: saved)!.page(at: 0)!.annotations.compactMap { $0.value(forAnnotationKey: PDFAnnotationKey(rawValue: "/InkfoldBig")) as? String }.first
        XCTFail("PROBE big saved=\(saved.count) read=\(read?.count ?? -1) time=\(Date().timeIntervalSince(start)) alone=\(engine.serialized()!.count)")
    }
}
