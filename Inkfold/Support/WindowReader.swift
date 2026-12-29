import SwiftUI
import UIKit

/// Tells a SwiftUI view which window it is in, once it is on screen.
struct WindowReader: UIViewRepresentable {
    let onWindow: (UIWindowScene) -> Void

    func makeUIView(context: Context) -> Probe {
        let probe = Probe()
        probe.isUserInteractionEnabled = false
        probe.onWindow = onWindow
        return probe
    }

    func updateUIView(_ probe: Probe, context: Context) {
        probe.onWindow = onWindow
    }

    final class Probe: UIView {
        var onWindow: ((UIWindowScene) -> Void)?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if let scene = window?.windowScene {
                onWindow?(scene)
            }
        }
    }
}
