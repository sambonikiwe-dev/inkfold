import InkfoldCore
import PDFKit
import PencilKit

/// Rewrites new handwriting in a pen font. The result is ink in the pen's own
/// colour, so it can be erased, moved, recoloured and saved like any other. Its
/// ink type sets it apart from handwriting, whose width is saved differently.
/// Writing that can't be read with confidence stays as it was.
enum PenFontWriter {
    /// The ink afterwards, the new strokes, the ones they replaced, and the ones
    /// left as they were in the middle of rewritten words.
    struct Outcome {
        let drawing: PKDrawing
        let added: [PKStroke]
        let replaced: [PKStroke]
        let kept: [PKStroke]
        var size: Double?
        var text = ""
        var read: Set<Date> = []
        var isHeld = false
        var isUnclear = false
        var stretch: Double?
        var place: SetWord?
        var height: Double?
        var inkHeight: Double?
    }

    /// What surrounds a single word: the ink before it, the text around it (`after` is
    /// nil while the next word isn't known, `following` its ink), how wide and tall the hand
    /// writes, the word it closes up to, whose `covered` ink is replaced, and its `line`.
    struct WordPlace {
        var following: Set<Date> = []
        var covered: Set<Date> = []
        var printed: PrintedPage?
        let context: Set<Date>
        let before: String
        let after: String?
        var hand = HandWidth()
        var sizes = LetterSizes()
        var previous: SetWord?
        var line: SetWord?
    }

    /// Font letters are finer than handwriting, so their pen is too.
    private static let penShare = 0.8
    static let inkType = PKInk.InkType.monoline

    static func write(
        _ drawing: PKDrawing,
        writtenAt dates: Set<Date>,
        in font: PenFont,
        size lastSize: Double? = nil,
        page: CGRect,
        place: WordPlace? = nil,
        reading read: ([PKStroke], Double, Double) async -> [ReadWord] = HandwritingReader.read
    ) async -> Outcome {
        let nothing = Outcome(drawing: drawing, added: [], replaced: [], kept: [])
        guard let book = PenFontBook.book(for: font) else { return nothing }
        let ink = drawing.strokes
        let around = InkTidy.strokes(in: drawing, near: dates.union(place?.following ?? []))
        let near = around.filter { InkTidy.canRewrite(ink[$0]) }
        let new = Set(near.indices.filter { dates.contains(ink[near[$0]].path.creationDate) })
        guard !new.isEmpty else { return nothing }
        let context = near.filter { place?.context.contains(ink[$0].path.creationDate) == true }
        let following = near.filter { place?.following.contains(ink[$0].path.creationDate) == true }
        let points = near.map { finePoints(of: ink[$0]) }
        let runs = place == nil
            ? WritingRun.find(in: points, new: new, page: page)
            : [WritingRun.word(new, before: Set(near.indices.filter { place?.covered.contains(ink[near[$0]].path.creationDate) == true }), around: around.filter { !InkTidy.canRewrite(ink[$0]) }.map { finePoints(of: ink[$0]) }, along: place?.line?.angle, in: points, page: page, printed: place?.printed)].compactMap { $0 }

        var written: [Int: [PKStroke]] = [:]
        var removed = Set<Int>()
        var kept = Set<Int>()
        var size = lastSize
        var texts: [String] = []
        var seen = Set<Date>()
        var stretch: Double?
        var setAs: SetWord?
        var isUnclear = false
        var height: Double?
        var inkHeight: Double?
        for run in runs {
            let own = run.strokes.map { near[$0] }
            let words = await read((context + own + following).map { ink[$0] }, run.angle, run.letterHeight).filter { word in
                let middle = (word.start + word.end) / 2
                return (context.isEmpty || middle > run.start) && (following.isEmpty || middle < run.end)
            }.map { word in
                word.isClear && book.words(in: word.text) == nil
                    ? ReadWord(text: word.text, start: word.start, end: word.end, isClear: false)
                    : word
            }
            let text = words.map(\.text).joined(separator: " ")
            texts.append(text)
            isUnclear = isUnclear || words.isEmpty || !words.allSatisfy(\.isClear)
            seen.formUnion(own.map { ink[$0].path.creationDate })
            guard place.map({ isPlainText(text, in: $0) && !couldBeMark(text, strokes: own.count) }) ?? isPlainText(text) else { continue }
            if let place {
                let word = self.word(run, reading: words, in: book, place: place, lastSize: lastSize)
                stretch = word.stretch
                setAs = word.place
                guard let paths = word.paths else { continue }
                let indices = run.strokes.map { near[$0] }.sorted()
                let originals = indices.map { ink[$0] }
                size = word.place.size
                height = word.height
                inkHeight = word.inkHeight
                written[indices[0]] = strokes(along: paths, colour: originals[0].ink.color, width: penWidth(of: originals, letterHeight: word.place.size))
                removed.formUnion(indices)
                continue
            }
            for part in run.parts(reading: words) {
                let indices = part.run.strokes.map { near[$0] }.sorted()
                let originals = indices.map { ink[$0] }
                guard let set = book.words(in: part.words.joined(separator: " ")) else { continue }
                let nextSize = part.run.size(after: size)
                guard let paths = part.run.setting(set, xHeight: book.xHeight, size: nextSize) else { continue }
                size = nextSize
                written[indices[0]] = strokes(along: paths, colour: originals[0].ink.color, width: penWidth(of: originals, letterHeight: nextSize))
                removed.formUnion(indices)
                kept.formUnion(own)
            }
        }
        var outcome = nothing
        outcome.text = texts.joined(separator: " ")
        outcome.read = seen
        outcome.stretch = stretch
        outcome.isUnclear = isUnclear
        if let place, place.after == nil, needsNextWord(outcome.text, after: place.before) {
            outcome.isHeld = true
            return outcome
        }
        outcome.place = setAs
        outcome.height = height
        guard !removed.isEmpty else { return outcome }
        let result = ink.indices.flatMap { index in
            written[index] ?? (removed.contains(index) ? [] : [ink[index]])
        }
        return Outcome(
            drawing: PKDrawing(strokes: result),
            added: written.values.flatMap { $0 },
            replaced: removed.map { ink[$0] },
            kept: kept.subtracting(removed).map { ink[$0] },
            size: size,
            text: outcome.text,
            read: seen,
            stretch: stretch,
            place: setAs,
            height: height,
            inkHeight: inkHeight
        )
    }

    /// One word in the font, closed up to the word before it. One that isn't clear, or
    /// is too unlike its ink, keeps its own ink but still closes up.
    private static func word(
        _ run: WritingRun,
        reading words: [ReadWord],
        in book: PenFontBook,
        place: WordPlace,
        lastSize: Double?
    ) -> (paths: [[CGPoint]]?, place: SetWord, height: Double?, inkHeight: Double?, stretch: Double?) {
        let size = place.sizes.size(for: run.letterHeight, isShort: true, line: place.line?.size, last: lastSize)
        let kept = run.kept(size: size, after: place.previous, on: place.line)
        let said = words.map(\.text).joined(separator: " ")
        guard !words.isEmpty, words.allSatisfy(\.isClear), let set = book.words(in: said) else { return (nil, kept, nil, nil, nil) }
        let stretch = run.stretch(to: set, saying: said, xHeight: book.xHeight, letterWidth: book.letterWidth)
        let height = run.fitted(to: set, saying: said, xHeight: book.xHeight)
        let isShort = said.filter(\.isLetter).count < 3
        let nextSize = place.sizes.size(for: height.letterHeight, inked: height.inkHeight, isShort: isShort, line: place.line?.size, last: lastSize)
        guard stretch.map(place.hand.fits) ?? true,
              let found = height.set(PenWord(set, space: 0.8 * book.xHeight), xHeight: book.xHeight, size: nextSize, after: place.previous, on: place.line)
        else { return (nil, kept, nil, nil, stretch) }
        return (found.strokes, found.place, isShort ? nil : height.letterHeight, height.inkHeight, stretch)
    }

    static func finePoints(of stroke: PKStroke) -> [CGPoint] {
        stroke.path.interpolatedPoints(by: .distance(1.5)).map { $0.location.applying(stroke.transform) }
    }

    /// Sums and formulas keep the shape they were written in, because their
    /// layout carries meaning that a line of text would lose.
    static func isPlainText(_ text: String) -> Bool {
        let letters = text.filter(\.isLetter).count
        let marks = text.filter { !$0.isWhitespace }.count
        return letters >= 2 && 2 * letters > marks && !hasFormulaSigns(text)
    }

    private static func hasFormulaSigns(_ text: String) -> Bool {
        text.contains { "=+×÷<>^√∑∫±≈≤≥→←|\\".contains($0) }
    }

    /// Whether a single word is part of ordinary text, going by its line so far.
    private static func isPlainText(_ word: String, in place: WordPlace) -> Bool {
        let line = [place.before, word, place.after ?? ""].joined(separator: " ")
        return !hasFormulaSigns(line) && (isPlainText(word) || isPlainText(line))
    }

    /// A tick, a bullet or a short line can read as a letter or number made in one
    /// stroke, and a cross as an "x" or a "t", so those stay as drawn. "a", "I" and
    /// rounder numbers still change.
    private static func couldBeMark(_ word: String, strokes: Int) -> Bool {
        let parts = word.split(whereSeparator: \.isWhitespace).map { $0.trimmingCharacters(in: CharacterSet(charactersIn: ".,;:!?'\"()")) }
        if parts.contains(where: { ["x", "t", "y", "k", "*"].contains($0.lowercased()) }) { return true }
        let text = word.filter { $0.isLetter || $0.isNumber }
        return strokes == 1 && text.count == 1 && !"aI2345689".contains(text)
    }

    /// Numbers and lone letters could start a sum, so they wait for what follows.
    private static func needsNextWord(_ word: String, after before: String) -> Bool {
        let letters = word.filter(\.isLetter)
        guard letters.count < 2, word.contains(where: { $0.isLetter || $0.isNumber }) else { return false }
        return !(["a", "I"].contains(letters) && !word.contains(where: \.isNumber) && isPlainText(before))
    }

    /// The width to draw with: finer than the writing, within what suits its size.
    private static func penWidth(of originals: [PKStroke], letterHeight: Double) -> Double {
        let widths = originals.map { stroke in
            StrokeGeometry.averageWidth(stroke.path.map { Double($0.size.width) }) * Double(hypot(stroke.transform.a, stroke.transform.b))
        }.sorted()
        return min(max(penShare * PenLineWidth.drawn(atSize: widths[widths.count / 2]), 0.07 * letterHeight), 0.22 * letterHeight)
    }

    static func strokes(along paths: [[CGPoint]], colour: UIColor, width: Double) -> [PKStroke] {
        let start = Date()
        return paths.enumerated().map { index, path in
            let points = PenInk.points(along: path, width: width, seed: UInt64(index)).enumerated().map { step, point in
                let size = PenLineWidth.size(drawing: point.width)
                return PKStrokePoint(
                    location: point.location,
                    timeOffset: TimeInterval(step) * 0.005,
                    size: CGSize(width: size, height: size),
                    opacity: 1,
                    force: 1,
                    azimuth: 0,
                    altitude: .pi / 2
                )
            }
            let date = start.addingTimeInterval(TimeInterval(index) * 0.0001)
            return PKStroke(ink: PKInk(inkType, color: colour), path: PKStrokePath(controlPoints: points, creationDate: date))
        }
    }
}

extension DocumentSession {
    /// Rewrites strokes just written on `page` in the pen font. Any left over are
    /// tidied instead when "Tidy as I write" is on too. One undo takes back both.
    func writeInPenFont(_ font: PenFont, _ dates: Set<Date>, on page: PDFPage) {
        guard let ticket = autoTidy.ticket(for: page) else { return }
        let before = ink.lift(page)
        let structure = structureVersion
        let tidies = tidiesAsYouWrite
        let size = penFontSize
        let area = CGRect(origin: .zero, size: page.inkfoldMapper.displaySize)
        Task.detached(priority: .userInitiated) { [weak self] in
            let written = await PenFontWriter.write(before, writtenAt: dates, in: font, size: size, page: area)
            let left = dates.subtracting(written.replaced.map(\.path.creationDate))
            let tidied = tidies && !left.isEmpty ? InkTidy.tidy(written.drawing, writtenAt: left) : nil
            guard let self else { return }
            await MainActor.run {
                guard !self.autoTidy.isPenDown, self.autoTidy.ticket(for: page) == ticket,
                      self.structureVersion == structure else { return }
                let changed = written.added + (tidied?.changed ?? [])
                guard !changed.isEmpty else { return }
                self.penFontSize = written.size ?? size
                self.autoTidy.settle(changed + written.replaced + written.kept, on: page)
                self.replaceDrawing(on: page, with: tidied?.drawing ?? written.drawing, undoingTo: before)
            }
        }
    }
}
