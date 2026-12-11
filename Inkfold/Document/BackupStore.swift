import Foundation

struct BackupEntry: Codable, Identifiable, Equatable {
    var id: UUID
    var displayName: String
    var createdAt: Date

    var fileName: String { "\(id.uuidString).pdf" }
}

/// Copies of each original PDF, kept until the document closes after a
/// successful save. Anything left at launch survived a crash or a failed save.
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

    @discardableResult
    func makeBackup(of data: Data, displayName: String) -> BackupEntry? {
        let entry = BackupEntry(id: UUID(), displayName: displayName, createdAt: Date())
        do {
            try data.write(to: url(for: entry), options: .atomic)
        } catch {
            return nil
        }
        save(entries() + [entry])
        return entry
    }

    func discard(_ entry: BackupEntry) {
        try? FileManager.default.removeItem(at: url(for: entry))
        save(entries().filter { $0.id != entry.id })
    }

    func url(for entry: BackupEntry) -> URL {
        folder.appendingPathComponent(entry.fileName)
    }

    private func save(_ list: [BackupEntry]) {
        guard let data = try? JSONEncoder().encode(list) else { return }
        try? data.write(to: indexURL, options: .atomic)
    }
}
