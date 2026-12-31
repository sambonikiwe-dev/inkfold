import InkfoldCore
import PDFKit
import PencilKit
import UIKit
import XCTest
@testable import Inkfold

/// Closing, leaving and reopening PDFs without losing notes. The list, backups and
/// kept copies go in a fresh folder for each test.
final class LaunchFindingTests: XCTestCase {
    private var folder: URL!
    private var backupFolder: URL { folder.appendingPathComponent("Backups", isDirectory: true) }
    private let notifications = NotificationCenter()

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
    }

    private func makeStore() -> LibraryStore {
        LibraryStore(folder: folder, backupStore: BackupStore(folder: backupFolder))
    }

    private func makeModel(_ store: LibraryStore) -> LibraryModel {
        LibraryModel(store: store, copies: CopyFolder(in: folder), notifications: notifications)
    }

    private func wait(for what: String, timeout: TimeInterval = 15, until isDone: () -> Bool) {
        let end = Date(timeIntervalSinceNow: timeout)
        while !isDone(), Date() < end {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
        }
        XCTAssertTrue(isDone(), "Timed out waiting for: \(what)")
    }

    private func makePDF(_ name: String = "Notes.pdf") throws -> URL {
        let url = folder.appendingPathComponent(name)
        try TestPDFs.data(pages: 2).write(to: url)
        return url
    }

    private func open(_ url: URL, in model: LibraryModel) throws -> DocumentSession {
        model.open(url: url)
        wait(for: "opened") { model.openSession != nil || model.errorMessage != nil }
        return try XCTUnwrap(model.openSession, model.errorMessage ?? "Nothing opened")
    }

    private func write(in session: DocumentSession, y: CGFloat = 400) throws {
        let page = try XCTUnwrap(session.engine.document.page(at: 0))
        let stroke = TestPDFs.stroke(from: CGPoint(x: 72, y: y), to: CGPoint(x: 300, y: y + 20))
        session.inkDidChange(on: page, drawing: PKDrawing(strokes: session.ink.lift(page).strokes + [stroke]))
    }

    private func strokes(in url: URL) throws -> Int {
        let document = try XCTUnwrap(PDFDocument(url: url), "No PDF at \(url.path)")
        return InkStore().lift(try XCTUnwrap(document.page(at: 0))).strokes.count
    }

    /// Takes away the folder the open PDF is in, so nothing can be saved there.
    private func breakSaving(of session: DocumentSession) throws {
        try FileManager.default.removeItem(at: URL(fileURLWithPath: session.pathKey).deletingLastPathComponent())
    }

    func testAFailedLastSaveKeepsYourVersionAsABackup() throws {
        let store = makeStore()
        let model = makeModel(store)
        let session = try open(makePDF(), in: model)
        try write(in: session)
        try breakSaving(of: session)
        model.close(session)
        wait(for: "closed") { model.openSession == nil }
        let mine = try XCTUnwrap(model.backups.first { $0.displayName == "Notes (my edits).pdf" })
        XCTAssertEqual(mine.holdsEdits, true)
        XCTAssertEqual(try strokes(in: model.backupURL(mine)), 1, "The backup is missing the new ink")
        XCTAssertTrue(model.backups.contains { $0.displayName == "Notes.pdf" }, "The original's backup is gone")
        XCTAssertTrue(try XCTUnwrap(model.errorMessage).contains("under Backups"))
        XCTAssertFalse(store.isOpen(session.pathKey))
    }

    func testThePDFStaysOpenWhenYourVersionCanBeKeptNowhere() throws {
        let store = makeStore()
        let model = makeModel(store)
        let session = try open(makePDF(), in: model)
        try write(in: session)
        try breakSaving(of: session)
        try FileManager.default.removeItem(at: backupFolder)
        model.close(session)
        wait(for: "asked") { session.asksBeforeLosingEdits }
        XCTAssertTrue(model.openSession === session)
        XCTAssertTrue(store.isOpen(session.pathKey))
        try write(in: session, y: 500)
        let data = try XCTUnwrap(session.exportData())
        let copy = folder.appendingPathComponent("Copy.pdf")
        try data.write(to: copy)
        XCTAssertEqual(try strokes(in: copy), 2, "Ink from before or after the failed close is missing")
        model.closeWithoutSaving(session)
        XCTAssertNil(model.openSession)
        XCTAssertFalse(store.isOpen(session.pathKey))
    }

    func testACloseThatFailsOnceWorksOnceThereIsRoom() throws {
        let model = makeModel(makeStore())
        let session = try open(makePDF(), in: model)
        try write(in: session)
        let home = URL(fileURLWithPath: session.pathKey).deletingLastPathComponent()
        try breakSaving(of: session)
        try FileManager.default.removeItem(at: backupFolder)
        model.close(session)
        wait(for: "asked") { session.asksBeforeLosingEdits }
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        model.close(session)
        wait(for: "closed") { model.openSession == nil }
        XCTAssertEqual(try strokes(in: URL(fileURLWithPath: session.pathKey)), 1)
        XCTAssertNil(model.errorMessage)
    }

    private func lock(_ file: URL, _ isLocked: Bool = true) throws {
        try FileManager.default.setAttributes([.immutable: isLocked], ofItemAtPath: file.path)
    }

    func testABackupThatCannotBeListedIsKeptAndStillShows() throws {
        let backups = BackupStore(folder: backupFolder)
        let list = backupFolder.appendingPathComponent("index.json")
        for contents in ["[]", "[{"] {
            try Data(contents.utf8).write(to: list)
            try lock(list)
            defer { try? lock(list, false) }
            let data = TestPDFs.data(pages: 1)
            let backup = try XCTUnwrap(backups.makeBackup(of: data, displayName: "Notes.pdf"))
            XCTAssertEqual(backup.isUnlisted, true)
            XCTAssertEqual(try Data(contentsOf: backups.url(for: backup)), data)
            XCTAssertEqual(backups.entries().map(\.id), [backup.id])
            XCTAssertEqual(try Data(contentsOf: list), Data(contents.utf8))
            backups.discard(backup)
            XCTAssertEqual(backups.entries(), [])
        }
    }

    func testNotesAreKeptWhenAWindowClosesAndTheBackupListCannotBeSaved() throws {
        let store = makeStore()
        let model = makeModel(store)
        let session = try open(makePDF(), in: model)
        try write(in: session)
        try breakSaving(of: session)
        let list = backupFolder.appendingPathComponent("index.json")
        try lock(list)
        defer { try? lock(list, false) }
        model.windowClosed()
        wait(for: "unlocked") { !store.isOpen(session.pathKey) }
        let mine = try XCTUnwrap(store.backups.first { $0.isUnlisted == true }, "The notes were dropped")
        XCTAssertEqual(try strokes(in: store.backupStore.url(for: mine)), 1)
    }

    private func keptLists() throws -> [URL] {
        try FileManager.default.contentsOfDirectory(at: backupFolder, includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent.hasPrefix("index-kept-") }
    }

    func testBackupsStayInTheLibraryWhenTheirListCannotBeRead() throws {
        let earlier = BackupStore(folder: backupFolder)
        let mine = try XCTUnwrap(earlier.makeBackup(of: TestPDFs.data(pages: 1), displayName: "Thesis (my edits).pdf", holdsEdits: true))
        let unreadable = Data("[{\"id\":".utf8)
        try unreadable.write(to: backupFolder.appendingPathComponent("index.json"))

        let store = makeStore()
        XCTAssertEqual(store.backups.map(\.id), [mine.id])
        XCTAssertEqual(store.backups.map(\.kind), ["Backup"])
        let model = makeModel(store)
        let session = try open(makePDF(), in: model)
        XCTAssertNotNil(session.backup)
        XCTAssertEqual(store.backups.map(\.id), [mine.id])
        model.close(session)
        wait(for: "closed") { model.openSession == nil }
        XCTAssertEqual(store.backups.map(\.id), [mine.id])
        XCTAssertEqual(try keptLists().map { try Data(contentsOf: $0) }, [unreadable])
    }

    func testBackupsGetTheirNamesBackOnceTheListCanBeRead() throws {
        let earlier = BackupStore(folder: backupFolder)
        let mine = try XCTUnwrap(earlier.makeBackup(of: TestPDFs.data(pages: 1), displayName: "Thesis (my edits).pdf", holdsEdits: true))
        let discarded = try XCTUnwrap(earlier.makeBackup(of: TestPDFs.data(pages: 1), displayName: "Old.pdf"))
        let list = backupFolder.appendingPathComponent("index.json")
        let readable = try Data(contentsOf: list)
        try Data("[{".utf8).write(to: list)
        let backups = BackupStore(folder: backupFolder)
        let new = try XCTUnwrap(backups.makeBackup(of: TestPDFs.data(pages: 1), displayName: "New.pdf"))
        backups.discard(discarded)
        let kept = try keptLists()
        try readable.write(to: XCTUnwrap(kept.first))

        let reopened = BackupStore(folder: backupFolder)
        XCTAssertEqual(reopened.entries().map(\.id), [new.id, mine.id])
        XCTAssertEqual(reopened.entries().map(\.displayName), ["New.pdf", "Thesis (my edits).pdf"])
        XCTAssertEqual(reopened.entries().map(\.kind), ["Original", "Your version"])
        XCTAssertEqual(try keptLists(), [])
    }

    func testBackupsListedByEarlierVersionsStillShow() throws {
        let old = #"[{"id":"6F9619FF-8B86-D011-B42D-00CF4FC964FF","displayName":"Notes.pdf","createdAt":0}]"#
        let entries = try JSONDecoder().decode([BackupEntry].self, from: Data(old.utf8))
        XCTAssertEqual(entries.first?.displayName, "Notes.pdf")
        XCTAssertNil(entries.first?.holdsEdits)
    }

    func testATemporaryCopyMovesIntoInkfoldsFolder() throws {
        let store = makeStore()
        let model = makeModel(store)
        let arrived = try makePDF()
        let session = try open(arrived, in: model)
        XCTAssertFalse(FileManager.default.fileExists(atPath: arrived.path), "The copy is still in the temporary folder")
        let record = try XCTUnwrap(model.index.records.first)
        XCTAssertEqual(model.index.records.count, 1)
        XCTAssertEqual(record.displayName, "Notes.pdf")
        XCTAssertTrue(FileSource.isKeptCopy(path: record.pathKey), record.pathKey)
        XCTAssertEqual(record.pathKey, session.pathKey)
        let listed = try DocumentFile.resolve(bookmark: record.bookmark, name: record.displayName)
        XCTAssertEqual(DocumentFile(url: listed).pathKey, record.pathKey, "The bookmark points somewhere else")
        XCTAssertEqual(session.copyState, .localOnly, "The copy banner and Save back are gone")
        try write(in: session)
        model.close(session)
        wait(for: "closed") { model.openSession == nil }
        XCTAssertEqual(try strokes(in: listed), 1)
        model.open(record)
        wait(for: "reopened") { model.openSession != nil }
        XCTAssertEqual(model.index.records.map(\.id), [record.id])
    }

    func testACopyListedBeforeThisKeepsItsRecord() throws {
        let store = makeStore()
        let url = try makePDF()
        let file = DocumentFile(url: url)
        store.change { index in
            let record = index.recordOpen(displayName: "Notes.pdf", pathKey: file.pathKey, bookmark: file.makeBookmark() ?? Data(), source: .thisDevice)
            index.update(record.id) { $0.isPinned = true; $0.lastPageIndex = 1 }
        }
        let model = makeModel(store)
        let before = try XCTUnwrap(model.index.records.first)
        model.open(before)
        wait(for: "opened") { model.openSession != nil }
        XCTAssertEqual(model.index.records.map(\.id), [before.id])
        XCTAssertEqual(model.index.records.first?.isPinned, true)
        XCTAssertEqual(model.openSession?.currentPageIndex, 1)
        XCTAssertTrue(FileSource.isKeptCopy(path: try XCTUnwrap(model.index.records.first).pathKey))
    }

    func testAKeptCopyIsFoundAfterTheAppFolderMoves() throws {
        let copies = CopyFolder(in: folder)
        let place = copies.keep(try makePDF())
        let inside = place.pathComponents.suffix(3).joined(separator: "/")
        let record = DocumentRecord(displayName: "Notes.pdf", pathKey: "/var/mobile/OLD/Library/Application Support/\(inside)", bookmark: Data(), source: .thisDevice)
        XCTAssertEqual(try copies.url(for: record).path, place.path)
    }

    func testRemovingAKeptCopyDeletesOnlyThatCopy() throws {
        let model = makeModel(makeStore())
        let first = try open(makePDF("First.pdf"), in: model)
        model.close(first)
        wait(for: "closed") { model.openSession == nil }
        let second = try open(makePDF("Second.pdf"), in: model)
        model.remove(try XCTUnwrap(model.index.record(second.recordID)))
        XCTAssertNotNil(model.errorMessage, "A copy open on screen was deleted")
        XCTAssertNotNil(model.index.record(second.recordID))
        let record = try XCTUnwrap(model.index.record(first.recordID))
        XCTAssertTrue(model.removingDeletes(record))
        model.remove(record)
        XCTAssertNil(model.index.record(first.recordID))
        XCTAssertFalse(FileManager.default.fileExists(atPath: first.pathKey))
        XCTAssertTrue(FileManager.default.fileExists(atPath: second.pathKey))
    }

    func testRemovingAPDFFromElsewhereLeavesTheFile() throws {
        let store = makeStore()
        let url = try makePDF()
        store.change { $0.recordOpen(displayName: "Notes.pdf", pathKey: url.path, bookmark: Data(), source: .files) }
        let model = makeModel(store)
        let record = try XCTUnwrap(model.index.records.first)
        XCTAssertFalse(model.removingDeletes(record))
        model.remove(record)
        XCTAssertTrue(model.index.records.isEmpty)
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
    }

    /// Counts the background time asked for and given back.
    private final class TimeKeeper {
        var given: [UIBackgroundTaskIdentifier] = []
        var returned: [UIBackgroundTaskIdentifier] = []
        var expire: (() -> Void)?

        var tasks: BackgroundTasks {
            BackgroundTasks(
                begin: { [self] _, expired in
                    expire = expired
                    given.append(UIBackgroundTaskIdentifier(rawValue: given.count + 1))
                    return given[given.count - 1]
                },
                end: { [self] in returned.append($0) }
            )
        }
    }

    func testLeavingTheAppHoldsBackgroundTimeUntilTheSaveIsDone() throws {
        let model = makeModel(makeStore())
        defer { withExtendedLifetime(model) {} }
        let session = try open(makePDF(), in: model)
        let time = TimeKeeper()
        session.backgroundTasks = time.tasks
        try write(in: session)
        session.leaveApp(inBackground: false)
        XCTAssertTrue(time.given.isEmpty, "Losing focus alone isn't leaving the app")
        session.leaveApp(inBackground: true)
        XCTAssertEqual(session.saveState, .saving)
        XCTAssertEqual(time.given.count, 1)
        XCTAssertTrue(time.returned.isEmpty, "The time was given back before the save was done")
        wait(for: "saved") { session.saveState == .saved }
        XCTAssertEqual(time.returned, time.given)
        XCTAssertEqual(try strokes(in: URL(fileURLWithPath: session.pathKey)), 1)
    }

    func testBackgroundTimeIsGivenBackOnceWhenItRunsOut() throws {
        let model = makeModel(makeStore())
        defer { withExtendedLifetime(model) {} }
        let session = try open(makePDF(), in: model)
        let time = TimeKeeper()
        session.backgroundTasks = time.tasks
        try write(in: session)
        session.leaveApp(inBackground: true)
        time.expire?()
        XCTAssertEqual(time.returned, time.given)
        wait(for: "saved") { session.saveState == .saved }
        XCTAssertEqual(time.returned, time.given, "The time was given back twice")
    }

    func testClosingTheWindowSavesAndUnlocksThePDF() throws {
        let store = makeStore()
        let model = makeModel(store)
        let window = NSObject()
        model.watch(window)
        let session = try open(makePDF(), in: model)
        try write(in: session)
        notifications.post(name: UIScene.didDisconnectNotification, object: NSObject())
        XCTAssertTrue(model.openSession === session, "Another window closing closed this PDF")
        notifications.post(name: UIScene.didDisconnectNotification, object: window)
        XCTAssertNil(model.openSession)
        wait(for: "unlocked") { !store.isOpen(session.pathKey) }
        XCTAssertEqual(try strokes(in: URL(fileURLWithPath: session.pathKey)), 1)
        XCTAssertTrue(store.backups.isEmpty, "The original's backup was left behind")
        let other = makeModel(store)
        other.open(try XCTUnwrap(store.index.records.first))
        wait(for: "opened again") { other.openSession != nil || other.errorMessage != nil }
        XCTAssertNil(other.errorMessage)
    }

    func testAWindowThatClosesWhileSavingFailsKeepsYourVersionOnce() throws {
        let store = makeStore()
        let model = makeModel(store)
        let session = try open(makePDF(), in: model)
        try write(in: session)
        try breakSaving(of: session)
        model.close(session)
        model.windowClosed()
        wait(for: "unlocked") { !store.isOpen(session.pathKey) }
        XCTAssertEqual(store.backups.filter { $0.displayName == "Notes (my edits).pdf" }.count, 1)
    }

    func testAPDFIsUnlockedWhenItsLibraryGoesAway() throws {
        let store = makeStore()
        var model: LibraryModel? = makeModel(store)
        let path = try autoreleasepool { try open(makePDF(), in: XCTUnwrap(model)).pathKey }
        XCTAssertTrue(store.isOpen(path))
        model = nil
        wait(for: "unlocked") { !store.isOpen(path) }
        XCTAssertTrue(store.backups.isEmpty)
    }

    func testMenuLinksComeOnlyFromRealAddresses() {
        let links = AppLinks(privacyPage: "example.com/inkfold/privacy", supportEmail: "support@example.com")
        XCTAssertEqual(links.privacyPolicy?.absoluteString, "https://example.com/inkfold/privacy")
        XCTAssertEqual(links.supportMail?.absoluteString, "mailto:support@example.com?subject=Inkfold%20support")
        XCTAssertFalse(links.isEmpty)
        for empty in [nil, "", " ", "$(INKFOLD_PRIVACY_PAGE)", "https:"] {
            XCTAssertTrue(AppLinks(privacyPage: empty, supportEmail: empty).isEmpty, "\(empty ?? "nil") became a link")
        }
    }

    func testTheLinkSettingsReachTheApp() {
        for key in ["InkfoldPrivacyPage", "InkfoldSupportEmail"] {
            let value = Bundle.main.object(forInfoDictionaryKey: key) as? String
            XCTAssertNotNil(value, "\(key) is missing from Info.plist")
            XCTAssertFalse(value?.contains("$") ?? false, "\(key) didn't resolve: \(value ?? "")")
        }
    }
}
