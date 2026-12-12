import GoogleMobileAds
import InkfoldCore
import SwiftUI

/// The one ad in Inkfold: a banner along the bottom of the Library, which keeps its
/// room while loading and folds away if no ad comes.
struct LibraryAdBanner: View {
    @ObservedObject var ads: AdsController
    @State private var width: CGFloat = 0
    @State private var state: AdBannerState = .loading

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
                    VStack(spacing: 0) {
                        Divider()
                        BannerAdView(unitID: unitID, adSize: size, state: $state)
                            .frame(width: size.size.width, height: size.size.height)
                        Spacer(minLength: 0)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: CGFloat(AdPolicy.containerHeight(for: state)), alignment: .top)
                    .clipped()
                    .opacity(state == .failed ? 0 : 1)
                    .background(.bar)
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("Ad banner")
                }
            case .placeholder:
                VStack(spacing: 0) {
                    Divider()
                    Text("Advertisement")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .frame(height: CGFloat(AdPolicy.reservedBannerHeight))
                .background(.bar)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("Ad banner")
            case .off:
                EmptyView()
            }
        }
    }
}

/// Wraps Google's banner view, reports whether an ad arrived, and reloads when the width changes.
private struct BannerAdView: UIViewRepresentable {
    let unitID: String
    let adSize: AdSize
    @Binding var state: AdBannerState

    func makeCoordinator() -> Coordinator {
        Coordinator(state: $state)
    }

    func makeUIView(context: Context) -> BannerView {
        let banner = BannerView(adSize: adSize)
        banner.adUnitID = unitID
        banner.delegate = context.coordinator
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
