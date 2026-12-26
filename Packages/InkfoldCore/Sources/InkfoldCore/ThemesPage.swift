import CoreGraphics
import Foundation

/// What the themes page lists: one theme's excerpts, or the highlights without a theme.
public enum BoardSelection: Equatable, Hashable {
    case theme(UUID)
    case untagged
}

/// How many columns the themes page has room for. Two columns open tagging as a
/// sheet, and one column opens the list of themes as a sheet too.
public enum BoardLayout: Equatable {
    case threeColumns
    case twoColumns
    case oneColumn

    public static func fitting(width: CGFloat, largeText: Bool) -> BoardLayout {
        let room = largeText ? width / 1.35 : width
        if room >= 1000 { return .threeColumns }
        return room >= 700 ? .twoColumns : .oneColumn
    }

    public static func sidebarWidth(in width: CGFloat, largeText: Bool) -> CGFloat {
        min(max(width * 0.21, largeText ? 310 : 230), 320)
    }

    public static func panelWidth(in width: CGFloat, largeText: Bool) -> CGFloat {
        min(max(width * 0.25, largeText ? 340 : 280), 380)
    }
}

public enum BoardText {
    /// Counts a list and the PDFs it came from, such as "11 excerpts from 4 PDFs".
    public static func summary(of excerpts: [Excerpt], noun: String) -> String {
        let documents = Set(excerpts.map(\.documentID)).count
        guard !excerpts.isEmpty else { return "No \(noun)s yet" }
        return "\(count(excerpts.count, noun)) from \(count(documents, "PDF"))"
    }

    /// Says which PDFs the untagged highlights cover, and what to do about the rest.
    public static func coverage(covered: Int, total: Int, unchecked: [UncheckedPDF]) -> String {
        guard total > 0 else {
            return "Open a PDF in Inkfold and its highlights are listed here."
        }
        let scope = covered == total ? (total == 1 ? "the PDF" : "all \(total) PDFs") : "\(covered) of the \(total) PDFs"
        var parts = ["Counts highlights over readable text in \(scope) in your Library."]
        parts += unchecked.prefix(3).map(\.explanation)
        if unchecked.count > 3 {
            parts.append("\(unchecked.count - 3) more couldn't be checked.")
        }
        return parts.joined(separator: " ")
    }

    private static func count(_ number: Int, _ noun: String) -> String {
        "\(number) \(noun)\(number == 1 ? "" : "s")"
    }
}

/// A Library PDF whose highlights couldn't be read this time.
public struct UncheckedPDF: Equatable, Identifiable {
    public enum Reason: Equatable {
        case notDownloaded
        case missing
        case unreadable
    }

    public var id: UUID
    public var name: String
    public var reason: Reason
    public var hasEarlierHighlights: Bool

    public init(id: UUID, name: String, reason: Reason, hasEarlierHighlights: Bool) {
        self.id = id
        self.name = name
        self.reason = reason
        self.hasEarlierHighlights = hasEarlierHighlights
    }

    var explanation: String {
        let problem: String
        switch reason {
        case .notDownloaded: problem = "\(name) isn't downloaded to this iPad, so open it once to check it."
        case .missing: problem = "\(name) can't be found, so open it again from Files."
        case .unreadable: problem = "\(name) can't be read."
        }
        return hasEarlierHighlights ? "\(problem) Its highlights are from the last time Inkfold read it." : problem
    }
}
