import Foundation
import InkfoldCore

/// PDFs that reached Inkfold as copies, each in a folder of its own. iPadOS clears
/// temporary files when it likes, and never clears these.
final class CopyFolder {
    static let shared = CopyFolder()

    private let folder: URL

    init(in parent: URL? = nil) {
        let base = parent ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        folder = base.appendingPathComponent(FileSource.keptCopiesFolder, isDirectory: true)
    }

    /// Moves a temporary copy in here and gives its new place. Any other file, and a
    /// copy that can't be moved, stays where it is.
    func keep(_ url: URL) -> URL {
        guard FileSource.isTemporaryCopy(path: url.path, appContainerPath: NSHomeDirectory()) else { return url }
        let home = folder.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let place = home.appendingPathComponent(url.lastPathComponent)
        do {
            try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
            try FileManager.default.moveItem(at: url, to: place)
            return place
        } catch {
            try? FileManager.default.removeItem(at: home)
            return url
        }
    }

    /// Where a listed PDF is now. An app update can move Inkfold's own folder, so a
    /// kept copy is looked up by its place in here before its bookmark is tried.
    func url(for record: DocumentRecord) throws -> URL {
        if let place = place(of: record), FileManager.default.fileExists(atPath: place.path) {
            return place
        }
        return try DocumentFile.resolve(bookmark: record.bookmark, name: record.displayName)
    }

    /// Deletes a kept copy and the folder made for it. Other files are never touched.
    func delete(_ record: DocumentRecord) {
        guard let place = place(of: record) else { return }
        try? FileManager.default.removeItem(at: place.deletingLastPathComponent())
    }

    private func place(of record: DocumentRecord) -> URL? {
        guard let range = record.pathKey.range(of: "/\(FileSource.keptCopiesFolder)/") else { return nil }
        let parts = record.pathKey[range.upperBound...].split(separator: "/").map(String.init)
        guard parts.count == 2, UUID(uuidString: parts[0]) != nil, parts[1] != ".." else { return nil }
        return folder.appendingPathComponent(parts[0], isDirectory: true).appendingPathComponent(parts[1])
    }
}
