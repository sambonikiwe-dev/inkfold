import InkfoldCore
import SwiftUI

/// The PDF and page an excerpt opens at.
struct ExcerptPlace: Equatable {
    let recordID: UUID
    let page: Int
}

/// The themes page: every theme, the excerpts under the chosen one and the tags of
/// the picked excerpt, side by side where the window has room.
struct ResearchBoardView: View {
    let backTitle: String
    var openDocumentID: UUID?
    let onOpen: (ExcerptPlace) -> Void

    @StateObject private var model = ThemesPageModel()
    @ObservedObject private var store: ResearchStore = .shared
    @ObservedObject private var highlights: HighlightStore = .shared
    @ObservedObject private var library: LibraryStore = .shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var newProjectName = ""
    @State private var showsNewProject = false
    @State private var showsCodebook = false
    @State private var showsThemeList = false
    @State private var showsTagSheet = false
    @State private var exporting: ExportedFiles?
    @State private var waitingToLeave: Departure?

    /// Leaving the page while edits aren't saved, with where to go afterwards.
    private struct Departure {
        let place: ExcerptPlace?
    }

    var body: some View {
        NavigationStack {
            HStack(spacing: 0) { GeometryReader { proxy in
                columns(width: proxy.size.width)
            }
            .frame(maxWidth: UserDefaults.standard.integer(forKey: "PictureWidth") > 0 ? CGFloat(UserDefaults.standard.integer(forKey: "PictureWidth")) : .infinity) }
            .background(Color(.systemGroupedBackground))
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbarContent }
            .alert("New research project", isPresented: $showsNewProject) {
                TextField("Project name", text: $newProjectName)
                Button("Create") {
                    store.addProject(named: newProjectName)
                    newProjectName = ""
                }
                Button("Cancel", role: .cancel) { newProjectName = "" }
            }
            .alert("Save your changes?", isPresented: leaveShown) {
                Button("Save") {
                    model.saveDrafts()
                    finishLeaving()
                }
                Button("Discard", role: .destructive) {
                    model.discardDrafts()
                    finishLeaving()
                }
                Button("Keep editing", role: .cancel) { waitingToLeave = nil }
            } message: {
                Text("Some tags or notes on this page aren't saved yet.")
            }
        }
        .sheet(isPresented: $showsCodebook) {
            if let id = store.currentProjectID {
                CodebookView(projectID: id)
            }
        }
        .sheet(isPresented: $showsThemeList) { themeListSheet }
        .sheet(isPresented: $showsTagSheet) { tagSheet }
        .sheet(item: $exporting) { files in
            ActivitySheet(items: files.urls)
        }
        .onAppear {
            highlights.check(library.index.records, skipping: openDocumentID)
        }
        .onDisappear {
            highlights.stopChecking()
        }
    }

    private var title: String {
        model.project.map { "Themes · \($0.name)" } ?? "Themes"
    }

    @ViewBuilder
    private func columns(width: CGFloat) -> some View {
        let largeText = typeSize.isAccessibilitySize
        let layout = BoardLayout.fitting(width: width, largeText: largeText)
        HStack(spacing: 0) {
            if layout != .oneColumn {
                ThemeSidebar(model: model)
                    .frame(width: BoardLayout.sidebarWidth(in: width, largeText: largeText))
                Divider()
            }
            excerptList(layout)
                .frame(maxWidth: .infinity)
            if layout == .threeColumns {
                Divider()
                TagPanel(model: model)
                    .frame(width: BoardLayout.panelWidth(in: width, largeText: largeText))
            }
        }
        .onChange(of: layout) { _, new in
            showsThemeList = showsThemeList && new == .oneColumn
            showsTagSheet = showsTagSheet && new != .threeColumns
        }
    }

    private func excerptList(_ layout: BoardLayout) -> some View {
        ExcerptListView(
            model: model,
            coverage: coverage,
            isChecking: highlights.isChecking,
            marksPicked: layout == .threeColumns,
            canOpen: { library.index.record(for: $0) != nil },
            onChooseTheme: layout == .oneColumn ? { showsThemeList = true } : nil,
            onPick: { excerpt in
                model.pick(excerpt)
                showsTagSheet = layout != .threeColumns
            },
            onOpen: open,
            onExport: export
        )
    }

    private var coverage: String {
        let records = library.index.records
        let covered = records.filter { highlights.index.highlights(in: $0.id) != nil }.count
        return BoardText.coverage(covered: covered, total: records.count, unchecked: highlights.unchecked)
    }

    private var themeListSheet: some View {
        NavigationStack {
            ThemeSidebar(model: model) { showsThemeList = false }
                .navigationTitle("Themes")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Close") { showsThemeList = false }
                    }
                }
        }
    }

    private var tagSheet: some View {
        NavigationStack {
            TagPanel(model: model) { showsTagSheet = false }
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close") { showsTagSheet = false }
                    }
                }
        }
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button {
                leave(for: nil)
            } label: {
                NamedBarLabel(title: backTitle, systemImage: "chevron.backward")
            }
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

    private var leaveShown: Binding<Bool> {
        Binding(
            get: { waitingToLeave != nil },
            set: { _ in }
        )
    }

    private func open(_ excerpt: Excerpt) {
        guard let record = library.index.record(for: excerpt) else { return }
        leave(for: ExcerptPlace(recordID: record.id, page: excerpt.pageIndex))
    }

    private func leave(for place: ExcerptPlace?) {
        waitingToLeave = Departure(place: place)
        if model.drafts.isEmpty {
            finishLeaving()
        }
    }

    private func finishLeaving() {
        if let place = waitingToLeave?.place {
            onOpen(place)
        }
        waitingToLeave = nil
        dismiss()
    }

    private func export() {
        guard let project = model.project, let theme = model.theme,
              let files = store.exportFiles(projectID: project.id, constructID: theme.id) else { return }
        exporting = ExportedFiles(urls: [files.word, files.markdown])
    }
}

/// The themes and subtopics of one project, set up before reading or tidied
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
                        Button("Delete theme", role: .destructive) {
                            store.updateProject(projectID) { $0.removeConstruct(construct.id) }
                        }
                    } header: {
                        Text(construct.name)
                    }
                }
                Section("Add a theme") {
                    HStack {
                        TextField("Theme name", text: $newConstruct)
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

/// A Word and Markdown copy of one theme's excerpts, ready to share.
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
