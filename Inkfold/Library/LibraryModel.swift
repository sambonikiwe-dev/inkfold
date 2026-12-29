import Combine
import Foundation
import InkfoldCore
import SwiftUI
import UIKit

/// The library and the list of open files, shared by every window so two windows
/// never overwrite each other's list or edit the same PDF at once.
final class LibraryStore: ObservableObject {
    static let shared = LibraryStore(folder: StoreLocation.folder)

    @Published private(set) var index: LibraryIndex
    @Published private(set) var backups: [BackupEntry] = []
    private(set) var openPaths: Set<String> = []
    private var openBackupIDs: Set<UUID> = []
    private let storeURL: URL
    let backupStore: BackupStore

    init(folder: URL? = nil, backupStore: BackupStore = .shared) {
        self.backupStore = backupStore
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

    /// Lets go of a closed PDF once its notes are safe, in the file or in a backup of
    /// your own version. False means neither worked, and the PDF then stays open
    /// unless `evenIfLost` says nobody is left to ask.
    func finish(_ session: DocumentSession, evenIfLost: Bool = false) -> Bool {
        guard !session.isFinished else { return true }
        guard session.saveState == .saved || keepEdits(of: session) || evenIfLost else { return false }
        session.finish()
        change {
            $0.update(session.recordID) {
                $0.lastPageIndex = session.currentPageIndex
                $0.pageCount = session.pageCount
            }
        }
        didClose(session.pathKey, backup: session.backup)
        return true
    }

    /// Saves and lets go of a PDF whose window has gone.
    func settle(_ session: DocumentSession) {
        session.close { _ = self.finish(session, evenIfLost: true) }
    }

    private func keepEdits(of session: DocumentSession) -> Bool {
        guard let mine = session.exportData() else { return false }
        let name = (session.displayName as NSString).deletingPathExtension + " (my edits).pdf"
        return backupStore.makeBackup(of: mine, displayName: name, holdsEdits: true) != nil
    }

    /// Backups of files open in this run are still in use, so only the rest are
    /// shown as left over from a crash or a failed save.
    func refreshBackups() {
        backups = backupStore.entries().filter { !openBackupIDs.contains($0.id) }
    }
}

/// One window's library: what it has open and any message to show.
final class LibraryModel: ObservableObject {
    @Published private(set) var index: LibraryIndex
    @Published private(set) var backups: [BackupEntry]
    @Published var openSession: DocumentSession?
    @Published var isOpening = false
    @Published var errorMessage: String?

    private struct OpenedFile {
        let file: DocumentFile
        let data: Data
        let bookmark: Data?
    }

    private let store: LibraryStore
    private let copies: CopyFolder
    private weak var window: AnyObject?
    private var isWindowGone = false
    private var nextToOpen: (recordID: UUID, page: Int)?
    private var subscriptions: Set<AnyCancellable> = []

    init(store: LibraryStore = .shared, copies: CopyFolder = .shared, notifications: NotificationCenter = .default) {
        self.store = store
        self.copies = copies
        index = store.index
        backups = store.backups
        store.$index.sink { [weak self] in self?.index = $0 }.store(in: &subscriptions)
        store.$backups.sink { [weak self] in self?.backups = $0 }.store(in: &subscriptions)
        notifications.publisher(for: UIScene.didDisconnectNotification).sink { [weak self] notice in
            guard let self, let window = self.window, window === (notice.object as AnyObject?) else { return }
            self.windowClosed()
        }.store(in: &subscriptions)
    }

    deinit {
        guard let session = openSession else { return }
        let store = self.store
        DispatchQueue.main.async { store.settle(session) }
    }

    /// Notes the window this library is in. If it goes away while a PDF is open, the
    /// PDF is saved and can be opened again elsewhere.
    func watch(_ window: AnyObject) {
        self.window = window
        isWindowGone = false
    }

    func windowClosed() {
        isWindowGone = true
        guard let session = openSession else { return }
        openSession = nil
        store.settle(session)
    }

    func open(url: URL) {
        open(url: url, listedAs: nil)
    }

    private func open(url: URL, listedAs listedPath: String?) {
        guard openSession == nil, !isOpening else { return }
        let file = DocumentFile(url: url)
        let listedPath = listedPath ?? file.pathKey
        guard !store.isOpen(file.pathKey) else {
            errorMessage = "\(file.displayName) is already open in another window."
            return
        }
        isOpening = true
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { () -> OpenedFile in
                let data = try file.read()
                let place = self.copies.keep(url)
                let opened = place == url ? file : DocumentFile(url: place)
                return OpenedFile(file: opened, data: data, bookmark: opened.makeBookmark())
            }
            DispatchQueue.main.async {
                self.finishOpening(result, listedAs: listedPath)
            }
        }
    }

    func open(_ record: DocumentRecord) {
        do {
            open(url: try copies.url(for: record), listedAs: record.pathKey)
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

    private func finishOpening(_ result: Result<OpenedFile, Error>, listedAs listedPath: String) {
        defer { isOpening = false }
        do {
            let opened = try result.get()
            let file = opened.file
            guard !store.isOpen(file.pathKey) else {
                errorMessage = "\(file.displayName) is already open in another window."
                return
            }
            var record: DocumentRecord?
            store.change { index in
                if FileSource.isKeptCopy(path: file.pathKey) {
                    index.move(from: listedPath, to: file.pathKey)
                }
                record = index.recordOpen(
                    displayName: file.displayName,
                    pathKey: file.pathKey,
                    bookmark: opened.bookmark ?? Data(),
                    source: FileSource.detect(path: file.url.path, appContainerPath: NSHomeDirectory())
                )
            }
            guard let record else { return }
            let session = try DocumentSession(
                file: file, data: opened.data, recordID: record.id,
                startPage: record.lastPageIndex, backups: store.backupStore
            )
            store.change { $0.update(record.id) { $0.pageCount = session.pageCount } }
            store.didOpen(file.pathKey, backup: session.backup)
            openSession = session
            if isWindowGone {
                windowClosed()
            }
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
        session.close { [weak self, store] in
            guard let self, self.openSession === session else {
                _ = store.finish(session, evenIfLost: true)
                return
            }
            guard store.finish(session) else {
                self.nextToOpen = nil
                session.stayOpen()
                return
            }
            if session.saveState == .conflict {
                self.errorMessage = "\(session.displayName) changed somewhere else while it was open, so Inkfold didn't overwrite it. Your version is under Backups at the top of the library."
            } else if case .failed(let message) = session.saveState {
                self.errorMessage = "Your last changes to \(session.displayName) didn't save back to the file: \(message) Your version is under Backups at the top of the library, with the original."
            }
            self.openSession = nil
        }
    }

    /// Closes a PDF whose latest changes could be kept nowhere, after you chose to.
    func closeWithoutSaving(_ session: DocumentSession) {
        session.autoTidy.stop()
        session.leaveOriginalAlone()
        _ = store.finish(session)
        openSession = nil
    }

    func togglePin(_ record: DocumentRecord) {
        store.change { $0.update(record.id) { $0.isPinned.toggle() } }
    }

    /// True when taking a PDF off the list also deletes it, as this list is the only
    /// way to a copy Inkfold keeps.
    func removingDeletes(_ record: DocumentRecord) -> Bool {
        FileSource.isKeptCopy(path: record.pathKey)
    }

    func remove(_ record: DocumentRecord) {
        if removingDeletes(record) {
            guard !store.isOpen(record.pathKey) else {
                errorMessage = "\(record.displayName) is open in another window. Close it there first."
                return
            }
            copies.delete(record)
        }
        store.change { $0.remove(record.id) }
        HighlightStore.shared.forget(record.id)
    }

    func discard(_ backup: BackupEntry) {
        store.backupStore.discard(backup)
        store.refreshBackups()
    }

    func backupURL(_ backup: BackupEntry) -> URL {
        store.backupStore.url(for: backup)
    }
}
