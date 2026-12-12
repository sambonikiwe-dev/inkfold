#if DEBUG
import InkfoldCore
import PDFKit
import UIKit

/// Sample content for marketing screenshots and recordings, opened with the
/// `-InkfoldMarketingSample` launch argument. Debug builds only.
///
/// It writes a short set of lecture slides with a few highlights, a note and some
/// ink already in the file, and fills the library with a handful of other PDFs so
/// the library screen looks lived in.
enum MarketingFixture {
    static let launchArgument = "-InkfoldMarketingSample"

    static var isRequested: Bool {
        ProcessInfo.processInfo.arguments.contains(launchArgument)
    }

    private static let blue = UIColor(red: 0x24 / 255, green: 0x57 / 255, blue: 0xC5 / 255, alpha: 1)
    private static let red = UIColor(red: 0xD9 / 255, green: 0x3B / 255, blue: 0x3B / 255, alpha: 1)
    private static let yellow = UIColor(red: 0xF7 / 255, green: 0xD0 / 255, blue: 0x46 / 255, alpha: 1)
    private static let ink = UIColor(red: 0x16 / 255, green: 0x19 / 255, blue: 0x1D / 255, alpha: 1)
    private static let slideSize = CGSize(width: 960, height: 540)

    /// Writes every sample file, records them in the library and returns the
    /// slides to open.
    static func prepare() -> URL? {
        let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let slides = folder.appendingPathComponent("Week 6 Pricing strategy.pdf")
        guard let data = makeSlides(), (try? data.write(to: slides, options: .atomic)) != nil else { return nil }

        let now = Date()
        let others: [(name: String, title: String, pages: Int, read: Int, hoursAgo: Double, pinned: Bool)] = [
            ("Thesis outline.pdf", "Thesis outline", 6, 2, 20, true),
            ("Consumer behaviour reading.pdf", "Consumer behaviour", 14, 8, 5, false),
            ("Operations case pack.pdf", "Operations case pack", 22, 11, 30, false),
            ("Board meeting notes.pdf", "Board meeting notes", 4, 0, 75, false),
            ("Statistics problem set 3.pdf", "Problem set 3", 5, 4, 140, true)
        ]
        LibraryStore.shared.change { index in
            for other in others {
                let url = folder.appendingPathComponent(other.name)
                guard let pdf = makeReading(title: other.title, pages: other.pages),
                      (try? pdf.write(to: url, options: .atomic)) != nil else { continue }
                let file = DocumentFile(url: url)
                let record = index.recordOpen(
                    displayName: file.displayName,
                    pathKey: file.pathKey,
                    bookmark: file.makeBookmark() ?? Data(),
                    source: FileSource.detect(path: url.path, appContainerPath: NSHomeDirectory()),
                    at: now.addingTimeInterval(-other.hoursAgo * 3600)
                )
                index.update(record.id) {
                    $0.pageCount = other.pages
                    $0.lastPageIndex = other.read
                    $0.isPinned = other.pinned
                }
            }
            let file = DocumentFile(url: slides)
            let record = index.recordOpen(
                displayName: file.displayName,
                pathKey: file.pathKey,
                bookmark: file.makeBookmark() ?? Data(),
                source: FileSource.detect(path: slides.path, appContainerPath: NSHomeDirectory()),
                at: now.addingTimeInterval(-60)
            )
            index.update(record.id) {
                $0.lastPageIndex = 1
                $0.pageCount = 4
            }
        }
        return slides
    }

    // MARK: - Slides

    private static func makeSlides() -> Data? {
        let bounds = CGRect(origin: .zero, size: slideSize)
        let raw = UIGraphicsPDFRenderer(bounds: bounds).pdfData { context in
            context.beginPage()
            drawTitleSlide()
            context.beginPage()
            drawBullets(
                title: "Three ways to set a price",
                bullets: [
                    "Cost-plus: add a margin to what each unit costs",
                    "Competition-based: price against close rivals",
                    "Value-based: price to what customers will pay",
                    "Most firms blend all three"
                ],
                page: 2
            )
            context.beginPage()
            drawChartSlide()
            context.beginPage()
            drawBullets(
                title: "Case: a streaming service raises its price",
                bullets: [
                    "Price up 15%, subscribers down 2% in a quarter",
                    "Revenue still grew: demand was inelastic",
                    "A cheaper tier with ads kept price-sensitive users",
                    "Question: where does the next increase stop working?"
                ],
                page: 4
            )
        }
        guard let document = PDFDocument(data: raw) else { return nil }
        annotate(document)
        return document.dataRepresentation()
    }

    private static func drawTitleSlide() {
        let bounds = CGRect(origin: .zero, size: slideSize)
        UIColor(red: 0.95, green: 0.96, blue: 0.98, alpha: 1).setFill()
        UIRectFill(bounds)
        blue.setFill()
        UIRectFill(CGRect(x: 72, y: 200, width: 64, height: 6))
        draw("Week 6", at: CGPoint(x: 72, y: 150), size: 22, weight: .semibold, color: blue)
        draw("Pricing strategy", at: CGPoint(x: 72, y: 222), size: 56, weight: .bold, color: ink)
        draw("Marketing management · Lecture slides", at: CGPoint(x: 72, y: 300), size: 22, weight: .regular, color: .darkGray)
    }

    private static func drawBullets(title: String, bullets: [String], page: Int) {
        drawFrame(page: page)
        draw(title, at: CGPoint(x: 64, y: 56), size: 36, weight: .bold, color: ink)
        for (offset, bullet) in bullets.enumerated() {
            let y = 150 + CGFloat(offset) * 72
            blue.setFill()
            UIBezierPath(ovalIn: CGRect(x: 70, y: y + 11, width: 9, height: 9)).fill()
            draw(bullet, at: CGPoint(x: 96, y: y), size: 26, weight: .regular, color: ink)
        }
    }

    private static func drawChartSlide() {
        drawFrame(page: 3)
        draw("Price and volume", at: CGPoint(x: 64, y: 56), size: 36, weight: .bold, color: ink)
        draw("Units sold per week at each price", at: CGPoint(x: 64, y: 108), size: 20, weight: .regular, color: .darkGray)
        let baseline: CGFloat = 450
        let prices = ["$8", "$10", "$12", "$14", "$16"]
        let units: [CGFloat] = [260, 238, 214, 150, 96]
        UIColor.lightGray.setStroke()
        let axis = UIBezierPath()
        axis.move(to: CGPoint(x: 120, y: 160))
        axis.addLine(to: CGPoint(x: 120, y: baseline))
        axis.addLine(to: CGPoint(x: 760, y: baseline))
        axis.lineWidth = 1.5
        axis.stroke()
        for (offset, price) in prices.enumerated() {
            let x = 160 + CGFloat(offset) * 120
            let height = units[offset]
            (offset == 2 ? blue : UIColor(red: 0.62, green: 0.71, blue: 0.9, alpha: 1)).setFill()
            UIBezierPath(roundedRect: CGRect(x: x, y: baseline - height, width: 72, height: height), cornerRadius: 6).fill()
            draw(price, at: CGPoint(x: x + 18, y: baseline + 12), size: 20, weight: .medium, color: ink)
        }
        draw("Revenue peaks at $12", at: CGPoint(x: 790, y: 200), size: 18, weight: .semibold, color: ink)
        draw("then falls fast", at: CGPoint(x: 790, y: 226), size: 18, weight: .regular, color: .darkGray)
    }

    private static func drawFrame(page: Int) {
        UIColor(red: 0.93, green: 0.94, blue: 0.96, alpha: 1).setFill()
        UIRectFill(CGRect(x: 0, y: slideSize.height - 36, width: slideSize.width, height: 36))
        draw("Marketing management · Week 6", at: CGPoint(x: 64, y: slideSize.height - 28), size: 13, weight: .regular, color: .gray)
        draw("\(page)", at: CGPoint(x: slideSize.width - 80, y: slideSize.height - 28), size: 13, weight: .regular, color: .gray)
    }

    private static func draw(_ text: String, at point: CGPoint, size: CGFloat, weight: UIFont.Weight, color: UIColor) {
        (text as NSString).draw(at: point, withAttributes: [
            .font: UIFont.systemFont(ofSize: size, weight: weight),
            .foregroundColor: color
        ])
    }

    // MARK: - Markup already in the file

    private static func annotate(_ document: PDFDocument) {
        guard document.pageCount >= 4,
              let titlePage = document.page(at: 0),
              let bullets = document.page(at: 1),
              let chart = document.page(at: 2),
              let cases = document.page(at: 3) else { return }

        highlight("Pricing strategy", in: document, on: titlePage, color: yellow)
        highlight("Value-based: price to what customers will pay", in: document, on: bullets, color: yellow)
        underline("Most firms blend all three", in: document, on: bullets, color: red)
        highlight("demand was inelastic", in: document, on: cases, color: yellow)

        // Slide 2: a circle round "Value-based", a star and a note in the margin.
        if let word = bounds(of: "Value-based", in: document, on: bullets) {
            addInk([loop(around: word.insetBy(dx: -10, dy: -8))], color: red, on: bullets)
        }
        addInk(star(center: CGPoint(x: 830, y: 312), radius: 16), color: red, on: bullets)
        addNote("Ask in seminar: how do you find willingness to pay?", at: CGPoint(x: 880, y: 300), on: bullets)
        addInk([bracket(top: 140, bottom: 290, x: 880)], color: blue, on: bullets)

        // Slide 3: an arrow to the best bar and a tick.
        addInk(arrow(from: CGPoint(x: 800, y: 260), to: CGPoint(x: 445, y: 222)), color: blue, on: chart)
        addInk(tick(at: CGPoint(x: 395, y: 200)), color: blue, on: chart)

        // Slide 4: a question mark next to the last bullet.
        addInk([wave(from: CGPoint(x: 96, y: 404), to: CGPoint(x: 410, y: 404))], color: blue, on: cases)
    }

    /// Bounds of the first match on a page, in PDF space.
    private static func bounds(of text: String, in document: PDFDocument, on page: PDFPage) -> CGRect? {
        for selection in document.findString(text, withOptions: []) where selection.pages.contains(page) {
            return selection.bounds(for: page)
        }
        return nil
    }

    private static func highlight(_ text: String, in document: PDFDocument, on page: PDFPage, color: UIColor) {
        markup(text, in: document, on: page, type: .highlight, color: color.withAlphaComponent(0.5))
    }

    private static func underline(_ text: String, in document: PDFDocument, on page: PDFPage, color: UIColor) {
        markup(text, in: document, on: page, type: .underline, color: color)
    }

    private static func markup(_ text: String, in document: PDFDocument, on page: PDFPage, type: PDFAnnotationSubtype, color: UIColor) {
        guard let bounds = bounds(of: text, in: document, on: page), bounds.width > 1 else { return }
        let annotation = PDFAnnotation(bounds: bounds, forType: type, withProperties: nil)
        annotation.color = color
        annotation.quadrilateralPoints = [
            NSValue(cgPoint: CGPoint(x: 0, y: bounds.height)),
            NSValue(cgPoint: CGPoint(x: bounds.width, y: bounds.height)),
            NSValue(cgPoint: CGPoint(x: 0, y: 0)),
            NSValue(cgPoint: CGPoint(x: bounds.width, y: 0))
        ]
        annotation.userName = InkKeys.author
        page.addAnnotation(annotation)
    }

    private static func addNote(_ text: String, at point: CGPoint, on page: PDFPage) {
        let pdfPoint = CGPoint(x: point.x, y: slideSize.height - point.y)
        let side: CGFloat = 22
        let note = PDFAnnotation(
            bounds: CGRect(x: pdfPoint.x - side / 2, y: pdfPoint.y - side / 2, width: side, height: side),
            forType: .text,
            withProperties: nil
        )
        note.contents = text
        note.iconType = .comment
        note.color = UIColor(red: 1, green: 0.84, blue: 0.04, alpha: 1)
        note.userName = InkKeys.author
        page.addAnnotation(note)
    }

    /// Adds one ink annotation. Strokes are in slide coordinates with the origin
    /// at the top left; each becomes its own path, as Inkfold stores them.
    private static func addInk(_ strokes: [[CGPoint]], color: UIColor, width: CGFloat = 2.8, on page: PDFPage) {
        for stroke in strokes where stroke.count > 1 {
            let points = stroke.map { CGPoint(x: $0.x, y: slideSize.height - $0.y) }
            let xs = points.map(\.x)
            let ys = points.map(\.y)
            guard let minX = xs.min(), let maxX = xs.max(), let minY = ys.min(), let maxY = ys.max() else { continue }
            let bounds = CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY).insetBy(dx: -width * 2, dy: -width * 2)
            let path = UIBezierPath()
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            path.move(to: CGPoint(x: points[0].x - bounds.minX, y: points[0].y - bounds.minY))
            for point in points.dropFirst() {
                path.addLine(to: CGPoint(x: point.x - bounds.minX, y: point.y - bounds.minY))
            }
            let annotation = PDFAnnotation(bounds: bounds, forType: .ink, withProperties: nil)
            annotation.add(path)
            let border = PDFBorder()
            border.lineWidth = width
            annotation.border = border
            annotation.color = color
            annotation.userName = InkKeys.author
            page.addAnnotation(annotation)
        }
    }

    // MARK: - Shapes, with a little wobble so they read as hand drawn

    private static func loop(around rect: CGRect) -> [CGPoint] {
        // `rect` is in PDF space; convert its centre to slide space.
        let center = CGPoint(x: rect.midX, y: slideSize.height - rect.midY)
        let rx = rect.width / 2
        let ry = rect.height / 2
        return stride(from: 0.0, through: 2.15 * Double.pi, by: 0.04).map { t -> CGPoint in
            let grow = CGFloat(1 + 0.06 * t / (2 * Double.pi))
            let wobble = CGFloat(1 + 0.025 * sin(3 * t))
            let dx: CGFloat = rx * grow * wobble * CGFloat(cos(t - 2.2))
            let dy: CGFloat = ry * grow * CGFloat(sin(t - 2.2))
            return CGPoint(x: center.x + dx, y: center.y + dy)
        }
    }

    private static func star(center: CGPoint, radius: CGFloat) -> [[CGPoint]] {
        let corners = (0...5).map { (step: Int) -> CGPoint in
            let angle = -Double.pi / 2 + Double(step) * 4 * Double.pi / 5
            return CGPoint(x: center.x + radius * CGFloat(cos(angle)), y: center.y + radius * CGFloat(sin(angle)))
        }
        return [densify(corners)]
    }

    private static func bracket(top: CGFloat, bottom: CGFloat, x: CGFloat) -> [CGPoint] {
        densify([
            CGPoint(x: x - 10, y: top),
            CGPoint(x: x, y: top + 6),
            CGPoint(x: x + 2, y: (top + bottom) / 2 - 8),
            CGPoint(x: x + 12, y: (top + bottom) / 2),
            CGPoint(x: x + 2, y: (top + bottom) / 2 + 8),
            CGPoint(x: x, y: bottom - 6),
            CGPoint(x: x - 10, y: bottom)
        ])
    }

    private static func arrow(from start: CGPoint, to end: CGPoint) -> [[CGPoint]] {
        let control = CGPoint(x: (start.x + end.x) / 2, y: min(start.y, end.y) - 70)
        let shaft = stride(from: 0.0, through: 1.0, by: 0.02).map { t -> CGPoint in
            let v = CGFloat(t)
            let u: CGFloat = 1 - v
            let a: CGFloat = u * u
            let b: CGFloat = 2 * u * v
            let c: CGFloat = v * v
            let x: CGFloat = a * start.x + b * control.x + c * end.x
            let y: CGFloat = a * start.y + b * control.y + c * end.y
            return CGPoint(x: x, y: y)
        }
        let before = shaft[shaft.count - 4]
        let angle = atan2(end.y - before.y, end.x - before.x)
        let head: (CGFloat) -> CGPoint = { turn in
            CGPoint(x: end.x - 18 * cos(angle + turn), y: end.y - 18 * sin(angle + turn))
        }
        return [shaft, densify([head(0.5), end, head(-0.5)])]
    }

    private static func tick(at point: CGPoint) -> [[CGPoint]] {
        [densify([point, CGPoint(x: point.x + 10, y: point.y + 12), CGPoint(x: point.x + 30, y: point.y - 18)])]
    }

    private static func wave(from start: CGPoint, to end: CGPoint) -> [CGPoint] {
        stride(from: 0.0, through: 1.0, by: 0.01).map { t -> CGPoint in
            CGPoint(x: start.x + (end.x - start.x) * CGFloat(t), y: start.y + 3 * CGFloat(sin(t * 18)))
        }
    }

    private static func densify(_ corners: [CGPoint]) -> [CGPoint] {
        guard var last = corners.first else { return [] }
        var result = [last]
        for corner in corners.dropFirst() {
            let steps = max(Int(hypot(corner.x - last.x, corner.y - last.y) / 3), 1)
            for step in 1...steps {
                let t = CGFloat(step) / CGFloat(steps)
                result.append(CGPoint(x: last.x + (corner.x - last.x) * t, y: last.y + (corner.y - last.y) * t))
            }
            last = corner
        }
        return result
    }

    // MARK: - Other library files

    private static func makeReading(title: String, pages: Int) -> Data? {
        let bounds = CGRect(x: 0, y: 0, width: 612, height: 792)
        return UIGraphicsPDFRenderer(bounds: bounds).pdfData { context in
            for number in 1...pages {
                context.beginPage()
                if number == 1 {
                    draw(title, at: CGPoint(x: 72, y: 96), size: 30, weight: .bold, color: ink)
                    blue.setFill()
                    UIRectFill(CGRect(x: 72, y: 140, width: 48, height: 4))
                }
                UIColor(white: 0.82, alpha: 1).setFill()
                let top: CGFloat = number == 1 ? 180 : 90
                var y = top
                var line = 0
                while y < 700 {
                    let width: CGFloat = line % 7 == 6 ? 260 : 468 - CGFloat((line * 37) % 60)
                    UIRectFill(CGRect(x: 72, y: y, width: width, height: 7))
                    y += line % 7 == 6 ? 30 : 17
                    line += 1
                }
            }
        }
    }
}
#endif
