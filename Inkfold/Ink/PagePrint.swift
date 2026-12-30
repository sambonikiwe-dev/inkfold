import InkfoldCore
import PDFKit
import PencilKit
import UIKit

/// Pictures a page without its handwriting, so words don't slide over its print. One
/// picture serves until the page or something typed or marked on it changes.
final class PagePrint {
    private var key: Int?
    private var picture: Task<PrintedPage?, Never>?

    /// Call this on the main thread. The drawing happens off it, on a copy of the page.
    func picture(of page: PDFPage) -> Task<PrintedPage?, Never> {
        let key = Self.key(for: page)
        if let picture, key == self.key { return picture }
        let copy = page.copy() as? PDFPage
        let picture = Task.detached(priority: .userInitiated) { copy.flatMap(Self.draw) }
        self.key = key
        self.picture = picture
        return picture
    }

    func forget() {
        key = nil
        picture = nil
    }

    private static func key(for page: PDFPage) -> Int {
        var hasher = Hasher()
        hasher.combine(ObjectIdentifier(page))
        hasher.combine(page.rotation)
        for annotation in page.annotations {
            hasher.combine(annotation.type)
            hasher.combine(annotation.contents)
            for side in [annotation.bounds.minX, annotation.bounds.minY, annotation.bounds.width, annotation.bounds.height] {
                hasher.combine(side)
            }
        }
        return hasher.finalize()
    }

    /// Two pixels to a point, fewer on a very large page.
    static func draw(_ page: PDFPage) -> PrintedPage? {
        let shown = page.inkfoldMapper.displaySize
        guard shown.width > 0, shown.height > 0 else { return nil }
        let scale = min(2, 3000 / max(shown.width, shown.height))
        let fitting = CGSize(width: shown.width * scale, height: shown.height * scale)
        guard let image = PageThumbnailer.render(page, drawing: PKDrawing(), fitting: fitting, scale: 1)?.cgImage else { return nil }
        var pixels = [UInt8](repeating: 255, count: image.width * image.height)
        let isDrawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
            ) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            return true
        }
        return isDrawn ? PrintedPage(pixels: pixels, width: image.width, height: image.height, scale: Double(scale)) : nil
    }
}
