import Foundation

/// Every place an ad may appear. The reader, its sheets and popovers have no case
/// here, so nothing outside the Library can ask for one.
public enum AdPlacement: String, CaseIterable {
    case libraryBanner
}

/// Where the Library banner stands, from asking for an ad to showing or giving up.
public enum AdBannerState: Equatable {
    case loading
    case loaded(height: Double)
    case failed
}

/// When the Library banner shows and how much room it takes, so the list never
/// jumps while an ad loads and never shows an empty box when one fails.
public enum AdPolicy {
    public static let reservedBannerHeight: Double = 66

    /// Calm first screens: no banner on the first launch or while the Library is empty.
    public static func showsBanner(at placement: AdPlacement, adsEnabled: Bool, libraryIsEmpty: Bool, launchCount: Int) -> Bool {
        switch placement {
        case .libraryBanner:
            return adsEnabled && !libraryIsEmpty && launchCount > 1
        }
    }

    public static func containerHeight(for state: AdBannerState) -> Double {
        switch state {
        case .loading: return reservedBannerHeight
        case .loaded(let height): return max(height, 0)
        case .failed: return 0
        }
    }
}
