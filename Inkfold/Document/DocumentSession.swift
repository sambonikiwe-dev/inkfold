import CryptoKit
import InkfoldCore
import PDFKit
import PencilKit
import SwiftUI
import UIKit

enum SaveState: Equatable {
    case saved
    case edited
    case saving
    case conflict
    case failed(String)

    var label: String {
        switch self {
        case .saved: return "Saved"
        case .edited: return "Edited"
        case .saving: return "Saving…"
        case .conflict: return "Changed elsewhere"
        case .failed: return "Not saved"
        }
    }

    /// The label with the place added once the file is saved, if the place is known.
    func line(in place: FileSource?) -> String {
        guard self == .saved, let place else { return label }
        return label + " · " + place.label
    }
}

struct NoteDraft: Identifiable {
    let id = UUID()
    let page: PDFPage
    let point: CGPoint
    let existing: PDFAnnotation?
    var text: String
}

/// Where a file opened as a copy stands: only on this iPad, or saved back somewhere.
enum CopyState: Equatable {
    case original
    case localOnly
    case savedBack(String)
}

/// Where changing the writing space inside a page stands: off, waiting for a tap
/// on a spot or on lines added earlier, showing the lines picked, which can grow
/// or go, or just removed.
enum SpacePlacement: Equatable {
    case idle
    case choosing
    case added(pageIndex: Int, endY: CGFloat, lines: Int)
    case removed(lines: Int)
}

/// The highlight made last, kept so its text can be tagged to a theme for as
/// long as it stays on the page.
struct LastHighlight: Equatable {
    let text: String
    let pageIndex: Int
    let annotations: [PDFAnnotation]
}

struct SearchHit: Identifiable {
    let id = UUID()
    let selection: PDFSelection
    let pageIndex: Int
    let snippet: String
}

/// One open PDF: the document, its live ink, the current tool and autosave.
final class DocumentSession: ObservableObject, Identifiable {
    let id = UUID()
    let recordID: UUID
    let displayName: String
    let engine: PDFKitEngine
    let ink = InkStore()
    let autoTidy = AutoTidy()
    let undoManager = UndoManager()
    let overlayProvider = InkOverlayProvider()
    let thumbnailChanges = ThumbnailChanges()
    let zoom = ReaderZoom()
    weak var pdfView: PDFView?

    @Published private(set) var saveState: SaveState = .saved
    @Published private(set) var pageCount: Int
    @Published private(set) var structureVersion = 0
    @Published var currentPageIndex: Int {
        didSet {
            if currentPageIndex != oldValue {
                autoTidy.cancel()
            }
        }
    }
    @Published var hasTextSelection = false
    @Published var noteDraft: NoteDraft?
    @Published var tool: MarkupTool = .pen {
        didSet {
            if spacePlacement != .idle {
                spacePlacement = .idle
            }
            if tool != oldValue {
                lastHighlight = nil
                tidyMessage = nil
                drawingTip = nil
            }
            applyToolToOverlays()
        }
    }
    @Published var palette: ToolPalette {
        didSet {
            applyToolToOverlays()
            Preferences.palette = palette
        }
    }
    @Published var allowsFingerDrawing: Bool {
        didSet {
            applyToolToOverlays()
            Preferences.allowsFingerDrawing = allowsFingerDrawing
            drawingTip = nil
        }
    }
    @Published var lassoAction: LassoAction = .move {
        didSet {
            tidyMessage = nil
            applyToolToOverlays()
        }
    }
    @Published var tidyMessage: String?
    @Published var tidiesAsYouWrite: Bool {
        didSet {
            autoTidy.cancel()
            Preferences.tidiesAsYouWrite = tidiesAsYouWrite
        }
    }
    @Published var writesInPenFont: Bool {
        didSet {
            autoTidy.cancel()
            Preferences.writesInPenFont = writesInPenFont
        }
    }
    @Published var penFont: PenFont {
        didSet { Preferences.penFont = penFont }
    }
    /// The letter height the pen font last wrote at in this document.
    var penFontSize: Double?
    var activePenFont: PenFont? { writesInPenFont ? penFont : nil }
    var changesWriting: Bool { tidiesAsYouWrite || writesInPenFont }
    /// Whether writing changes word by word, or once the pen pauses.
    @Published var changesWordByWord: Bool {
        didSet {
            autoTidy.cancel()
            Preferences.changesWordByWord = changesWordByWord
        }
    }
    @Published var recolourIndex = 0
    @Published var notice: String?
    @Published var excerptDraft: ExcerptDraft?
    @Published private(set) var templates: [TemplateStore.Template] = TemplateStore.shared.templates()
    @Published private(set) var recognitionStatus: String?
    @Published var doubleTapAction: PencilAction {
        didSet { Preferences.doubleTapAction = doubleTapAction }
    }
    @Published var squeezeAction: PencilAction {
        didSet { Preferences.squeezeAction = squeezeAction }
    }
    @Published var snapsToText: Bool {
        didSet { Preferences.snapsToText = snapsToText }
    }
    @Published var lineMark: TextLineMark {
        didSet { Preferences.lineMark = lineMark }
    }
    @Published private(set) var copyState: CopyState
    @Published private(set) var spacePlacement: SpacePlacement = .idle
    @Published var asksToRemoveWriting = false
    @Published var asksBeforeLosingEdits = false
    private var selectedSpace: AddedSpace?
    private var knownSpaces: [ObjectIdentifier: [AddedSpace]] = [:]
    private let shownText = ShownText()
    @Published private(set) var lastHighlight: LastHighlight?
    @Published private(set) var drawingTip: DrawingTip?
    private var tipSchedule = DrawingTipSchedule(timesShown: Preferences.drawingTipShows)
    private let openedFrom: FileSource?
    private var savedBackTo: FileSource?

    private let file: DocumentFile

    var pathKey: String { file.pathKey }
    let backup: BackupEntry?
    var backgroundTasks = BackgroundTasks.app
    private let backups: BackupStore
    private(set) var isFinished = false
    private var saveWork: DispatchWorkItem?
    private var isWriting = false
    private var needsAnotherSave = false
    private var pendingCompletions: [() -> Void] = []
    private var knownModification: Date?
    private var knownDigest: SHA256.Digest
    private var overwritesNextConflict = false
    private var pencilSwitch = PencilToolSwitch()

    init(file: DocumentFile, data: Data, recordID: UUID, startPage: Int, backups: BackupStore = .shared) throws {
        engine = try PDFKitEngine(data: data)
        self.file = file
        self.recordID = recordID
        displayName = file.displayName
        self.backups = backups
        backup = backups.makeBackup(of: data, displayName: file.displayName)
        knownModification = file.modificationDate()
        knownDigest = SHA256.hash(data: data)
        pageCount = engine.pageCount
        currentPageIndex = min(max(startPage, 0), max(engine.pageCount - 1, 0))
        palette = Preferences.palette
        allowsFingerDrawing = Preferences.allowsFingerDrawing
        doubleTapAction = Preferences.doubleTapAction
        squeezeAction = Preferences.squeezeAction
        snapsToText = Preferences.snapsToText
        lineMark = Preferences.lineMark
        writesInPenFont = Preferences.writesInPenFont
        penFont = Preferences.penFont
        tidiesAsYouWrite = Preferences.tidiesAsYouWrite
        changesWordByWord = Preferences.changesWordByWord
        openedFrom = FileSource.knownPlace(path: file.url.path, appContainerPath: NSHomeDirectory())
        copyState = FileSource.isLocalCopy(path: file.url.path, appContainerPath: NSHomeDirectory()) ? .localOnly : .original
        overlayProvider.session = self
        autoTidy.session = self
        ink.liftAll(in: engine.document)
    }

    func pencilKitTool(for tool: MarkupTool) -> PKTool? {
        switch tool {
        case .pen:
            return PKInkingTool(.pen, color: palette.colour(for: .pen).uiColor, width: Self.penWidth(palette.width(for: .pen)))
        case .highlighter:
            return PKInkingTool(.marker, color: palette.colour(for: .highlighter).uiColor, width: CGFloat(palette.width(for: .highlighter)))
        case .underline:
            return PKInkingTool(.pen, color: palette.colour(for: .underline).uiColor, width: Self.penWidth(palette.width(for: .underline)))
        case .eraser:
            return PKEraserTool(.vector)
        case .lasso:
            return lassoAction == .move ? PKLassoTool() : nil
        case .textMarkup, .note:
            return nil
        }
    }

    /// A pen width in page points, kept within what PencilKit's pen can draw.
    static func penWidth(_ width: Double) -> CGFloat {
        max(CGFloat(width), PKInkingTool.InkType.pen.validWidthRange.lowerBound)
    }

    func configure(_ overlay: PageCanvasView) {
        let mode: OverlayMode
        if spacePlacement == .choosing || !tool.drawsInk {
            mode = .off
        } else if tool == .lasso && lassoAction != .move {
            mode = .lasso
        } else {
            mode = .draw
        }
        overlay.apply(
            tool: pencilKitTool(for: tool),
            drawingPolicy: allowsFingerDrawing ? .anyInput : .pencilOnly,
            mode: mode
        )
        overlay.outline(spacesToShow(on: overlay.page), filled: spacePlacement == .choosing)
    }

    /// The added lines to point out on a page: all of them while you choose a
    /// spot, and then the ones you picked.
    private func spacesToShow(on page: PDFPage) -> [CGRect] {
        switch spacePlacement {
        case .choosing:
            return spaces(on: page).map { shownArea(of: $0, on: page) }
        case .added(let index, _, _):
            guard let selectedSpace, engine.document.page(at: index) === page else { return [] }
            return [shownArea(of: selectedSpace, on: page)]
        case .idle, .removed:
            return []
        }
    }

    private func spaces(on page: PDFPage) -> [AddedSpace] {
        let key = ObjectIdentifier(page)
        if let known = knownSpaces[key] {
            return known
        }
        let found = page.addedSpaces
        knownSpaces[key] = found
        return found
    }

    /// Where added lines show now, even if the page was turned since.
    private func shownArea(of space: AddedSpace, on page: PDFPage) -> CGRect {
        let added = PageSpaceMapper(pageBox: page.bounds(for: .cropBox), rotation: space.rotation)
        return page.inkfoldMapper.toDisplay(added.toPDF(space.area))
    }

    func applyToolToOverlays() {
        overlayProvider.visibleOverlays.forEach(configure)
        pdfView?.isInMarkupMode = tool.drawsInk
        pdfView?.inkfoldScrollView?.panGestureRecognizer.minimumNumberOfTouches = scrollingFingers
        if tool != .textMarkup {
            pdfView?.clearSelection()
        }
    }

    /// How many fingers it takes to scroll. One finger draws when that is on.
    var scrollingFingers: Int { tool.drawsInk && allowsFingerDrawing ? 2 : 1 }

    func handlePencilGesture(isSqueeze: Bool) {
        let chosen = isSqueeze ? squeezeAction : doubleTapAction
        tool = pencilSwitch.tool(after: resolved(chosen, isSqueeze: isSqueeze), current: tool)
    }

    private func resolved(_ action: PencilAction, isSqueeze: Bool) -> PencilAction {
        guard action == .followSystem else { return action }
        if isSqueeze, #available(iOS 17.5, *) {
            switch UIPencilInteraction.preferredSqueezeAction {
            case .switchEraser: return .eraser
            case .switchPrevious: return .previousTool
            default: return .nothing
            }
        }
        switch UIPencilInteraction.preferredTapAction {
        case .ignore: return .nothing
        case .switchPrevious: return .previousTool
        case .switchEraser: return .eraser
        default: return .nothing
        }
    }

    func inkDidChange(on page: PDFPage, drawing: PKDrawing) {
        ink.update(page, drawing: drawing)
        autoTidy.inkChanged(on: page)
        tipSchedule.wrote()
        closeDrawingTip()
        thumbnailChanges.pageChanged(page)
        markEdited()
    }

    /// Shows the tip about drawing with a finger if this is the first PDF.
    func readerAppeared() {
        showDrawingTip(isDue: tipSchedule.pdfOpened(drawsWithFinger: allowsFingerDrawing))
    }

    /// True while finger drags on the page could still bring the tip back.
    var countsFingerDrags: Bool {
        tool == .pen && !allowsFingerDrawing && drawingTip == nil && spacePlacement == .idle && tipSchedule.canRepeat
    }

    func fingerDragged() {
        guard countsFingerDrags else { return }
        showDrawingTip(isDue: tipSchedule.fingerDragged())
    }

    func closeDrawingTip() {
        if drawingTip != nil {
            drawingTip = nil
        }
    }

    /// iPadOS prefers drawing with the Pencil only once one has been paired, so
    /// without that preference the tip leads with the finger.
    private func showDrawingTip(isDue: Bool) {
        Preferences.drawingTipShows = tipSchedule.timesShown
        guard isDue else { return }
        drawingTip = UIPencilInteraction.prefersPencilOnlyDrawing ? .pencilWrites : .fingerDraws
    }

    /// Recolours the strokes inside a lasso loop drawn on `page`, in canvas space.
    func recolourStrokes(on page: PDFPage, inside loop: [CGPoint]) {
        let before = ink.lift(page)
        let result = InkRecolour.recolour(before, inside: loop, colourIndex: recolourIndex)
        guard result.changed > 0 else { return }
        replaceDrawing(on: page, with: result.drawing, undoingTo: before)
    }

    /// Swaps a page's ink as one step that undo takes back exactly.
    func replaceDrawing(on page: PDFPage, with drawing: PKDrawing, undoingTo previous: PKDrawing) {
        _ = ink.lift(page)
        ink.update(page, drawing: drawing)
        overlayProvider.overlay(for: page)?.setDrawing(drawing)
        autoTidy.inkChanged(on: page)
        thumbnailChanges.pageChanged(page)
        undoManager.registerUndo(withTarget: self) { session in
            session.replaceDrawing(on: page, with: previous, undoingTo: drawing)
        }
        markEdited()
    }

    /// Turns a stroke across printed text into a real PDF highlight, underline or
    /// strikethrough. Returns the step that adds it, or nil to keep the stroke as ink.
    func textSnap(for stroke: PKStroke, on page: PDFPage) -> (() -> Void)? {
        let mark: TextLineMark
        switch tool {
        case .highlighter:
            guard snapsToText else { return nil }
            mark = .highlight
        case .underline:
            mark = lineMark
        default:
            return nil
        }
        guard let selection = textLine(markedBy: stroke, on: page, mark: mark) else { return nil }
        let kind: TextMarkupKind
        switch mark {
        case .highlight: kind = .highlight
        case .underline: kind = .underline
        case .strikeOut: kind = .strikeOut
        }
        let colour = mark == .highlight ? palette.colour(for: .highlighter) : palette.colour(for: .underline)
        return { [weak self] in
            guard let self else { return }
            let added = self.engine.addTextMarkup(kind, selection: selection, color: colour.uiColor)
            guard !added.isEmpty else { return }
            self.registerUndo(for: added, wereAdded: true)
            if kind == .highlight {
                self.rememberHighlight(selection, on: page, as: added)
            }
            self.markEdited()
        }
    }

    private func textLine(markedBy stroke: PKStroke, on page: PDFPage, mark: TextLineMark) -> PDFSelection? {
        guard let text = page.string, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        let mapper = page.inkfoldMapper
        let points = stroke.path.map { mapper.toPDF($0.location.applying(stroke.transform)) }
        guard let first = points.first else { return nil }
        let bounds = points.dropFirst().reduce(CGRect(origin: first, size: .zero)) { $0.union(CGRect(origin: $1, size: .zero)) }
        if mark == .highlight, TextSnap.isPassageStroke(bounds), let passage = passage(markedBy: bounds, on: page) {
            return passage
        }
        guard TextSnap.isMarkingStroke(bounds),
              let found = page.selection(for: TextSnap.searchArea(for: bounds, mark: mark)).flatMap(onlyShown) else { return nil }
        let lines = found.selectionsByLine().filter { !($0.string ?? "").trimmingCharacters(in: .whitespaces).isEmpty }
        guard let index = TextSnap.markedLine(in: lines.map { $0.bounds(for: page) }, stroke: bounds, mark: mark) else { return nil }
        return lines[index]
    }

    private func onlyShown(_ selection: PDFSelection) -> PDFSelection? {
        shownText.shown(selection, in: engine.document)
    }

    /// Every printed line beside or under a stroke that runs down the page, as
    /// one selection, so a whole passage can be highlighted in one go.
    private func passage(markedBy stroke: CGRect, on page: PDFPage) -> PDFSelection? {
        let box = page.bounds(for: .cropBox)
        let band = CGRect(x: box.minX, y: stroke.minY - 6, width: box.width, height: stroke.height + 12)
        guard let found = page.selection(for: band).flatMap(onlyShown) else { return nil }
        let lines = found.selectionsByLine().filter { !($0.string ?? "").trimmingCharacters(in: .whitespaces).isEmpty }
        guard let covered = TextSnap.passageLines(in: lines.map { $0.bounds(for: page) }, stroke: stroke) else { return nil }
        let result = PDFSelection(document: engine.document)
        covered.forEach { result.add(lines[$0]) }
        return result
    }

    private func rememberHighlight(_ selection: PDFSelection, on page: PDFPage, as added: [PlacedAnnotation]) {
        let text = (selection.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let index = engine.document.index(for: page)
        guard !text.isEmpty, index != NSNotFound else { return }
        lastHighlight = LastHighlight(text: text, pageIndex: index, annotations: added.map(\.annotation))
    }

    /// Stops offering the last highlight for tagging once its marks leave the page.
    private func forgetHighlight(markedBy removed: [PlacedAnnotation]) {
        guard let marks = lastHighlight?.annotations else { return }
        if removed.contains(where: { item in marks.contains { $0 === item.annotation } }) {
            lastHighlight = nil
        }
    }

    /// Opens the highlight made last for tagging to a theme and subtopic.
    func tagLastHighlight() {
        guard let lastHighlight else { return }
        excerptDraft = draft(text: lastHighlight.text, pageIndex: lastHighlight.pageIndex)
        self.lastHighlight = nil
    }

    func applyTextMarkup(_ kind: TextMarkupKind) {
        guard let pdfView, let selection = pdfView.currentSelection.flatMap(onlyShown), !(selection.string ?? "").isEmpty else { return }
        let colour = kind == .highlight ? palette.colour(for: .highlighter) : palette.colour(for: .pen)
        let added = engine.addTextMarkup(kind, selection: selection, color: colour.uiColor)
        guard !added.isEmpty else { return }
        registerUndo(for: added, wereAdded: true)
        if kind == .highlight, let page = selection.pages.first {
            rememberHighlight(selection, on: page, as: added)
        }
        pdfView.clearSelection()
        hasTextSelection = false
        markEdited()
    }

    /// Highlights the selected text and opens it for tagging as a research excerpt.
    func tagSelection() {
        guard let pdfView, let selection = pdfView.currentSelection.flatMap(onlyShown),
              let text = selection.string?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty,
              let page = selection.pages.first else { return }
        let pageIndex = engine.document.index(for: page)
        applyTextMarkup(.highlight)
        lastHighlight = nil
        excerptDraft = draft(text: text, pageIndex: pageIndex)
    }

    func draft(text: String, pageIndex: Int) -> ExcerptDraft {
        ExcerptDraft(
            excerpt: Excerpt(documentID: recordID, documentName: displayName, pageIndex: max(pageIndex, 0), text: text, constructIDs: []),
            isNew: true
        )
    }

    func beginNote(at viewPoint: CGPoint) {
        guard let pdfView, let page = pdfView.page(for: viewPoint, nearest: true) else { return }
        let point = pdfView.convert(viewPoint, to: page)
        if let existing = page.annotation(at: point), existing.type == "Text" {
            noteDraft = NoteDraft(page: page, point: point, existing: existing, text: existing.contents ?? "")
        } else {
            noteDraft = NoteDraft(page: page, point: point, existing: nil, text: "")
        }
    }

    func saveNote(_ draft: NoteDraft, text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let existing = draft.existing {
            if trimmed.isEmpty {
                deleteNote(draft)
                return
            }
            existing.contents = trimmed
        } else if !trimmed.isEmpty {
            let placed = engine.addNote(text: trimmed, at: draft.point, on: draft.page)
            registerUndo(for: [placed], wereAdded: true)
        }
        markEdited()
    }

    func deleteNote(_ draft: NoteDraft) {
        guard let existing = draft.existing else { return }
        draft.page.removeAnnotation(existing)
        registerUndo(for: [PlacedAnnotation(page: draft.page, annotation: existing)], wereAdded: false)
        markEdited()
    }

    /// Records how to take back annotations just added or removed. Undoing and
    /// redoing both come through here again, so their thumbnails redraw too.
    private func registerUndo(for items: [PlacedAnnotation], wereAdded: Bool) {
        items.forEach { thumbnailChanges.pageChanged($0.page) }
        undoManager.registerUndo(withTarget: self) { session in
            for item in items {
                if wereAdded {
                    item.page.removeAnnotation(item.annotation)
                } else {
                    item.page.addAnnotation(item.annotation)
                }
            }
            if wereAdded {
                session.forgetHighlight(markedBy: items)
            }
            session.registerUndo(for: items, wereAdded: !wereAdded)
            session.markEdited()
        }
    }

    func syncCurrentPage() {
        guard let page = pdfView?.currentPage else { return }
        let index = engine.document.index(for: page)
        if index != NSNotFound, index != currentPageIndex {
            currentPageIndex = index
        }
    }

    func go(toPage index: Int) {
        guard pageCount > 0, let page = engine.document.page(at: min(max(index, 0), pageCount - 1)) else { return }
        pdfView?.go(to: page)
    }

    /// Names what a thumbnail shows, and changes whenever it should be redrawn.
    func thumbnailKey(forPageAt index: Int) -> ThumbnailKey {
        let page = engine.document.page(at: index)
        return ThumbnailKey(
            pageIndex: index,
            structureVersion: structureVersion,
            contentVersion: page.map(thumbnailChanges.version(of:)) ?? 0
        )
    }

    /// A small picture of a page with its handwriting. The slow drawing happens
    /// off the main thread, on a copy of the page, so writing never waits for it.
    @MainActor
    func thumbnail(ofPageAt index: Int, fitting size: CGSize, scale: CGFloat) async -> UIImage? {
        guard let page = engine.document.page(at: index), let copy = page.copy() as? PDFPage else { return nil }
        let drawing = ink.lift(page)
        return await PageThumbnailer.shared.image(of: copy, drawing: drawing, fitting: size, scale: scale)
    }

    func search(_ text: String) -> [SearchHit] {
        let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return [] }
        let matches = engine.document.findString(query, withOptions: [.caseInsensitive, .diacriticInsensitive])
        var places: Set<String> = []
        var shown: [PDFSelection] = []
        for match in matches where shown.count < 300 && onlyShown(match) != nil {
            if places.insert(shownText.place(of: match)).inserted {
                shown.append(match)
            }
        }
        return shown.compactMap { selection in
            guard let page = selection.pages.first else { return nil }
            let context = (selection.copy() as? PDFSelection) ?? selection
            context.extend(atStart: 40)
            context.extend(atEnd: 40)
            let snippet = (context.string ?? query)
                .replacingOccurrences(of: "\n", with: " ")
                .trimmingCharacters(in: .whitespaces)
            return SearchHit(selection: selection, pageIndex: engine.document.index(for: page), snippet: snippet)
        }
    }

    func reveal(_ hit: SearchHit) {
        if tool != .textMarkup {
            tool = .textMarkup
        }
        pdfView?.go(to: hit.selection)
        pdfView?.setCurrentSelection(hit.selection, animate: true)
    }

    /// Adds an invisible text layer to scanned pages so they can be searched and
    /// selected. Pages that already have text are left alone.
    func makeTextSearchable(allPages: Bool) {
        guard recognitionStatus == nil else { return }
        let targets: [Int]
        if allPages {
            targets = engine.pagesWithoutText()
            guard !targets.isEmpty else {
                notice = "Every page already has text you can search and select."
                return
            }
        } else {
            guard let page = engine.document.page(at: currentPageIndex) else { return }
            guard !TextRecognizer.hasTextLayer(page) else {
                notice = "Page \(currentPageIndex + 1) already has text you can search and select."
                return
            }
            targets = [currentPageIndex]
        }
        let pages = targets.compactMap { engine.document.page(at: $0) }
        recognizeText(on: pages, total: pages.count, updated: 0)
    }

    private func recognizeText(on pages: [PDFPage], total: Int, updated: Int) {
        guard let page = pages.first else {
            recognitionStatus = nil
            switch updated {
            case 0: notice = "Inkfold didn't find any printed text to add."
            case 1: notice = "1 page now has text you can search and select."
            default: notice = "\(updated) pages now have text you can search and select."
            }
            return
        }
        let rest = Array(pages.dropFirst())
        recognitionStatus = "Reading text \(total - pages.count + 1) of \(total)…"
        let media = page.bounds(for: .mediaBox)
        guard let image = TextRecognizer.image(of: page) else {
            recognizeText(on: rest, total: total, updated: updated)
            return
        }
        DispatchQueue.global(qos: .userInitiated).async {
            let lines = (try? TextRecognizer.recognize(image, mediaBox: media)) ?? []
            DispatchQueue.main.async {
                var changed = false
                let index = self.engine.document.index(for: page)
                if index != NSNotFound, !lines.isEmpty {
                    self.editPages { engine in
                        changed = engine.addTextLayer(lines, toPageAt: index)
                        return changed
                    }
                }
                self.recognizeText(on: rest, total: total, updated: updated + (changed ? 1 : 0))
            }
        }
    }

    func notesAndHighlights() -> [SummaryItem] {
        inkedCopy().map { AnnotationList.items(in: $0) } ?? []
    }

    /// Writes the Markdown summary to a temporary file ready to share.
    func summaryFile() -> URL? {
        let text = NotesSummary.markdown(title: displayName, items: notesAndHighlights())
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let url = folder.appendingPathComponent(NotesSummary.fileName(for: displayName))
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try text.write(to: url, atomically: true, encoding: .utf8)
            return url
        } catch {
            return nil
        }
    }

    func flattenedData() -> Data? {
        inkedCopy()?.dataRepresentation(options: [PDFDocumentWriteOption.burnInAnnotationsOption: true])
    }

    func saveTemplate(fromPageAt index: Int, name: String) {
        guard let page = engine.document.page(at: index) else { return }
        let saved = ink.withInkWritten { TemplateStore.shared.save(page, name: name) }
        templates = TemplateStore.shared.templates()
        notice = saved == nil ? "Inkfold couldn't save that page as a template." : "Saved page \(index + 1) as the template \"\(saved?.name ?? name)\"."
    }

    func insertTemplate(_ template: TemplateStore.Template, at index: Int) {
        guard let source = TemplateStore.shared.document(for: template) else {
            notice = "Inkfold couldn't open the template \"\(template.name)\"."
            return
        }
        editPages { $0.insertTemplate(source, at: index) }
    }

    func removeTemplate(_ template: TemplateStore.Template) {
        TemplateStore.shared.remove(template)
        templates = TemplateStore.shared.templates()
    }

    func insertPage(style: PaperStyle, at index: Int, sizedLike reference: Int) {
        editPages { $0.insertBlankPage(style: style, at: index, sizedLike: reference) }
    }

    /// Waits for a tap on the spot where five ruled lines should open up, or on
    /// lines added earlier to change them.
    func beginAddingSpace() {
        knownSpaces.removeAll()
        spacePlacement = .choosing
        applyToolToOverlays()
    }

    func finishAddingSpace() {
        spacePlacement = .idle
        applyToolToOverlays()
    }

    func addSpace(atViewPoint viewPoint: CGPoint) {
        guard let pdfView, let page = pdfView.page(for: viewPoint, nearest: true) else { return }
        let index = engine.document.index(for: page)
        guard index != NSNotFound else { return }
        chooseSpace(onPage: index, at: page.inkfoldMapper.toDisplay(pdfView.convert(viewPoint, to: page)))
    }

    /// Picks the added lines at a spot on the page, or adds lines there if there are none.
    func chooseSpace(onPage index: Int, at point: CGPoint) {
        guard let page = engine.document.page(at: index) else { return }
        if let space = spaces(on: page).first(where: { shownArea(of: $0, on: page).contains(point) }) {
            select(space, onPage: index)
        } else {
            addSpace(onPage: index, atDisplayY: point.y, displayX: point.x)
        }
    }

    private func select(_ space: AddedSpace, onPage index: Int) {
        selectedSpace = space
        spacePlacement = .added(pageIndex: index, endY: space.area.maxY, lines: space.lines)
        applyToolToOverlays()
    }

    /// Opens five ruled lines at `displayY` on the page, moved below any printed
    /// line or picture the spot falls in, and pushes what is underneath down. On a page set
    /// in columns, a tap at `displayX` opens the lines in that column only.
    func addSpace(onPage index: Int, atDisplayY displayY: CGFloat, displayX: CGFloat? = nil) {
        guard let page = engine.document.page(at: index) else { return }
        let size = page.inkfoldMapper.displaySize
        let lines = page.printedLines
        let spaces = page.addedSpaces.filter { $0.rotation == page.inkfoldMapper.rotation }
        let column = displayX.flatMap { x in
            GapPlanner.column(atX: Double(x), y: Double(displayY), lines: lines, pageWidth: Double(size.width))
        }.map { GapPlanner.settle($0, near: Double(displayY), among: spaces) }
        let pageHeight = Double(size.height)
        let found = PictureFinder.find(on: page)
        let images = GapPlanner.pictures(in: found.images, pageHeight: pageHeight)
        let pictures = GapPlanner.pictures(in: found.images + found.shapes, pageHeight: pageHeight)
        let printed = lines.filter { line in
            guard let column else { return true }
            return Double(line.maxX) > column.lowerBound && Double(line.minX) < column.upperBound
        }.map { Double($0.minY)...Double($0.maxY) }
        let avoiding = printed + GapPlanner.ranges(ofImages: images, lines: lines, column: column)
            + GapPlanner.ranges(ofSpaces: spaces, column: column, pageWidth: Double(size.width))
        let y = GapPlanner.snap(Double(displayY), pageHeight: pageHeight, avoiding: avoiding)
        let end = column.map { column -> Double in
            let own = GapPlanner.columnEnd(below: y, column: column, lines: lines, pictures: pictures + spaces.map(\.area), pageWidth: Double(size.width), pageHeight: pageHeight)
            return GapPlanner.sharedEnd(own, below: y, among: spaces, pageWidth: Double(size.width))
        }
        insertSpace(onPage: index, atDisplayY: CGFloat(y), column: column, columnEnd: end)
    }

    /// Grows the picked lines by another five, in the same column.
    func addMoreSpace() {
        guard case .added(let index, _, _) = spacePlacement, let space = selectedSpace,
              let page = engine.document.page(at: index) else { return }
        guard space.rotation == page.inkfoldMapper.rotation else {
            notice = "Turn the page back to how it was when you added these lines, then add more."
            return
        }
        let isFull = space.spansPage(width: Double(page.inkfoldMapper.displaySize.width))
        insertSpace(onPage: index, atDisplayY: space.area.maxY, column: isFull ? nil : space.column, columnEnd: isFull ? nil : space.blockEnd)
    }

    private func insertSpace(onPage index: Int, atDisplayY y: CGFloat, column: ClosedRange<Double>?, columnEnd: Double?) {
        let height = CGFloat(GapPlanner.height(forLines: GapPlanner.linesPerStep))
        let style = spaceStyle
        let added = editOnePage(at: index, showing: y) { engine, ink in
            engine.insertGap(atPage: index, displayY: y, height: height, column: column, columnEnd: columnEnd, style: style, ink: ink)
        }
        guard added, let page = engine.document.page(at: index) else {
            finishAddingSpace()
            return
        }
        let middle = column.map { ($0.lowerBound + $0.upperBound) / 2 } ?? Double(page.inkfoldMapper.displaySize.width) / 2
        let spot = CGPoint(x: middle, y: Double(y + height / 2))
        guard let space = spaces(on: page).first(where: { shownArea(of: $0, on: page).contains(spot) }) else {
            finishAddingSpace()
            return
        }
        select(space, onPage: index)
    }

    /// Takes the picked lines out, asking first if anything is written in them.
    func removeSpace() {
        guard case .added(let index, _, _) = spacePlacement, let space = selectedSpace,
              let page = engine.document.page(at: index) else { return }
        if engine.markup(in: space, atPage: index, ink: ink.annotations(for: page)).isEmpty {
            removeSpaceAndWriting()
        } else {
            asksToRemoveWriting = true
        }
    }

    func removeSpaceAndWriting() {
        guard case .added(let index, _, _) = spacePlacement, let space = selectedSpace,
              let page = engine.document.page(at: index) else { return }
        let removed = editOnePage(at: index, showing: shownArea(of: space, on: page).minY) { engine, ink in
            engine.removeSpace(space, atPage: index, ink: ink)
        }
        spacePlacement = removed ? .removed(lines: space.lines) : .idle
        applyToolToOverlays()
    }

    private var spaceStyle: PaperStyle {
        let chosen = UserDefaults.standard.string(forKey: "newPageStyle").flatMap(PaperStyle.init(rawValue:)) ?? .lined
        return chosen == .cornell ? .lined : chosen
    }

    func didSaveBack(to url: URL) {
        let source = FileSource.detect(path: url.path)
        let place = source == .files ? url.deletingLastPathComponent().lastPathComponent : source.label
        savedBackTo = FileSource.knownPlace(path: url.path, appContainerPath: NSHomeDirectory())
        copyState = .savedBack(place.isEmpty ? "Files" : place)
    }

    func splitPage(at index: Int, mode: SplitMode, style: PaperStyle) {
        editPages { $0.splitPage(at: index, mode: mode, style: style) }
    }

    func duplicatePage(at index: Int) {
        editPages { $0.duplicatePage(at: index) }
    }

    func rotatePage(at index: Int, clockwise: Bool) {
        editPages { $0.rotatePage(at: index, clockwise: clockwise) }
    }

    func deletePage(at index: Int) {
        editPages { $0.deletePage(at: index) }
    }

    func movePages(from source: IndexSet, to destination: Int) {
        guard let from = source.first else { return }
        let target = destination > from ? destination - 1 : destination
        editPages { $0.movePage(from: from, to: target) }
    }

    /// Page edits change which page every stroke sits on, so all ink is written into
    /// the PDF first, then lifted off the edited pages before the view shows them.
    private func editPages(_ edit: (PDFKitEngine) -> Bool) {
        let shown = visibleTop()
        ink.settleAll()
        let changed = edit(engine)
        ink.liftAll(in: engine.document)
        undoManager.removeAllActions()
        lastHighlight = nil
        spacePlacement = .idle
        knownSpaces.removeAll()
        shownText.reset()
        pageCount = engine.pageCount
        currentPageIndex = min(currentPageIndex, max(pageCount - 1, 0))
        structureVersion += 1
        overlayProvider.reset()
        reloadPDFView(keepingViewAt: shown)
        if changed {
            markEdited()
        }
    }

    /// Changes one page by building a new one in its place, and makes that
    /// undoable: the old page, its handwriting and its canvas are all kept, so
    /// undoing puts back exactly what was there. Other pages aren't touched.
    private func editOnePage(at index: Int, showing displayY: CGFloat, _ edit: (PDFKitEngine, [PDFAnnotation]) -> Bool) -> Bool {
        guard let before = engine.document.page(at: index), edit(engine, ink.annotations(for: before)),
              let after = engine.document.page(at: index), after !== before else { return false }
        didReplacePage(at: index, showing: displayY)
        registerPageUndo(replacing: after, with: before, showing: displayY)
        return true
    }

    private func registerPageUndo(replacing shown: PDFPage, with other: PDFPage, showing displayY: CGFloat) {
        undoManager.registerUndo(withTarget: self) { session in
            let index = session.engine.document.index(for: shown)
            guard index != NSNotFound, session.engine.replacePage(at: index, with: other) else { return }
            session.didReplacePage(at: index, showing: displayY)
            session.registerPageUndo(replacing: other, with: shown, showing: displayY)
        }
    }

    private func didReplacePage(at index: Int, showing displayY: CGFloat) {
        ink.liftAll(in: engine.document)
        lastHighlight = nil
        spacePlacement = .idle
        asksToRemoveWriting = false
        knownSpaces.removeAll()
        shownText.reset()
        currentPageIndex = index
        structureVersion += 1
        reloadPDFView(keepingViewAt: (index, displayY))
        markEdited()
    }

    /// The page and display y at the top of the reader, to return to after a reload.
    private func visibleTop() -> (page: Int, displayY: CGFloat)? {
        guard let pdfView, let page = pdfView.page(for: CGPoint(x: pdfView.bounds.midX, y: pdfView.bounds.minY + 1), nearest: true) else { return nil }
        let index = engine.document.index(for: page)
        guard index != NSNotFound else { return nil }
        let point = pdfView.convert(CGPoint(x: pdfView.bounds.midX, y: pdfView.bounds.minY + 1), to: page)
        return (index, page.inkfoldMapper.toDisplay(point).y)
    }

    private func reloadPDFView(keepingViewAt anchor: (page: Int, displayY: CGFloat)? = nil) {
        guard let pdfView else { return }
        let sideways = pdfView.inkfoldScrollView?.contentOffset.x ?? 0
        zoom.keepZoom {
            pdfView.document = nil
            pdfView.document = engine.document
        }
        if let anchor, let page = engine.document.page(at: anchor.page) {
            pdfView.layoutDocumentView()
            let mapper = page.inkfoldMapper
            let top = max(anchor.displayY - 60, 0)
            pdfView.go(to: PDFDestination(page: page, at: mapper.toPDF(CGPoint(x: 0, y: top))))
        } else if let page = engine.document.page(at: currentPageIndex) {
            pdfView.go(to: page)
        }
        if !zoom.isFitting, let scrollView = pdfView.inkfoldScrollView {
            scrollView.scroll(by: CGPoint(x: sideways - scrollView.contentOffset.x, y: 0))
        }
        applyToolToOverlays()
    }

    /// The save status for the top bar, naming where the notes are when that's known.
    var saveLine: String {
        if case .savedBack = copyState {
            return saveState.line(in: savedBackTo)
        }
        return saveState.line(in: openedFrom)
    }

    func markEdited() {
        if case .savedBack = copyState {
            copyState = .localOnly
        }
        if case .saving = saveState {
            needsAnotherSave = true
        } else {
            saveState = .edited
        }
        scheduleSave()
    }

    private func scheduleSave(after delay: TimeInterval = 3) {
        saveWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.saveNow() }
        saveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    /// Writes the PDF back to its file. Calls `completion` once nothing is left to save.
    func saveNow(completion: (() -> Void)? = nil) {
        saveWork?.cancel()
        if let completion {
            pendingCompletions.append(completion)
        }
        if isWriting {
            needsAnotherSave = true
            return
        }
        guard saveState != .saved else {
            finishPendingCompletions()
            return
        }
        guard let base = engine.serialized() else {
            saveState = .failed(Self.prepareFailure)
            finishPendingCompletions()
            return
        }
        let pendingInk = ink.pending(in: engine.document)
        isWriting = true
        needsAnotherSave = false
        saveState = .saving
        let file = self.file
        let known = (date: knownModification, digest: knownDigest, overwrite: overwritesNextConflict)
        overwritesNextConflict = false
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { () -> (Date?, Data)? in
                guard let data = InkStore.data(base, adding: pendingInk) else {
                    throw SaveFailure.couldNotPrepare
                }
                if !known.overwrite, Self.changedElsewhere(file, knownDate: known.date, knownDigest: known.digest) {
                    return nil
                }
                try file.write(data)
                return (file.modificationDate(), data)
            }
            DispatchQueue.main.async {
                self.isWriting = false
                switch result {
                case .success(.some((let written, let data))):
                    self.knownModification = written
                    self.knownDigest = SHA256.hash(data: data)
                    self.saveState = self.needsAnotherSave ? .edited : .saved
                case .success(.none):
                    self.saveState = .conflict
                    self.needsAnotherSave = false
                case .failure(let error):
                    self.saveState = .failed(error.localizedDescription)
                    self.needsAnotherSave = false
                }
                if self.needsAnotherSave {
                    self.needsAnotherSave = false
                    self.saveNow()
                } else {
                    self.finishPendingCompletions()
                }
            }
        }
    }

    private static let prepareFailure = "Inkfold couldn't prepare the PDF for saving."

    private enum SaveFailure: LocalizedError {
        case couldNotPrepare

        var errorDescription: String? { DocumentSession.prepareFailure }
    }

    /// True when another app or device saved different content to the file
    /// since Inkfold last read or wrote it.
    private static func changedElsewhere(_ file: DocumentFile, knownDate: Date?, knownDigest: SHA256.Digest) -> Bool {
        guard let knownDate, let current = file.modificationDate(), abs(current.timeIntervalSince(knownDate)) > 0.001 else {
            return false
        }
        guard let onDisk = try? file.read() else { return false }
        return SHA256.hash(data: onDisk) != knownDigest
    }

    func saveMineOverConflict() {
        overwritesNextConflict = true
        saveState = .edited
        saveNow()
    }

    /// Stops saving to the original so the other version stays as it is, after
    /// the user kept their own version as a separate copy.
    func leaveOriginalAlone() {
        saveWork?.cancel()
        needsAnotherSave = false
        saveState = .saved
    }

    func exportData() -> Data? {
        guard let base = engine.serialized() else { return nil }
        return InkStore.data(base, adding: ink.pending(in: engine.document))
    }

    /// A separate copy of the PDF with the ink written in, so reading it never
    /// changes the pages on screen.
    private func inkedCopy() -> PDFDocument? {
        guard let base = engine.serialized() else { return nil }
        return InkStore.copy(of: base, adding: ink.pending(in: engine.document))
    }

    /// Keeps the ink as written when the app stops being active, and saves it once
    /// the app is in the background, with time from iPadOS to finish a large PDF.
    func leaveApp(inBackground: Bool) {
        autoTidy.cancel()
        if inBackground {
            let time = BackgroundTime("Save PDF", from: backgroundTasks)
            saveNow { time.end() }
        }
    }

    /// Saves, then drops the backup of the original unless the save failed. The ink
    /// stays live, so the PDF can stay open if its notes have nowhere to go.
    func close(completion: @escaping () -> Void) {
        autoTidy.stop()
        let time = BackgroundTime("Close PDF", from: backgroundTasks)
        saveNow { [weak self] in
            defer { time.end() }
            guard let self else { return completion() }
            switch self.saveState {
            case .failed, .conflict:
                completion()
                return
            default:
                break
            }
            if let backup = self.backup {
                self.backups.discard(backup)
            }
            completion()
        }
    }

    /// Notes that everything about closing is settled, so it never happens twice.
    func finish() {
        isFinished = true
    }

    /// Carries on after a close that found nowhere to keep the latest changes, and
    /// asks what to do with them.
    func stayOpen() {
        autoTidy.resume()
        asksBeforeLosingEdits = true
    }

    private func finishPendingCompletions() {
        let completions = pendingCompletions
        pendingCompletions.removeAll()
        completions.forEach { $0() }
    }
}

enum Preferences {
    private static let paletteKey = "toolPalette"
    private static let fingerKey = "allowsFingerDrawing"
    private static let doubleTapKey = "pencilDoubleTapAction"
    private static let squeezeKey = "pencilSqueezeAction"
    private static let snapKey = "snapsToText"
    private static let lineMarkKey = "lineMark"
    private static let writesInPenFontKey = "writesInPenFont"
    private static let penFontKey = "penFont"
    private static let autoTidyKey = "tidiesAsYouWrite"
    private static let wordByWordKey = "changesWordByWord"
    private static let drawingTipKey = "drawingTipShows"

    static var palette: ToolPalette {
        get {
            guard let data = UserDefaults.standard.data(forKey: paletteKey),
                  let palette = try? JSONDecoder().decode(ToolPalette.self, from: data) else { return ToolPalette() }
            return palette
        }
        set {
            UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: paletteKey)
        }
    }

    static var allowsFingerDrawing: Bool {
        get { UserDefaults.standard.bool(forKey: fingerKey) }
        set { UserDefaults.standard.set(newValue, forKey: fingerKey) }
    }

    static var drawingTipShows: Int {
        get { UserDefaults.standard.integer(forKey: drawingTipKey) }
        set { UserDefaults.standard.set(newValue, forKey: drawingTipKey) }
    }

    static var doubleTapAction: PencilAction {
        get { UserDefaults.standard.string(forKey: doubleTapKey).flatMap(PencilAction.init(rawValue:)) ?? .followSystem }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: doubleTapKey) }
    }

    static var snapsToText: Bool {
        get { UserDefaults.standard.object(forKey: snapKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: snapKey) }
    }

    static var tidiesAsYouWrite: Bool {
        get { UserDefaults.standard.bool(forKey: autoTidyKey) }
        set { UserDefaults.standard.set(newValue, forKey: autoTidyKey) }
    }

    static var changesWordByWord: Bool {
        get { UserDefaults.standard.bool(forKey: wordByWordKey) }
        set { UserDefaults.standard.set(newValue, forKey: wordByWordKey) }
    }

    static var writesInPenFont: Bool {
        get { UserDefaults.standard.bool(forKey: writesInPenFontKey) }
        set { UserDefaults.standard.set(newValue, forKey: writesInPenFontKey) }
    }

    static var penFont: PenFont {
        get { UserDefaults.standard.string(forKey: penFontKey).flatMap(PenFont.init(rawValue:)) ?? .playwrite }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: penFontKey) }
    }

    static var lineMark: TextLineMark {
        get { UserDefaults.standard.string(forKey: lineMarkKey).flatMap(TextLineMark.init(rawValue:)).flatMap { $0 == .highlight ? nil : $0 } ?? .underline }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: lineMarkKey) }
    }

    static var squeezeAction: PencilAction {
        get { UserDefaults.standard.string(forKey: squeezeKey).flatMap(PencilAction.init(rawValue:)) ?? .followSystem }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: squeezeKey) }
    }
}
