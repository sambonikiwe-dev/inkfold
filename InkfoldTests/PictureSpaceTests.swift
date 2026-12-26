import InkfoldCore
import PDFKit
import PencilKit
import XCTest
@testable import Inkfold

/// Writing space on a two-column page never splits a picture that runs across
/// both columns, whether it is an image or a chart drawn as lines.
final class PictureSpaceTests: XCTestCase {
    private static let picture = CGRect(x: 60, y: 260, width: 492, height: 120)
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        UserDefaults.standard.removeObject(forKey: "newPageStyle")
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
    }

    /// Two columns of text above and below whatever `drawing` puts in the middle.
    private func openSession(drawing: (UIGraphicsPDFRendererContext) -> Void) throws -> DocumentSession {
        let data = UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: TestPDFs.letter)).pdfData { context in
            context.beginPage()
            let font = UIFont.systemFont(ofSize: 14)
            for top in [100, 420] {
                for row in 0..<6 {
                    let y = CGFloat(top + row * 20)
                    ("Left column line number \(row)" as NSString).draw(at: CGPoint(x: 60, y: y), withAttributes: [.font: font])
                    ("Right column line number \(row)" as NSString).draw(at: CGPoint(x: 340, y: y), withAttributes: [.font: font])
                }
            }
            drawing(context)
        }
        let url = folder.appendingPathComponent("Picture.pdf")
        try data.write(to: url)
        let file = DocumentFile(url: url)
        return try DocumentSession(file: file, data: file.read(), recordID: UUID(), startPage: 0)
    }

    private func drawPhoto(_ context: UIGraphicsPDFRendererContext) {
        let photo = UIGraphicsImageRenderer(size: CGSize(width: 246, height: 60)).image { image in
            UIColor.black.setFill()
            image.fill(CGRect(x: 0, y: 0, width: 246, height: 60))
        }
        photo.draw(in: Self.picture)
    }

    private func drawChart(_ context: UIGraphicsPDFRendererContext) {
        UIColor.black.setFill()
        for index in 0..<12 {
            context.fill(CGRect(x: Self.picture.minX + CGFloat(index) * 41, y: Self.picture.minY, width: 40, height: Self.picture.height - 2))
        }
        context.fill(CGRect(x: Self.picture.minX, y: Self.picture.maxY - 1, width: Self.picture.width, height: 1))
    }

    /// Dark rows of the page 20 points inside the picture's left and right edges.
    private func darkRows(on page: PDFPage) throws -> (left: [Int], right: [Int]) {
        let size = page.inkfoldMapper.displaySize
        let image = try XCTUnwrap(PageThumbnailer.render(page, drawing: PKDrawing(), fitting: size, scale: 1))
        func rows(at x: CGFloat) -> [Int] {
            (0..<Int(size.height)).filter { y in
                (PixelColour(at: CGPoint(x: x, y: CGFloat(y) + 0.5), in: image)?.brightness ?? 1) < 0.3
            }
        }
        let inPicture = (left: rows(at: 80), right: rows(at: 530))
        return (inPicture.left.filter { $0 > 230 && $0 < 640 }, inPicture.right.filter { $0 > 230 && $0 < 640 })
    }

    private func assertWhole(movedBy shift: CGFloat, on page: PDFPage, file: StaticString = #filePath, line: UInt = #line) throws {
        let rows = try darkRows(on: page)
        let top = Int(Self.picture.minY + shift)
        for (side, found) in [("left", rows.left), ("right", rows.right)] {
            let long = found.filter { $0 >= top - 2 && $0 <= top + 122 }
            XCTAssertGreaterThan(long.count, 110, "The \(side) of the picture isn't at \(top): \(found)", file: file, line: line)
        }
    }

    func testTheFinderSeesAnImageAndAChart() throws {
        let photo = try openSession(drawing: drawPhoto)
        let photoPage = try XCTUnwrap(photo.engine.document.page(at: 0))
        let images = PictureFinder.find(on: photoPage).images
        XCTAssertEqual(images.count, 1)
        assertRect(try XCTUnwrap(images.first), Self.picture, tolerance: 1)

        let chart = try openSession(drawing: drawChart)
        let chartPage = try XCTUnwrap(chart.engine.document.page(at: 0))
        let shapes = GapPlanner.pictures(in: PictureFinder.find(on: chartPage).shapes, pageHeight: 792)
        XCTAssertEqual(shapes.count, 1, "Shapes: \(shapes)")
        assertRect(try XCTUnwrap(shapes.first), Self.picture, tolerance: 2)
    }

    func testAFullWidthImageMovesDownWhole() throws {
        let session = try openSession(drawing: drawPhoto)
        session.addSpace(onPage: 0, atDisplayY: 150, displayX: 450)
        XCTAssertNotEqual(session.spacePlacement, .idle)
        try assertWhole(movedBy: 120, on: XCTUnwrap(session.engine.document.page(at: 0)))
    }

    func testAFullWidthChartMovesDownWholeAgainWhenMoreSpaceIsAdded() throws {
        let session = try openSession(drawing: drawChart)
        session.addSpace(onPage: 0, atDisplayY: 150, displayX: 450)
        try assertWhole(movedBy: 120, on: XCTUnwrap(session.engine.document.page(at: 0)))
        session.addMoreSpace()
        try assertWhole(movedBy: 240, on: XCTUnwrap(session.engine.document.page(at: 0)))
    }

    func testAnImageIsStillFoundOnAPageThatAlreadyHasSpace() throws {
        let session = try openSession(drawing: drawPhoto)
        session.addSpace(onPage: 0, atDisplayY: 150, displayX: 450)
        session.finishAddingSpace()
        let page = try XCTUnwrap(session.engine.document.page(at: 0))
        let images = PictureFinder.find(on: page).images
        let joined = GapPlanner.pictures(in: images, pageHeight: Double(page.inkfoldMapper.displaySize.height))
        XCTAssertEqual(joined.count, 1, "Images: \(images)")
        assertRect(try XCTUnwrap(joined.first), Self.picture.offsetBy(dx: 0, dy: 120), tolerance: 1)
    }

    func testATapOnAnImageOpensTheSpaceBelowIt() throws {
        let session = try openSession(drawing: drawPhoto)
        session.addSpace(onPage: 0, atDisplayY: 320, displayX: 450)
        guard case .added(0, let endY, 5) = session.spacePlacement else {
            return XCTFail("No space was added: \(session.spacePlacement)")
        }
        XCTAssertEqual(endY, Self.picture.maxY + 2 + 120, accuracy: 1.5)
        try assertWhole(movedBy: 0, on: XCTUnwrap(session.engine.document.page(at: 0)))
    }
}
