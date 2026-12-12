import XCTest
@testable import InkfoldCore

final class AdPolicyTests: XCTestCase {
    func testTheLibraryBannerIsTheOnlyPlacement() {
        XCTAssertEqual(AdPlacement.allCases, [.libraryBanner])
    }

    func testBannerShowsOnlyAfterTheFirstLaunchWithFilesInTheLibrary() {
        XCTAssertTrue(AdPolicy.showsBanner(at: .libraryBanner, adsEnabled: true, libraryIsEmpty: false, launchCount: 2))
        XCTAssertFalse(AdPolicy.showsBanner(at: .libraryBanner, adsEnabled: true, libraryIsEmpty: false, launchCount: 1))
        XCTAssertFalse(AdPolicy.showsBanner(at: .libraryBanner, adsEnabled: true, libraryIsEmpty: true, launchCount: 5))
        XCTAssertFalse(AdPolicy.showsBanner(at: .libraryBanner, adsEnabled: false, libraryIsEmpty: false, launchCount: 5))
    }

    func testRoomIsKeptWhileLoadingAndGivenBackOnFailure() {
        XCTAssertEqual(AdPolicy.containerHeight(for: .loading), 66)
        XCTAssertEqual(AdPolicy.containerHeight(for: .loaded(height: 90)), 90)
        XCTAssertEqual(AdPolicy.containerHeight(for: .failed), 0)
    }

    func testLibraryRowNamesALocalCopy() {
        let home = "/var/mobile/Containers/Data/Application/ABC"
        let copy = DocumentRecord(displayName: "Notes.pdf", pathKey: home + "/Documents/Inbox/Notes.pdf", bookmark: Data(), source: .thisDevice)
        let drive = DocumentRecord(displayName: "Notes.pdf", pathKey: "/private/var/mobile/Library/CloudStorage/GoogleDrive/Notes.pdf", bookmark: Data(), source: .googleDrive)
        XCTAssertEqual(FileSource.listLabel(for: copy, appContainerPath: home), "This iPad (copy)")
        XCTAssertEqual(FileSource.listLabel(for: drive, appContainerPath: home), "Google Drive")
    }
}
