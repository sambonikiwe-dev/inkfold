import CoreGraphics
import InkfoldCore
import PDFKit

/// Finds the pictures and drawn shapes on a page by reading its content, so
/// writing space can open around them. It also finds the rules Inkfold drew for
/// added lines, the windows content is clipped to, and where each run of text
/// that shows begins. Everything is in the page's display space.
enum PictureFinder {
    struct Found: Equatable {
        var images: [CGRect] = []
        var shapes: [CGRect] = []
        var rules: [CGRect] = []
        var windows: [CGRect] = []
        var texts: [CGPoint] = []
    }

    static func find(on page: PDFPage) -> Found {
        guard let content = page.pageRef else { return Found() }
        let reader = ContentReader(clip: page.bounds(for: .cropBox))
        reader.read(content)
        let mapper = page.inkfoldMapper
        return Found(
            images: reader.images.map { mapper.toDisplay($0) },
            shapes: reader.shapes.map { mapper.toDisplay($0) },
            rules: reader.rules.map { mapper.toDisplay($0) },
            windows: reader.windows.map { mapper.toDisplay($0) },
            texts: reader.texts.map { mapper.toDisplay($0) }
        )
    }
}

/// Follows a page's drawing commands closely enough to know where each image and
/// path lands, including inside nested forms and clipped areas.
private final class ContentReader {
    private struct State {
        var matrix = CGAffineTransform.identity
        var clip: CGRect
        var stroke: [CGFloat] = []
    }

    private(set) var images: [CGRect] = []
    private(set) var shapes: [CGRect] = []
    private(set) var rules: [CGRect] = []
    private(set) var windows: [CGRect] = []
    private(set) var texts: [CGPoint] = []
    private var textMatrix = CGAffineTransform.identity
    private var lineMatrix = CGAffineTransform.identity
    private var leading: CGFloat = 0
    private var state: State
    private var saved: [State] = []
    private var path = CGRect.null
    private var clipsToPath = false
    private var depth = 0
    private static let deepestForm = 12

    init(clip: CGRect) {
        state = State(clip: clip)
    }

    func read(_ page: CGPDFPage) {
        let content = CGPDFContentStreamCreateWithPage(page)
        scan(content)
        CGPDFContentStreamRelease(content)
    }

    private func scan(_ content: CGPDFContentStreamRef) {
        let scanner = CGPDFScannerCreate(content, Self.operators, Unmanaged.passUnretained(self).toOpaque())
        CGPDFScannerScan(scanner)
        CGPDFScannerRelease(scanner)
    }

    private static func reader(_ info: UnsafeMutableRawPointer?) -> ContentReader? {
        info.map { Unmanaged<ContentReader>.fromOpaque($0).takeUnretainedValue() }
    }

    private static let operators: CGPDFOperatorTableRef? = {
        let created: CGPDFOperatorTableRef? = CGPDFOperatorTableCreate()
        guard let table = created else { return nil }
        CGPDFOperatorTableSetCallback(table, "q") { _, info in ContentReader.reader(info)?.save() }
        CGPDFOperatorTableSetCallback(table, "Q") { _, info in ContentReader.reader(info)?.restore() }
        CGPDFOperatorTableSetCallback(table, "cm") { scanner, info in ContentReader.reader(info)?.transform(scanner) }
        CGPDFOperatorTableSetCallback(table, "m") { scanner, info in ContentReader.reader(info)?.addPoints(1, scanner) }
        CGPDFOperatorTableSetCallback(table, "l") { scanner, info in ContentReader.reader(info)?.addPoints(1, scanner) }
        CGPDFOperatorTableSetCallback(table, "c") { scanner, info in ContentReader.reader(info)?.addPoints(3, scanner) }
        CGPDFOperatorTableSetCallback(table, "v") { scanner, info in ContentReader.reader(info)?.addPoints(2, scanner) }
        CGPDFOperatorTableSetCallback(table, "y") { scanner, info in ContentReader.reader(info)?.addPoints(2, scanner) }
        CGPDFOperatorTableSetCallback(table, "re") { scanner, info in ContentReader.reader(info)?.addRectangle(scanner) }
        for name in ["f", "F", "f*", "B", "B*", "b", "b*"] {
            CGPDFOperatorTableSetCallback(table, name) { _, info in ContentReader.reader(info)?.paintPath() }
        }
        for name in ["S", "s"] {
            CGPDFOperatorTableSetCallback(table, name) { _, info in ContentReader.reader(info)?.strokePath() }
        }
        for name in ["SC", "SCN", "RG"] {
            CGPDFOperatorTableSetCallback(table, name) { scanner, info in ContentReader.reader(info)?.setStroke(scanner) }
        }
        for name in ["W", "W*"] {
            CGPDFOperatorTableSetCallback(table, name) { _, info in ContentReader.reader(info)?.clipsToPath = true }
        }
        CGPDFOperatorTableSetCallback(table, "BT") { _, info in ContentReader.reader(info)?.startText(.identity) }
        CGPDFOperatorTableSetCallback(table, "Tm") { scanner, info in ContentReader.reader(info)?.setTextMatrix(scanner) }
        CGPDFOperatorTableSetCallback(table, "Td") { scanner, info in ContentReader.reader(info)?.moveLine(scanner, setsLeading: false) }
        CGPDFOperatorTableSetCallback(table, "TD") { scanner, info in ContentReader.reader(info)?.moveLine(scanner, setsLeading: true) }
        CGPDFOperatorTableSetCallback(table, "TL") { scanner, info in ContentReader.reader(info)?.setLeading(scanner) }
        CGPDFOperatorTableSetCallback(table, "T*") { _, info in ContentReader.reader(info)?.nextLine() }
        for name in ["Tj", "TJ"] {
            CGPDFOperatorTableSetCallback(table, name) { _, info in ContentReader.reader(info)?.showText() }
        }
        for name in ["'", "\""] {
            CGPDFOperatorTableSetCallback(table, name) { _, info in
                ContentReader.reader(info)?.nextLine()
                ContentReader.reader(info)?.showText()
            }
        }
        CGPDFOperatorTableSetCallback(table, "n") { _, info in ContentReader.reader(info)?.endPath() }
        CGPDFOperatorTableSetCallback(table, "sh") { _, info in ContentReader.reader(info)?.paintClip() }
        CGPDFOperatorTableSetCallback(table, "EI") { _, info in ContentReader.reader(info)?.addImage() }
        CGPDFOperatorTableSetCallback(table, "Do") { scanner, info in ContentReader.reader(info)?.drawObject(scanner) }
        return table
    }()

    private func save() {
        saved.append(state)
    }

    private func restore() {
        if let last = saved.popLast() {
            state = last
        }
    }

    /// The operands of a command, in the order they were written.
    private func numbers(_ count: Int, _ scanner: CGPDFScannerRef) -> [CGFloat]? {
        var result: [CGFloat] = []
        for _ in 0..<count {
            var number: CGPDFReal = 0
            guard CGPDFScannerPopNumber(scanner, &number) else { return nil }
            result.append(number)
        }
        return result.reversed()
    }

    private func transform(_ scanner: CGPDFScannerRef) {
        guard let values = numbers(6, scanner) else { return }
        state.matrix = Self.matrix(values).concatenating(state.matrix)
    }

    private static func matrix(_ values: [CGFloat]) -> CGAffineTransform {
        CGAffineTransform(a: values[0], b: values[1], c: values[2], d: values[3], tx: values[4], ty: values[5])
    }

    private func addPoints(_ count: Int, _ scanner: CGPDFScannerRef) {
        guard let values = numbers(count * 2, scanner) else { return }
        for index in 0..<count {
            let point = CGPoint(x: values[index * 2], y: values[index * 2 + 1]).applying(state.matrix)
            path = path.union(CGRect(origin: point, size: .zero))
        }
    }

    private func addRectangle(_ scanner: CGPDFScannerRef) {
        guard let values = numbers(4, scanner) else { return }
        let rectangle = CGRect(x: values[0], y: values[1], width: values[2], height: values[3]).standardized
        path = path.union(rectangle.applying(state.matrix))
    }

    private func paintPath() {
        if !path.isNull, let shown = visible(path.insetBy(dx: -0.25, dy: -0.25)) {
            shapes.append(shown)
        }
        endPath()
    }

    private func strokePath() {
        if PageFactory.isRuleColour(state.stroke), !path.isNull, let shown = visible(path.insetBy(dx: -0.25, dy: -0.25)) {
            rules.append(shown)
        }
        paintPath()
    }

    private func startText(_ matrix: CGAffineTransform) {
        textMatrix = matrix
        lineMatrix = matrix
    }

    private func setTextMatrix(_ scanner: CGPDFScannerRef) {
        if let values = numbers(6, scanner) {
            startText(Self.matrix(values))
        }
    }

    private func moveLine(_ scanner: CGPDFScannerRef, setsLeading: Bool) {
        guard let values = numbers(2, scanner) else { return }
        if setsLeading {
            leading = -values[1]
        }
        startText(CGAffineTransform(translationX: values[0], y: values[1]).concatenating(lineMatrix))
    }

    private func setLeading(_ scanner: CGPDFScannerRef) {
        leading = numbers(1, scanner)?.first ?? leading
    }

    private func nextLine() {
        startText(CGAffineTransform(translationX: 0, y: -leading).concatenating(lineMatrix))
    }

    private func showText() {
        let start = CGPoint.zero.applying(textMatrix).applying(state.matrix)
        if state.clip.contains(start) {
            texts.append(start)
        }
    }

    private func setStroke(_ scanner: CGPDFScannerRef) {
        state.stroke = numbers(3, scanner) ?? []
    }

    private func endPath() {
        if clipsToPath {
            windows.append(path)
            state.clip = state.clip.intersection(path)
        }
        path = .null
        clipsToPath = false
    }

    private func paintClip() {
        if let shown = visible(state.clip) {
            shapes.append(shown)
        }
    }

    private func addImage() {
        if let shown = visible(CGRect(x: 0, y: 0, width: 1, height: 1).applying(state.matrix)) {
            images.append(shown)
        }
    }

    /// The part of a box that shows through the clip, or nil for a sliver.
    private func visible(_ box: CGRect) -> CGRect? {
        let shown = box.intersection(state.clip)
        return shown.isNull || min(shown.width, shown.height) < 0.4 ? nil : shown
    }

    private func drawObject(_ scanner: CGPDFScannerRef) {
        var popped: UnsafePointer<CChar>?
        guard CGPDFScannerPopName(scanner, &popped), let name = popped else { return }
        let content = CGPDFScannerGetContentStream(scanner)
        guard let object = CGPDFContentStreamGetResource(content, "XObject", name) else { return }
        var found: CGPDFStreamRef?
        guard CGPDFObjectGetValue(object, .stream, &found), let stream = found,
              let dictionary = CGPDFStreamGetDictionary(stream) else { return }
        var subtype: UnsafePointer<CChar>?
        guard CGPDFDictionaryGetName(dictionary, "Subtype", &subtype), let kind = subtype else { return }
        switch String(cString: kind) {
        case "Image":
            addImage()
        case "Form":
            readForm(stream, dictionary, inside: content)
        default:
            break
        }
    }

    private func readForm(_ stream: CGPDFStreamRef, _ dictionary: CGPDFDictionaryRef, inside parent: CGPDFContentStreamRef) {
        guard depth < Self.deepestForm else { return }
        let outerState = state
        let outerSaved = saved
        saved = []
        path = .null
        depth += 1
        if let values = Self.numbers("Matrix", count: 6, in: dictionary) {
            state.matrix = Self.matrix(values).concatenating(state.matrix)
        }
        if let values = Self.numbers("BBox", count: 4, in: dictionary) {
            let box = CGRect(x: values[0], y: values[1], width: values[2] - values[0], height: values[3] - values[1])
            state.clip = state.clip.intersection(box.standardized.applying(state.matrix))
        }
        var resources: CGPDFDictionaryRef?
        CGPDFDictionaryGetDictionary(dictionary, "Resources", &resources)
        let form = CGPDFContentStreamCreateWithStream(stream, resources ?? dictionary, parent)
        scan(form)
        CGPDFContentStreamRelease(form)
        depth -= 1
        path = .null
        clipsToPath = false
        saved = outerSaved
        state = outerState
    }

    private static func numbers(_ key: String, count: Int, in dictionary: CGPDFDictionaryRef) -> [CGFloat]? {
        var found: CGPDFArrayRef?
        guard CGPDFDictionaryGetArray(dictionary, key, &found), let array = found, CGPDFArrayGetCount(array) == count else { return nil }
        return (0..<count).map { index in
            var number: CGPDFReal = 0
            CGPDFArrayGetNumber(array, index, &number)
            return number
        }
    }
}
