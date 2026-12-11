import Foundation

public enum AnnotationKind: String, Codable, CaseIterable {
    case highlight
    case underline
    case strikeOut
    case note
    case ink

    public var title: String {
        switch self {
        case .highlight: return "Highlight"
        case .underline: return "Underline"
        case .strikeOut: return "Strikethrough"
        case .note: return "Note"
        case .ink: return "Handwriting"
        }
    }
}

/// One annotation as it appears in the notes and highlights list.
public struct SummaryItem: Equatable, Identifiable {
    public var id: String { "\(pageIndex)-\(order)" }
    public var pageIndex: Int
    public var order: Int
    public var kind: AnnotationKind
    public var text: String

    public init(pageIndex: Int, order: Int, kind: AnnotationKind, text: String) {
        self.pageIndex = pageIndex
        self.order = order
        self.kind = kind
        self.text = text
    }
}

/// Builds the Markdown summary of a document's notes and highlights. Handwriting
/// is counted per page, since strokes have no text to quote.
public enum NotesSummary {
    public static func markdown(title: String, items: [SummaryItem]) -> String {
        var lines = ["# Notes and highlights: \(title)", ""]
        let pages = Dictionary(grouping: items, by: \.pageIndex)
        if pages.isEmpty {
            lines.append("No notes or highlights yet.")
        }
        for pageIndex in pages.keys.sorted() {
            let pageItems = (pages[pageIndex] ?? []).sorted { $0.order < $1.order }
            lines.append("## Page \(pageIndex + 1)")
            lines.append("")
            for item in pageItems where item.kind != .ink {
                lines.append(line(for: item))
            }
            let strokes = pageItems.filter { $0.kind == .ink }.count
            if strokes > 0 {
                lines.append("- Handwriting: \(strokes) \(strokes == 1 ? "stroke" : "strokes")")
            }
            lines.append("")
        }
        return lines.joined(separator: "\n")
    }

    static func line(for item: SummaryItem) -> String {
        let text = item.text
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        switch item.kind {
        case .note:
            return "- Note: \(text.isEmpty ? "(empty)" : text)"
        default:
            return "- \(item.kind.title): \"\(text)\""
        }
    }

    public static func fileName(for title: String) -> String {
        let base = (title as NSString).deletingPathExtension
        return "\(base) notes.md"
    }
}
