import Foundation

enum DocumentFileError: LocalizedError {
    case unreadable
    case notAPDF
    case passwordProtected
    case missing(String)

    var errorDescription: String? {
        switch self {
        case .unreadable:
            return "Inkfold couldn't read this file."
        case .notAPDF:
            return "This file isn't a PDF Inkfold can open."
        case .passwordProtected:
            return "This PDF is password protected, which Inkfold doesn't support yet."
        case .missing(let name):
            return "Inkfold couldn't find \(name). It may have been moved or deleted, so open it again from Files."
        }
    }
}

/// A PDF opened in place from Files. Holds the security-scoped access for as
/// long as the document is open and coordinates every read and write.
final class DocumentFile: @unchecked Sendable {
    let url: URL
    private let isScoped: Bool

    init(url: URL) {
        self.url = url
        isScoped = url.startAccessingSecurityScopedResource()
    }

    deinit {
        if isScoped {
            url.stopAccessingSecurityScopedResource()
        }
    }

    var displayName: String { url.lastPathComponent }

    var pathKey: String { url.standardizedFileURL.path }

    func read() throws -> Data {
        var coordinationError: NSError?
        var result: Result<Data, Error> = .failure(DocumentFileError.unreadable)
        NSFileCoordinator(filePresenter: nil).coordinate(readingItemAt: url, options: [], error: &coordinationError) { readURL in
            result = Result { try Data(contentsOf: readURL) }
        }
        if let coordinationError {
            throw coordinationError
        }
        return try result.get()
    }

    func write(_ data: Data) throws {
        var coordinationError: NSError?
        var writeError: Error?
        NSFileCoordinator(filePresenter: nil).coordinate(writingItemAt: url, options: .forReplacing, error: &coordinationError) { writeURL in
            do {
                try data.write(to: writeURL, options: .atomic)
            } catch {
                writeError = error
            }
        }
        if let error = coordinationError ?? writeError {
            throw error
        }
    }

    func modificationDate() -> Date? {
        var fresh = url
        fresh.removeAllCachedResourceValues()
        return try? fresh.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
    }

    func makeBookmark() -> Data? {
        try? url.bookmarkData(options: .minimalBookmark, includingResourceValuesForKeys: nil, relativeTo: nil)
    }

    static func resolve(bookmark: Data, name: String) throws -> URL {
        var isStale = false
        guard let url = try? URL(resolvingBookmarkData: bookmark, options: [], relativeTo: nil, bookmarkDataIsStale: &isStale) else {
            throw DocumentFileError.missing(name)
        }
        return url
    }
}
