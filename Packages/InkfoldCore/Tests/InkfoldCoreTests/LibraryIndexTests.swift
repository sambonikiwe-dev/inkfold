import XCTest
import CoreGraphics
@testable import InkfoldCore

final class LibraryIndexTests: XCTestCase {
    func testReopeningTheSameFileUpdatesItsRecord() {
        var index = LibraryIndex()
        let first = index.recordOpen(displayName: "Week 1.pdf", pathKey: "/a/Week 1.pdf", bookmark: Data([1]), source: .files, at: Date(timeIntervalSince1970: 10))
        index.update(first.id) { $0.lastPageIndex = 4; $0.isPinned = true }
        let again = index.recordOpen(displayName: "Week 1.pdf", pathKey: "/a/Week 1.pdf", bookmark: Data([2]), source: .oneDrive, at: Date(timeIntervalSince1970: 20))
        XCTAssertEqual(index.records.count, 1)
        XCTAssertEqual(again.id, first.id)
        XCTAssertEqual(again.lastPageIndex, 4)
        XCTAssertTrue(again.isPinned)
        XCTAssertEqual(again.bookmark, Data([2]))
        XCTAssertEqual(again.source, .oneDrive)
    }

    func testRecentsPinnedAndContinueReading() {
        var index = LibraryIndex()
        index.recordOpen(displayName: "B.pdf", pathKey: "b", bookmark: Data(), source: .files, at: Date(timeIntervalSince1970: 1))
        let a = index.recordOpen(displayName: "a.pdf", pathKey: "a", bookmark: Data(), source: .files, at: Date(timeIntervalSince1970: 2))
        index.update(a.id) { $0.isPinned = true }
        XCTAssertEqual(index.recents.map(\.pathKey), ["a", "b"])
        XCTAssertEqual(index.pinned.map(\.pathKey), ["a"])
        XCTAssertEqual(index.continueReading?.pathKey, "a")
    }

    func testSearchMatchesEveryWordIgnoringCaseAndAccents() {
        var index = LibraryIndex()
        index.recordOpen(displayName: "Opérations Management Notes.pdf", pathKey: "1", bookmark: Data(), source: .files)
        index.recordOpen(displayName: "Strategy reader.pdf", pathKey: "2", bookmark: Data(), source: .files)
        XCTAssertEqual(index.search("operations notes").map(\.pathKey), ["1"])
        XCTAssertEqual(index.search("  ").count, 2)
        XCTAssertTrue(index.search("finance").isEmpty)
    }

    func testPruningKeepsPinnedFiles() {
        var index = LibraryIndex(recentLimit: 2)
        let old = index.recordOpen(displayName: "old", pathKey: "old", bookmark: Data(), source: .files, at: Date(timeIntervalSince1970: 0))
        index.update(old.id) { $0.isPinned = true }
        for step in 1...4 {
            index.recordOpen(displayName: "f\(step)", pathKey: "f\(step)", bookmark: Data(), source: .files, at: Date(timeIntervalSince1970: Double(step)))
        }
        XCTAssertEqual(Set(index.records.map(\.pathKey)), ["old", "f3", "f4"])
    }

    func testSourceDetection() {
        XCTAssertEqual(FileSource.detect(path: "/private/var/mobile/Library/Mobile Documents/com~apple~CloudDocs/x.pdf"), .iCloudDrive)
        XCTAssertEqual(FileSource.detect(path: "/x/OneDrive - Example Company/x.pdf"), .oneDrive)
        XCTAssertEqual(FileSource.detect(path: "/x/Google Drive/My Drive/x.pdf"), .googleDrive)
        XCTAssertEqual(FileSource.detect(path: "/app/Documents/x.pdf", appContainerPath: "/app"), .thisDevice)
        XCTAssertEqual(FileSource.detect(path: "/File Provider Storage/x.pdf"), .files)
    }

    func testTheKnownPlaceIsNamedOnlyWhenThePathIsSure() {
        let app = "/var/mobile/Containers/Data/Application/ABC"
        func place(_ path: String) -> FileSource? {
            FileSource.knownPlace(path: path, appContainerPath: app)
        }
        XCTAssertEqual(place("/private/var/mobile/Library/Mobile Documents/com~apple~CloudDocs/x.pdf"), .iCloudDrive)
        XCTAssertEqual(place("/private/var/mobile/Library/CloudStorage/OneDrive-Personal/Notes/x.pdf"), .oneDrive)
        XCTAssertEqual(place("/private/var/mobile/Library/CloudStorage/GoogleDrive-me/My Drive/x.pdf"), .googleDrive)
        XCTAssertEqual(place("/private" + app + "/Documents/x.pdf"), .thisDevice)
        XCTAssertNil(place("/private/var/mobile/Containers/Shared/AppGroup/X/File Provider Storage/x.pdf"))
    }

    func testNamesSomeoneTypedNeverDecideTheKnownPlace() {
        let app = "/var/mobile/Containers/Data/Application/ABC"
        func place(_ path: String) -> FileSource? {
            FileSource.knownPlace(path: path, appContainerPath: app)
        }
        let storage = "/private/var/mobile/Containers/Shared/AppGroup/X/File Provider Storage"
        XCTAssertNil(place(storage + "/OneDrive guide.pdf"))
        XCTAssertNil(place(storage + "/Google Drive backup/x.pdf"))
        XCTAssertEqual(place(app + "/tmp/Inbox/OneDrive guide.pdf"), .thisDevice)
        XCTAssertEqual(place("/private/var/mobile/Library/CloudStorage/GoogleDrive-me/OneDrive copies/x.pdf"), .googleDrive)
    }

    func testKeptCopiesStayCopiesWhenTheAppFolderMoves() {
        let app = "/var/mobile/Containers/Data/Application/ABC"
        let kept = "/var/mobile/Containers/Data/Application/OLD/Library/Application Support/\(FileSource.keptCopiesFolder)/1/x.pdf"
        XCTAssertTrue(FileSource.isLocalCopy(path: kept, appContainerPath: app))
        XCTAssertFalse(FileSource.isTemporaryCopy(path: app + "/Library/Application Support/\(FileSource.keptCopiesFolder)/1/x.pdf", appContainerPath: app))
        XCTAssertTrue(FileSource.isTemporaryCopy(path: "/private" + app + "/Documents/Inbox/x.pdf", appContainerPath: app))
        XCTAssertTrue(FileSource.isTemporaryCopy(path: app + "/tmp/x.pdf", appContainerPath: app))
        XCTAssertFalse(FileSource.isLocalCopy(path: app + "/Documents/x.pdf", appContainerPath: app))
    }

    func testMovingAFileKeepsItsRecord() {
        var index = LibraryIndex()
        let first = index.recordOpen(displayName: "x.pdf", pathKey: "/tmp/x.pdf", bookmark: Data(), source: .thisDevice)
        index.update(first.id) { $0.lastPageIndex = 3; $0.isPinned = true }
        index.move(from: "/tmp/x.pdf", to: "/kept/x.pdf")
        let again = index.recordOpen(displayName: "x.pdf", pathKey: "/kept/x.pdf", bookmark: Data([1]), source: .thisDevice)
        XCTAssertEqual(again.id, first.id)
        XCTAssertEqual(again.lastPageIndex, 3)
        XCTAssertTrue(again.isPinned)
        XCTAssertEqual(index.records.count, 1)
    }

    func testPruningNeverDropsAKeptCopy() {
        var index = LibraryIndex(recentLimit: 1)
        let kept = "/app/\(FileSource.keptCopiesFolder)/1/x.pdf"
        index.recordOpen(displayName: "x", pathKey: kept, bookmark: Data(), source: .thisDevice, at: Date(timeIntervalSince1970: 0))
        for step in 1...3 {
            index.recordOpen(displayName: "f\(step)", pathKey: "f\(step)", bookmark: Data(), source: .files, at: Date(timeIntervalSince1970: Double(step)))
        }
        XCTAssertEqual(Set(index.records.map(\.pathKey)), [kept, "f3"])
    }

    func testProgressText() {
        let record = DocumentRecord(displayName: "x", pathKey: "x", bookmark: Data(), source: .files, lastPageIndex: 2, pageCount: 10)
        XCTAssertEqual(record.progressText, "Page 3 of 10")
    }
}
