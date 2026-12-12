#if DEBUG
import UIKit

/// A two-page sample PDF that screen tests open with the `-InkfoldUITestSample` launch argument.
enum UITestFixture {
    static let launchArgument = "-InkfoldUITestSample"
    static let previewArgument = "-InkfoldPreviewSample"
    static let adPlaceholderArgument = "-InkfoldAdPlaceholder"

    static var isRequested: Bool {
        let arguments = ProcessInfo.processInfo.arguments
        return arguments.contains(launchArgument) || arguments.contains(previewArgument)
    }

    static var isPreview: Bool {
        ProcessInfo.processInfo.arguments.contains(previewArgument)
    }

    static func makeSample() -> URL? {
        if isPreview {
            return makePreviewSample()
        }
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

    /// Lecture notes for recording the App Store preview, kept in Documents so the reader treats them as the original file.
    private static func makePreviewSample() -> URL? {
        guard let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return nil }
        let url = documents.appendingPathComponent("Operations Strategy - Week 3.pdf")
        let bounds = CGRect(x: 0, y: 0, width: 612, height: 792)
        let ink = UIColor(white: 0.12, alpha: 1)
        let muted = UIColor(white: 0.4, alpha: 1)
        let accent = UIColor(red: 0.43, green: 0.34, blue: 0.81, alpha: 1)
        let body: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 12.5), .foregroundColor: ink]
        let heading: [NSAttributedString.Key: Any] = [.font: UIFont.boldSystemFont(ofSize: 15), .foregroundColor: ink]
        let data = UIGraphicsPDFRenderer(bounds: bounds).pdfData { context in
            context.beginPage()
            ("OPERATIONS STRATEGY · WEEK 3" as NSString).draw(at: CGPoint(x: 64, y: 56), withAttributes: [.font: UIFont.boldSystemFont(ofSize: 10), .foregroundColor: accent, .kern: 1.2])
            ("Capacity and flow" as NSString).draw(at: CGPoint(x: 64, y: 72), withAttributes: [.font: UIFont.boldSystemFont(ofSize: 30), .foregroundColor: ink])
            ("Lecture notes" as NSString).draw(at: CGPoint(x: 64, y: 112), withAttributes: [.font: UIFont.systemFont(ofSize: 13), .foregroundColor: muted])
            ("Key ideas" as NSString).draw(at: CGPoint(x: 64, y: 150), withAttributes: heading)
            let bullets = [
                "• The bottleneck is the step with the least capacity. It sets the pace of the whole process.",
                "• An hour lost at the bottleneck is an hour lost for the system.",
                "• Adding capacity anywhere else only builds up work in progress.",
            ]
            for (index, line) in bullets.enumerated() {
                (line as NSString).draw(in: CGRect(x: 72, y: 176 + CGFloat(index) * 34, width: 470, height: 34), withAttributes: body)
            }
            ("Little's Law" as NSString).draw(at: CGPoint(x: 64, y: 290), withAttributes: heading)
            ("Inventory = Throughput × Flow time" as NSString).draw(at: CGPoint(x: 64, y: 318), withAttributes: [.font: UIFont.systemFont(ofSize: 18, weight: .medium), .foregroundColor: ink])
            let paragraph = "If a clinic sees 12 patients an hour and each visit takes 30 minutes from arrival to exit, about six patients are inside at any moment. Cut the flow time and the waiting room empties without adding a single doctor."
            (paragraph as NSString).draw(in: CGRect(x: 64, y: 352, width: 484, height: 80), withAttributes: body)
            ("Utilisation" as NSString).draw(at: CGPoint(x: 64, y: 444), withAttributes: heading)
            let utilisation = "Utilisation is the share of available time a resource is busy. Queues grow sharply as utilisation nears 100 per cent, so a little spare capacity at the bottleneck buys a lot of speed."
            (utilisation as NSString).draw(in: CGRect(x: 64, y: 470, width: 484, height: 80), withAttributes: body)
            ("For next week" as NSString).draw(at: CGPoint(x: 64, y: 560), withAttributes: heading)
            ("Read the case and map its process. Mark the bottleneck and work out its utilisation." as NSString).draw(in: CGRect(x: 64, y: 586, width: 484, height: 40), withAttributes: body)
            context.beginPage()
            ("Process map exercise" as NSString).draw(at: CGPoint(x: 64, y: 72), withAttributes: [.font: UIFont.boldSystemFont(ofSize: 22), .foregroundColor: ink])
            ("Sketch each step, its capacity per hour and the queue in front of it." as NSString).draw(in: CGRect(x: 64, y: 110, width: 484, height: 40), withAttributes: body)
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
