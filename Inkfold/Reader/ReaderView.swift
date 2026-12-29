import SwiftUI
import UniformTypeIdentifiers

struct ReaderView: View {
    @ObservedObject var session: DocumentSession
    let onClose: () -> Void
    let onCloseWithoutSaving: () -> Void
    let onOpenOther: (ExcerptPlace) -> Void

    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.scenePhase) private var scenePhase
    @State private var showsThumbnails = true
    @State private var showsSearch = false
    @State private var showsPages = false
    @State private var showsJump = false
    @State private var showsPencilSettings = false
    @State private var showsNotes = false
    @State private var showsThemes = false
    @State private var excerptPlace: ExcerptPlace?
    @State private var exportName = ""
    @State private var closesAfterExport = false
    @State private var conflictDismissed = false
    @State private var showsExporter = false
    @State private var exportFile: PDFFile?
    @State private var savesBack = false

    private var isRegular: Bool { sizeClass == .regular }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if case .failed(let message) = session.saveState {
                    saveFailedBanner(message)
                }
                if session.copyState != .original {
                    copyBanner
                }
                HStack(spacing: 0) {
                    if showsThumbnails && isRegular {
                        ThumbnailRail(session: session)
                    }
                    PDFReaderView(session: session)
                }
                .overlay(alignment: .top) {
                    MarkupToolbar(session: session)
                }
            }
            .navigationTitle(session.displayName)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbarContent }
        }
        .sheet(isPresented: $showsSearch) {
            SearchSheet(session: session)
        }
        .sheet(isPresented: $showsPages) {
            PagesSheet(session: session)
        }
        .sheet(isPresented: $showsJump) {
            PageJumpSheet(session: session)
        }
        .sheet(item: $session.excerptDraft) { draft in
            TagExcerptSheet(draft: draft)
        }
        .sheet(isPresented: $showsNotes) {
            NotesSheet(session: session)
        }
        .fullScreenCover(isPresented: $showsThemes, onDismiss: openExcerptPlace) {
            ResearchBoardView(backTitle: "Back to PDF", openDocumentID: session.recordID) { excerptPlace = $0 }
        }
        .sheet(isPresented: $showsPencilSettings) {
            PencilSettingsSheet(session: session)
        }
        .alert(session.notice ?? "", isPresented: noticeShown) {
            Button("OK", role: .cancel) {}
        }
        .alert("Remove what's written in these lines too?", isPresented: $session.asksToRemoveWriting) {
            Button("Remove lines and writing", role: .destructive) { session.removeSpaceAndWriting() }
            Button("Keep lines", role: .cancel) {}
        } message: {
            Text("These lines have handwriting, a note or a highlight in them, and it goes with the lines. Undo brings everything back.")
        }
        .sheet(item: $session.noteDraft) { draft in
            NoteEditorSheet(
                draft: draft,
                onSave: { session.saveNote(draft, text: $0) },
                onDelete: { session.deleteNote(draft) }
            )
        }
        .fileExporter(
            isPresented: $showsExporter,
            document: exportFile,
            contentType: .pdf,
            defaultFilename: exportName
        ) { result in
            exportFile = nil
            if savesBack {
                savesBack = false
                if case .success(let url) = result {
                    session.didSaveBack(to: url)
                }
            }
            if closesAfterExport {
                closesAfterExport = false
                if case .success = result {
                    session.leaveOriginalAlone()
                    onClose()
                }
            }
        }
        .alert("This PDF changed somewhere else", isPresented: conflictShown) {
            Button("Save mine over it") { session.saveMineOverConflict() }
            Button("Keep both") { keepBoth() }
            Button("Decide later", role: .cancel) {}
        } message: {
            Text("Another app or device saved a different version while you were editing. Saving yours replaces that version. Keeping both saves yours as a separate PDF and closes this one, leaving the other version as it is.")
        }
        .alert("Your last changes aren't saved yet", isPresented: $session.asksBeforeLosingEdits) {
            Button("Export a copy", action: exportThenClose)
            Button("Close without saving", role: .destructive, action: onCloseWithoutSaving)
            Button("Keep open", role: .cancel) {}
        } message: {
            Text("Inkfold couldn't save them to the file or keep a backup on this iPad. Export a copy somewhere else, or free up some space and tap Done again.")
        }
        .onAppear(perform: session.readerAppeared)
        .onChange(of: session.saveState) { _, state in
            if state == .conflict {
                conflictDismissed = false
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active {
                session.leaveApp(inBackground: phase == .background)
            }
        }
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarLeading) {
            Button("Done", action: onClose)
            if isRegular {
                Button(action: openThemes) {
                    NamedBarLabel(title: "Themes", systemImage: "books.vertical")
                }
            }
            Text(isRegular ? session.saveLine : session.saveState.label)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            if let status = session.recognitionStatus {
                Text(status)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        ToolbarItemGroup(placement: .topBarTrailing) {
            Button {
                if session.spacePlacement == .choosing {
                    session.finishAddingSpace()
                } else {
                    session.beginAddingSpace()
                }
            } label: {
                Image(systemName: "text.append")
            }
            .accessibilityLabel("Add or remove writing space")
            Button {
                session.undoManager.undo()
            } label: {
                Image(systemName: "arrow.uturn.backward")
            }
            .accessibilityLabel("Undo")
            Button {
                session.undoManager.redo()
            } label: {
                Image(systemName: "arrow.uturn.forward")
            }
            .accessibilityLabel("Redo")
            if isRegular {
                Button {
                    showsThumbnails.toggle()
                } label: {
                    Image(systemName: "sidebar.left")
                }
                .accessibilityLabel("Page thumbnails")
            }
            Button {
                showsSearch = true
            } label: {
                Image(systemName: "magnifyingglass")
            }
            .accessibilityLabel("Search")
            if isRegular {
                ZoomMenu(zoom: session.zoom)
                Button {
                    showsJump = true
                } label: {
                    Text("\(session.currentPageIndex + 1) / \(session.pageCount)")
                        .monospacedDigit()
                }
                .accessibilityLabel("Go to page")
                .accessibilityValue("\(session.currentPageIndex + 1) of \(session.pageCount)")
                Button {
                    showsPages = true
                } label: {
                    Image(systemName: "square.grid.2x2")
                }
                .accessibilityLabel("Pages")
            }
            Menu {
                if !isRegular {
                    ZoomButtons(zoom: session.zoom)
                    Button {
                        showsJump = true
                    } label: {
                        Label("Go to page (\(session.currentPageIndex + 1) of \(session.pageCount))", systemImage: "number")
                    }
                    Button {
                        showsPages = true
                    } label: {
                        Label("Pages", systemImage: "square.grid.2x2")
                    }
                    Button(action: openThemes) {
                        Label("Themes", systemImage: "books.vertical")
                    }
                }
                Button {
                    showsNotes = true
                } label: {
                    Label("Notes and highlights", systemImage: "list.bullet.rectangle")
                }
                Toggle("Draw with finger", isOn: $session.allowsFingerDrawing)
                Button {
                    showsPencilSettings = true
                } label: {
                    Label("Pencil and touch", systemImage: "applepencil")
                }
                Menu {
                    Button("This page") { session.makeTextSearchable(allPages: false) }
                    Button("All scanned pages") { session.makeTextSearchable(allPages: true) }
                } label: {
                    Label("Make text searchable", systemImage: "text.viewfinder")
                }
                .disabled(session.recognitionStatus != nil)
                Button {
                    exportCopy()
                } label: {
                    Label("Export a copy", systemImage: "square.and.arrow.up")
                }
                Button {
                    exportFlattenedCopy()
                } label: {
                    Label("Export a flattened copy", systemImage: "square.and.arrow.up.on.square")
                }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .accessibilityLabel("More")
        }
    }

    private func openThemes() {
        HighlightStore.shared.record(session.engine.document, id: session.recordID, name: session.displayName)
        showsThemes = true
    }

    /// Goes to an excerpt picked on the themes page, in this PDF or another one.
    private func openExcerptPlace() {
        guard let place = excerptPlace else { return }
        excerptPlace = nil
        if place.recordID == session.recordID {
            session.go(toPage: place.page)
        } else {
            onOpenOther(place)
        }
    }

    private var conflictShown: Binding<Bool> {
        Binding(
            get: { session.saveState == .conflict && !conflictDismissed && !showsExporter && !session.asksBeforeLosingEdits },
            set: { if !$0 { conflictDismissed = true } }
        )
    }

    private func exportThenClose() {
        guard let data = session.exportData() else {
            session.notice = "Inkfold couldn't prepare a copy. Your changes are still in this open PDF."
            return
        }
        startExport(data, named: session.displayName, closing: true)
    }

    private func keepBoth() {
        guard let data = session.exportData() else { return }
        startExport(data, named: ((session.displayName as NSString).deletingPathExtension) + " (my edits).pdf", closing: true)
    }

    /// Every export says what follows it, so one that was cancelled never decides
    /// what happens after the next.
    private func startExport(_ data: Data, named name: String, closing: Bool = false, savingBack: Bool = false) {
        exportName = name
        exportFile = PDFFile(data: data)
        closesAfterExport = closing
        savesBack = savingBack
        showsExporter = true
    }

    private var noticeShown: Binding<Bool> {
        Binding(
            get: { session.notice != nil },
            set: { if !$0 { session.notice = nil } }
        )
    }

    private func saveFailedBanner(_ message: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            Text("Inkfold couldn't save back to the file. \(message)")
                .font(.footnote)
            Spacer()
            Button("Try again") { session.saveNow() }
            Button("Export a copy", action: exportCopy)
        }
        .padding(10)
        .background(Color.orange.opacity(0.12))
    }

    /// Names where the notes really are when iPadOS handed Inkfold a copy, so
    /// nobody believes their notes reached the cloud when they haven't.
    private var copyBanner: some View {
        HStack(spacing: 12) {
            switch session.copyState {
            case .savedBack(let place):
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                Text("Saved to \(place)")
                    .font(.footnote)
            default:
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                Text("Copy on this iPad · your notes aren't in the original file yet")
                    .font(.footnote)
            }
            Spacer()
            if session.copyState == .localOnly {
                Button("Save back…", action: saveBack)
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(session.copyState == .localOnly ? Color.orange.opacity(0.12) : Color.green.opacity(0.1))
    }

    private func saveBack() {
        guard let data = session.exportData() else { return }
        startExport(data, named: session.displayName, savingBack: true)
    }

    private func exportCopy() {
        guard let data = session.exportData() else { return }
        startExport(data, named: session.displayName)
    }

    private func exportFlattenedCopy() {
        guard let data = session.flattenedData() else { return }
        startExport(data, named: ((session.displayName as NSString).deletingPathExtension) + " (flattened).pdf")
    }
}
