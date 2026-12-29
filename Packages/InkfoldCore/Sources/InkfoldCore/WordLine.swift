import CoreGraphics
import Foundation

/// Where a word stands on its line, in the page's space: its ends on the baseline,
/// and where its ink began and ended before it was set in the font. `lineStart` is
/// where the ink of its line began, and `count` how many words that line has so far.
public struct SetWord: Equatable {
    public var start: CGPoint
    public var end: CGPoint
    public let inkStart: CGPoint
    public let inkEnd: CGPoint
    public let angle: Double
    public let size: Double
    let lineStart: CGPoint
    let count: Int

    /// How far the word went from where it was written, along its line.
    public var shift: CGVector {
        let place = { (point: CGPoint) in Double(InkMath.turned(point, by: angle).x) }
        let step = (place(start) + place(end) - place(inkStart) - place(inkEnd)) / 2
        return CGVector(dx: step * cos(angle), dy: step * sin(angle))
    }

    public func moved(by shift: CGVector) -> SetWord {
        var moved = self
        moved.start = CGPoint(x: start.x + shift.dx, y: start.y + shift.dy)
        moved.end = CGPoint(x: end.x + shift.dx, y: end.y + shift.dy)
        return moved
    }

    /// The move that brings the next word on the line back up to this one, or nil if it
    /// can stay. It never goes right, stops at anything drawn in between, and stays if
    /// something is drawn on it. `others` is the ink that isn't part of the line's words.
    public func pull(on next: SetWord, around others: [[CGPoint]] = []) -> CGVector? {
        let turned = { (point: CGPoint) in InkMath.turned(point, by: angle) }
        let from = Double(turned(next.start).x)
        let shown = Double(turned(end).x)
        let written = Double(turned(next.inkStart).x - turned(inkEnd).x)
        let gap = written >= 0 ? written : from - shown
        guard gap < Self.widestGap * size else { return nil }
        var to = shown + Self.space(for: gap, size: size)
        let level = Double(turned(next.start).y)
        for other in others where !other.isEmpty {
            let ink = InkSpan(other.map(turned))
            guard ink.maxY > level - 1.2 * size, ink.minY < level + 0.5 * size,
                  ink.maxX > shown, ink.minX < Double(turned(next.end).x) else { continue }
            guard ink.maxX < from + 0.1 * size else { return nil }
            to = max(to, ink.maxX + 0.4 * size)
        }
        let step = to - from
        return step < -0.02 * size ? CGVector(dx: step * cos(angle), dy: step * sin(angle)) : nil
    }

    /// `WrittenWords` decides which words make a sentence, by the gaps of the hand. This
    /// only catches a word that was moved away since.
    static let widestGap = 8.0

    /// The space to leave where a hand left `gap`.
    static func space(for gap: Double, size: Double) -> Double {
        InkMath.clamp(gap, 0.6 * size, 1.1 * size)
    }
}

/// The letter heights words were written at lately. A single word tells little, so a
/// new line takes what is usual, and every word on a line shares its size.
public struct LetterSizes {
    private var recent: [Double] = []

    public init() {}

    public mutating func learn(_ height: Double) {
        recent = recent.suffix(8) + [height]
    }

    /// The size to write a word of this `height` at. `line` is the size of the line it
    /// is on, and `last` the one used before. A clearly larger or smaller word keeps its
    /// own size, unless it is too short to tell.
    public func size(for height: Double, isShort: Bool, line: Double?, last: Double?) -> Double {
        let middle = InkMath.median(recent.isEmpty ? [last ?? height] : recent + (isShort ? [] : [height]))
        let usual = line ?? last.flatMap { abs(log(middle / $0)) < 0.1 ? $0 : nil } ?? middle
        return !isShort && abs(log(height / usual)) > 0.5 ? height : usual
    }
}

extension WritingRun {
    private struct Spot {
        let angle: Double
        let start: Double
        let level: Double
        let written: Double
        let room: Double
        let inkStart: CGPoint
        let inkEnd: CGPoint
        var lineStart: CGPoint?
        var count = 1

        func word(width: Double, size: Double) -> SetWord {
            SetWord(start: onPage(0), end: onPage(width), inkStart: inkStart, inkEnd: inkEnd, angle: angle, size: size, lineStart: lineStart ?? inkStart, count: count)
        }

        func onPage(_ x: Double, _ y: Double = 0) -> CGPoint {
            InkMath.turned(CGPoint(x: start + x, y: level + y), by: -angle)
        }
    }

    /// This word in the font at `size`, about as wide as it was written, or nil if it
    /// can't be what the ink says. It closes up to `previous`, and shares the angle and
    /// baseline of `line`, another word nearby on the same line.
    public func set(_ word: PenWord, xHeight: Double, size: Double, after previous: SetWord?, on line: SetWord?) -> (strokes: [[CGPoint]], place: SetWord)? {
        let spot = self.spot(size: size, after: previous, on: line)
        let scale = size / xHeight
        let text = word.width * scale
        guard xHeight > 0, text > 0.4 * spot.written, text < 2.2 * spot.written + size else { return nil }
        let stretch = min(InkMath.clamp(spot.written / text, 0.85, 1.15), spot.room / text)
        guard stretch >= 0.7 else { return nil }
        let strokes = word.strokes.map { stroke in
            stroke.map { spot.onPage(Double($0.x) * scale * stretch, -Double($0.y) * scale) }
        }
        return (strokes, spot.word(width: text * stretch, size: size))
    }

    /// Where a word that keeps its own ink goes, so that it closes up as well.
    public func kept(size: Double, after previous: SetWord?, on line: SetWord?) -> SetWord {
        let spot = self.spot(size: size, after: previous, on: line)
        return spot.word(width: spot.written, size: size)
    }

    private func spot(size: Double, after previous: SetWord?, on line: SetWord?) -> Spot {
        let inkStart = InkMath.turned(CGPoint(x: start, y: base(start)), by: -angle)
        let inkEnd = InkMath.turned(CGPoint(x: end, y: base(end)), by: -angle)
        let own = Spot(angle: angle, start: start, level: (base(start) + base(end)) / 2, written: end - start, room: limit - start, inkStart: inkStart, inkEnd: inkEnd)
        guard let line, abs(angle - line.angle) < 0.5 else { return own }

        let shared = slope(from: line, to: inkEnd, size: size)
        let turned = { (point: CGPoint) in InkMath.turned(point, by: shared) }
        let first = turned(inkStart)
        let last = turned(inkEnd)
        let isAfter = turned(line.start).x < first.x
        let expected = Double(turned(isAfter ? line.end : line.start).y)
        let off = Double(first.y + last.y) / 2 - expected
        guard abs(off) < 1.4 * size else { return own }

        let begins = Double(first.x)
        var place = begins
        if let previous {
            let shown = Double(turned(previous.end).x)
            let written = begins - Double(turned(previous.inkEnd).x)
            let gap = written >= 0 ? written : begins - shown
            if gap < SetWord.widestGap * size {
                place = shown + SetWord.space(for: gap, size: size)
                let inTheWay = obstacles.map { begins - (start - $0) }.filter { $0 > shown }.max()
                place = max(place, min(inTheWay.map { $0 + 0.4 * size } ?? place, begins))
            }
        }
        return Spot(
            angle: shared,
            start: place,
            level: expected + InkMath.clamp(0.35 * off, -0.2 * size, 0.2 * size),
            written: Double(last.x - first.x),
            room: limit - start + begins - place,
            inkStart: inkStart,
            inkEnd: inkEnd,
            lineStart: isAfter ? line.lineStart : inkStart,
            count: line.count + 1
        )
    }

    /// The angle to go on at. One word hardly shows the slope of its line, but the way
    /// from the start of the line to here does, more so the longer it is.
    private func slope(from line: SetWord, to point: CGPoint, size: Double) -> Double {
        let way = CGVector(dx: point.x - line.lineStart.x, dy: point.y - line.lineStart.y)
        let ahead = Double(way.dx) * cos(line.angle) + Double(way.dy) * sin(line.angle)
        let across = Double(way.dy) * cos(line.angle) - Double(way.dx) * sin(line.angle)
        let trust = ahead > 0 ? ahead / (ahead + 4 * size) : 0
        let turn = trust * atan2(across, max(ahead, size)) + (1 - trust) * (angle - line.angle)
        return line.angle + (line.count < 2 ? 0.8 : 0.35) * InkMath.clamp(turn, -0.25, 0.25)
    }
}
