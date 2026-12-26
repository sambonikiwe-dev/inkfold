import Combine
import Foundation
import InkfoldCore

/// What the themes page shows and is editing. Edits stay in `drafts` until they
/// are saved, so moving between cards never loses them.
final class ThemesPageModel: ObservableObject {
    @Published private(set) var project: ResearchProject?
    @Published private(set) var untagged: [Excerpt] = []
    @Published private(set) var selection: BoardSelection = .untagged
    @Published private(set) var subtopic: String?
    @Published private(set) var selectedID: UUID?
    @Published private(set) var drafts: [UUID: Excerpt] = [:]
    @Published private(set) var savedMessage: String?

    private let research: ResearchStore
    private var position = 0
    private var subscriptions: Set<AnyCancellable> = []

    init(research: ResearchStore = .shared, highlights: HighlightStore = .shared) {
        self.research = research
        selection = research.lastSelection ?? .untagged
        research.$library
            .combineLatest(research.$currentProjectID, highlights.$index)
            .sink { [weak self] library, projectID, index in
                self?.reload(library.projects.first { $0.id == projectID }, index: index)
            }
            .store(in: &subscriptions)
        if research.lastSelection == nil {
            select(startingSelection)
        }
    }

    var themes: [Construct] { project?.constructs ?? [] }

    var theme: Construct? {
        guard case .theme(let id) = selection else { return nil }
        return themes.first { $0.id == id }
    }

    /// Everything under the chosen theme, or without one, before any subtopic filter.
    var listed: [Excerpt] {
        guard case .theme(let id) = selection else { return untagged }
        return project?.excerpts(for: id) ?? []
    }

    var visible: [Excerpt] {
        guard let subtopic else { return listed }
        return listed.filter { $0.subtopic == subtopic }
    }

    var subtopics: [String] {
        guard case .theme(let id) = selection else { return [] }
        return project?.subtopicsInUse(for: id) ?? []
    }

    var hasTaggedAnything: Bool {
        project?.excerpts.contains { !$0.constructIDs.isEmpty } ?? false
    }

    /// The excerpt in the tagging panel, with any edits not saved yet.
    var current: Excerpt? {
        guard let selectedID else { return nil }
        return drafts[selectedID] ?? visible.first { $0.id == selectedID }
    }

    var currentHasChanges: Bool {
        selectedID.map { drafts[$0] != nil } ?? false
    }

    func count(for themeID: UUID) -> Int {
        project?.excerpts.filter { $0.constructIDs.contains(themeID) }.count ?? 0
    }

    func isSaved(_ excerpt: Excerpt) -> Bool {
        project?.excerpts.contains { $0.id == excerpt.id } ?? false
    }

    func select(_ selection: BoardSelection) {
        self.selection = selection
        research.lastSelection = selection
        subtopic = nil
        savedMessage = nil
        selectFirst()
    }

    func filter(by subtopic: String?) {
        self.subtopic = subtopic
        savedMessage = nil
        keepSelectionVisible()
    }

    func pick(_ excerpt: Excerpt) {
        selectedID = excerpt.id
        position = visible.firstIndex { $0.id == excerpt.id } ?? 0
        savedMessage = nil
    }

    func edit(_ change: (inout Excerpt) -> Void) {
        guard var excerpt = current else { return }
        change(&excerpt)
        let original = visible.first { $0.id == excerpt.id }
        if let original, Set(excerpt.constructIDs) == Set(original.constructIDs) {
            excerpt.constructIDs = original.constructIDs
        }
        drafts[excerpt.id] = excerpt == original ? nil : excerpt
        savedMessage = nil
    }

    func setTheme(_ id: UUID, isOn: Bool) {
        edit { excerpt in
            excerpt.constructIDs.removeAll { $0 == id }
            if isOn {
                excerpt.constructIDs.append(id)
            }
        }
    }

    /// Adds a theme to the codebook, making a first project if there is none.
    @discardableResult
    func addTheme(named name: String) -> Construct? {
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        var added: Construct?
        research.updateProject(research.projectForTagging().id) { added = $0.addConstruct(named: name) }
        return added
    }

    func save() {
        guard let excerpt = current else { return }
        position = visible.firstIndex { $0.id == excerpt.id } ?? position
        store(excerpt)
        let names = themes.filter { excerpt.constructIDs.contains($0.id) }.map(\.name)
        savedMessage = names.isEmpty ? "Saved without a theme" : "Saved to \(names.formatted(.list(type: .and)))"
    }

    func saveDrafts() {
        drafts.values.sorted { $0.pageIndex < $1.pageIndex }.forEach(store)
    }

    func discardDrafts() {
        drafts = [:]
    }

    /// Takes the excerpt off its themes with its note. The highlight stays in the
    /// PDF, so it turns up again among the untagged ones.
    func removeCurrent() {
        guard let project, let excerpt = current else { return }
        drafts[excerpt.id] = nil
        research.updateProject(project.id) { $0.removeExcerpt(excerpt.id) }
        savedMessage = nil
    }

    private func store(_ excerpt: Excerpt) {
        var excerpt = excerpt
        if !isSaved(excerpt) {
            excerpt.createdAt = Date()
        }
        drafts[excerpt.id] = nil
        research.save(excerpt, in: research.projectForTagging().id)
    }

    private var startingSelection: BoardSelection {
        let used = themes.first { count(for: $0.id) > 0 }
        guard let start = used ?? (untagged.isEmpty ? themes.first : nil) else { return .untagged }
        return .theme(start.id)
    }

    private func reload(_ project: ResearchProject?, index: HighlightIndex) {
        let changedProject = self.project != nil && self.project?.id != project?.id
        self.project = project
        untagged = index.untagged(in: project)
        if changedProject {
            drafts = [:]
            select(startingSelection)
            return
        }
        if case .theme(let id) = selection, !themes.contains(where: { $0.id == id }) {
            select(startingSelection)
        }
        let known = Set((project?.excerpts ?? []).map(\.id)).union(untagged.map(\.id))
        drafts = drafts.filter { known.contains($0.key) }
        keepSelectionVisible()
    }

    private func selectFirst() {
        position = 0
        selectedID = visible.first?.id
    }

    /// Keeps the picked card, or moves to the one now in its place once it has
    /// left the list, so a run of highlights can be tagged one after another.
    private func keepSelectionVisible() {
        if let subtopic, !subtopics.contains(subtopic) {
            self.subtopic = nil
        }
        let list = visible
        guard !list.contains(where: { $0.id == selectedID }) else { return }
        selectedID = list.isEmpty ? nil : list[min(position, list.count - 1)].id
    }
}
