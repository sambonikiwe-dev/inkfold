import XCTest
import PDFKit
import PencilKit
import UIKit

/// Small PDFs and strokes built in memory for the app's tests.
enum TestPDFs {
    static let letter = CGSize(width: 612, height: 792)

    static func data(pages: Int, size: CGSize = letter) -> Data {
        UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: size)).pdfData { context in
            for number in 1...pages {
                context.beginPage()
                ("Page \(number)" as NSString).draw(at: CGPoint(x: 72, y: 72), withAttributes: [.font: UIFont.systemFont(ofSize: 24)])
            }
        }
    }

    static func document(pages: Int, size: CGSize = letter) -> PDFDocument {
        PDFDocument(data: data(pages: pages, size: size))!
    }

    static func stroke(from start: CGPoint, to end: CGPoint, width: CGFloat = 3, ink: PKInk.InkType = .pen) -> PKStroke {
        let count = 20
        let points = (0...count).map { step -> PKStrokePoint in
            let t = CGFloat(step) / CGFloat(count)
            let location = CGPoint(x: start.x + (end.x - start.x) * t, y: start.y + (end.y - start.y) * t)
            return PKStrokePoint(
                location: location,
                timeOffset: TimeInterval(step) * 0.01,
                size: CGSize(width: width, height: width),
                opacity: 1,
                force: 1,
                azimuth: 0,
                altitude: .pi / 2
            )
        }
        return PKStroke(ink: PKInk(ink, color: .black), path: PKStrokePath(controlPoints: points, creationDate: Date()))
    }
}

/// Asserts two rectangles match within `tolerance` points on every edge.
func assertRect(_ actual: CGRect, _ expected: CGRect, tolerance: CGFloat, file: StaticString = #filePath, line: UInt = #line) {
    for (a, e, edge) in [(actual.minX, expected.minX, "minX"), (actual.minY, expected.minY, "minY"), (actual.maxX, expected.maxX, "maxX"), (actual.maxY, expected.maxY, "maxY")] {
        if abs(a - e) > tolerance {
            XCTFail("\(edge) is \(a), expected \(e) within \(tolerance). Got \(actual), expected \(expected)", file: file, line: line)
        }
    }
}
