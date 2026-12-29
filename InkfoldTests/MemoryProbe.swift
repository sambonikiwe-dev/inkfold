import InkfoldCore
import PDFKit
import PencilKit
import SwiftUI
import XCTest
@testable import Inkfold

/// Measures how much memory the app holds. Temporary, never merged.
final class MemoryProbe: XCTestCase {
    private var folder: URL!
    private static let log = URL(fileURLWithPath: "/tmp/memory-probe.txt")

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        clearSettings()
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
        clearSettings()
    }

    private func clearSettings() {
        ["tidiesAsYouWrite", "writesInPenFont", "penFont", "changesWordByWord"].forEach(UserDefaults.standard.removeObject)
    }

    private func say(_ line: String) {
        let data = Data((line + "\n").utf8)
        if let handle = try? FileHandle(forWritingTo: Self.log) {
            handle.seekToEndOfFile()
            handle.write(data)
            try? handle.close()
        } else {
            try? data.write(to: Self.log)
        }
    }

    static func footprint() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        _ = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return Double(info.phys_footprint) / 1_048_576
    }

    private func mb(_ value: Double) -> String { String(format: "%.0f MB", value) }

    private func run(_ seconds: TimeInterval) {
        RunLoop.main.run(until: Date(timeIntervalSinceNow: seconds))
    }

    private final class Highest: @unchecked Sendable {
        private let lock = NSLock()
        private var value = 0.0
        private var isDone = false

        func note(_ now: Double) -> Bool {
            lock.lock()
            defer { lock.unlock() }
            value = max(value, now)
            return !isDone
        }

        func finish() -> Double {
            lock.lock()
            defer { lock.unlock() }
            isDone = true
            return value
        }
    }

    private final class Known: @unchecked Sendable {
        private let lock = NSLock()
        private var words: [Date: String] = [:]

        subscript(date: Date) -> String {
            get { lock.lock(); defer { lock.unlock() }; return words[date] ?? "" }
            set { lock.lock(); defer { lock.unlock() }; words[date] = newValue }
        }
    }

    /// Runs `body` while another thread notes the highest footprint.
    private func peak(during body: () -> Void) -> Double {
        let highest = Highest()
        let thread = Thread {
            while highest.note(MemoryProbe.footprint()) { usleep(3000) }
        }
        thread.start()
        body()
        return highest.finish()
    }

    private func open(_ data: Data, name: String = "Notes.pdf") throws -> DocumentSession {
        let url = folder.appendingPathComponent(name)
        try data.write(to: url)
        let file = DocumentFile(url: url)
        return try DocumentSession(file: file, data: file.read(), recordID: UUID(), startPage: 0)
    }

    private func write(_ text: String, at origin: CGPoint, size: Double, from start: Date) throws -> [(String, [PKStroke])] {
        let book = try XCTUnwrap(PenFontBook.book(for: .badScript))
        var x = origin.x
        var date = start
        return try text.split(separator: " ").map { part in
            let letters = try XCTUnwrap(book.words(in: String(part)))
            let strokes = WritingRun.sample(of: letters, xHeight: book.xHeight, letterHeight: size).map { path -> PKStroke in
                date.addTimeInterval(0.001)
                return stroke(path.map { CGPoint(x: x + $0.x, y: origin.y + $0.y) }, at: date)
            }
            x = PKDrawing(strokes: strokes).bounds.maxX + 1.3 * size
            return (String(part), strokes)
        }
    }

    private func stroke(_ points: [CGPoint], at date: Date) -> PKStroke {
        PKStroke(ink: PKInk(.pen, color: .blue), path: PKStrokePath(controlPoints: points.map {
            PKStrokePoint(location: $0, timeOffset: 0, size: CGSize(width: 2.6, height: 2.6), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
        }, creationDate: date))
    }

    @MainActor private func hold(_ session: DocumentSession) -> UIWindow {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 1032, height: 1376))
        window.rootViewController = UIHostingController(rootView: PDFReaderView(session: session))
        window.makeKeyAndVisible()
        window.layoutIfNeeded()
        run(1)
        return window
    }

    /// Fills pages word by word and notes what the undo history holds on to.
    @MainActor func testUndoHistory() throws {
        try writeFor(isWordByWord: true, shown: true)
    }

    @MainActor private func writeFor(isWordByWord: Bool, shown: Bool) throws {
        let session = try open(TestPDFs.data(pages: 3))
        session.tool = .pen
        session.writesInPenFont = true
        session.changesWordByWord = isWordByWord
        session.autoTidy.words.rest = 60
        let window = shown ? hold(session) : nil
        defer { window?.isHidden = true }
        let known = Known()
        session.autoTidy.words.read = { strokes, angle, _ in
            let groups = Dictionary(grouping: strokes) { known[$0.path.creationDate] }
            return groups.compactMap { key, own in
                guard let text = key.split(separator: "|").first, !text.isEmpty else { return nil }
                let bounds = PKDrawing(strokes: own).transformed(using: CGAffineTransform(rotationAngle: -angle)).bounds
                return ReadWord(text: String(text), start: Double(bounds.minX), end: Double(bounds.maxX), isClear: true)
            }.sorted { $0.start < $1.start }
        }
        let first = Self.footprint()
        say("UNDO start \(mb(first))")
        var number = 0
        var slowest = 0.0
        for pageIndex in 0..<2 {
            let page = try XCTUnwrap(session.engine.document.page(at: pageIndex))
            for row in 0..<28 {
                let words = try write("people work better together when there", at: CGPoint(x: 50, y: 50 + 26 * CGFloat(row)), size: 9, from: Date())
                for (text, strokes) in words {
                    number += 1
                    for stroke in strokes { known[stroke.path.creationDate] = "\(text)|\(number)" }
                }
                for stroke in words.flatMap(\.1) {
                    autoreleasepool {
                        session.autoTidy.penDown()
                        session.autoTidy.penUp()
                        let drawing = PKDrawing(strokes: session.ink.lift(page).strokes + [stroke])
                        session.autoTidy.strokesAdded([stroke], on: page)
                        session.overlayProvider.overlay(for: page)?.setDrawing(drawing)
                        session.inkDidChange(on: page, drawing: drawing)
                    }
                    let before = Date()
                    run(0.001)
                    slowest = max(slowest, Date().timeIntervalSince(before))
                }
                run(0.3)
                if row % 7 == 6 {
                    let ink = session.ink.lift(page).strokes
                    let letters = ink.filter { $0.ink.inkType == PenFontWriter.inkType }.count
                    say("UNDO page \(pageIndex + 1) words \(number) strokes \(ink.count) font \(letters) footprint \(mb(Self.footprint())) longest main step \(String(format: "%.2f", slowest))")
                    slowest = 0
                }
            }
        }
        run(1)
        let full = Self.footprint()
        session.undoManager.removeAllActions()
        run(1)
        say("UNDO end \(mb(full)), after clearing undo \(mb(Self.footprint()))")
    }

    /// Reads the same writing over and over with Apple's own reader.
    func testReading() async throws {
        let strokes = try write("people work better together", at: CGPoint(x: 80, y: 300), size: 11, from: Date()).flatMap(\.1)
        for round in 0...160 {
            if round % 40 == 0 { say("READING after \(round) \(mb(Self.footprint()))") }
            _ = await HandwritingReader.read(strokes, angle: 0, letterHeight: 11)
        }
    }

    private func inkedPage(_ index: Int) throws -> PKDrawing {
        PKDrawing(strokes: try (0..<20).flatMap { row in
            try write("people work better together when", at: CGPoint(x: 50, y: 60 + 34 * CGFloat(row)), size: 9, from: Date(timeIntervalSinceNow: Double(index * 100 + row))).flatMap(\.1)
        })
    }

    /// Scrolls through written pages at a normal and a large zoom.
    @MainActor func testScrolling() throws {
        let session = try open(TestPDFs.data(pages: 40))
        let drawing = try inkedPage(0)
        for index in 0..<40 {
            session.ink.update(try XCTUnwrap(session.engine.document.page(at: index)), drawing: drawing)
        }
        say("SCROLL opened \(mb(Self.footprint()))")
        let window = hold(session)
        defer { window.isHidden = true }
        let view = try XCTUnwrap(session.pdfView)
        for zoom in [view.scaleFactorForSizeToFit, 2 * view.scaleFactorForSizeToFit, 4 * view.scaleFactorForSizeToFit] {
            view.maxScaleFactor = max(view.maxScaleFactor, zoom)
            view.scaleFactor = zoom
            run(0.6)
            var highest = 0.0
            for index in 0..<30 {
                view.go(to: try XCTUnwrap(session.engine.document.page(at: index)))
                run(0.25)
                highest = max(highest, Self.footprint())
            }
            say("SCROLL zoom \(String(format: "%.1f", view.scaleFactor)) highest \(mb(highest)) at rest \(mb(Self.footprint()))")
        }
    }

    /// A PDF of photographed pages, about 2.5 MB each.
    private func scans(_ pages: Int) -> Data {
        UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: TestPDFs.letter)).pdfData { context in
            for _ in 0..<pages {
                autoreleasepool {
                    let width = 1500, height = 1950
                    var bytes = [UInt8](repeating: 0, count: width * height * 4)
                    arc4random_buf(&bytes, bytes.count)
                    let image = CGImage(
                        width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                        provider: CGDataProvider(data: Data(bytes) as CFData)!, decode: nil, shouldInterpolate: false, intent: .defaultIntent
                    )!
                    let jpeg = UIImage(cgImage: image).jpegData(compressionQuality: 0.6)!
                    context.beginPage()
                    UIImage(data: jpeg)!.draw(in: CGRect(origin: .zero, size: TestPDFs.letter))
                }
            }
        }
    }

    /// Writes on a large PDF and saves it after each stroke, as autosave does.
    @MainActor func testSavingALargePDF() throws {
        let data = autoreleasepool { scans(60) }
        run(0.5)
        say("SAVE file \(mb(Double(data.count) / 1_048_576)) before opening \(mb(Self.footprint()))")
        let session = try open(data)
        let window = hold(session)
        defer { window.isHidden = true }
        let page = try XCTUnwrap(session.engine.document.page(at: 0))
        say("SAVE opened \(mb(Self.footprint()))")
        for round in 1...6 {
            let stroke = TestPDFs.stroke(from: CGPoint(x: 100, y: 100 + 20 * round), to: CGPoint(x: 300, y: 100 + 20 * round))
            session.inkDidChange(on: page, drawing: PKDrawing(strokes: session.ink.lift(page).strokes + [stroke]))
            var blocked = 0.0
            let done = expectation(description: "saved")
            let start = Date()
            let highest = peak {
                session.saveNow { done.fulfill() }
                blocked = Date().timeIntervalSince(start)
                wait(for: [done], timeout: 60)
            }
            say("SAVE \(round) highest \(mb(highest)) then \(mb(Self.footprint())) main thread held \(String(format: "%.2f", blocked)) s, whole save \(String(format: "%.2f", Date().timeIntervalSince(start))) s")
            run(0.3)
        }
        for index in 0..<60 {
            session.pdfView?.go(to: try XCTUnwrap(session.engine.document.page(at: index)))
            run(0.15)
        }
        say("SAVE after scrolling it all \(mb(Self.footprint()))")
    }

    /// Opens and closes a PDF again and again, and says whether any stays in memory.
    @MainActor func testClosing() throws {
        let data = autoreleasepool { scans(12) }
        for round in 1...5 {
            weak var left: DocumentSession?
            try autoreleasepool {
                let session = try open(data, name: "Notes\(round).pdf")
                left = session
                let window = hold(session)
                let page = try XCTUnwrap(session.engine.document.page(at: 0))
                let before = session.ink.lift(page)
                session.replaceDrawing(on: page, with: PKDrawing(strokes: [TestPDFs.stroke(from: CGPoint(x: 100, y: 100), to: CGPoint(x: 300, y: 100))]), undoingTo: before)
                let done = expectation(description: "closed")
                session.close { done.fulfill() }
                wait(for: [done], timeout: 30)
                window.rootViewController = nil
                window.isHidden = true
            }
            run(4)
            say("CLOSE \(round) footprint \(mb(Self.footprint())) still in memory \(left != nil)")
        }
    }
}
