import XCTest
@testable import InkfoldCore

final class AdPolicyTests: XCTestCase {
    func testOnlyTheLibraryShowsABanner() {
        let screens = AppScreen.allCases.filter { AdPolicy.allowsBanner(on: $0) }
        XCTAssertEqual(screens, [.library])
    }

    func testAdsAreRequestedNonPersonalised() {
        XCTAssertEqual(AdPolicy.requestParameters["npa"], "1")
    }

    func testGoogleTestIDsAreValidAndMarkedAsTest() throws {
        let config = try XCTUnwrap(AdConfiguration(appID: AdConfiguration.googleTestAppID, bannerUnitID: AdConfiguration.googleTestBannerID))
        XCTAssertTrue(config.usesTestAds)
    }

    func testRealIDsAreNotTest() throws {
        let config = try XCTUnwrap(AdConfiguration(appID: "ca-app-pub-1234567890123456~1234567890", bannerUnitID: "ca-app-pub-1234567890123456/0987654321"))
        XCTAssertFalse(config.usesTestAds)
    }

    func testMissingOrMalformedIDsGiveNoConfiguration() {
        XCTAssertNil(AdConfiguration(appID: nil, bannerUnitID: AdConfiguration.googleTestBannerID))
        XCTAssertNil(AdConfiguration(appID: "$(INKFOLD_ADMOB_APP_ID)", bannerUnitID: AdConfiguration.googleTestBannerID))
        XCTAssertNil(AdConfiguration(appID: AdConfiguration.googleTestBannerID, bannerUnitID: AdConfiguration.googleTestBannerID))
        XCTAssertNil(AdConfiguration(appID: AdConfiguration.googleTestAppID, bannerUnitID: "ca-app-pub-123/456"))
        XCTAssertNil(AdConfiguration(appID: "ca-app-pub-12345678901234ab~1234567890", bannerUnitID: AdConfiguration.googleTestBannerID))
    }

    func testBannerShowsOnlyAfterTheFirstLaunchWithFilesInTheLibrary() {
        XCTAssertTrue(AdPolicy.showsLibraryBanner(libraryIsEmpty: false, launchCount: 2))
        XCTAssertFalse(AdPolicy.showsLibraryBanner(libraryIsEmpty: false, launchCount: 1))
        XCTAssertFalse(AdPolicy.showsLibraryBanner(libraryIsEmpty: true, launchCount: 5))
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
