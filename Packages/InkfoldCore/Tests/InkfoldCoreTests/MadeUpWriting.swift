import CoreGraphics
import Foundation
@testable import InkfoldCore

/// Made-up handwriting: a small printed alphabet, ten points from the baseline
/// to the top of an "o", with repeatable unevenness and shake.
struct MadeUpWriting {
    var seed: UInt64 = 1
    var shake = 0.0
    var space = 14.0

    /// The strokes of `text`, starting at `origin` and running along `degrees`.
    func strokes(_ text: String, at origin: CGPoint, degrees: Double = 0) -> [[CGPoint]] {
        var random = seed &* 7919 &+ 17
        func next() -> Double {
            random = random &* 6364136223846793005 &+ 1442695040888963407
            return Double(random >> 33) / Double(UInt32.max >> 1) * 2 - 1
        }
        var result: [[CGPoint]] = []
        var x = 0.0
        for character in text {
            guard let letter = Self.letter(character) else {
                x += space + 6 * next()
                continue
            }
            let scale = 1 + 0.18 * next()
            let drop = 2.5 * next()
            for stroke in letter.strokes {
                var points: [CGPoint] = []
                for point in InkMath.resample(stroke, step: 1) {
                    let across = x + scale * Double(point.x) + shake * next()
                    let down = drop + scale * Double(point.y) + shake * next()
                    points.append(CGPoint(x: across, y: down))
                }
                result.append(Self.place(points, at: origin, degrees: degrees))
            }
            x += scale * letter.width + 2.5 + 1.5 * next()
        }
        return result
    }

    /// `text` in the same alphabet without any unevenness, the way a font holds it.
    static func penWord(_ text: String) -> PenWord {
        var strokes: [[CGPoint]] = []
        var x = 0.0
        for letter in text.compactMap(Self.letter) {
            strokes += letter.strokes.map { stroke in stroke.map { CGPoint(x: x + Double($0.x), y: -Double($0.y)) } }
            x += letter.width + 2.5
        }
        return PenWord(strokes: strokes, width: x)
    }

    static func place(_ points: [CGPoint], at origin: CGPoint, degrees: Double) -> [CGPoint] {
        points.map { point in
            let turned = InkMath.turned(point, by: -degrees * .pi / 180)
            return CGPoint(x: origin.x + turned.x, y: origin.y + turned.y)
        }
    }

    static func line(_ points: (Double, Double)...) -> [CGPoint] {
        InkMath.resample(points.map { CGPoint(x: $0.0, y: $0.1) }, step: 1)
    }

    static func arc(_ x: Double, _ y: Double, _ rx: Double, _ ry: Double, _ from: Double, _ to: Double) -> [CGPoint] {
        (0...20).map { step in
            let angle = (from + (to - from) * Double(step) / 20) * .pi / 180
            return CGPoint(x: x + rx * cos(angle), y: y + ry * sin(angle))
        }
    }

    private static func letter(_ character: Character) -> (width: Double, strokes: [[CGPoint]])? {
        let bowl = arc(4, -5, 4, 5, -40, -320)
        let hump = arc(4.5, -6.5, 3.5, 3.5, 180, 360) + line((8, -6), (8, 0))
        switch character {
        case "a": return (10, [bowl + line((8, -10), (8, -2), (9.5, 0))])
        case "e": return (9, [line((1, -5), (8, -5.5)) + arc(4.5, -5, 3.8, 5, -10, -300)])
        case "g": return (10, [bowl + line((8, -10), (8, 5)) + arc(4.5, 5, 3.5, 4, 0, 150)])
        case "h": return (10, [line((1, -19), (1, 0), (1, -7)) + hump])
        case "i": return (4, [line((2, -10), (2, 0)), line((2, -14), (2.3, -13.6))])
        case "l": return (4, [line((2, -19), (2, -1), (3.5, 0))])
        case "n": return (10, [line((1, -10), (1, 0), (1, -7)) + hump])
        case "o": return (9, [arc(4, -5, 4, 5, -90, -450)])
        case "p": return (10, [line((1, -10), (1, 9)), arc(4.5, -5, 3.8, 5, -170, 170)])
        case "s": return (8, [arc(4, -7.5, 3, 2.5, -30, -270) + arc(4, -2.5, 3, 2.5, -90, 150)])
        case "t": return (7, [line((3.5, -18), (3.5, -2), (6, 0)), line((0, -10.5), (7, -10.5))])
        case "u": return (10, [line((1, -10), (1, -4)) + arc(4.5, -3.5, 3.5, 3.5, 180, 0) + line((8, -4), (8, -10), (8, 0))])
        default: return nil
        }
    }
}
