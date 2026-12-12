import GoogleMobileAds
import InkfoldCore
import SwiftUI

/// Google's public test IDs. Real Inkfold IDs replace these once the AdMob
/// account exists; the app ID lives in Config/Info.plist as GADApplicationIdentifier.
enum AdUnits {
    static let libraryBanner = "ca-app-pub-3940256099942544/2435281174"
}

/// Starts the ads SDK and counts launches, and keeps ads out of test runs so
/// tests never wait on the network.
enum Ads {
    static let disableArgument = "-InkfoldNoAds"
    private static let launchCountKey = "launchCount"

    static var isEnabled: Bool {
        let process = ProcessInfo.processInfo
        return !process.arguments.contains(disableArgument)
            && process.environment["XCTestConfigurationFilePath"] == nil
    }

    static var launchCount: Int {
        UserDefaults.standard.integer(forKey: launchCountKey)
    }

    static func appDidLaunch() {
        UserDefaults.standard.set(launchCount + 1, forKey: launchCountKey)
        if isEnabled {
            MobileAds.shared.start()
        }
    }
}

/// The one ad in Inkfold: a banner pinned to the bottom of the Library, in a box
/// that keeps its height while loading and folds away if no ad comes.
struct LibraryAdBanner: View {
    @State private var state: AdBannerState = .loading

    private static let labelWidth: CGFloat = 32

    var body: some View {
        let height = CGFloat(AdPolicy.containerHeight(for: state))
        VStack(spacing: 0) {
            Divider()
            GeometryReader { proxy in
                let bannerWidth = max(proxy.size.width - Self.labelWidth, 0)
                HStack(alignment: .top, spacing: 0) {
                    Text("Ad")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(8)
                        .frame(width: Self.labelWidth, alignment: .topLeading)
                    if bannerWidth > 0 {
                        BannerContainer(width: bannerWidth, state: $state)
                            .id(Int(bannerWidth))
                            .frame(width: bannerWidth)
                    }
                }
            }
        }
        .frame(height: height)
        .opacity(height > 0 ? 1 : 0)
        .background(Color(uiColor: .systemBackground))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("libraryAdBanner")
    }
}

/// Hosts the banner in a view controller so a tap on the ad can present
/// Google's page over the Library.
private struct BannerContainer: UIViewControllerRepresentable {
    let width: CGFloat
    @Binding var state: AdBannerState

    func makeCoordinator() -> Coordinator {
        Coordinator(state: $state)
    }

    func makeUIViewController(context: Context) -> UIViewController {
        let controller = UIViewController()
        let banner = BannerView(adSize: largeAnchoredAdaptiveBanner(width: width))
        banner.adUnitID = AdUnits.libraryBanner
        banner.rootViewController = controller
        banner.delegate = context.coordinator
        banner.translatesAutoresizingMaskIntoConstraints = false
        controller.view.addSubview(banner)
        NSLayoutConstraint.activate([
            banner.topAnchor.constraint(equalTo: controller.view.topAnchor),
            banner.centerXAnchor.constraint(equalTo: controller.view.centerXAnchor)
        ])
        banner.load(Request())
        return controller
    }

    func updateUIViewController(_ controller: UIViewController, context: Context) {}

    final class Coordinator: NSObject, BannerViewDelegate {
        private let state: Binding<AdBannerState>

        init(state: Binding<AdBannerState>) {
            self.state = state
        }

        func bannerViewDidReceiveAd(_ bannerView: BannerView) {
            state.wrappedValue = .loaded(height: Double(bannerView.adSize.size.height))
        }

        func bannerView(_ bannerView: BannerView, didFailToReceiveAdWithError error: Error) {
            state.wrappedValue = .failed
        }
    }
}
