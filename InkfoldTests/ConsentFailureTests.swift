import XCTest
@testable import Inkfold

/// A broken ad consent setup leaves a message in the device log.
final class ConsentFailureTests: XCTestCase {
    func testAFailureNamesTheStepAndTheError() throws {
        let error = NSError(domain: "com.google.user_messaging_platform", code: 3, userInfo: [NSLocalizedDescriptionKey: "No form is published"])
        let message = try XCTUnwrap(AdsController.failureMessage(for: error, during: .form))
        XCTAssertEqual(message, "Loading or showing the consent form failed: No form is published (com.google.user_messaging_platform 3)")
    }

    func testNoFailureLeavesNoMessage() {
        XCTAssertNil(AdsController.failureMessage(for: nil, during: .infoUpdate))
    }
}
