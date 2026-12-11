import Foundation
import CoreGraphics

/// Maps between PDF user space (origin bottom-left, y up, unrotated) and display
/// space (origin top-left, y down, after the page's clockwise /Rotate), one point
/// per PDF unit. Ink on screen lives in display space; annotations in PDF space.
public struct PageSpaceMapper: Equatable {
    public let pageBox: CGRect
    public let rotation: Int
    public let pdfToDisplay: PlaneTransform
    public let displayToPDF: PlaneTransform

    public init(pageBox: CGRect, rotation: Int) {
        let normalized = PageSpaceMapper.normalize(rotation)
        self.pageBox = pageBox
        self.rotation = normalized
        let w = Double(pageBox.width)
        let h = Double(pageBox.height)
        let toOrigin = PlaneTransform.translation(x: -Double(pageBox.minX), y: -Double(pageBox.minY))
        let turn: PlaneTransform
        switch normalized {
        case 90:
            turn = PlaneTransform(a: 0, b: 1, c: 1, d: 0, tx: 0, ty: 0)
        case 180:
            turn = PlaneTransform(a: -1, b: 0, c: 0, d: 1, tx: w, ty: 0)
        case 270:
            turn = PlaneTransform(a: 0, b: -1, c: -1, d: 0, tx: h, ty: w)
        default:
            turn = PlaneTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: h)
        }
        let forward = toOrigin.concatenating(turn)
        pdfToDisplay = forward
        displayToPDF = forward.inverted ?? .identity
    }

    public static func normalize(_ rotation: Int) -> Int {
        let quarter = Int((Double(rotation) / 90).rounded()) * 90
        return ((quarter % 360) + 360) % 360
    }

    public var isSideways: Bool { rotation == 90 || rotation == 270 }

    public var displaySize: CGSize {
        isSideways
            ? CGSize(width: pageBox.height, height: pageBox.width)
            : CGSize(width: pageBox.width, height: pageBox.height)
    }

    public func toDisplay(_ point: CGPoint) -> CGPoint { pdfToDisplay.apply(point) }
    public func toPDF(_ point: CGPoint) -> CGPoint { displayToPDF.apply(point) }
    public func toDisplay(_ rect: CGRect) -> CGRect { pdfToDisplay.apply(rect) }
    public func toPDF(_ rect: CGRect) -> CGRect { displayToPDF.apply(rect) }

    /// Size of a PDF page box whose display size, at this mapper's rotation, is `size`.
    public func pdfSize(forDisplaySize size: CGSize) -> CGSize {
        isSideways ? CGSize(width: size.height, height: size.width) : size
    }
}
