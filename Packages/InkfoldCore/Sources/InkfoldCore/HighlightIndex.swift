import CoreGraphics
import Foundation

public enum PassageText {
    /// Joins the lines of a passage with spaces. A line that ends in a hyphen
    /// runs straight into the next one.
    public static func joined(_ lines: [String]) -> String {
        lines
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .reduce("") { text, line in
                if text.isEmpty { return line }
                return text.hasSuffix("-") ? text + line : "\(text) \(line)"
            }
    }
}

/// One highlighted line on a page, in PDF space. Lines with the same `group` were
/// highlighted together. A nil group is an older Inkfold line, which was saved
/// without one.
public struct HighlightLine: Equatable {
    public var rect: CGRect
    public var group: String?
    public var colour: String

    public init(rect: CGRect, group: String?, colour: String) {
        self.rect = rect
        self.group = group
        self.colour = colour
    }
}

public enum HighlightGrouping {
    /// Gathers lines into whole highlights, each a list of line indices from top
    /// to bottom. Lines without a group join the line just above them when they
    /// share its colour and sit in the same column.
    public static func passages(in lines: [HighlightLine]) -> [[Int]] {
        let order = lines.indices.sorted { first, second in
            let a = lines[first].rect
            let b = lines[second].rect
            return abs(a.midY - b.midY) > 2 ? a.midY > b.midY : a.minX < b.minX
        }
        var passages: [[Int]] = []
        for index in order {
            let line = lines[index]
            let home = passages.firstIndex { passage in
                guard let last = passage.last else { return false }
                if let group = line.group {
                    return lines[last].group == group
                }
                return lines[last].group == nil && continues(line, after: lines[last])
            }
            if let home {
                passages[home].append(index)
            } else {
                passages.append([index])
            }
        }
        return passages
    }

    private static func continues(_ line: HighlightLine, after last: HighlightLine) -> Bool {
        let height = max(line.rect.height, last.rect.height)
        let gap = last.rect.minY - line.rect.maxY
        let overlap = min(line.rect.maxX, last.rect.maxX) - max(line.rect.minX, last.rect.minX)
        return line.colour == last.colour && gap > -height * 0.5 && gap < height * 0.9 && overlap > 0
    }
}

public enum HighlightMatch {
    /// True when a highlight read back from a PDF is the passage of an excerpt.
    /// Reading text back can gain or lose a letter at either end, so the edges of
    /// longer passages don't have to agree. Short ones have to match almost exactly,
    /// because a word on its own turns up in many passages.
    static func isSame(_ highlight: String, as excerpt: String) -> Bool {
        guard !highlight.isEmpty, !excerpt.isEmpty else { return false }
        if highlight == excerpt { return true }
        let edge = 3
        if highlight.count >= longPassage, excerpt.contains(highlight.dropFirst(edge).dropLast(edge)) {
            return true
        }
        if excerpt.count >= longPassage, excerpt.count * 2 >= highlight.count,
           highlight.contains(excerpt.dropFirst(edge).dropLast(edge)) {
            return true
        }
        return abs(highlight.count - excerpt.count) <= 2 && (highlight.contains(excerpt) || excerpt.contains(highlight))
    }

    /// Letters and digits only, so line breaks, hyphens and case don't matter.
    static func key(for text: String) -> String {
        let folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
        return String(String.UnicodeScalarView(folded.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }))
    }

    static let longPassage = 16
}

/// A highlight as it was read from a PDF.
public struct FoundHighlight: Equatable {
    public var pageIndex: Int
    public var text: String

    public init(pageIndex: Int, text: String) {
        self.pageIndex = pageIndex
        self.text = text
    }
}

public struct HighlightRecord: Codable, Equatable, Identifiable {
    public var id: UUID
    public var pageIndex: Int
    public var text: String
}

public struct DocumentHighlights: Codable, Equatable {
    public var documentID: UUID
    public var documentName: String
    public var modified: Date?
    public var highlights: [HighlightRecord]
}

/// Every highlight Inkfold has read from the Library's PDFs, kept so they can be
/// listed when a file is offline or gone.
public struct HighlightIndex: Codable, Equatable {
    public private(set) var documents: [DocumentHighlights] = []

    public init() {}

    public func highlights(in documentID: UUID) -> DocumentHighlights? {
        documents.first { $0.documentID == documentID }
    }

    /// Replaces what is known about one PDF. A highlight seen before keeps its id.
    /// Leave `modified` nil to have the file read again next time.
    public mutating func set(_ found: [FoundHighlight], for documentID: UUID, name: String, modified: Date?) {
        var earlier = highlights(in: documentID)?.highlights ?? []
        var seen: [FoundHighlight] = []
        var records: [HighlightRecord] = []
        for highlight in found where !seen.contains(highlight) {
            seen.append(highlight)
            let match = earlier.firstIndex { $0.text == highlight.text && $0.pageIndex == highlight.pageIndex }
                ?? earlier.firstIndex { $0.text == highlight.text }
            let id = match.map { earlier.remove(at: $0).id } ?? UUID()
            records.append(HighlightRecord(id: id, pageIndex: highlight.pageIndex, text: highlight.text))
        }
        let updated = DocumentHighlights(documentID: documentID, documentName: name, modified: modified, highlights: records)
        if let index = documents.firstIndex(where: { $0.documentID == documentID }) {
            documents[index] = updated
        } else {
            documents.append(updated)
        }
    }

    public mutating func keep(only ids: Set<UUID>) {
        documents.removeAll { !ids.contains($0.documentID) }
    }

    /// Everything without a theme in `project`: excerpts saved without one, and
    /// highlights in the PDFs that no excerpt covers. By file, then page.
    public func untagged(in project: ResearchProject?) -> [Excerpt] {
        let saved = (project?.excerpts ?? []).map { excerpt in
            (excerpt: excerpt, keys: Set([excerpt.markedText ?? excerpt.text, excerpt.text].map(HighlightMatch.key)))
        }
        var items = project?.untagged ?? []
        for document in documents {
            let local = saved.filter { $0.excerpt.documentID == document.documentID || $0.excerpt.documentName == document.documentName }
            for highlight in document.highlights {
                let key = HighlightMatch.key(for: highlight.text)
                let isSaved = local.contains { entry in
                    let near = entry.excerpt.pageIndex == highlight.pageIndex || key.count >= HighlightMatch.longPassage
                    return near && entry.keys.contains { HighlightMatch.isSame(key, as: $0) }
                }
                guard !isSaved else { continue }
                items.append(Excerpt(
                    id: highlight.id,
                    documentID: document.documentID,
                    documentName: document.documentName,
                    pageIndex: highlight.pageIndex,
                    text: highlight.text,
                    constructIDs: [],
                    createdAt: .distantPast
                ))
            }
        }
        return items.enumerated()
            .sorted { ($0.element.documentName, $0.element.pageIndex, $0.offset) < ($1.element.documentName, $1.element.pageIndex, $1.offset) }
            .map(\.element)
    }
}
