import Combine
import Foundation
import InkfoldCore
import SwiftUI

/// The library and the list of open files, shared by every window so two windows
/// never overwrite each other's list or edit the same PDF at once.
final class LibraryStore: ObservableObject {
    static let shared = LibraryStore(folder: StoreLocation.folder)

    @Published private(set) var index: LibraryIndex
    @Published private(set) var backups: [BackupEntry] = []
    private(set) var openPaths: Set<String> = []
    private var openBackupIDs: Set<UUID> = []
    private let storeURL: URL

    init(folder: URL? = nil) {
        let base = folder ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        storeURL = base.appendingPathComponent("library.json")
        if let data = try? Data(contentsOf: storeURL), let saved = try? JSONDecoder().decode(LibraryIndex.self, from: data) {
            index = saved
        } else {
            index = LibraryIndex()
        }
        refreshBackups()
    }

    func change(_ body: (inout LibraryIndex) -> Void) {
        body(&index)
        guard let data = try? JSONEncoder().encode(index) else { return }
        try? data.write(to: storeURL, options: .atomic)
    }

    func isOpen(_ pathKey: String) -> Bool {
        openPaths.contains(pathKey)
    }

    func didOpen(_ pathKey: String, backup: BackupEntry?) {
        openPaths.insert(pathKey)
        if let backup {
            openBackupIDs.insert(backup.id)
        }
        refreshBackups()
    }

    func didClose(_ pathKey: String, backup: BackupEntry?) {
        openPaths.remove(pathKey)
        if let backup {
            openBackupIDs.remove(backup.id)
        }
        refreshBackups()
    }

    /// Backups of files open in this run are still in use, so only the rest are
    /// shown as left over from a crash or a failed save.
    func refreshBackups() {
        backups = BackupStore.shared.entries().filter { !openBackupIDs.contains($0.id) }
    }
}

/// One window's library: what it has open and any message to show.
final class LibraryModel: ObservableObject {
    @Published private(set) var index: LibraryIndex
    @Published private(set) var backups: [BackupEntry]
    @Published var openSession: DocumentSession?
    @Published var isOpening = false
    @Published var errorMessage: String?

    private let store: LibraryStore
    private var openingPath: String?
    private var nextToOpen: (recordID: UUID, page: Int)?
    private var subscriptions: Set<AnyCancellable> = []

    init(store: LibraryStore = .shared) {
        self.store = store
        index = store.index
        backups = store.backups
        store.$index.sink { [weak self] in self?.index = $0 }.store(in: &subscriptions)
        store.$backups.sink { [weak self] in self?.backups = $0 }.store(in: &subscriptions)
    }

    func open(url: URL) {
        guard openSession == nil, !isOpening else { return }
        let file = DocumentFile(url: url)
        guard !store.isOpen(file.pathKey) else {
            errorMessage = "\(file.displayName) is already open in another window."
            return
        }
        isOpening = true
        DispatchQueue.global(qos: .userInitiated).async {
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

    func open(recordID: UUID, page: Int? = nil) {
        if let page {
            store.change { $0.update(recordID) { $0.lastPageIndex = page } }
        }
        guard let record = store.index.record(recordID) else { return }
        open(record)
    }

    private func finishOpening(file: DocumentFile, result: Result<Data, Error>, bookmark: Data?) {
        defer { isOpening = false }
        guard !store.isOpen(file.pathKey) else {
            errorMessage = "\(file.displayName) is already open in another window."
            return
        }
        do {
            let data = try result.get()
            var record: DocumentRecord?
            store.change { index in
                record = index.recordOpen(
                    displayName: file.displayName,
                    pathKey: file.pathKey,
                    bookmark: bookmark ?? Data(),
                    source: FileSource.detect(path: file.url.path, appContainerPath: NSHomeDirectory())
                )
            }
            guard let record else { return }
            let session = try DocumentSession(file: file, data: data, recordID: record.id, startPage: record.lastPageIndex)
            store.change { $0.update(record.id) { $0.pageCount = session.pageCount } }
            store.didOpen(file.pathKey, backup: session.backup)
            openSession = session
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Closes one PDF, then opens another at a page once the first has left the screen.
    func close(_ session: DocumentSession, thenOpen recordID: UUID, page: Int) {
        nextToOpen = (recordID, page)
        close(session)
    }

    func openNext() {
        guard let next = nextToOpen else { return }
        nextToOpen = nil
        guard errorMessage == nil else { return }
        open(recordID: next.recordID, page: next.page)
    }

    func close(_ session: DocumentSession) {
        HighlightStore.shared.record(session.engine.document, id: session.recordID, name: session.displayName)
        session.close { [weak self] in
            guard let self else { return }
            self.store.change {
                $0.update(session.recordID) {
                    $0.lastPageIndex = session.currentPageIndex
                    $0.pageCount = session.pageCount
                }
            }
            self.store.didClose(session.pathKey, backup: session.backup)
            if session.saveState == .conflict, let mine = session.exportData() {
                let name = (session.displayName as NSString).deletingPathExtension + " (my edits).pdf"
                BackupStore.shared.makeBackup(of: mine, displayName: name)
                self.store.refreshBackups()
                self.errorMessage = "\(session.displayName) changed somewhere else while it was open, so Inkfold didn't overwrite it. Your version is under Backups at the top of the library."
            } else if case .failed(let message) = session.saveState {
                self.errorMessage = "Your last changes to \(session.displayName) didn't save back to the file: \(message) Inkfold kept a backup of the original."
            }
            self.openSession = nil
        }
    }

    func togglePin(_ record: DocumentRecord) {
        store.change { $0.update(record.id) { $0.isPinned.toggle() } }
    }

    func remove(_ record: DocumentRecord) {
        store.change { $0.remove(record.id) }
        HighlightStore.shared.forget(record.id)
    }

    func discard(_ backup: BackupEntry) {
        BackupStore.shared.discard(backup)
        store.refreshBackups()
    }

    func backupURL(_ backup: BackupEntry) -> URL {
        BackupStore.shared.url(for: backup)
    }
}
