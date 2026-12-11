import InkfoldCore
import SwiftUI

struct SearchSheet: View {
    @ObservedObject var session: DocumentSession
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var hits: [SearchHit] = []
    @State private var hasSearched = false

    var body: some View {
        NavigationStack {
            List {
                if hasSearched && hits.isEmpty {
                    Text("No matches. To search a scanned page, choose Make text searchable in the More menu first.")
                        .foregroundStyle(.secondary)
                }
                ForEach(hits) { hit in
                    Button {
                        session.reveal(hit)
                        dismiss()
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Page \(hit.pageIndex + 1)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text(hit.snippet)
                                .lineLimit(3)
                                .foregroundStyle(.primary)
                        }
                    }
                }
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search this PDF")
            .onSubmit(of: .search) {
                hits = session.search(query)
                hasSearched = true
            }
            .navigationTitle("Search")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
        }
    }
}

struct PageJumpSheet: View {
    @ObservedObject var session: DocumentSession
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""

    var body: some View {
        NavigationStack {
            Form {
                TextField("Page number, 1 to \(session.pageCount)", text: $text)
                    .keyboardType(.numberPad)
                    .onSubmit(go)
            }
            .navigationTitle("Go to page")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Go", action: go)
                        .disabled(Int(text) == nil)
                }
            }
        }
        .presentationDetents([.height(220)])
    }

    private func go() {
        guard let number = Int(text) else { return }
        session.go(toPage: number - 1)
        dismiss()
    }
}

struct NoteEditorSheet: View {
    let draft: NoteDraft
    let onSave: (String) -> Void
    let onDelete: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var text: String

    init(draft: NoteDraft, onSave: @escaping (String) -> Void, onDelete: @escaping () -> Void) {
        self.draft = draft
        self.onSave = onSave
        self.onDelete = onDelete
        _text = State(initialValue: draft.text)
    }

    var body: some View {
        NavigationStack {
            TextEditor(text: $text)
                .padding(.horizontal)
                .navigationTitle(draft.existing == nil ? "New note" : "Note")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { dismiss() }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") {
                            onSave(text)
                            dismiss()
                        }
                    }
                    if draft.existing != nil {
                        ToolbarItem(placement: .bottomBar) {
                            Button("Delete note", role: .destructive) {
                                onDelete()
                                dismiss()
                            }
                        }
                    }
                }
        }
        .presentationDetents([.medium, .large])
    }
}

struct PencilSettingsSheet: View {
    @ObservedObject var session: DocumentSession
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Draw with finger", isOn: $session.allowsFingerDrawing)
                } footer: {
                    Text("When this is off, only Apple Pencil draws. Your palm and fingers can rest on the page and scroll without leaving marks.")
                }
                Section("Apple Pencil") {
                    Picker("Double-tap", selection: $session.doubleTapAction) {
                        ForEach(PencilAction.allCases) { action in
                            Text(action.title).tag(action)
                        }
                    }
                    Picker("Squeeze", selection: $session.squeezeAction) {
                        ForEach(PencilAction.allCases) { action in
                            Text(action.title).tag(action)
                        }
                    }
                }
            }
            .navigationTitle("Pencil and touch")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

struct NotesSheet: View {
    @ObservedObject var session: DocumentSession
    @Environment(\.dismiss) private var dismiss
    @State private var items: [SummaryItem] = []
    @State private var summaryURL: URL?
    @State private var draft: ExcerptDraft?

    private var pages: [Int] {
        Array(Set(items.map(\.pageIndex))).sorted()
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(pages, id: \.self) { pageIndex in
                    Section("Page \(pageIndex + 1)") {
                        ForEach(items.filter { $0.pageIndex == pageIndex && $0.kind != .ink }) { item in
                            Button {
                                session.go(toPage: pageIndex)
                                dismiss()
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(item.kind.title)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    Text(item.text.isEmpty ? "No text" : item.text)
                                        .lineLimit(4)
                                        .foregroundStyle(.primary)
                                }
                            }
                            .swipeActions(edge: .trailing) {
                                if !item.text.isEmpty {
                                    Button {
                                        draft = session.draft(text: item.text, pageIndex: pageIndex)
                                    } label: {
                                        Label("Tag", systemImage: "tag")
                                    }
                                    .tint(.indigo)
                                }
                            }
                            .contextMenu {
                                if !item.text.isEmpty {
                                    Button {
                                        draft = session.draft(text: item.text, pageIndex: pageIndex)
                                    } label: {
                                        Label("Tag for research", systemImage: "tag")
                                    }
                                }
                            }
                        }
                        let strokes = items.filter { $0.pageIndex == pageIndex && $0.kind == .ink }.count
                        if strokes > 0 {
                            Button {
                                session.go(toPage: pageIndex)
                                dismiss()
                            } label: {
                                Label("Handwriting, \(strokes) \(strokes == 1 ? "stroke" : "strokes")", systemImage: "pencil.tip")
                                    .foregroundStyle(.primary)
                            }
                        }
                    }
                }
            }
            .overlay {
                if items.isEmpty {
                    ContentUnavailableView("No notes or highlights yet", systemImage: "highlighter")
                }
            }
            .navigationTitle("Notes and highlights")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    if let summaryURL {
                        ShareLink(item: summaryURL) {
                            Label("Export summary", systemImage: "square.and.arrow.up")
                        }
                    }
                }
            }
        }
        .sheet(item: $draft) { draft in
            TagExcerptSheet(draft: draft)
        }
        .onAppear {
            items = session.notesAndHighlights()
            summaryURL = session.summaryFile()
        }
    }
}
