import Foundation
import InkfoldCore
import SwiftUI

/// Research projects, codebooks and excerpts, saved on this device and shared by
/// every window.
final class ResearchStore: ObservableObject {
    static let shared = ResearchStore(folder: StoreLocation.folder)

    @Published private(set) var library: ResearchLibrary
    @Published var currentProjectID: UUID? {
        didSet { UserDefaults.standard.set(currentProjectID?.uuidString, forKey: Self.currentKey) }
    }

    /// Shows once per launch when the saved themes couldn't be read.
    @Published var showsUnreadableNotice: Bool

    /// The theme the themes page showed last, so it reopens in the same place.
    var lastSelection: BoardSelection?

    private static let currentKey = "currentResearchProject"
    private let file: SavedFile<ResearchLibrary>

    init(folder: URL? = nil) {
        let base = folder ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        let file = SavedFile<ResearchLibrary>(url: base.appendingPathComponent("research.json"))
        var saved = file.load() ?? ResearchLibrary()
        let unreadable = file.isUnreadable
        let returned = file.readableAgain()
        if !returned.isEmpty {
            returned.forEach { saved.restore($0.value) }
            if file.save(saved) {
                returned.forEach { try? FileManager.default.removeItem(at: $0.url) }
            }
        }
        self.file = file
        library = saved
        showsUnreadableNotice = unreadable
        let remembered = UserDefaults.standard.string(forKey: Self.currentKey).flatMap(UUID.init(uuidString:))
        currentProjectID = library.projects.first { $0.id == remembered }?.id ?? library.projects.first?.id
    }

    var currentProject: ResearchProject? {
        library.projects.first { $0.id == currentProjectID }
    }

    @discardableResult
    func addProject(named name: String) -> ResearchProject {
        var created = ResearchProject(name: name)
        change { created = $0.addProject(named: name) }
        currentProjectID = created.id
        return created
    }

    func renameProject(_ id: UUID, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        change { $0.update(id) { $0.name = trimmed } }
    }

    func deleteProject(_ id: UUID) {
        change { $0.projects.removeAll { $0.id == id } }
        if currentProjectID == id {
            currentProjectID = library.projects.first?.id
        }
    }

    func updateProject(_ id: UUID, _ body: (inout ResearchProject) -> Void) {
        change { $0.update(id, body) }
    }

    /// The project to tag into, made on first use so tagging never dead-ends.
    func projectForTagging() -> ResearchProject {
        currentProject ?? addProject(named: "My research")
    }

    /// Saves an excerpt, and adds its subtopic to the codebook under each of its themes.
    func save(_ excerpt: Excerpt, in projectID: UUID) {
        var excerpt = excerpt
        excerpt.subtopic = excerpt.subtopic.trimmingCharacters(in: .whitespacesAndNewlines)
        updateProject(projectID) { project in
            project.save(excerpt)
            excerpt.constructIDs.forEach { project.addSubtopic(excerpt.subtopic, to: $0) }
        }
    }

    private func change(_ body: (inout ResearchLibrary) -> Void) {
        body(&library)
        file.save(library)
    }

    func exportFiles(projectID: UUID, constructID: UUID) -> (markdown: URL, word: URL)? {
        guard let project = library.projects.first(where: { $0.id == projectID }),
              let construct = project.constructs.first(where: { $0.id == constructID }) else { return nil }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let base = Self.safeFileName("\(project.name) - \(construct.name)")
        let markdownURL = folder.appendingPathComponent("\(base).md")
        let wordURL = folder.appendingPathComponent("\(base).docx")
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try ResearchExport.markdown(project: project, constructID: constructID).write(to: markdownURL, atomically: true, encoding: .utf8)
            let word = DocxWriter.document(title: construct.name, paragraphs: ResearchExport.paragraphs(project: project, constructID: constructID))
            try word.write(to: wordURL, options: .atomic)
            return (markdownURL, wordURL)
        } catch {
            return nil
        }
    }

    static func safeFileName(_ name: String) -> String {
        let banned = CharacterSet(charactersIn: "/\\:?%*|\"<>")
        let cleaned = name.components(separatedBy: banned).joined(separator: "-").trimmingCharacters(in: .whitespaces)
        return cleaned.isEmpty ? "Excerpts" : cleaned
    }
}

extension View {
    /// Says that the saved themes couldn't be read and are kept, on the screens that
    /// would otherwise look as if they were gone.
    func unreadableThemesAlert(_ store: ResearchStore) -> some View {
        alert("Your saved themes couldn't be opened", isPresented: Binding(
            get: { store.showsUnreadableNotice },
            set: { store.showsUnreadableNotice = $0 }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Inkfold has kept them on this iPad and will try again each time it opens. Themes you add now are saved separately, and your PDFs and highlights are safe.")
        }
    }
}

/// The passage being tagged, before it becomes an excerpt.
struct ExcerptDraft: Identifiable {
    let id = UUID()
    var excerpt: Excerpt
    var isNew: Bool
}
