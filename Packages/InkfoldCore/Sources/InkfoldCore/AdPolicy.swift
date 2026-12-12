import Foundation

/// The screens Inkfold has, for deciding where an ad may appear.
public enum AppScreen: CaseIterable, Sendable {
    case library
    case reader
    case pages
    case research
}

/// Where the Library banner stands, from asking for an ad to showing or giving up.
public enum AdBannerState: Equatable, Sendable {
    case loading
    case loaded(height: Double)
    case failed
}

/// Where ads may show, when, and how they are requested.
public enum AdPolicy {
    public static let reservedBannerHeight: Double = 66

    /// Only the Library carries a banner, so nothing ever covers the page being written on.
    public static func allowsBanner(on screen: AppScreen) -> Bool {
        screen == .library
    }

    /// Calm first screens: no banner on the first launch or while the Library is empty.
    public static func showsLibraryBanner(libraryIsEmpty: Bool, launchCount: Int) -> Bool {
        !libraryIsEmpty && launchCount > 1
    }

    /// Keeps room while an ad loads so the list doesn't jump, and gives it back if none comes.
    public static func containerHeight(for state: AdBannerState) -> Double {
        switch state {
        case .loading: return reservedBannerHeight
        case .loaded(let height): return max(height, 0)
        case .failed: return 0
        }
    }

    /// Asks Google for non-personalised ads only.
    public static let requestParameters = ["npa": "1"]
}

/// The AdMob app and banner IDs the app was built with.
public struct AdConfiguration: Equatable, Sendable {
    public static let googleTestAppID = "ca-app-pub-3940256099942544~1458791347"
    public static let googleTestBannerID = "ca-app-pub-3940256099942544/2435281174"

    public let appID: String
    public let bannerUnitID: String

    /// Nil when either ID is missing, unexpanded or not in AdMob's format.
    public init?(appID: String?, bannerUnitID: String?) {
        guard let appID, let bannerUnitID,
              Self.isID(appID, separator: "~"), Self.isID(bannerUnitID, separator: "/")
        else { return nil }
        self.appID = appID
        self.bannerUnitID = bannerUnitID
    }

    /// True while the build still uses Google's test IDs, which never earn anything.
    public var usesTestAds: Bool {
        appID == Self.googleTestAppID || bannerUnitID == Self.googleTestBannerID
    }

    private static func isID(_ value: String, separator: Character) -> Bool {
        let prefix = "ca-app-pub-"
        guard value.hasPrefix(prefix) else { return false }
        let parts = value.dropFirst(prefix.count).split(separator: separator, omittingEmptySubsequences: false)
        guard parts.count == 2, parts[0].count == 16, parts[1].count == 10 else { return false }
        return parts.allSatisfy { $0.allSatisfy(\.isASCII) && $0.allSatisfy(\.isNumber) }
    }
}
