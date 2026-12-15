#if DEBUG
import UIKit

/// A two-page sample PDF that screen tests open with the `-InkfoldUITestSample` launch argument.
enum UITestFixture {
    static let launchArgument = "-InkfoldUITestSample"
    static let adPlaceholderArgument = "-InkfoldAdPlaceholder"

    static var isRequested: Bool {
        ProcessInfo.processInfo.arguments.contains(launchArgument)
    }

    /// Drops originals left by the unit tests, which share this simulator, so the
    /// Library list starts with the sample in view.
    static func clearBackups() {
        BackupStore.shared.entries().forEach(BackupStore.shared.discard)
    }

    static func makeSample() -> URL? {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Inkfold Sample.pdf")
        let bounds = CGRect(x: 0, y: 0, width: 612, height: 792)
        let data = UIGraphicsPDFRenderer(bounds: bounds).pdfData { context in
            for number in 1...2 {
                context.beginPage()
                let text = "Inkfold sample page \(number)" as NSString
                text.draw(at: CGPoint(x: 72, y: 72), withAttributes: [.font: UIFont.systemFont(ofSize: 24)])
            }
        }
        do {
            try data.write(to: url, options: .atomic)
            return url
        } catch {
            return nil
        }
    }
}
#endif
