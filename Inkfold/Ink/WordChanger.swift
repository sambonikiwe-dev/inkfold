import InkfoldCore
import PDFKit
import PencilKit

/// Changes handwriting a word at a time, once the pen has moved on or rests, and closes
/// each word up to the one before it. Words go on the page only between strokes, so
/// nothing being written is lost.
final class WordChanger {
    /// An `unclear` word couldn't be read by itself, and is read again when the words
    /// after it are there to help, at most two of them.
    private enum State {
        case writing
        case ready
        case held
        case unclear
        case settled
    }

    /// A word as it was written, and what was made of it. `hidden` are the strokes
    /// that font letters now stand in for.
    private struct Word {
        var ink: [PKStroke]
        let continuesLine: Bool
        var state = State.writing
        var isLast = false
        var letters: Set<Date> = []
        var hidden: Set<Date> = []
        var late: Set<Date> = []
        var text: String?
        var version = 0
        var help = 0
        var place: SetWord?
        var anchor: Anchor?
    }

    /// A stroke of a word and where it was when the word's place was noted. How far it
    /// is from there now shows whether the word was moved or undone since.
    private struct Anchor {
        let stroke: Date
        let origin: CGPoint
    }

    /// What a word turned into, waiting for the pen to lift. `scene` are the strokes that
    /// were on the page when work on it began.
    private struct Change {
        let word: Int
        let version: Int
        let round: Int
        let structure: Int
        let written: PenFontWriter.Outcome?
        let tidied: [PKStroke]
        let previous: SetWord?
        let printed: PrintedPage?
        let scene: Set<Date>
        let help: Int
    }

    weak var session: DocumentSession?
    var rest: TimeInterval = 0.7
    var read: ([PKStroke], Double, Double) async -> [ReadWord] = HandwritingReader.read
    private weak var page: PDFPage?
    private let pagePrint = PagePrint()
    private var places = WrittenWords()
    private var hand = HandWidth()
    private var sizes = LetterSizes()
    private var words: [Word] = []
    private var seen: Set<Date> = []
    private var arriving: Set<Date> = []
    private var isReaderAwake = false
    private var untidied: Set<Date> = []
    private var change: Change?
    private var isWorking = false
    private var round = 0
    private var isPenDown = false
    private var strokesDue = 0
    private var liftedAt = Date.distantPast
    private var touchedSince: Date?
    private var restTimer: DispatchWorkItem?

    func penDown() {
        forgetOverdueStrokes()
        isPenDown = true
        strokesDue += 1
        restTimer?.cancel()
    }

    func penUp() {
        isPenDown = false
        liftedAt = Date()
        waitForRest()
        putDownSoon(after: strokesDue > 0 ? Self.deliveryTime + 0.05 : 0.01)
    }

    func reset() {
        restTimer?.cancel()
        pagePrint.forget()
        page = nil
        places.startOver()
        words = []
        untidied = []
        change = nil
        isWorking = false
        round += 1
    }

    /// Takes strokes the canvas has just handed over. They reach the page's ink a
    /// moment later, so work on them starts after that.
    func strokesAdded(_ strokes: [PKStroke], on page: PDFPage) {
        strokesDue = max(strokesDue - strokes.count, 0)
        arriving = Set(strokes.map(\.path.creationDate))
        if page !== self.page {
            reset()
            self.page = page
        }
        for stroke in strokes where InkTidy.canRewrite(stroke) && seen.insert(stroke.path.creationDate).inserted {
            place(stroke, on: page)
        }
        waitForRest()
        DispatchQueue.main.async { [weak self] in
            self?.arriving = []
            self?.wakeReader(with: strokes)
            self?.work()
            self?.putDownSoon(after: 0.01)
        }
    }

    /// The first reading after the app opens is slow, and so is the first picture of a
    /// page, so both are done while the first word is being written.
    private func wakeReader(with strokes: [PKStroke]) {
        guard let session, session.activePenFont != nil else { return }
        _ = page.map(pagePrint.picture)
        guard !isReaderAwake else { return }
        isReaderAwake = true
        let read = self.read
        Task.detached(priority: .utility) { _ = await read(strokes, 0, 20) }
    }

    private func place(_ stroke: PKStroke, on page: PDFPage) {
        let date = stroke.path.creationDate
        let points = PenFontWriter.finePoints(of: stroke)
        guard !points.isEmpty else { return }
        switch places.add(points) {
        case let .startsWord(continuesLine):
            startWord(with: stroke, continuesLine: continuesLine)
        case .joinsLast:
            let last = words.count - 1
            guard isUntouched(words[last], on: page) else {
                places.startWordWithLastStroke()
                startWord(with: stroke, continuesLine: true)
                return
            }
            add(stroke, to: last)
            words[last].state = .writing
        case let .marks(word):
            guard isUntouched(words[word], on: page) else { return }
            add(stroke, to: word)
            words[word].state = .ready
        }
        untidied.insert(date)
    }

    private func startWord(with stroke: PKStroke, continuesLine: Bool) {
        if let last = words.indices.last, words[last].state == .writing {
            words[last].state = .ready
        }
        if let last = words.indices.last {
            words[last].isLast = false
        }
        words.append(Word(ink: [stroke], continuesLine: continuesLine))
        untidied.insert(stroke.path.creationDate)
    }

    private func add(_ stroke: PKStroke, to word: Int) {
        words[word].ink.append(stroke)
        words[word].late.insert(stroke.path.creationDate)
        words[word].isLast = false
        words[word].version += 1
    }

    /// Whether a word is still on the page the way it was left here, not undone,
    /// moved or erased since.
    private func isUntouched(_ word: Word, on page: PDFPage) -> Bool {
        guard let session else { return false }
        let strokes = session.ink.lift(page).strokes
        if !word.letters.isEmpty {
            return word.letters.isSubset(of: strokes.map(\.path.creationDate))
        }
        let ink = Self.byDate(strokes)
        return word.ink.contains { stroke in
            arriving.contains(stroke.path.creationDate) || Self.isSame(ink[stroke.path.creationDate], stroke)
        }
    }

    private static func byDate(_ strokes: [PKStroke]) -> [Date: PKStroke] {
        Dictionary(strokes.map { ($0.path.creationDate, $0) }, uniquingKeysWith: { $1 })
    }

    private static func isSame(_ a: PKStroke?, _ b: PKStroke) -> Bool {
        guard let a else { return false }
        let before = a.renderBounds
        let after = b.renderBounds
        return a.path.count == b.path.count && a.mask == nil && b.mask == nil && a.ink.color == b.ink.color
            && abs(before.minX - after.minX) + abs(before.minY - after.minY) < 0.1
            && abs(before.maxX - after.maxX) + abs(before.maxY - after.maxY) < 0.1
    }

    private func waitForRest() {
        restTimer?.cancel()
        guard !isPenDown, let last = words.last, last.state != .settled, last.state != .unclear else { return }
        let timer = DispatchWorkItem { [weak self] in self?.penRested() }
        restTimer = timer
        DispatchQueue.main.asyncAfter(deadline: .now() + rest, execute: timer)
    }

    private func penRested() {
        guard let last = words.indices.last, words[last].state != .settled, words[last].state != .unclear else { return }
        words[last].isLast = true
        words[last].state = .ready
        work()
    }

    /// The text of the next word on the line once it has been read, empty when the
    /// line ends here, or nil while that isn't known yet.
    private func textAfter(_ index: Int) -> String? {
        guard index + 1 < words.count else { return words[index].isLast ? "" : nil }
        guard words[index + 1].continuesLine else { return "" }
        return words[index + 1].text ?? (words[index].isLast ? "" : nil)
    }

    private func wordsBefore(_ index: Int) -> [Int] {
        var result: [Int] = []
        var current = index
        while current > 0, words[current].continuesLine {
            current -= 1
            result.insert(current, at: 0)
        }
        return result
    }

    /// The words that help to read an unclear one again, or nil while more are coming or
    /// they were tried before.
    private func helpAfter(_ index: Int) -> [Int]? {
        let finished = Array(words.indices.dropFirst(index + 1).prefix { words[$0].continuesLine && words[$0].state != .writing }.prefix(2))
        let next = index + finished.count + 1
        let isComplete = next < words.count ? !words[next].continuesLine : words.last?.isLast == true
        guard finished.count > words[index].help else { return nil }
        return finished.count == 2 || isComplete ? finished : nil
    }

    /// The words after this one on its line, as far as they were already placed.
    private func wordsAfter(_ index: Int, on page: PDFPage) -> [Int] {
        Array(words.indices.dropFirst(index + 1).prefix { words[$0].continuesLine && words[$0].place != nil && isUntouched(words[$0], on: page) })
    }

    /// Where a finished word is now, or nil if it was never placed or is gone.
    private func place(of index: Int, in live: [Date: PKStroke], on page: PDFPage) -> SetWord? {
        let word = words[index]
        guard let place = word.place, let anchor = word.anchor, let stroke = live[anchor.stroke],
              isUntouched(word, on: page) else { return nil }
        let origin = stroke.renderBounds.origin
        return place.moved(by: CGVector(dx: origin.x - anchor.origin.x, dy: origin.y - anchor.origin.y))
    }

    private func previousPlace(of index: Int, in live: [Date: PKStroke], on page: PDFPage) -> SetWord? {
        guard index > 0, words[index].continuesLine else { return nil }
        return place(of: index - 1, in: live, on: page)
    }

    /// Starts on the next word that is ready, one at a time and away from the main
    /// thread. The word before it helps to read it, but takes time, so it's left out
    /// when words are piling up.
    private func work() {
        guard !isWorking, change == nil, let session, let page else { return }
        guard let index = words.indices.first(where: { index in
            words[index].state == .ready || words[index].state == .held && textAfter(index) != nil
        }) ?? words.indices.first(where: { words[$0].state == .unclear && helpAfter($0) != nil }) else { return }
        let help = words[index].state == .unclear ? helpAfter(index) ?? [] : []
        let drawing = session.ink.lift(page)
        let live = Self.byDate(drawing.strokes)
        if words[index].letters.isEmpty {
            words[index].ink = words[index].ink.filter { Self.isSame(live[$0.path.creationDate], $0) }
        }
        guard !words[index].ink.isEmpty, isUntouched(words[index], on: page) else {
            leave(index)
            return work()
        }
        _ = forgetLostInk(of: index, on: page)

        let earlier = wordsBefore(index)
        let isBehind = words.filter { $0.state == .ready }.count > 2
        let context = earlier.suffix(isBehind ? 0 : 1).filter { isUntouched(words[$0], on: page) }
        let scene = asWritten(drawing, words: context + [index] + help)
        let word = words[index]
        let dates = Set(word.ink.map(\.path.creationDate))
        let previous = previousPlace(of: index, in: live, on: page)
        let following = wordsAfter(index, on: page)
        let place = PenFontWriter.WordPlace(
            following: Set(help.flatMap { words[$0].ink.map(\.path.creationDate) }),
            covered: Set(context.flatMap { words[$0].hidden }),
            context: Set(context.flatMap { words[$0].ink.map(\.path.creationDate) }),
            before: earlier.compactMap { words[$0].text }.joined(separator: " "),
            after: textAfter(index),
            hand: hand,
            sizes: sizes,
            previous: previous,
            line: (Array(earlier.reversed()) + following).lazy.compactMap { self.place(of: $0, in: live, on: page) }.first
        )
        let oldest = Date(timeIntervalSinceNow: -AutoTidy.memory)
        untidied = untidied.filter { $0 > oldest }
        let finished = words.indices.filter { words[$0].state != .writing && words[$0].state != .held }
        let toTidy = session.tidiesAsYouWrite
            ? untidied.intersection(finished.flatMap { words[$0].ink.map(\.path.creationDate) })
            : []
        let font = session.activePenFont
        let size = session.penFontSize
        let area = CGRect(origin: .zero, size: page.inkfoldMapper.displaySize)
        let structure = session.structureVersion
        let round = self.round
        let read = self.read
        let picture = font == nil ? nil : pagePrint.picture(of: page)
        isWorking = true
        Task.detached(priority: .userInitiated) { [weak self] in
            let printed = await picture?.value
            var place = place
            place.printed = printed
            var written: PenFontWriter.Outcome?
            if let font {
                written = await PenFontWriter.write(scene, writtenAt: dates, in: font, size: size, page: area, place: place, reading: read)
            }
            let left = toTidy.subtracting(written?.replaced.map(\.path.creationDate) ?? [])
            let tidied = left.isEmpty || written?.isHeld == true ? [] : InkTidy.tidy(written?.drawing ?? scene, writtenAt: left).changed
            let change = Change(word: index, version: word.version, round: round, structure: structure, written: written, tidied: tidied, previous: previous, printed: printed, scene: Set(live.keys), help: help.count)
            await self?.finished(change)
        }
    }

    /// The page with these words back in their own writing, in the order it was
    /// written, which is what finding lines goes by.
    private func asWritten(_ drawing: PKDrawing, words indices: [Int]) -> PKDrawing {
        var owner: [Date: Int] = [:]
        for index in indices where !words[index].letters.isEmpty {
            for date in words[index].letters.union(words[index].ink.map(\.path.creationDate)) {
                owner[date] = index
            }
        }
        var placed: Set<Int> = []
        return PKDrawing(strokes: drawing.strokes.flatMap { stroke -> [PKStroke] in
            guard let index = owner[stroke.path.creationDate] else { return [stroke] }
            return placed.insert(index).inserted ? words[index].ink : []
        })
    }

    @MainActor
    private func finished(_ change: Change) {
        guard change.round == round else { return }
        isWorking = false
        self.change = change
        putDown()
    }

    private static let deliveryTime: TimeInterval = 0.5

    /// PencilKit takes a moment to hand over a stroke after the pen lifts. One that
    /// takes much longer was a tap that drew nothing.
    private func forgetOverdueStrokes() {
        if !isPenDown, Date().timeIntervalSince(liftedAt) > Self.deliveryTime {
            strokesDue = 0
        }
    }

    /// Whether the page can be changed without disturbing a stroke: every stroke has
    /// been handed over and the pen isn't landing. A touch that draws nothing for a
    /// while is a resting hand.
    private func isBetweenStrokes(on page: PDFPage) -> Bool {
        let isTouched = session?.overlayProvider.overlay(for: page)?.isTouched == true
        touchedSince = isTouched ? touchedSince ?? Date() : nil
        guard !isPenDown else { return false }
        forgetOverdueStrokes()
        return strokesDue == 0 && (touchedSince.map { Date().timeIntervalSince($0) > 0.3 } ?? true)
    }

    private func putDownSoon(after delay: TimeInterval) {
        guard change != nil || isWorking else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in self?.putDown() }
    }

    /// Puts a finished word on the page, unless it was added to or changed since.
    private func putDown() {
        guard let change, let session, let page else { return }
        guard isBetweenStrokes(on: page) else {
            if !isPenDown {
                putDownSoon(after: 0.1)
            }
            return
        }
        self.change = nil
        defer { work() }
        guard change.structure == session.structureVersion else { return reset() }
        let index = change.word
        guard words[index].version == change.version else { return }
        guard isUntouched(words[index], on: page) else { return leave(index) }
        guard !forgetLostInk(of: index, on: page) else { return }
        let drawing = session.ink.lift(page)
        let live = Self.byDate(drawing.strokes)
        guard change.previous == previousPlace(of: index, in: live, on: page) else {
            words[index].state = change.help > 0 ? .unclear : .ready
            return
        }
        guard !isInTheWay(of: change, on: live) else {
            words[index].state = change.help > 0 ? .unclear : .ready
            return
        }
        if change.written?.isHeld == true {
            words[index].state = words[index].isLast ? .ready : .held
            return
        }
        let isUnclear = change.written?.isUnclear == true && words[index].letters.isEmpty
        words[index].state = isUnclear && change.help < 2 ? .unclear : .settled
        words[index].help = change.help
        words[index].text = change.written?.text ?? ""
        if let stretch = change.written?.stretch {
            hand.learn(stretch)
        }
        if let height = change.written?.height {
            sizes.learn(height)
        }
        let hadLetters = !words[index].letters.isEmpty
        let (removed, added) = change.written.map { settle(index, as: $0, over: live) } ?? ([], [])
        var changed = settle(change.tidied, over: live)
        var moved: [Int] = []
        if !(removed.isEmpty && (hadLetters || change.help > 0)) {
            let known = live.filter { !removed.contains($0.key) }.merging(changed) { $1 }.merging(Self.byDate(added)) { $1 }
            let moves = closeUp(index, to: change.written?.place, over: known, on: page, printed: change.printed)
            changed.merge(moves.strokes) { $1 }
            moved = moves.words
        }
        print("TIME \(Date().timeIntervalSince1970) word \(index) help \(change.help) unclear \(isUnclear) removed \(removed.count) added \(added.count) changed \(changed.count) moved \(moved) size \(session.penFontSize ?? -1) place \(change.written?.place.map { "\($0.start.x) \($0.end.x) ink \($0.inkStart.x) \($0.inkEnd.x) size \($0.size)" } ?? "none") previous \(change.previous?.end.x ?? -1) continues \(words.map(\.continuesLine)) places \(words.map { $0.place.map { "\($0.start.x)-\($0.end.x)" } ?? "none" })")
        guard !removed.isEmpty || !changed.isEmpty else { return }
        let place = drawing.strokes.firstIndex { removed.contains($0.path.creationDate) }
        let strokes = drawing.strokes.enumerated().flatMap { number, stroke -> [PKStroke] in
            let date = stroke.path.creationDate
            let own = removed.contains(date) ? [] : [changed[date] ?? stroke]
            return number == place ? added.map { changed[$0.path.creationDate] ?? $0 } + own : own
        }
        let now = Self.byDate(strokes)
        for word in moved {
            places.show(word, as: shownDates(of: words[word]).compactMap { now[$0] }.map(PenFontWriter.finePoints))
        }
        session.replaceDrawing(on: page, with: PKDrawing(strokes: strokes), undoingTo: drawing)
    }

    /// Whether something was drawn where a word would go while it was being worked out.
    /// The words that follow it on its line are always to the right of it.
    private func isInTheWay(of change: Change, on live: [Date: PKStroke]) -> Bool {
        guard let place = change.written?.place else { return false }
        let own = wordsBefore(change.word) + [change.word] + words.indices.dropFirst(change.word + 1).prefix { words[$0].continuesLine }
        let known = change.scene.union(own.flatMap { words[$0].letters.union(words[$0].ink.map(\.path.creationDate)) })
        let ends = [change.previous?.end ?? place.start, place.start, place.end, place.inkStart, place.inkEnd]
        var area = StrokeGeometry.annotationBounds(for: ends, lineWidth: 0, margin: 0)
        area.origin.y -= place.size
        area.size.height += 1.2 * place.size
        return live.contains { !known.contains($0.key) && $0.value.renderBounds.intersects(area) }
    }

    private func shownDates(of word: Word) -> Set<Date> {
        word.letters.union(word.ink.map(\.path.creationDate)).subtracting(word.hidden)
    }

    /// Notes where a word ended up, takes the ink it kept along, and brings the words
    /// already placed after it back beside it. Gives the strokes that moved, by when
    /// they were written, and the words that look different now.
    private func closeUp(_ index: Int, to place: SetWord?, over live: [Date: PKStroke], on page: PDFPage, printed: PrintedPage?) -> (strokes: [Date: PKStroke], words: [Int]) {
        words[index].place = nil
        guard let place else { return ([:], []) }
        let following = wordsAfter(index, on: page).compactMap { word in
            self.place(of: word, in: live, on: page).map { (word: word, place: $0) }
        }
        var strokes = move(index, by: place.shift, over: live, takingLetters: false)
        note(place, for: index, over: live.merging(strokes) { $1 })
        var changed = [index]
        var last = place
        for next in following {
            guard let word = changed.last, next.word == word + 1 else { break }
            let others = ink(around: word, followedBy: following.map(\.word), over: live.merging(strokes) { $1 })
            guard let pull = last.pull(on: next.place, around: others, printed: printed) else { break }
            strokes.merge(move(next.word, by: pull, over: live, takingLetters: true)) { $1 }
            last = next.place.moved(by: pull)
            note(last, for: next.word, over: live.merging(strokes) { $1 })
            changed.append(next.word)
        }
        return (strokes, changed)
    }

    /// The ink the next word mustn't land on: all but the words themselves. What a word
    /// has besides its letters, like an underline, counts, because it may reach further.
    private func ink(around word: Int, followedBy following: [Int], over live: [Date: PKStroke]) -> [[CGPoint]] {
        let line = [word] + following.filter { $0 > word }
        let known = Set(line.flatMap { words[$0].letters.union(words[$0].ink.map(\.path.creationDate)) })
        let besides = shownDates(of: words[word]).subtracting(words[word].letters)
        return live.filter { !known.subtracting(besides).contains($0.key) }.values.map(PenFontWriter.finePoints)
    }

    private func note(_ place: SetWord, for index: Int, over live: [Date: PKStroke]) {
        let anchor = shownDates(of: words[index]).min().flatMap { live[$0] }
        words[index].place = place
        words[index].anchor = anchor.map { Anchor(stroke: $0.path.creationDate, origin: $0.renderBounds.origin) }
    }

    private func move(_ index: Int, by shift: CGVector, over live: [Date: PKStroke], takingLetters: Bool) -> [Date: PKStroke] {
        guard abs(shift.dx) + abs(shift.dy) > 0.01 else { return [:] }
        let moved = { (stroke: PKStroke) -> PKStroke in
            var stroke = stroke
            stroke.transform = stroke.transform.concatenating(CGAffineTransform(translationX: shift.dx, y: shift.dy))
            return stroke
        }
        words[index].ink = words[index].ink.map(moved)
        let dates = takingLetters ? shownDates(of: words[index]) : shownDates(of: words[index]).subtracting(words[index].letters)
        return Dictionary(uniqueKeysWithValues: dates.compactMap { date in live[date].map { (date, moved($0)) } })
    }

    /// Drops a word's strokes that were undone or erased since, and says whether there
    /// were any, because the word then has to be read again.
    private func forgetLostInk(of index: Int, on page: PDFPage) -> Bool {
        guard let session else { return false }
        let live = Set(session.ink.lift(page).strokes.map(\.path.creationDate))
        let shown = Set(words[index].ink.map(\.path.creationDate)).subtracting(words[index].hidden)
        let lost = shown.subtracting(live)
        guard !lost.isEmpty else { return false }
        words[index].ink.removeAll { lost.contains($0.path.creationDate) }
        words[index].late.subtract(lost)
        words[index].state = .ready
        return true
    }

    private func leave(_ index: Int) {
        words[index].state = .settled
        words[index].text = words[index].text ?? ""
    }

    /// Records what became of a word, and gives the strokes to take off the page and
    /// the ones to put there. A word that was added to after it changed is read
    /// again as a whole, and gets its own writing back if that can't be read.
    private func settle(_ index: Int, as written: PenFontWriter.Outcome, over live: [Date: PKStroke]) -> (Set<Date>, [PKStroke]) {
        let word = words[index]
        let replaced = Set(written.replaced.map(\.path.creationDate))
        words[index].late = []
        let isNew: Bool
        if word.letters.isEmpty {
            isNew = !replaced.isEmpty && written.replaced.allSatisfy { Self.isSame(live[$0.path.creationDate], $0) }
        } else if replaced.isEmpty {
            isNew = word.late.isSubset(of: written.read)
        } else {
            isNew = written.text != word.text || !word.late.isDisjoint(with: replaced)
        }
        guard isNew else {
            if !word.letters.isEmpty {
                words[index].text = word.text
                words[index].ink.removeAll { word.late.contains($0.path.creationDate) }
            }
            return ([], [])
        }
        let back = word.ink.filter { word.hidden.contains($0.path.creationDate) && !replaced.contains($0.path.creationDate) }
        words[index].letters = Set(written.added.map(\.path.creationDate))
        words[index].hidden = replaced
        untidied.subtract(replaced)
        session?.penFontSize = written.size ?? session?.penFontSize
        return (word.letters.union(replaced), written.added + back)
    }

    /// Records the tidied strokes that still fit the page, by when they were written.
    private func settle(_ tidied: [PKStroke], over live: [Date: PKStroke]) -> [Date: PKStroke] {
        guard !tidied.isEmpty else { return [:] }
        let known = Self.byDate(words.filter(\.letters.isEmpty).flatMap(\.ink))
        let fitting = Self.byDate(tidied.filter { stroke in
            let date = stroke.path.creationDate
            return untidied.contains(date) && (known[date].map { Self.isSame(live[date], $0) } ?? false)
        })
        untidied.subtract(fitting.keys)
        for word in words.indices where words[word].letters.isEmpty {
            words[word].ink = words[word].ink.map { fitting[$0.path.creationDate] ?? $0 }
        }
        return fitting
    }
}
