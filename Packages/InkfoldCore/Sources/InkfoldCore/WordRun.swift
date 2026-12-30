import CoreGraphics
import Foundation

extension WritingRun {
    /// Stands in for the stroke number of ink that isn't writing, like a highlight. A word
    /// under it stays there.
    static let markIndex = -1

    /// The run of one word. A few letters say little about size and angle, so those come
    /// from the lines nearby or `slope`, the angle of its line so far. `before` are strokes
    /// it may cover. `marks`, ink that isn't writing, and `printed` can be in its way.
    public static func word(_ word: Set<Int>, before: Set<Int> = [], around marks: [[CGPoint]] = [], along slope: Double? = nil, in strokes: [[CGPoint]], page: CGRect, printed: PrintedPage? = nil) -> WritingRun? {
        let pieces = strokes.enumerated().compactMap { index, points -> InkPiece? in
            points.isEmpty ? nil : InkPiece(index: index, points: points)
        }
        let size = InkPiece.letterSize(of: pieces)
        guard size > 0 else { return nil }
        let lines = HandwritingTidy.writingLines(among: pieces, takesShortWords: true)
        let drawings = DrawingFinder.drawings(in: pieces, letterSize: size)
        let own = pieces.filter { word.contains($0.index) && (!drawings.contains($0.index) || isLongLetter($0, size: size)) }
        let host = trustedLine(of: own, among: lines, size: size).flatMap { line in
            slope.map { abs(line.angle - $0) < 0.2 } ?? true ? line : nil
        }
        let angle = host?.angle ?? slope ?? nearestAngle(to: own, among: lines, size: size)
        let letters = extents(of: own, at: angle).filter { letter in
            !isRule(letter, beside: extents(of: own.filter { $0.index != letter.stroke }, at: angle), size: size)
        }
        guard let start = letters.map(\.start).min(), let end = letters.map(\.end).max(),
              let top = letters.map(\.top).min(), let bottom = letters.map(\.bottom).max() else { return nil }

        let marks = marks.filter { !$0.isEmpty }.map { InkPiece(index: markIndex, points: $0) }
        let others = extents(of: pieces.filter { !word.contains($0.index) } + marks, at: angle)
        let around = others.filter { !before.contains($0.stroke) }
        let beside = around.filter { $0.bottom > top && $0.top < bottom }
        let next = beside.map(\.start).filter { $0 > end - 0.2 * size }.min() ?? .infinity
        let line = host.flatMap { $0.letterHeight > 0.4 * size && $0.letterHeight < 1.1 * size ? $0 : nil }
        let height = line?.letterHeight ?? 0.7 * size
        let base = { (x: Double) in line.map { $0.straightenedMiddle(at: x) + $0.baseline } ?? bottom }
        let origin = InkMath.turned(CGPoint(x: start, y: bottom), by: -angle)
        return WritingRun(
            angle: angle,
            letterHeight: height,
            extents: letters.sorted { $0.start < $1.start },
            base: base,
            limit: min(next - 0.4 * height, start + room(from: origin, along: angle, in: page)),
            isRough: line == nil,
            obstacles: around,
            printed: printed
        )
    }

    /// This run at the size its letters show once it is known what they say, balanced with
    /// the usual size of the strokes, because some hands write tall letters taller than the
    /// font. A run measured on a whole line keeps the line's size unless it is clearly off.
    public func fitted(to words: [PenWord], saying text: String, xHeight: Double) -> WritingRun {
        guard let ink = inked(words, saying: text, xHeight: xHeight) else { return self }
        let height = min(ink.height, largest(words, saying: text, xHeight: xHeight, tall: ink.height))
        let isSized = !isRough && abs(log(height / letterHeight)) < 0.6
        let isLevel = !isRough && abs(base((start + end) / 2) - ink.baseline) < 0.35 * letterHeight
        return WritingRun(
            angle: angle,
            letterHeight: isSized ? letterHeight : (height * letterHeight).squareRoot(),
            inkHeight: ink.height,
            extents: extents,
            base: isLevel ? base : { _ in ink.baseline },
            limit: limit,
            obstacles: obstacles,
            printed: printed
        )
    }

    /// The letter height at which `words` get about as wide as this ink. One or two
    /// letters tell less about it, so they only bring it down a little.
    private func largest(_ words: [PenWord], saying text: String, xHeight: Double, tall: Double) -> Double {
        let spread = Self.width(of: words, xHeight: xHeight) - Self.edges
        guard spread > 0.05, !text.contains(where: \.isNumber) else { return tall }
        return max(1.15 * (end - start) / spread, Self.showsWidth(text) ? 0 : 0.85 * tall)
    }

    /// How much wider this ink's word would be in the font, as tall as it was written,
    /// on a log scale where 0 is a hand as wide as the font. `letterWidth` is the font's
    /// usual one, in x-heights. Nil for numbers and very short words, which vary too much.
    public func stretch(to words: [PenWord], saying text: String, xHeight: Double, letterWidth: Double) -> Double? {
        guard words.count == 1, Self.showsWidth(text), letterWidth > 0,
              let ink = inked(words, saying: text, xHeight: xHeight) else { return nil }
        let width = Self.width(of: words, xHeight: xHeight) * ink.height
        return log(width / (end - start + Self.edges * ink.height) / letterWidth)
    }

    /// Whether a text is long enough to tell how wide a hand writes.
    private static func showsWidth(_ text: String) -> Bool {
        text.filter(\.isLetter).count > 2 && !text.contains(where: \.isNumber)
    }

    /// The white space a font keeps around a word, in x-heights.
    private static let edges = 0.3

    private static func width(of words: [PenWord], xHeight: Double) -> Double {
        words.reduce(0) { $0 + $1.width } / xHeight
    }

    /// The letter height and baseline of `words` stretched over the ink from top to
    /// bottom.
    private func inked(_ words: [PenWord], saying text: String, xHeight: Double) -> (height: Double, baseline: Double)? {
        let heights = words.flatMap(\.strokes).joined().map { Double($0.y) }
        let level = levelUnderLongF(in: text)
        guard let high = heights.max(), let low = level == nil ? heights.min() : 0, high > low, xHeight > 0,
              let top = extents.map(\.top).min(), let bottom = level ?? extents.map(\.bottom).max(), bottom > top else { return nil }
        let scale = (bottom - top) / (high - low)
        return (scale * xHeight, bottom + low * scale)
    }

    /// Some hands and fonts draw "f" down below the line and others don't, so a word
    /// with one is measured down to where its other letters stand.
    private func levelUnderLongF(in text: String) -> Double? {
        guard text.contains("f"), !text.contains(where: { "gjpqyQ,;".contains($0) }),
              let top = extents.map(\.top).min(), let bottom = extents.map(\.bottom).max() else { return nil }
        return extents.filter { $0.bottom - $0.top < 0.7 * (bottom - top) && $0.bottom > (top + bottom) / 2 }.map(\.bottom).max()
    }

    /// A tall "f" is as long and straight as an underline, but stands up, even in a
    /// slanted hand.
    private static func isLongLetter(_ piece: InkPiece, size: Double) -> Bool {
        piece.bounds.height > 1.1 * piece.bounds.width && piece.bounds.height < 5.5 * size && piece.thickness < 2.6 * size
    }

    private static func extents(of pieces: [InkPiece], at angle: Double) -> [Extent] {
        pieces.map { piece in
            let span = InkSpan(piece.points.map { InkMath.turned($0, by: angle) })
            return Extent(stroke: piece.index, start: span.minX, end: span.maxX, top: span.minY, bottom: span.maxY)
        }
    }

    /// The line holding most of a word, if it is long enough to show its angle. A
    /// shorter one only counts when it isn't steep, and a lone word that leans a little
    /// is taken as level.
    private static func trustedLine(of word: [InkPiece], among lines: [WritingLine], size: Double) -> WritingLine? {
        let shares = lines.map { line in word.filter { piece in line.pieces.contains { $0 === piece } }.count }
        guard let most = shares.max(), most > 0, let index = shares.firstIndex(of: most) else { return nil }
        let line = lines[index]
        if line.width >= 6 * size { return line }
        let isAlone = line.pieces.allSatisfy { piece in word.contains { $0 === piece } }
        let isClear = abs(line.angle) < 0.6 && !(isAlone && abs(line.angle) < 0.2)
        return line.width >= 4 * size && isClear ? line : nil
    }

    private static func nearestAngle(to word: [InkPiece], among lines: [WritingLine], size: Double) -> Double {
        guard let centre = word.first?.centre else { return 0 }
        let distance = { (line: WritingLine) in line.pieces.map { InkMath.distance($0.centre, centre) }.min() ?? .infinity }
        return lines.filter { $0.width >= 6 * size }.min { distance($0) < distance($1) }?.angle ?? 0
    }

    /// Whether a stroke is an underline or a strike rather than part of a letter.
    private static func isRule(_ stroke: Extent, beside letters: [Extent], size: Double) -> Bool {
        guard let top = letters.map(\.top).min(), let bottom = letters.map(\.bottom).max() else { return false }
        let width = stroke.end - stroke.start
        let middle = (stroke.top + stroke.bottom) / 2
        guard stroke.bottom - stroke.top < 0.3 * width, width > 0.8 * size else { return false }
        return width > 2.4 * size || width > 1.5 * size && middle > bottom - 0.25 * (bottom - top) || middle > bottom + 0.05 * (bottom - top)
    }
}
