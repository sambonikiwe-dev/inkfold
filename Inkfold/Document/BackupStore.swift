import Foundation
import InkfoldCore

struct BackupEntry: Codable, Identifiable, Equatable {
    var id: UUID
    var displayName: String
    var createdAt: Date
    var holdsEdits: Bool?
    var isUnlisted: Bool?

    var fileName: String { "\(id.uuidString).pdf" }

    /// What the copy is, as far as the list of backups says.
    var kind: String {
        if isUnlisted == true { return "Backup" }
        return holdsEdits == true ? "Your version" : "Original"
    }
}

/// Copies of each original PDF, kept until the document closes after a
/// successful save. Anything left at launch survived a crash or a failed save.
/// Your own version is kept here too when it can't go back to the file.
final class BackupStore {
    static let shared = BackupStore()

    private let folder: URL
    private let list: SavedFile<[BackupEntry]>

    init(folder: URL? = nil) {
        let base = folder ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Backups", isDirectory: true)
        self.folder = base
        list = SavedFile(url: base.appendingPathComponent("index.json"))
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        restoreKeptLists()
    }

    /// Every backup there is. One that no readable list names still shows, because
    /// it may hold notes that are nowhere else.
    func entries() -> [BackupEntry] {
        let known = listed()
        return known + unlisted(besides: Set(known.map(\.id)))
    }

    /// Nil means the copy couldn't be written. One that couldn't be listed is kept and
    /// comes back as unlisted, because it may be the only copy of someone's notes.
    @discardableResult
    func makeBackup(of data: Data, displayName: String, holdsEdits: Bool = false) -> BackupEntry? {
        var entry = BackupEntry(id: UUID(), displayName: displayName, createdAt: Date(), holdsEdits: holdsEdits)
        guard (try? data.write(to: url(for: entry), options: .atomic)) != nil else {
            try? FileManager.default.removeItem(at: url(for: entry))
            return nil
        }
        if !list.save(listed() + [entry]) {
            entry.isUnlisted = true
        }
        return entry
    }

    /// The list only counts copies that exist, so the backup is gone even when the
    /// shorter list can't be saved.
    func discard(_ entry: BackupEntry) {
        try? FileManager.default.removeItem(at: url(for: entry))
        list.save(listed().filter { $0.id != entry.id })
    }

    func url(for entry: BackupEntry) -> URL {
        folder.appendingPathComponent(entry.fileName)
    }

    private func listed() -> [BackupEntry] {
        (list.load() ?? []).filter(exists)
    }

    private func exists(_ entry: BackupEntry) -> Bool {
        FileManager.default.fileExists(atPath: url(for: entry).path)
    }

    private func unlisted(besides known: Set<UUID>) -> [BackupEntry] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.creationDateKey])) ?? []
        return files.compactMap { file -> BackupEntry? in
            guard file.pathExtension == "pdf", let id = UUID(uuidString: file.deletingPathExtension().lastPathComponent),
                  !known.contains(id) else { return nil }
            let created = (try? file.resourceValues(forKeys: [.creationDateKey]))?.creationDate
            return BackupEntry(id: id, displayName: "Unnamed PDF", createdAt: created ?? Date(), isUnlisted: true)
        }
        .sorted { $0.createdAt < $1.createdAt }
    }

    /// Names the backups again from a list that was set aside and can be read now.
    private func restoreKeptLists() {
        let returned = list.readableAgain()
        guard !returned.isEmpty else { return }
        var all = listed()
        for entry in returned.flatMap({ $0.value }) where exists(entry) && !all.contains(where: { $0.id == entry.id }) {
            all.append(entry)
        }
        guard list.save(all) else { return }
        returned.forEach { try? FileManager.default.removeItem(at: $0.url) }
    }
}
