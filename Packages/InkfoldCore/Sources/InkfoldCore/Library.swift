import Foundation
import CoreGraphics

public enum FileSource: String, Codable, CaseIterable {
    case iCloudDrive
    case oneDrive
    case googleDrive
    case thisDevice
    case files

    public var label: String {
        switch self {
        case .iCloudDrive: return "iCloud Drive"
        case .oneDrive: return "OneDrive"
        case .googleDrive: return "Google Drive"
        case .thisDevice: return "This iPad"
        case .files: return "Files"
        }
    }

    /// Best guess from a file path. File provider paths often hide the provider,
    /// so anything unrecognised is labelled as plain Files.
    public static func detect(path: String, appContainerPath: String? = nil) -> FileSource {
        let lower = path.lowercased()
        if lower.contains("/mobile documents/") || lower.contains("com~apple~clouddocs") {
            return .iCloudDrive
        }
        if lower.contains("onedrive") || lower.contains("skydrive") {
            return .oneDrive
        }
        if lower.contains("google drive") || lower.contains("com.google.drive") || lower.contains("googledrive") {
            return .googleDrive
        }
        if let container = appContainerPath?.lowercased(), !container.isEmpty, lower.hasPrefix(container) {
            return .thisDevice
        }
        return .files
    }

    /// The place a file is certain to be in, or nil when its path doesn't say. Only
    /// the part of the path the system sets counts, never a name someone typed.
    public static func knownPlace(path: String, appContainerPath: String) -> FileSource? {
        let whole = withoutPrivatePrefix(path.lowercased())
        let container = withoutPrivatePrefix(appContainerPath.lowercased())
        if !container.isEmpty, whole.hasPrefix(container + "/") {
            return .thisDevice
        }
        var folders = whole.split(separator: "/").dropLast().map(String.init)
        if let storage = folders.firstIndex(of: "file provider storage") {
            folders = Array(folders[..<storage])
        } else if let cloud = folders.firstIndex(of: "cloudstorage") {
            folders = Array(folders.prefix(cloud + 2))
        }
        let source = detect(path: "/" + folders.joined(separator: "/") + "/")
        return source == .files ? nil : source
    }

    /// The folder Inkfold moves opened copies into.
    public static let keptCopiesFolder = "InkfoldOpenedCopies"

    /// True when a PDF reached the app as a copy, because its provider couldn't hand
    /// over the original.
    public static func isLocalCopy(path: String, appContainerPath: String) -> Bool {
        isKeptCopy(path: path) || isTemporaryCopy(path: path, appContainerPath: appContainerPath)
    }

    /// True for a copy in the folder Inkfold keeps them in. The rest of the path
    /// doesn't count, because an app update can change it.
    public static func isKeptCopy(path: String) -> Bool {
        path.contains("/\(keptCopiesFolder)/")
    }

    /// True when a file sits in the app's own inbox or temporary folder, where
    /// iPadOS puts copies and can clear them.
    public static func isTemporaryCopy(path: String, appContainerPath: String) -> Bool {
        let lower = withoutPrivatePrefix(path.lowercased())
        let container = withoutPrivatePrefix(appContainerPath.lowercased())
        guard !container.isEmpty, lower.hasPrefix(container) else { return false }
        let inside = String(lower.dropFirst(container.count))
        return inside.contains("/inbox/") || inside.contains("-inbox/") || inside.hasPrefix("/tmp/")
    }

    /// The source a Library row shows. A local copy says so, because its notes
    /// haven't reached the provider it came from.
    public static func listLabel(for record: DocumentRecord, appContainerPath: String) -> String {
        if isLocalCopy(path: record.pathKey, appContainerPath: appContainerPath) {
            return "This iPad (copy)"
        }
        return record.source.label
    }

    private static func withoutPrivatePrefix(_ path: String) -> String {
        path.hasPrefix("/private/") ? String(path.dropFirst("/private".count)) : path
    }
}

public struct DocumentRecord: Codable, Identifiable, Equatable {
    public var id: UUID
    public var displayName: String
    public var pathKey: String
    public var bookmark: Data
    public var source: FileSource
    public var lastPageIndex: Int
    public var pageCount: Int
    public var lastOpened: Date
    public var isPinned: Bool

    public init(
        id: UUID = UUID(),
        displayName: String,
        pathKey: String,
        bookmark: Data,
        source: FileSource,
        lastPageIndex: Int = 0,
        pageCount: Int = 0,
        lastOpened: Date = Date(),
        isPinned: Bool = false
    ) {
        self.id = id
        self.displayName = displayName
        self.pathKey = pathKey
        self.bookmark = bookmark
        self.source = source
        self.lastPageIndex = lastPageIndex
        self.pageCount = pageCount
        self.lastOpened = lastOpened
        self.isPinned = isPinned
    }

    public var progressText: String? {
        guard pageCount > 0 else { return nil }
        return "Page \(min(lastPageIndex + 1, pageCount)) of \(pageCount)"
    }
}

/// The library's list of files, kept as plain values so ordering, search and
/// pruning can be tested without the file system.
public struct LibraryIndex: Codable, Equatable {
    public private(set) var records: [DocumentRecord]
    public var recentLimit: Int

    public init(records: [DocumentRecord] = [], recentLimit: Int = 50) {
        self.records = records
        self.recentLimit = recentLimit
    }

    /// Adds a file or refreshes the existing record for the same path, keeping its
    /// id, pin and reading position. Returns the stored record.
    @discardableResult
    public mutating func recordOpen(
        displayName: String,
        pathKey: String,
        bookmark: Data,
        source: FileSource,
        at date: Date = Date()
    ) -> DocumentRecord {
        if let index = records.firstIndex(where: { $0.pathKey == pathKey }) {
            records[index].displayName = displayName
            records[index].bookmark = bookmark
            records[index].source = source
            records[index].lastOpened = date
            let record = records[index]
            prune()
            return record
        }
        let record = DocumentRecord(displayName: displayName, pathKey: pathKey, bookmark: bookmark, source: source, lastOpened: date)
        records.append(record)
        prune()
        return record
    }

    public mutating func update(_ id: UUID, _ change: (inout DocumentRecord) -> Void) {
        guard let index = records.firstIndex(where: { $0.id == id }) else { return }
        change(&records[index])
    }

    /// Points a listed file at its new place, keeping its id, pin and reading position.
    public mutating func move(from oldPathKey: String, to newPathKey: String) {
        guard !records.contains(where: { $0.pathKey == newPathKey }),
              let index = records.firstIndex(where: { $0.pathKey == oldPathKey }) else { return }
        records[index].pathKey = newPathKey
    }

    public mutating func remove(_ id: UUID) {
        records.removeAll { $0.id == id }
    }

    public func record(_ id: UUID) -> DocumentRecord? {
        records.first { $0.id == id }
    }

    /// The file an excerpt came from. A file taken off the list and opened again
    /// gets a new id, so its name is tried when only one file has it.
    public func record(for excerpt: Excerpt) -> DocumentRecord? {
        if let exact = record(excerpt.documentID) { return exact }
        let named = records.filter { $0.displayName == excerpt.documentName }
        return named.count == 1 ? named.first : nil
    }

    public var recents: [DocumentRecord] {
        records.sorted { $0.lastOpened > $1.lastOpened }
    }

    public var pinned: [DocumentRecord] {
        records.filter(\.isPinned).sorted {
            $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending
        }
    }

    public var continueReading: DocumentRecord? {
        recents.first
    }

    /// Matches every word of the query against the file name, ignoring case and accents.
    public func search(_ query: String) -> [DocumentRecord] {
        let words = query
            .split(whereSeparator: { $0.isWhitespace })
            .map { String($0).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }
        guard !words.isEmpty else { return recents }
        return recents.filter { record in
            let name = record.displayName.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            return words.allSatisfy { name.contains($0) }
        }
    }

    /// Keeps every pinned file and the most recent unpinned ones up to the limit. A
    /// kept copy always stays, since this list is the only way to it.
    mutating func prune() {
        let unpinned = records.filter { !$0.isPinned && !FileSource.isKeptCopy(path: $0.pathKey) }.sorted { $0.lastOpened > $1.lastOpened }
        guard unpinned.count > recentLimit else { return }
        let drop = Set(unpinned.dropFirst(recentLimit).map(\.id))
        records.removeAll { drop.contains($0.id) }
    }
}
