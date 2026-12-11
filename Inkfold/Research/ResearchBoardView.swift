import InkfoldCore
import SwiftUI

/// Every tagged excerpt across all PDFs, grouped by construct, with the codebook
/// and exports for writing up.
struct ResearchBoardView: View {
    @ObservedObject var store: ResearchStore = .shared
    let onOpen: (Excerpt) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var newProjectName = ""
    @State private var showsNewProject = false
    @State private var showsCodebook = false
    @State private var editing: ExcerptDraft?
    @State private var exporting: ExportedFiles?

    var body: some View {
        NavigationStack {
            Group {
                if let project = store.currentProject {
                    board(project)
                } else {
                    ContentUnavailableView {
                        Label("No research project yet", systemImage: "books.vertical")
                    } description: {
                        Text("Make a project, then select text in a PDF and choose Highlight and tag.")
                    } actions: {
                        Button("New project") { showsNewProject = true }
                            .buttonStyle(.borderedProminent)
                    }
                }
            }
            .navigationTitle(store.currentProject?.name ?? "Research")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
                ToolbarItemGroup(placement: .primaryAction) {
                    if store.currentProject != nil {
                        Button {
                            showsCodebook = true
                        } label: {
                            Label("Codebook", systemImage: "list.bullet.indent")
                        }
                    }
                    Menu {
                        ForEach(store.library.projects) { project in
                            Button {
                                store.currentProjectID = project.id
                            } label: {
                                if project.id == store.currentProjectID {
                                    Label(project.name, systemImage: "checkmark")
                                } else {
                                    Text(project.name)
                                }
                            }
                        }
                        Divider()
                        Button {
                            showsNewProject = true
                        } label: {
                            Label("New project", systemImage: "plus")
                        }
                    } label: {
                        Label("Projects", systemImage: "folder")
                    }
                }
            }
            .alert("New research project", isPresented: $showsNewProject) {
                TextField("Project name", text: $newProjectName)
                Button("Create") {
                    store.addProject(named: newProjectName)
                    newProjectName = ""
                }
                Button("Cancel", role: .cancel) { newProjectName = "" }
            }
            .sheet(isPresented: $showsCodebook) {
                if let id = store.currentProjectID {
                    CodebookView(projectID: id)
                }
            }
            .sheet(item: $editing) { draft in
                TagExcerptSheet(draft: draft)
            }
            .sheet(item: $exporting) { files in
                ActivitySheet(items: files.urls)
            }
        }
    }

    private func board(_ project: ResearchProject) -> some View {
        List {
            if project.excerpts.isEmpty {
                Text("Select text in a PDF and choose Highlight and tag, or tag a highlight from Notes and highlights.")
                    .foregroundStyle(.secondary)
            }
            ForEach(project.constructs) { construct in
                let excerpts = project.excerpts(for: construct.id)
                Section {
                    ForEach(excerpts) { excerpt in
                        row(excerpt)
                    }
                    if excerpts.isEmpty {
                        Text("Nothing tagged yet")
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    HStack {
                        Circle()
                            .fill(InkColour(hex: construct.colourHex)?.color ?? .accentColor)
                            .frame(width: 10, height: 10)
                        Text("\(construct.name) (\(excerpts.count))")
                        Spacer()
                        if !excerpts.isEmpty {
                            Button {
                                if let files = store.exportFiles(projectID: project.id, constructID: construct.id) {
                                    exporting = ExportedFiles(urls: [files.word, files.markdown])
                                }
                            } label: {
                                Label("Export", systemImage: "square.and.arrow.up")
                                    .labelStyle(.iconOnly)
                            }
                            .accessibilityLabel("Export \(construct.name)")
                        }
                    }
                }
            }
            if !project.untagged.isEmpty {
                Section("Untagged") {
                    ForEach(project.untagged) { row($0) }
                }
            }
        }
    }

    private func row(_ excerpt: Excerpt) -> some View {
        Button {
            onOpen(excerpt)
            dismiss()
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(excerpt.text)
                    .lineLimit(5)
                    .foregroundStyle(.primary)
                HStack(spacing: 6) {
                    Text(excerpt.source)
                    if !excerpt.subtopic.isEmpty {
                        Text("· \(excerpt.subtopic)")
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                if !excerpt.note.isEmpty {
                    Text(excerpt.note)
                        .font(.callout)
                        .italic()
                        .foregroundStyle(.secondary)
                }
            }
        }
        .contextMenu {
            Button {
                editing = ExcerptDraft(excerpt: excerpt, isNew: false)
            } label: {
                Label("Edit tags", systemImage: "tag")
            }
        }
    }
}

/// The constructs and subtopics of one project, set up before reading or tidied
/// after tagging.
struct CodebookView: View {
    let projectID: UUID
    @ObservedObject var store: ResearchStore = .shared
    @Environment(\.dismiss) private var dismiss
    @State private var newConstruct = ""
    @State private var newSubtopics: [UUID: String] = [:]
    @State private var projectName = ""

    private var project: ResearchProject? {
        store.library.projects.first { $0.id == projectID }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Project") {
                    TextField("Project name", text: $projectName)
                        .onSubmit { store.renameProject(projectID, to: projectName) }
                }
                ForEach(project?.constructs ?? []) { construct in
                    Section {
                        ForEach(construct.subtopics, id: \.self) { subtopic in
                            Text(subtopic)
                        }
                        HStack {
                            TextField("New subtopic", text: subtopicBinding(construct.id))
                            Button("Add") {
                                store.updateProject(projectID) { $0.addSubtopic(newSubtopics[construct.id] ?? "", to: construct.id) }
                                newSubtopics[construct.id] = ""
                            }
                        }
                        Button("Delete construct", role: .destructive) {
                            store.updateProject(projectID) { $0.removeConstruct(construct.id) }
                        }
                    } header: {
                        Text(construct.name)
                    }
                }
                Section("Add a construct") {
                    HStack {
                        TextField("Construct name", text: $newConstruct)
                        Button("Add") {
                            store.updateProject(projectID) { _ = $0.addConstruct(named: newConstruct) }
                            newConstruct = ""
                        }
                        .disabled(newConstruct.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
                Section {
                    Button("Delete project", role: .destructive) {
                        store.deleteProject(projectID)
                        dismiss()
                    }
                } footer: {
                    Text("Deleting a project removes its codebook and tags. Your PDFs and highlights stay as they are.")
                }
            }
            .navigationTitle("Codebook")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        store.renameProject(projectID, to: projectName)
                        dismiss()
                    }
                }
            }
            .onAppear { projectName = project?.name ?? "" }
        }
    }

    private func subtopicBinding(_ id: UUID) -> Binding<String> {
        Binding(
            get: { newSubtopics[id] ?? "" },
            set: { newSubtopics[id] = $0 }
        )
    }
}

/// A Word and Markdown copy of one construct's excerpts, ready to share.
struct ExportedFiles: Identifiable {
    let id = UUID()
    let urls: [URL]
}

/// The system share sheet, for handing several files over at once.
struct ActivitySheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
