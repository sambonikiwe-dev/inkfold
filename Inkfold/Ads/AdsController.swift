import GoogleMobileAds
import InkfoldCore
import SwiftUI
import UserMessagingPlatform

/// Asks for ad consent where the law needs it, then starts Google's ads SDK once for the whole app.
@MainActor
final class AdsController: ObservableObject {
    enum Mode: Equatable {
        case off
        case placeholder
        case live(AdConfiguration)
    }

    static let shared = AdsController()
    private static let launchCountKey = "launchCount"

    @Published private(set) var canShowAds = false
    let mode: Mode
    private var hasStarted = false

    init(bundle: Bundle = .main, processInfo: ProcessInfo = .processInfo) {
        let configuration = AdConfiguration(
            appID: bundle.object(forInfoDictionaryKey: "GADApplicationIdentifier") as? String,
            bannerUnitID: bundle.object(forInfoDictionaryKey: "InkfoldBannerUnitID") as? String
        )
        mode = Self.mode(for: configuration, processInfo: processInfo)
    }

    /// Unit tests and screen tests never reach the network for ads; screen tests see a stand-in instead.
    static func mode(for configuration: AdConfiguration?, processInfo: ProcessInfo) -> Mode {
        #if DEBUG
        if processInfo.arguments.contains(UITestFixture.adPlaceholderArgument) {
            return .placeholder
        }
        #endif
        if processInfo.environment["XCTestConfigurationFilePath"] != nil {
            return .off
        }
        guard let configuration else { return .off }
        return .live(configuration)
    }

    /// Counts app launches, so the first launch can stay free of ads.
    static func recordLaunch(defaults: UserDefaults = .standard) {
        defaults.set(defaults.integer(forKey: launchCountKey) + 1, forKey: launchCountKey)
    }

    /// Screen tests count as a returning user, because a fresh simulator is always on its first launch.
    func showsLibraryBanner(libraryIsEmpty: Bool, defaults: UserDefaults = .standard) -> Bool {
        let launchCount = mode == .placeholder ? Int.max : defaults.integer(forKey: Self.launchCountKey)
        return AdPolicy.showsLibraryBanner(libraryIsEmpty: libraryIsEmpty, launchCount: launchCount)
    }

    var bannerUnitID: String? {
        if case .live(let configuration) = mode {
            return configuration.bannerUnitID
        }
        return nil
    }

    func start() {
        guard !hasStarted else { return }
        hasStarted = true
        switch mode {
        case .off:
            return
        case .placeholder:
            canShowAds = true
        case .live:
            startIfConsented()
            ConsentInformation.shared.requestConsentInfoUpdate(with: RequestParameters()) { [weak self] _ in
                Task { @MainActor in
                    ConsentForm.loadAndPresentIfRequired(from: nil) { _ in
                        Task { @MainActor in self?.startIfConsented() }
                    }
                }
            }
        }
    }

    /// A request for a non-personalised ad.
    static func makeRequest() -> Request {
        let request = Request()
        let extras = Extras()
        extras.additionalParameters = AdPolicy.requestParameters
        request.register(extras)
        return request
    }

    private func startIfConsented() {
        guard !canShowAds, ConsentInformation.shared.canRequestAds else { return }
        MobileAds.shared.start(completionHandler: nil)
        canShowAds = true
    }
}
