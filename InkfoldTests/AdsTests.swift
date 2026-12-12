import XCTest
@testable import Inkfold

final class AdsTests: XCTestCase {
    func testAdsUseGoogleTestIDsUntilTheAdMobAccountExists() throws {
        let testPublisher = "ca-app-pub-3940256099942544"
        XCTAssertTrue(AdUnits.libraryBanner.hasPrefix(testPublisher + "/"))
        let appID = try XCTUnwrap(Bundle.main.object(forInfoDictionaryKey: "GADApplicationIdentifier") as? String)
        XCTAssertTrue(appID.hasPrefix(testPublisher + "~"))
    }

    func testTestRunsNeverLoadAds() {
        XCTAssertFalse(Ads.isEnabled)
    }
}
