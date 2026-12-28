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
        reading read: ([PKStroke], Double, Double) async -> [ReadWord] = HandwritingReader.read
    ) async -> Outcome {
        let nothing = Outcome(drawing: drawing, added: [], replaced: [], kept: [])
        guard let book = PenFontBook.book(for: font) else { return nothing }
        let ink = drawing.strokes
        let near = InkTidy.strokes(in: drawing, near: dates).filter { InkTidy.canRewrite(ink[$0]) }
        let new = Set(near.indices.filter { dates.contains(ink[near[$0]].path.creationDate) })
        guard !new.isEmpty else { return nothing }
        let runs = WritingRun.find(in: near.map { finePoints(of: ink[$0]) }, new: new, page: page)

        var written: [Int: [PKStroke]] = [:]
        var removed = Set<Int>()
        var kept = Set<Int>()
        var size = lastSize
        for run in runs {
            let words = await read(run.strokes.map { ink[near[$0]] }, run.angle, run.letterHeight).map { word in
                word.isClear && book.words(in: word.text) == nil
                    ? ReadWord(text: word.text, start: word.start, end: word.end, isClear: false)
                    : word
            }
            guard isPlainText(words.map(\.text).joined(separator: " ")) else { continue }
            for part in run.parts(reading: words) {
                let indices = part.run.strokes.map { near[$0] }.sorted()
                let originals = indices.map { ink[$0] }
                let nextSize = part.run.size(after: size)
                guard let set = book.words(in: part.words.joined(separator: " ")),
                      let paths = part.run.setting(set, xHeight: book.xHeight, size: nextSize) else { continue }
                size = nextSize
                written[indices[0]] = strokes(along: paths, colour: originals[0].ink.color, width: penWidth(of: originals, letterHeight: nextSize))
                removed.formUnion(indices)
                kept.formUnion(run.strokes.map { near[$0] })
            }
        }
        guard !removed.isEmpty else { return nothing }
        let result = ink.indices.flatMap { index in
            written[index] ?? (removed.contains(index) ? [] : [ink[index]])
        }
        return Outcome(
            drawing: PKDrawing(strokes: result),
            added: written.values.flatMap { $0 },
            replaced: removed.map { ink[$0] },
            kept: kept.subtracting(removed).map { ink[$0] },
            size: size
        )
    }

    private static func finePoints(of stroke: PKStroke) -> [CGPoint] {
        stroke.path.interpolatedPoints(by: .distance(1.5)).map { $0.location.applying(stroke.transform) }
    }

    /// Sums and formulas keep the shape they were written in, because their
    /// layout carries meaning that a line of text would lose.
    static func isPlainText(_ text: String) -> Bool {
        let letters = text.filter(\.isLetter).count
        let marks = text.filter { !$0.isWhitespace }.count
        return letters >= 2 && 2 * letters > marks && !text.contains { "=+×÷<>^√∑∫±≈≤≥→←|\\".contains($0) }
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
