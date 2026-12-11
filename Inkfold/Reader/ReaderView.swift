import SwiftUI
import UniformTypeIdentifiers

struct ReaderView: View {
    @ObservedObject var session: DocumentSession
    let onClose: () -> Void

    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.scenePhase) private var scenePhase
    @State private var showsThumbnails = true
    @State private var showsSearch = false
    @State private var showsPages = false
    @State private var showsJump = false
    @State private var showsPencilSettings = false
    @State private var showsExporter = false
    @State private var exportFile: PDFFile?

    private var isRegular: Bool { sizeClass == .regular }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if case .failed(let message) = session.saveState {
                    saveFailedBanner(message)
                }
                PDFReaderView(session: session, showsThumbnails: showsThumbnails && isRegular)
                MarkupToolbar(session: session)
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
        .sheet(isPresented: $showsPencilSettings) {
            PencilSettingsSheet(session: session)
        }
        .alert(session.notice ?? "", isPresented: noticeShown) {
            Button("OK", role: .cancel) {}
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
            defaultFilename: session.displayName
        ) { _ in
            exportFile = nil
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background {
                session.saveNow()
            }
        }
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarLeading) {
            Button("Done", action: onClose)
            Text(session.saveState.label)
                .font(.footnote)
                .foregroundStyle(.secondary)
            if let status = session.recognitionStatus {
                Text(status)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        ToolbarItemGroup(placement: .topBarTrailing) {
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
            Button {
                showsJump = true
            } label: {
                Text("\(session.currentPageIndex + 1) / \(session.pageCount)")
                    .monospacedDigit()
            }
            .accessibilityLabel("Go to page")
            if isRegular {
                Button {
                    showsPages = true
                } label: {
                    Image(systemName: "square.grid.2x2")
                }
                .accessibilityLabel("Pages")
            }
            Menu {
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
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .accessibilityLabel("More")
        }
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

    private func exportCopy() {
        guard let data = session.exportData() else { return }
        exportFile = PDFFile(data: data)
        showsExporter = true
    }
}
