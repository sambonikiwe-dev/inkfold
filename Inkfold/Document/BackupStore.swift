import Foundation

struct BackupEntry: Codable, Identifiable, Equatable {
    var id: UUID
    var displayName: String
    var createdAt: Date
    var holdsEdits: Bool?

    var fileName: String { "\(id.uuidString).pdf" }
}

/// Copies of each original PDF, kept until the document closes after a
/// successful save. Anything left at launch survived a crash or a failed save.
/// Your own version is kept here too when it can't go back to the file.
final class BackupStore {
    static let shared = BackupStore()

    private let folder: URL
    private let indexURL: URL

    init(folder: URL? = nil) {
        let base = folder ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Backups", isDirectory: true)
        self.folder = base
        indexURL = base.appendingPathComponent("index.json")
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
    }

    func entries() -> [BackupEntry] {
        guard let data = try? Data(contentsOf: indexURL),
              let list = try? JSONDecoder().decode([BackupEntry].self, from: data) else { return [] }
        return list.filter { FileManager.default.fileExists(atPath: url(for: $0).path) }
    }

    /// Nil means there is no backup, either because the copy couldn't be written or
    /// because it couldn't be listed.
    @discardableResult
    func makeBackup(of data: Data, displayName: String, holdsEdits: Bool = false) -> BackupEntry? {
        let entry = BackupEntry(id: UUID(), displayName: displayName, createdAt: Date(), holdsEdits: holdsEdits)
        do {
            try data.write(to: url(for: entry), options: .atomic)
            try save(entries() + [entry])
            return entry
        } catch {
            try? FileManager.default.removeItem(at: url(for: entry))
            return nil
        }
    }

    func discard(_ entry: BackupEntry) {
        try? FileManager.default.removeItem(at: url(for: entry))
        try? save(entries().filter { $0.id != entry.id })
    }

    func url(for entry: BackupEntry) -> URL {
        folder.appendingPathComponent(entry.fileName)
    }

    private func save(_ list: [BackupEntry]) throws {
        try JSONEncoder().encode(list).write(to: indexURL, options: .atomic)
    }
}
