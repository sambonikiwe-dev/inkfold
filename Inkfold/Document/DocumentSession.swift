import InkfoldCore
import PDFKit
import PencilKit
import SwiftUI
import UIKit

enum SaveState: Equatable {
    case saved
    case edited
    case saving
    case failed(String)

    var label: String {
        switch self {
        case .saved: return "Saved"
        case .edited: return "Edited"
        case .saving: return "Saving…"
        case .failed: return "Not saved"
        }
    }
}

struct NoteDraft: Identifiable {
    let id = UUID()
    let page: PDFPage
    let point: CGPoint
    let existing: PDFAnnotation?
    var text: String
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
    let undoManager = UndoManager()
    let overlayProvider = InkOverlayProvider()
    weak var pdfView: PDFView?

    @Published private(set) var saveState: SaveState = .saved
    @Published private(set) var pageCount: Int
    @Published private(set) var structureVersion = 0
    @Published var currentPageIndex: Int
    @Published var hasTextSelection = false
    @Published var noteDraft: NoteDraft?
    @Published var tool: MarkupTool = .pen {
        didSet { applyToolToOverlays() }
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
        }
    }
    @Published var lassoRecolours = false {
        didSet { applyToolToOverlays() }
    }
    @Published var recolourIndex = 0
    @Published var notice: String?
    @Published private(set) var recognitionStatus: String?
    @Published var doubleTapAction: PencilAction {
        didSet { Preferences.doubleTapAction = doubleTapAction }
    }
    @Published var squeezeAction: PencilAction {
        didSet { Preferences.squeezeAction = squeezeAction }
    }

    private let file: DocumentFile
    private let backup: BackupEntry?
    private var saveWork: DispatchWorkItem?
    private var isWriting = false
    private var needsAnotherSave = false
    private var pendingCompletions: [() -> Void] = []
    private var pencilSwitch = PencilToolSwitch()

    init(file: DocumentFile, data: Data, recordID: UUID, startPage: Int) throws {
        engine = try PDFKitEngine(data: data)
        self.file = file
        self.recordID = recordID
        displayName = file.displayName
        backup = BackupStore.shared.makeBackup(of: data, displayName: file.displayName)
        pageCount = engine.pageCount
        currentPageIndex = min(max(startPage, 0), max(engine.pageCount - 1, 0))
        palette = Preferences.palette
        allowsFingerDrawing = Preferences.allowsFingerDrawing
        doubleTapAction = Preferences.doubleTapAction
        squeezeAction = Preferences.squeezeAction
        overlayProvider.session = self
    }

    func pencilKitTool(for tool: MarkupTool) -> PKTool? {
        switch tool {
        case .pen:
            return PKInkingTool(.pen, color: palette.colour(for: .pen).uiColor, width: CGFloat(palette.width(for: .pen)))
        case .highlighter:
            return PKInkingTool(.marker, color: palette.colour(for: .highlighter).uiColor, width: CGFloat(palette.width(for: .highlighter)))
        case .eraser:
            return PKEraserTool(.vector)
        case .lasso:
            return lassoRecolours ? nil : PKLassoTool()
        case .textMarkup, .note:
            return nil
        }
    }

    func configure(_ overlay: PageCanvasView) {
        let mode: OverlayMode
        if !tool.drawsInk {
            mode = .off
        } else if tool == .lasso && lassoRecolours {
            mode = .lasso
        } else {
            mode = .draw
        }
        overlay.apply(
            tool: pencilKitTool(for: tool),
            drawingPolicy: allowsFingerDrawing ? .anyInput : .pencilOnly,
            mode: mode
        )
    }

    func applyToolToOverlays() {
        overlayProvider.visibleOverlays.forEach(configure)
        pdfView?.isInMarkupMode = tool.drawsInk
        if tool != .textMarkup {
            pdfView?.clearSelection()
        }
    }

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
        markEdited()
    }

    /// Recolours the strokes inside a lasso loop drawn on `page`, in canvas space.
    func recolourStrokes(on page: PDFPage, inside loop: [CGPoint]) {
        let before = ink.lift(page)
        let result = InkRecolour.recolour(before, inside: loop, colourIndex: recolourIndex)
        guard result.changed > 0 else { return }
        replaceDrawing(on: page, with: result.drawing, undoingTo: before)
    }

    private func replaceDrawing(on page: PDFPage, with drawing: PKDrawing, undoingTo previous: PKDrawing) {
        _ = ink.lift(page)
        ink.update(page, drawing: drawing)
        overlayProvider.overlay(for: page)?.setDrawing(drawing)
        undoManager.registerUndo(withTarget: self) { session in
            session.replaceDrawing(on: page, with: previous, undoingTo: drawing)
        }
        markEdited()
    }

    func applyTextMarkup(_ kind: TextMarkupKind) {
        guard let pdfView, let selection = pdfView.currentSelection, !(selection.string ?? "").isEmpty else { return }
        let colour = kind == .highlight ? palette.colour(for: .highlighter) : palette.colour(for: .pen)
        let added = engine.addTextMarkup(kind, selection: selection, color: colour.uiColor)
        guard !added.isEmpty else { return }
        registerUndo(for: added, wereAdded: true)
        pdfView.clearSelection()
        hasTextSelection = false
        markEdited()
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

    private func registerUndo(for items: [PlacedAnnotation], wereAdded: Bool) {
        undoManager.registerUndo(withTarget: self) { session in
            for item in items {
                if wereAdded {
                    item.page.removeAnnotation(item.annotation)
                } else {
                    item.page.addAnnotation(item.annotation)
                }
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

    func search(_ text: String) -> [SearchHit] {
        let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return [] }
        let matches = engine.document.findString(query, withOptions: [.caseInsensitive, .diacriticInsensitive])
        return matches.prefix(300).compactMap { selection in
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

    func insertPage(style: PaperStyle, at index: Int, sizedLike reference: Int) {
        editPages { $0.insertBlankPage(style: style, at: index, sizedLike: reference) }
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
    /// the PDF first and the view rebuilds its canvases from it afterwards.
    private func editPages(_ edit: (PDFKitEngine) -> Bool) {
        ink.settleAll()
        let changed = edit(engine)
        undoManager.removeAllActions()
        pageCount = engine.pageCount
        currentPageIndex = min(currentPageIndex, max(pageCount - 1, 0))
        structureVersion += 1
        reloadPDFView()
        if changed {
            markEdited()
        }
    }

    private func reloadPDFView() {
        overlayProvider.reset()
        guard let pdfView else { return }
        let index = currentPageIndex
        pdfView.document = nil
        pdfView.document = engine.document
        if let page = engine.document.page(at: index) {
            pdfView.go(to: page)
        }
        applyToolToOverlays()
    }

    func markEdited() {
        if case .saving = saveState {
            needsAnotherSave = true
        } else {
            saveState = .edited
        }
        scheduleSave()
    }

    private func scheduleSave(after delay: TimeInterval = 1.5) {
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
        guard let data = exportData() else {
            saveState = .failed("Inkfold couldn't prepare the PDF for saving.")
            finishPendingCompletions()
            return
        }
        isWriting = true
        needsAnotherSave = false
        saveState = .saving
        let file = self.file
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try file.write(data) }
            DispatchQueue.main.async {
                self.isWriting = false
                switch result {
                case .success:
                    self.saveState = self.needsAnotherSave ? .edited : .saved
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

    func exportData() -> Data? {
        ink.withInkWritten { engine.serialized() }
    }

    /// Saves, then drops the backup of the original unless the save failed.
    func close(completion: @escaping () -> Void) {
        ink.settleAll()
        saveNow { [weak self] in
            guard let self else { return completion() }
            if case .failed = self.saveState {
                completion()
                return
            }
            if let backup = self.backup {
                BackupStore.shared.discard(backup)
            }
            completion()
        }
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

    static var doubleTapAction: PencilAction {
        get { UserDefaults.standard.string(forKey: doubleTapKey).flatMap(PencilAction.init(rawValue:)) ?? .followSystem }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: doubleTapKey) }
    }

    static var squeezeAction: PencilAction {
        get { UserDefaults.standard.string(forKey: squeezeKey).flatMap(PencilAction.init(rawValue:)) ?? .followSystem }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: squeezeKey) }
    }
}
