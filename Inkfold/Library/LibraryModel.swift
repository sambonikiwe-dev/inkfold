import Foundation
import InkfoldCore
import SwiftUI

final class LibraryModel: ObservableObject {
    @Published private(set) var index: LibraryIndex
    @Published private(set) var backups: [BackupEntry]
    @Published var openSession: DocumentSession?
    @Published var isOpening = false
    @Published var errorMessage: String?

    private let storeURL: URL

    init() {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        storeURL = folder.appendingPathComponent("library.json")
        if let data = try? Data(contentsOf: storeURL), let saved = try? JSONDecoder().decode(LibraryIndex.self, from: data) {
            index = saved
        } else {
            index = LibraryIndex()
        }
        backups = BackupStore.shared.entries()
    }

    func open(url: URL) {
        guard openSession == nil, !isOpening else { return }
        isOpening = true
        DispatchQueue.global(qos: .userInitiated).async {
            let file = DocumentFile(url: url)
            let result = Result { try file.read() }
            let bookmark = file.makeBookmark()
            DispatchQueue.main.async {
                self.finishOpening(file: file, result: result, bookmark: bookmark)
            }
        }
    }

    func open(_ record: DocumentRecord) {
        do {
            open(url: try DocumentFile.resolve(bookmark: record.bookmark, name: record.displayName))
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func finishOpening(file: DocumentFile, result: Result<Data, Error>, bookmark: Data?) {
        defer { isOpening = false }
        do {
            let data = try result.get()
            let record = index.recordOpen(
                displayName: file.displayName,
                pathKey: file.pathKey,
                bookmark: bookmark ?? Data(),
                source: FileSource.detect(path: file.url.path, appContainerPath: NSHomeDirectory())
            )
            let session = try DocumentSession(file: file, data: data, recordID: record.id, startPage: record.lastPageIndex)
            index.update(record.id) { $0.pageCount = session.pageCount }
            persist()
            openSession = session
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func close(_ session: DocumentSession) {
        session.close { [weak self] in
            guard let self else { return }
            self.index.update(session.recordID) {
                $0.lastPageIndex = session.currentPageIndex
                $0.pageCount = session.pageCount
            }
            self.persist()
            self.backups = BackupStore.shared.entries()
            if case .failed(let message) = session.saveState {
                self.errorMessage = "Your last changes to \(session.displayName) didn't save back to the file: \(message) Inkfold kept a backup of the original."
            }
            self.openSession = nil
        }
    }

    func togglePin(_ record: DocumentRecord) {
        index.update(record.id) { $0.isPinned.toggle() }
        persist()
    }

    func remove(_ record: DocumentRecord) {
        index.remove(record.id)
        persist()
    }

    func discard(_ backup: BackupEntry) {
        BackupStore.shared.discard(backup)
        backups = BackupStore.shared.entries()
    }

    func backupURL(_ backup: BackupEntry) -> URL {
        BackupStore.shared.url(for: backup)
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(index) else { return }
        try? data.write(to: storeURL, options: .atomic)
    }
}
