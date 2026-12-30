import CoreGraphics
import Foundation

/// A grey picture of a page without its ink, to tell whether a word would land on
/// something printed there. Pixels run from the top left, `scale` of them to a point.
public struct PrintedPage {
    private let pixels: [UInt8]
    private let width: Int
    private let height: Int
    private let scale: Double

    public init?(pixels: [UInt8], width: Int, height: Int, scale: Double) {
        guard width > 0, height > 0, scale > 0, pixels.count == width * height else { return nil }
        self.pixels = pixels
        self.width = width
        self.height = height
        self.scale = scale
    }

    private static let step = 0.5
    private static let side = 160

    /// Whether something is printed between two places on a line of writing, given by
    /// how far along they are once the page is turned by `angle`. Letters and upright
    /// lines count. Writing lines, squared paper, tints and a scan's noise don't.
    func hasPrint(from start: Double, to end: Double, base: Double, size: Double, angle: Double) -> Bool {
        guard end - start >= 1, size > 0 else { return false }
        let rows = max(Int(0.85 * size / Self.step), 6)
        let inside = Int((end - start) / Self.step)
        let columns = inside + 2 * Self.side
        let corner = CGPoint(x: start - Double(Self.side) * Self.step, y: base - 0.95 * size)
        let darkness = self.darkness(from: corner, rows: rows, columns: columns, angle: angle)
        let marked = (Self.side..<Self.side + inside).filter { column in
            Self.isMarked(darkness, column: column, rows: rows, columns: columns)
        }
        guard !marked.isEmpty else { return false }
        let squares = Self.squares(in: darkness, rows: rows, columns: columns)
        return marked.contains { !squares.contains($0) }
    }

    /// How much darker each place is than what is usual on its row, from 0 to 255.
    private func darkness(from corner: CGPoint, rows: Int, columns: Int, angle: Double) -> [Int] {
        let along = (x: cos(angle) * Self.step * scale, y: sin(angle) * Self.step * scale)
        let first = InkMath.turned(corner, by: -angle)
        var result = [Int](repeating: 0, count: rows * columns)
        var counts = [Int](repeating: 0, count: 256)
        for row in 0..<rows {
            let left = (x: Double(first.x) * scale - Double(row) * along.y, y: Double(first.y) * scale + Double(row) * along.x)
            for shade in 0..<256 { counts[shade] = 0 }
            for column in 0..<columns {
                let x = Int((left.x + Double(column) * along.x).rounded(.down))
                let y = Int((left.y + Double(column) * along.y).rounded(.down))
                let isOnPage = x >= 0 && y >= 0 && x < width && y < height
                let shade = isOnPage ? Int(pixels[y * width + x]) : 255
                result[row * columns + column] = shade
                counts[shade] += 1
            }
            var usual = 0
            var passed = counts[0]
            while passed <= columns / 2 {
                usual += 1
                passed += counts[usual]
            }
            for index in row * columns..<(row + 1) * columns {
                result[index] = usual - result[index]
            }
        }
        return result
    }

    /// Whether an upright slice shows a line all the way down or a part of a letter. A line
    /// at a slight slope runs through the slices beside it too, and a faint one is still
    /// darker than the page two points away on both sides.
    private static func isMarked(_ darkness: [Int], column: Int, rows: Int, columns: Int) -> Bool {
        var longest = 0
        var run = 0
        var sum = 0
        var faint = 0
        for row in 0..<rows {
            let index = row * columns + column
            let own = darkness[index]
            run = own > 56 || darkness[index - 1] > 56 || darkness[index + 1] > 56 ? run + 1 : 0
            longest = max(longest, run)
            sum += 2 * own - darkness[index - 4] - darkness[index + 4]
            faint += own > 10 ? 1 : 0
        }
        return longest >= max(5, rows * 3 / 10) || sum > 40 * rows && faint * 100 > rows * 85
    }

    /// The slices on the upright lines of squared paper: four or more in a row, evenly
    /// strong and from 10 to 35 points apart.
    private static func squares(in darkness: [Int], rows: Int, columns: Int) -> Set<Int> {
        var lines = [Int](repeating: 0, count: columns)
        for column in 4..<columns - 4 {
            for index in stride(from: column, to: rows * columns, by: columns) {
                lines[column] += 2 * darkness[index] - darkness[index - 4] - darkness[index + 4]
            }
        }
        let near = lines.indices.map { max(lines[max($0 - 1, 0)], lines[$0], lines[min($0 + 1, columns - 1)]) }
        var best = (strength: 0, places: [Int]())
        for doubled in 40...140 {
            for first in 0..<doubled / 2 {
                var places: [Int] = []
                for place in stride(from: 2 * first, to: 2 * columns + doubled, by: doubled).map({ $0 / 2 }) {
                    if place < columns, near[place] > 15 * rows {
                        places.append(place)
                        continue
                    }
                    if places.count >= 4 {
                        let strengths = places.map { near[$0] }.sorted()
                        let strength = strengths.reduce(0, +)
                        if strength > best.strength, strengths[0] * 5 > strengths[strengths.count / 2] * 2 {
                            best = (strength, places)
                        }
                    }
                    places = []
                }
            }
        }
        return Set(best.places.flatMap { $0 - 3...$0 + 3 })
    }
}
