import InkfoldCore
import UIKit

/// The few document operations the screens rely on, so the PDFKit layer could be
/// swapped for a commercial SDK without rewriting the screens.
protocol PDFEngine: AnyObject {
    var pageCount: Int { get }
    func thumbnail(ofPageAt index: Int, size: CGSize) -> UIImage
    func insertBlankPage(style: PaperStyle, at index: Int, sizedLike referenceIndex: Int?) -> Bool
    func splitPage(at index: Int, mode: SplitMode, style: PaperStyle) -> Bool
    func duplicatePage(at index: Int) -> Bool
    func rotatePage(at index: Int, clockwise: Bool) -> Bool
    func deletePage(at index: Int) -> Bool
    func movePage(from source: Int, to destination: Int) -> Bool
    func serialized() -> Data?
}
