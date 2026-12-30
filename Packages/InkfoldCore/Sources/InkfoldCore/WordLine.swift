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
    /// can stay. It never goes right, stops at ink in between, and stays if there is ink
    /// on it or print in between. `others` is the ink that isn't part of either word.
    public func pull(on next: SetWord, around others: [[CGPoint]] = [], printed: PrintedPage? = nil) -> CGVector? {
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
                  ink.maxX > shown + Self.tail * size, ink.minX < Double(turned(next.end).x) else { continue }
            guard ink.maxX < from + 0.1 * size else {
                if Self.isUnderline(from: ink.minY, to: ink.maxY, level: level, size: size) { continue }
                return nil
            }
            to = max(to, ink.maxX + 0.4 * size)
        }
        let step = to - from
        if step < 0, printed?.hasPrint(from: shown, to: from, base: level, size: size, angle: angle) == true { return nil }
        return step < -0.02 * size ? CGVector(dx: step * cos(angle), dy: step * sin(angle)) : nil
    }

    /// `WrittenWords` decides which words make a sentence. This only catches a word that
    /// was moved away since.
    static let widestGap = 8.0

    static func isUnderline(from top: Double, to bottom: Double, level: Double, size: Double) -> Bool {
        top > level - 0.3 * size && bottom - top < 0.5 * size
    }

    /// How far ink of the word before may reach past where it ends, before it counts as
    /// something in the way, like the end of an underline.
    static let tail = 0.15

    /// The space to leave where a hand left `gap`.
    static func space(for gap: Double, size: Double) -> Double {
        InkMath.clamp(gap, 0.6 * size, 1.1 * size)
    }
}

/// The letter heights words were written at lately. A single word tells little, so a
/// new line takes what is usual, and every word on a line shares its size.
public struct LetterSizes {
    private var recent: [Double] = []
    private var ratios: [Double] = []

    public init() {}

    /// `inked` is the height a word's own ink shows. It is steady from word to word, but
    /// one hand's tall letters make all of them read high, so what counts is the ratio.
    public mutating func learn(_ height: Double, inked: Double? = nil) {
        recent = recent.suffix(8) + [height]
        ratios = ratios.suffix(8) + (inked.map { [$0 / height] } ?? [])
    }

    /// The size to write a word of this `height` at. `line` is the size of the line it
    /// is on, and `last` the one used before. A clearly larger or smaller word keeps its
    /// own size, unless it is too short to tell.
    public func size(for height: Double, inked: Double? = nil, isShort: Bool, line: Double?, last: Double?) -> Double {
        let middle = InkMath.median(recent.isEmpty ? [last ?? height] : recent + (isShort ? [] : [height]))
        let usual = line ?? last.flatMap { abs(log(middle / $0)) < 0.1 ? $0 : nil } ?? middle
        let own = ownSize(for: height, inked: inked, usual: usual)
        return !isShort && abs(log(own / usual)) > 0.5 ? own : usual
    }

    /// The height measured on a line can be half of what it is, so a word is only taken
    /// as larger or smaller when its own ink says so too.
    private func ownSize(for height: Double, inked: Double?, usual: Double) -> Double {
        guard let inked else { return height }
        let shown = ratios.isEmpty ? inked : inked / InkMath.median(ratios)
        return abs(log(shown / usual)) < abs(log(height / usual)) ? shown : height
    }
}

extension WritingRun {
    private struct Spot {
        let angle: Double
        let start: Double
        let level: Double
        let written: Double
        let room: Double
        let inkStop: Double
        let inkStart: CGPoint
        let inkEnd: CGPoint
        var lineStart: CGPoint?
        var count = 1

        var isPushed: Bool { start > inkStop - written + 0.1 }

        /// The room its ink took where it was written.
        func inkBox(size: Double) -> Box {
            let level = Double(InkMath.turned(inkStart, by: angle).y + InkMath.turned(inkEnd, by: angle).y) / 2
            return Box(start: inkStop - written, end: inkStop, level: level, size: size, angle: angle)
        }

        func box(width: Double, size: Double) -> Box {
            Box(start: start, end: start + width, level: level, size: size, angle: angle)
        }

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
        let wanted = min(InkMath.clamp(spot.written / text, 0.85, 1.15), spot.room / text)
        let stop = spot.start + text * wanted
        let isOverPrint = stop > spot.inkStop + 0.15 * size
            && printed?.hasPrint(from: spot.inkStop, to: stop, base: spot.level, size: size, angle: spot.angle) == true
        let stretch = isOverPrint ? min(wanted, (spot.inkStop - spot.start) / text) : wanted
        guard stretch >= 0.7, !isPushedOver(spot, width: text * stretch, size: size) else { return nil }
        let strokes = word.strokes.map { stroke in
            stroke.map { spot.onPage(Double($0.x) * scale * stretch, -Double($0.y) * scale) }
        }
        return (strokes, spot.word(width: text * stretch, size: size))
    }

    /// Where a word that keeps its own ink goes, so that it closes up as well. It stays
    /// where it was written if the word before would push it over print or ink.
    public func kept(size: Double, after previous: SetWord?, on line: SetWord?) -> SetWord {
        let near = self.spot(size: size, after: previous, on: line)
        let spot = isPushedOver(near, width: near.written, size: size) ? self.spot(size: size, after: nil, on: nil) : near
        return spot.word(width: spot.written, size: size)
    }

    private func spot(size: Double, after previous: SetWord?, on line: SetWord?) -> Spot {
        let inkStart = InkMath.turned(CGPoint(x: start, y: base(start)), by: -angle)
        let inkEnd = InkMath.turned(CGPoint(x: end, y: base(end)), by: -angle)
        let own = Spot(angle: angle, start: start, level: (base(start) + base(end)) / 2, written: end - start, room: limit - start, inkStop: end, inkStart: inkStart, inkEnd: inkEnd)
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
        let written = Double(last.x - first.x)
        let level = expected + InkMath.clamp(0.35 * off, -0.2 * size, 0.2 * size)
        var place = begins
        if let previous {
            let shown = Double(turned(previous.end).x)
            let between = begins - Double(turned(previous.inkEnd).x)
            let gap = between >= 0 ? between : begins - shown
            if gap < SetWord.widestGap * size {
                place = shown + SetWord.space(for: gap, size: size)
                let inTheWay = obstacles.filter { $0.start < start && isBeside($0) }
                    .map { begins - (start - $0.end) }.filter { $0 > shown + SetWord.tail * size }.max()
                place = max(place, min(inTheWay.map { $0 + 0.4 * size } ?? place, begins))
                let isMarked = obstacles.contains { $0.stroke == Self.markIndex && isBeside($0) && $0.end > start && $0.start < end }
                if place < begins, isMarked || printed?.hasPrint(from: shown, to: begins, base: level, size: size, angle: shared) == true {
                    place = begins
                }
            }
        }
        let spot = Spot(
            angle: shared,
            start: place,
            level: level,
            written: written,
            room: limit - start + begins - place,
            inkStop: begins + written,
            inkStart: inkStart,
            inkEnd: inkEnd,
            lineStart: isAfter ? line.lineStart : inkStart,
            count: line.count + 1
        )
        return spot.isPushed || !covers(spot.box(width: written, size: size), butNot: spot.inkBox(size: size)) ? spot : own
    }

    /// Whether ink can stop this word on its way back. An underline of the word before
    /// it counts, but not a line drawn under them both.
    private func isBeside(_ other: Extent) -> Bool {
        guard let top = extents.map(\.top).min(), let bottom = extents.map(\.bottom).max(), other.bottom > top else { return false }
        if SetWord.isUnderline(from: other.top, to: other.bottom, level: base(start), size: letterHeight) {
            return other.end < start && other.top < base(start) + 0.5 * letterHeight
        }
        return other.top < bottom
    }

    private struct Box {
        let start: Double
        let end: Double
        let level: Double
        let size: Double
        let angle: Double
    }

    /// Whether a word would cover print or ink that it wasn't written over.
    private func covers(_ new: Box, butNot was: Box) -> Bool {
        let hasPrint = { (box: Box) in
            printed?.hasPrint(from: box.start, to: box.end, base: box.level, size: box.size, angle: box.angle) == true
        }
        if hasPrint(new), !hasPrint(was) { return true }
        return obstacles.contains { isUnder(new, $0) && !isUnder(was, $0) }
    }

    /// Whether the word before pushes this one right, over print or ink. What stands at
    /// its end counts too, even if the word already touched it.
    private func isPushedOver(_ spot: Spot, width: Double, size: Double) -> Bool {
        guard spot.isPushed else { return false }
        let new = spot.box(width: width, size: size)
        let was = spot.inkBox(size: size)
        return covers(new, butNot: was)
            || printed?.hasPrint(from: was.end, to: new.end, base: new.level, size: size, angle: new.angle) == true
            || obstacles.contains { $0.start > end - 0.2 * size && isUnder(new, $0) }
    }

    private func isUnder(_ box: Box, _ other: Extent) -> Bool {
        let corners = [CGPoint(x: other.start, y: other.top), CGPoint(x: other.end, y: other.bottom)]
            .map { InkMath.turned(InkMath.turned($0, by: -angle), by: box.angle) }
        return Double(corners[1].x) > box.start + 0.1 * box.size && Double(corners[0].x) < box.end - 0.1 * box.size
            && Double(corners[1].y) > box.level - 0.9 * box.size && Double(corners[0].y) < box.level - 0.1 * box.size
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
