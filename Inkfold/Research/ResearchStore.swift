import Foundation
import InkfoldCore

/// Research projects, codebooks and excerpts, saved on this device and shared by
/// every window.
final class ResearchStore: ObservableObject {
    static let shared = ResearchStore(folder: StoreLocation.folder)

    @Published private(set) var library: ResearchLibrary
    @Published var currentProjectID: UUID? {
        didSet { UserDefaults.standard.set(currentProjectID?.uuidString, forKey: Self.currentKey) }
    }

    /// The theme the themes page showed last, so it reopens in the same place.
    var lastSelection: BoardSelection?

    private static let currentKey = "currentResearchProject"
    private let storeURL: URL

    init(folder: URL? = nil) {
        let base = folder ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        storeURL = base.appendingPathComponent("research.json")
        if let data = try? Data(contentsOf: storeURL), let saved = try? JSONDecoder().decode(ResearchLibrary.self, from: data) {
            library = saved
        } else {
            library = ResearchLibrary()
        }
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
        guard let data = try? JSONEncoder().encode(library) else { return }
        try? data.write(to: storeURL, options: .atomic)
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

/// The passage being tagged, before it becomes an excerpt.
struct ExcerptDraft: Identifiable {
    let id = UUID()
    var excerpt: Excerpt
    var isNew: Bool
}
