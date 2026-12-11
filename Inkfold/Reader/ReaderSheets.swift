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
                    Text("No matches. Scanned pages without a text layer can't be searched yet.")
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
