import GoogleMobileAds
import InkfoldCore
import os
import SwiftUI
import UserMessagingPlatform

/// Asks for ad consent where the law needs it, keeps a way back to that choice, and starts
/// Google's ads SDK once for the whole app.
@MainActor
final class AdsController: ObservableObject {
    enum Mode: Equatable {
        case off
        case placeholder
        case live(AdConfiguration)
    }

    /// The parts of Google's consent flow that can fail.
    enum ConsentStep: String {
        case infoUpdate = "Updating consent info"
        case form = "Loading or showing the consent form"
        case privacyOptions = "Showing the ad privacy choices"
    }

    static let shared = AdsController()
    nonisolated private static let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "Inkfold", category: "ads")
    private static let launchCountKey = "launchCount"

    @Published private(set) var canShowAds = false
    @Published private(set) var showsPrivacyOptions = false
    let mode: Mode
    private var hasRequestedConsentInfo = false
    private var isConsentInfoReady = false
    private var wantsBanner = false
    private var hasOfferedConsentForm = false
    private var hasStartedSDK = false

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

    /// Checks consent once per launch, and offers Google's consent form only at the
    /// first Library visit that can carry a banner, never over an open document.
    func libraryAppeared(bannerEligible: Bool) {
        switch mode {
        case .off:
            return
        case .placeholder:
            canShowAds = true
            showsPrivacyOptions = true
        case .live:
            if !hasRequestedConsentInfo {
                hasRequestedConsentInfo = true
                ConsentInformation.shared.requestConsentInfoUpdate(with: RequestParameters()) { [weak self] error in
                    Self.log(error, during: .infoUpdate)
                    Task { @MainActor in self?.consentInfoArrived() }
                }
            }
            wantsBanner = bannerEligible
            guard bannerEligible else { return }
            applyConsent()
            if isConsentInfoReady {
                offerConsentForm()
            }
        }
    }

    /// Opens Google's form for changing ad consent, for people in regions that require it.
    func presentPrivacyOptions() {
        guard case .live = mode else { return }
        ConsentForm.presentPrivacyOptionsForm(from: Self.topViewController()) { [weak self] error in
            Self.log(error, during: .privacyOptions)
            Task { @MainActor in self?.applyConsent() }
        }
    }

    /// Writes a consent failure to the device log, where Console shows it for
    /// TestFlight builds. Nothing in it identifies the person.
    nonisolated private static func log(_ error: Error?, during step: ConsentStep) {
        guard let message = failureMessage(for: error, during: step) else { return }
        logger.error("\(message, privacy: .public)")
    }

    nonisolated static func failureMessage(for error: Error?, during step: ConsentStep) -> String? {
        guard let error = error as NSError? else { return nil }
        return "\(step.rawValue) failed: \(error.localizedDescription) (\(error.domain) \(error.code))"
    }

    /// A request for a non-personalised ad.
    static func makeRequest() -> Request {
        let request = Request()
        let extras = Extras()
        extras.additionalParameters = AdPolicy.requestParameters
        request.register(extras)
        return request
    }

    private func consentInfoArrived() {
        isConsentInfoReady = true
        refreshPrivacyOptions()
        if wantsBanner {
            offerConsentForm()
        }
    }

    private func offerConsentForm() {
        guard !hasOfferedConsentForm else { return }
        hasOfferedConsentForm = true
        ConsentForm.loadAndPresentIfRequired(from: Self.topViewController()) { [weak self] error in
            Self.log(error, during: .form)
            Task { @MainActor in self?.applyConsent() }
        }
    }

    /// Starts the ads SDK once consent allows it, and takes the banner away if consent is withdrawn.
    private func applyConsent() {
        refreshPrivacyOptions()
        guard ConsentInformation.shared.canRequestAds else {
            canShowAds = false
            return
        }
        if !hasStartedSDK {
            hasStartedSDK = true
            MobileAds.shared.start(completionHandler: nil)
        }
        canShowAds = true
    }

    private func refreshPrivacyOptions() {
        showsPrivacyOptions = ConsentInformation.shared.privacyOptionsRequirementStatus == .required
    }

    private static func topViewController() -> UIViewController? {
        var controller = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first(where: \.isKeyWindow)?
            .rootViewController
        while let presented = controller?.presentedViewController {
            controller = presented
        }
        return controller
    }
}
