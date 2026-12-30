import Foundation

public struct Construct: Codable, Equatable, Identifiable, Hashable {
    public var id: UUID
    public var name: String
    public var colourHex: String
    public var subtopics: [String]

    public init(id: UUID = UUID(), name: String, colourHex: String, subtopics: [String] = []) {
        self.id = id
        self.name = name
        self.colourHex = colourHex
        self.subtopics = subtopics
    }
}

/// A tagged passage from a PDF, with enough to find its page again. `markedText`
/// is the passage as it was highlighted, kept when `text` is edited so the
/// highlight in the PDF still counts as tagged.
public struct Excerpt: Codable, Equatable, Identifiable {
    public var id: UUID
    public var documentID: UUID
    public var documentName: String
    public var pageIndex: Int
    public var text: String
    public var constructIDs: [UUID]
    public var subtopic: String
    public var note: String
    public var createdAt: Date
    public var markedText: String?

    public init(
        id: UUID = UUID(),
        documentID: UUID,
        documentName: String,
        pageIndex: Int,
        text: String,
        constructIDs: [UUID],
        subtopic: String = "",
        note: String = "",
        createdAt: Date = Date()
    ) {
        self.id = id
        self.documentID = documentID
        self.documentName = documentName
        self.pageIndex = pageIndex
        self.text = text
        self.constructIDs = constructIDs
        self.subtopic = subtopic
        self.note = note
        self.createdAt = createdAt
        markedText = text
    }

    public var source: String {
        "\((documentName as NSString).deletingPathExtension), page \(pageIndex + 1)"
    }

    /// The file and page as a card shows them.
    public var shortSource: String {
        "\(documentName) · p. \(pageIndex + 1)"
    }

    /// The passage without the line breaks it has on the page.
    public var passage: String {
        PassageText.joined(text.components(separatedBy: .newlines))
    }
}

/// A research project: its codebook of constructs and the excerpts tagged with them.
public struct ResearchProject: Codable, Equatable, Identifiable {
    public static let colours = ["#1E5EFF", "#E5484D", "#2F9E44", "#F08C00", "#7048E8", "#0C8599", "#D6336C", "#5C940D"]

    public var id: UUID
    public var name: String
    public var constructs: [Construct]
    public var excerpts: [Excerpt]

    public init(id: UUID = UUID(), name: String, constructs: [Construct] = [], excerpts: [Excerpt] = []) {
        self.id = id
        self.name = name
        self.constructs = constructs
        self.excerpts = excerpts
    }

    /// Adds a construct, or returns the existing one with the same name.
    @discardableResult
    public mutating func addConstruct(named name: String) -> Construct? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let existing = constructs.first(where: { $0.name.caseInsensitiveCompare(trimmed) == .orderedSame }) {
            return existing
        }
        let construct = Construct(name: trimmed, colourHex: Self.colours[constructs.count % Self.colours.count])
        constructs.append(construct)
        return construct
    }

    public mutating func addSubtopic(_ subtopic: String, to constructID: UUID) {
        let trimmed = subtopic.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let index = constructs.firstIndex(where: { $0.id == constructID }),
              !constructs[index].subtopics.contains(trimmed) else { return }
        constructs[index].subtopics.append(trimmed)
    }

    /// Removes a construct and untags it from every excerpt. Excerpts left with
    /// no construct stay on the board under "Untagged".
    public mutating func removeConstruct(_ id: UUID) {
        constructs.removeAll { $0.id == id }
        for index in excerpts.indices {
            excerpts[index].constructIDs.removeAll { $0 == id }
        }
    }

    public mutating func save(_ excerpt: Excerpt) {
        let known = Set(constructs.map(\.id))
        var cleaned = excerpt
        cleaned.constructIDs = excerpt.constructIDs.filter { known.contains($0) }
        if let index = excerpts.firstIndex(where: { $0.id == excerpt.id }) {
            excerpts[index] = cleaned
        } else {
            excerpts.append(cleaned)
        }
    }

    public mutating func removeExcerpt(_ id: UUID) {
        excerpts.removeAll { $0.id == id }
    }

    /// Excerpts for one construct, in reading order: by document, then page.
    public func excerpts(for constructID: UUID) -> [Excerpt] {
        excerpts
            .filter { $0.constructIDs.contains(constructID) }
            .sorted { ($0.documentName, $0.pageIndex, $0.createdAt) < ($1.documentName, $1.pageIndex, $1.createdAt) }
    }

    /// The subtopics that excerpts of one construct use, in codebook order, then
    /// any others by name.
    public func subtopicsInUse(for constructID: UUID) -> [String] {
        let used = Set(excerpts.filter { $0.constructIDs.contains(constructID) }.map(\.subtopic)).subtracting([""])
        let listed = (constructs.first { $0.id == constructID }?.subtopics ?? []).filter { used.contains($0) }
        return listed + used.subtracting(listed).sorted()
    }

    public var untagged: [Excerpt] {
        excerpts.filter { $0.constructIDs.isEmpty }
    }

    public func excerpts(inDocument documentID: UUID) -> [Excerpt] {
        excerpts.filter { $0.documentID == documentID }
    }
}

public struct ResearchLibrary: Codable, Equatable {
    public var projects: [ResearchProject]

    public init(projects: [ResearchProject] = []) {
        self.projects = projects
    }

    @discardableResult
    public mutating func addProject(named name: String) -> ResearchProject {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let project = ResearchProject(name: trimmed.isEmpty ? "My research" : trimmed)
        projects.append(project)
        return project
    }

    /// Adds the projects of another library that this one doesn't have.
    public mutating func restore(_ other: ResearchLibrary) {
        let known = Set(projects.map(\.id))
        projects += other.projects.filter { !known.contains($0.id) }
    }

    public mutating func update(_ id: UUID, _ change: (inout ResearchProject) -> Void) {
        guard let index = projects.firstIndex(where: { $0.id == id }) else { return }
        change(&projects[index])
    }
}

/// Writes a construct's excerpts with their sources, for writing up.
public enum ResearchExport {
    public static func markdown(project: ResearchProject, constructID: UUID) -> String {
        guard let construct = project.constructs.first(where: { $0.id == constructID }) else { return "" }
        var lines = ["# \(construct.name)", "", "Project: \(project.name)", ""]
        let excerpts = project.excerpts(for: constructID)
        if excerpts.isEmpty {
            lines.append("No excerpts tagged yet.")
            lines.append("")
        }
        let groups = Dictionary(grouping: excerpts) { $0.subtopic.trimmingCharacters(in: .whitespaces) }
        let named = construct.subtopics.filter { groups[$0] != nil }
        let others = groups.keys.filter { !$0.isEmpty && !construct.subtopics.contains($0) }.sorted()
        let order = named + others + (groups[""] == nil ? [] : [""])
        for subtopic in order {
            if !subtopic.isEmpty {
                lines.append("## \(subtopic)")
                lines.append("")
            } else if order.count > 1 {
                lines.append("## Other excerpts")
                lines.append("")
            }
            for excerpt in groups[subtopic] ?? [] {
                lines.append("> \(excerpt.text.replacingOccurrences(of: "\n", with: " "))")
                lines.append("")
                lines.append("Source: \(excerpt.source)")
                if !excerpt.note.isEmpty {
                    lines.append("")
                    lines.append("Note: \(excerpt.note)")
                }
                lines.append("")
            }
        }
        return lines.joined(separator: "\n")
    }

    /// The same content as paragraphs for a Word document: (style, text) pairs.
    public static func paragraphs(project: ResearchProject, constructID: UUID) -> [(style: String, text: String)] {
        markdown(project: project, constructID: constructID)
            .split(separator: "\n", omittingEmptySubsequences: true)
            .map { line in
                let text = String(line)
                if text.hasPrefix("## ") { return ("Heading2", String(text.dropFirst(3))) }
                if text.hasPrefix("# ") { return ("Heading1", String(text.dropFirst(2))) }
                if text.hasPrefix("> ") { return ("Quote", String(text.dropFirst(2))) }
                return ("Normal", text)
            }
    }
}
