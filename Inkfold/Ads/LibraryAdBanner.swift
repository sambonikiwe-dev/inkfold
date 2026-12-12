import GoogleMobileAds
import SwiftUI

/// The one ad in Inkfold: a banner along the bottom of the Library, sized to the screen's width.
struct LibraryAdBanner: View {
    @ObservedObject var ads: AdsController
    @State private var width: CGFloat = 0

    var body: some View {
        content
            .frame(maxWidth: .infinity)
            .background {
                GeometryReader { proxy in
                    Color.clear
                        .onAppear { width = proxy.size.width }
                        .onChange(of: proxy.size.width) { _, newWidth in width = newWidth }
                }
            }
    }

    @ViewBuilder
    private var content: some View {
        if ads.canShowAds {
            switch ads.mode {
            case .live:
                if let unitID = ads.bannerUnitID, width > 0 {
                    let size = currentOrientationAnchoredAdaptiveBanner(width: width)
                    BannerAdView(unitID: unitID, adSize: size)
                        .frame(width: size.size.width, height: size.size.height)
                        .frame(maxWidth: .infinity)
                        .background(.bar)
                        .accessibilityElement(children: .contain)
                        .accessibilityIdentifier("Ad banner")
                }
            case .placeholder:
                Text("Advertisement")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(.bar)
                    .accessibilityIdentifier("Ad banner")
            case .off:
                EmptyView()
            }
        }
    }
}

/// Wraps Google's banner view and reloads it when the width changes, as on rotation.
private struct BannerAdView: UIViewRepresentable {
    let unitID: String
    let adSize: AdSize

    func makeUIView(context: Context) -> BannerView {
        let banner = BannerView(adSize: adSize)
        banner.adUnitID = unitID
        banner.rootViewController = Self.rootViewController()
        banner.load(AdsController.makeRequest())
        return banner
    }

    func updateUIView(_ banner: BannerView, context: Context) {
        guard !CGSizeEqualToSize(banner.adSize.size, adSize.size) else { return }
        banner.adSize = adSize
        banner.load(AdsController.makeRequest())
    }

    private static func rootViewController() -> UIViewController? {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first(where: \.isKeyWindow)?
            .rootViewController
    }
}
