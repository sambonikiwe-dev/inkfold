import Foundation
import CoreGraphics

/// Groups strokes into lines of writing at any angle, several at once.
enum LineFinder {
    private static let steps = 45

    static func lines(in pieces: [InkPiece], letterSize size: Double) -> [[WritingLine]] {
        measureLocalSizes(pieces, fallback: size)
        measureAngles(pieces)
        smoothAngles(pieces)
        return blocks(of: pieces).map(lines(inBlock:))
    }

    private static func measureLocalSizes(_ pieces: [InkPiece], fallback: Double) {
        for piece in pieces {
            let size = InkPiece.letterSize(of: nearest(14, to: piece, among: pieces))
            piece.localSize = size > 0 ? size : fallback
        }
    }

    private static func nearest(_ count: Int, to piece: InkPiece, among pieces: [InkPiece]) -> [InkPiece] {
        var found: [(piece: InkPiece, distance: Double)] = []
        for other in pieces {
            let distance = InkMath.distance(other.centre, piece.centre)
            if found.count == count, let last = found.last, distance >= last.distance { continue }
            let place = found.firstIndex { distance < $0.distance } ?? found.count
            found.insert((other, distance), at: place)
            if found.count > count {
                found.removeLast()
            }
        }
        return found.map(\.piece)
    }

    /// Finds the direction the ink around each stroke lines up in: seen along the
    /// writing, the ink falls into a few dense rows. Headings are kept at twice
    /// the angle, so opposite directions agree.
    private static func measureAngles(_ pieces: [InkPiece]) {
        let across = (0..<steps).map { step -> (x: Double, y: Double) in
            let angle = Double(step) * .pi / Double(steps)
            return (-sin(angle), cos(angle))
        }
        for piece in pieces {
            let bin = piece.localSize / 4
            let radius = 5 * piece.localSize
            var near: [(x: Double, y: Double, weight: Double)] = []
            for other in pieces where InkMath.distance(other.centre, piece.centre) <= radius + other.reach {
                for index in stride(from: 0, to: other.samples.count, by: 2) {
                    let point = other.samples[index]
                    let x = Double(point.x - piece.centre.x)
                    let y = Double(point.y - piece.centre.y)
                    let squared = x * x + y * y
                    if squared < radius * radius {
                        near.append((x, y, exp(-2 * squared / (radius * radius))))
                    }
                }
            }
            let half = Int(radius / bin) + 2
            var scores = [Double](repeating: 0, count: steps)
            for step in 0..<steps {
                let (nx, ny) = across[step]
                var rows = [Double](repeating: 0, count: 2 * half + 1)
                for sample in near {
                    let place = (sample.x * nx + sample.y * ny) / bin
                    let floor = place.rounded(.down)
                    let share = place - floor
                    let row = Int(floor) + half
                    rows[row] += sample.weight * (1 - share)
                    rows[row + 1] += sample.weight * share
                }
                scores[step] = rows.reduce(0) { $0 + $1 * $1 }
            }
            setHeading(of: piece, from: scores)
        }
    }

    private static func setHeading(of piece: InkPiece, from scores: [Double]) {
        guard let best = scores.max(), best > 0, let peak = scores.firstIndex(of: best) else { return }
        var x = 0.0
        var y = 0.0
        for offset in -3...3 {
            let step = peak + offset
            let weight = max(0, scores[(step + steps) % steps] - 0.8 * best)
            let doubled = 2 * Double(step) * .pi / Double(steps)
            x += weight * cos(doubled)
            y += weight * sin(doubled)
        }
        let length = (x * x + y * y).squareRoot()
        guard length > 0 else { return }
        let certainty = best / InkMath.mean(scores) - 1
        piece.headingX = x / length * certainty
        piece.headingY = y / length * certainty
    }

    /// Lets neighbours outvote a stroke that points the wrong way. After the
    /// first round only strokes that already agree count, so two lines at
    /// different angles don't blend.
    private static func smoothAngles(_ pieces: [InkPiece]) {
        for round in 0..<3 {
            var headings: [(x: Double, y: Double)] = []
            for piece in pieces {
                var x = 0.0
                var y = 0.0
                for other in pieces {
                    let gap = InkMath.distance(piece.centre, other.centre) / (4 * piece.localSize)
                    guard gap <= 2 else { continue }
                    var weight = exp(-gap * gap)
                    if round > 0 {
                        let agreement = max(0, piece.headingX * other.headingX + piece.headingY * other.headingY)
                        let length = other.headingX * other.headingX + other.headingY * other.headingY
                        weight *= length > 0 ? agreement * agreement / length : 0
                    }
                    x += weight * other.headingX
                    y += weight * other.headingY
                }
                let length = (x * x + y * y).squareRoot()
                headings.append(length > 0 ? (x / length, y / length) : (1, 0))
            }
            for (piece, heading) in zip(pieces, headings) {
                piece.headingX = heading.x
                piece.headingY = heading.y
            }
        }
        for piece in pieces {
            piece.angle = atan2(piece.headingY, piece.headingX) / 2
        }
    }

    private static func turn(from a: Double, to b: Double) -> Double {
        abs((a - b).remainder(dividingBy: .pi))
    }

    /// Strokes near each other that share an angle and a letter size.
    private static func blocks(of pieces: [InkPiece]) -> [[InkPiece]] {
        var left = pieces
        var result: [[InkPiece]] = []
        while !left.isEmpty {
            var block = [left.removeFirst()]
            var next = 0
            while next < block.count {
                let piece = block[next]
                next += 1
                var rest: [InkPiece] = []
                for other in left {
                    let small = min(piece.localSize, other.localSize)
                    let large = max(piece.localSize, other.localSize)
                    let limit = 4.5 * small + (piece.reach + other.reach) / 2
                    if large < 1.6 * small, InkMath.distance(piece.centre, other.centre) < limit,
                       turn(from: piece.angle, to: other.angle) < 14 * .pi / 180 {
                        block.append(other)
                    } else {
                        rest.append(other)
                    }
                }
                left = rest
            }
            result.append(block.sorted { $0.index < $1.index })
        }
        return result
    }

    /// The angle a block was written at, pointing the way the pen moved on.
    private static func writingAngle(of block: [InkPiece], size: Double) -> Double {
        let x = block.reduce(0.0) { $0 + cos(2 * $1.angle) }
        let y = block.reduce(0.0) { $0 + sin(2 * $1.angle) }
        let angle = atan2(y, x) / 2
        var advance = 0.0
        for (a, b) in zip(block, block.dropFirst()) where InkMath.distance(a.centre, b.centre) < 4 * size {
            let run = Double(InkMath.turned(b.centre, by: angle).x - InkMath.turned(a.centre, by: angle).x)
            advance += InkMath.clamp(run, -size, size)
        }
        return advance < 0 ? angle + .pi : angle
    }

    private static func lines(inBlock block: [InkPiece]) -> [WritingLine] {
        let size = InkMath.median(block.map(\.localSize))
        let angle = writingAngle(of: block, size: size)
        for piece in block {
            piece.turn(to: angle)
        }
        let large = block.filter { $0.reach > 0.45 * size }
        let small = block.filter { $0.reach <= 0.45 * size }
        var lines = firstLines(through: large, size: size, angle: angle)
        for _ in 0..<4 {
            merge(&lines)
            reassign(large, to: &lines)
        }
        lines = absorbStrays(lines)
        for piece in small {
            let nearest = lines
                .map { line in (line: line, distance: line.pieces.reduce(Double.infinity) { min($0, piece.distance(to: $1, within: 1.6 * size)) }) }
                .min { $0.distance < $1.distance }
            if let nearest, nearest.distance < 1.6 * size {
                nearest.line.pieces.append(piece)
            }
        }
        lines.forEach { $0.updateExtent() }
        return lines
    }

    /// Walks along the writing and hands each stroke to the line it continues.
    private static func firstLines(through pieces: [InkPiece], size: Double, angle: Double) -> [WritingLine] {
        var lines: [WritingLine] = []
        for piece in pieces.sorted(by: { $0.span.minX < $1.span.minX }) {
            let candidates = lines
                .filter { piece.span.minX - $0.maxX <= 5 * size }
                .map { (line: $0, misfit: $0.misfit(piece)) }
                .filter { $0.misfit < 0.45 * size }
            if let best = candidates.min(by: { $0.misfit < $1.misfit }) {
                best.line.add(piece)
            } else {
                lines.append(WritingLine(pieces: [piece], size: size, angle: angle))
            }
        }
        lines.forEach { $0.fit(fromCurrent: false) }
        return lines
    }

    private static func merge(_ lines: inout [WritingLine]) {
        var index = 0
        while index < lines.count {
            let line = lines[index]
            let match = lines.indices.first { other in
                other > index && continues(line, lines[other])
            }
            if let match {
                line.pieces += lines[match].pieces
                lines.remove(at: match)
                line.fit(fromCurrent: false)
                line.fit(fromCurrent: true)
                index = 0
            } else {
                index += 1
            }
        }
    }

    private static func continues(_ a: WritingLine, _ b: WritingLine) -> Bool {
        let start = max(a.minX, b.minX)
        let end = min(a.maxX, b.maxX)
        let x = (start + end) / 2
        return start - end < 5 * a.size && abs(a.middle(at: x) - b.middle(at: x)) < 0.65 * a.size
    }

    private static func reassign(_ pieces: [InkPiece], to lines: inout [WritingLine]) {
        guard !lines.isEmpty else { return }
        var groups = [[InkPiece]](repeating: [], count: lines.count)
        for piece in pieces {
            var best = 0
            var lowest = Double.infinity
            for (index, line) in lines.enumerated() {
                let outside = max(0, max(line.minX - piece.span.minX, piece.span.maxX - line.maxX))
                guard outside < 5 * line.size else { continue }
                let cost = line.misfit(piece) + 0.15 * outside + 0.6 * line.size / Double(line.pieces.count + 1)
                if cost < lowest {
                    lowest = cost
                    best = index
                }
            }
            groups[best].append(piece)
        }
        for (line, group) in zip(lines, groups) {
            line.pieces = group
        }
        lines = lines.filter { !$0.pieces.isEmpty }
        lines.forEach { $0.fit(fromCurrent: true) }
    }

    /// Gives crossbars and other loose parts to the line they touch.
    private static func absorbStrays(_ lines: [WritingLine]) -> [WritingLine] {
        var kept: [WritingLine] = []
        let ordered = lines.sorted { ($0.pieces.count, $1.minX) > ($1.pieces.count, $0.minX) }
        for line in ordered {
            let host = line.pieces.count <= 3 ? kept.first { touches(line, $0) } : nil
            if let host {
                host.pieces += line.pieces
            } else {
                kept.append(line)
            }
        }
        return kept
    }

    private static func touches(_ stray: WritingLine, _ host: WritingLine) -> Bool {
        let size = host.size
        let x = (stray.minX + stray.maxX) / 2
        guard host.pieces.count >= 2 * stray.pieces.count,
              x > host.minX - 1.5 * size, x < host.maxX + 1.5 * size,
              abs(stray.middle(at: x) - host.middle(at: x)) < 1.1 * size else { return false }
        return stray.pieces.contains { part in
            host.pieces.contains { part.distance(to: $0, within: 0.4 * size) < 0.4 * size }
        }
    }
}
