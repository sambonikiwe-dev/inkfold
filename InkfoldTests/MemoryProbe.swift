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

    private func inkedPage(_ index: Int) throws -> PKDrawing {
        PKDrawing(strokes: try (0..<20).flatMap { row in
            try write("people work better together when", at: CGPoint(x: 50, y: 60 + 34 * CGFloat(row)), size: 9, from: Date(timeIntervalSinceNow: Double(index * 100 + row))).flatMap(\.1)
        })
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

    /// Swaps the ink of a shown page again and again, as each changed word does.
    @MainActor func testSwappingInk() throws {
        let session = try open(TestPDFs.data(pages: 1))
        let page = try XCTUnwrap(session.engine.document.page(at: 0))
        let strokes = try inkedPage(0).strokes
        say("SWAP strokes \(strokes.count)")
        for round in 0..<5 {
            for _ in 0..<60 { autoreleasepool { _ = PKDrawing(strokes: strokes).bounds } }
            say("SWAP drawings only \((round + 1) * 60) \(mb(Self.footprint()))")
        }
        let window = hold(session)
        defer { window.isHidden = true }
        for undo in [false, true] {
            for round in 0..<5 {
                for step in 0..<60 {
                    autoreleasepool {
                        let now = session.ink.lift(page)
                        let next = PKDrawing(strokes: Array(strokes.dropLast(step % 7)))
                        if undo {
                            session.replaceDrawing(on: page, with: next, undoingTo: now)
                        } else {
                            session.ink.update(page, drawing: next)
                            session.overlayProvider.overlay(for: page)?.setDrawing(next)
                        }
                    }
                    run(0.02)
                }
                say("SWAP undo \(undo) \((round + 1) * 60) \(mb(Self.footprint()))")
            }
        }
        run(4)
        session.undoManager.removeAllActions()
        run(1)
        say("SWAP after clearing undo \(mb(Self.footprint()))")
    }

    /// Writes on a PDF and saves it again and again, with each step's memory let go the
    /// way the app's own event loop does.
    @MainActor func testSavingAgainAndAgain() throws {
        let data = autoreleasepool { scans(20) }
        run(0.5)
        let session = try open(data)
        let window = hold(session)
        defer { window.isHidden = true }
        let page = try XCTUnwrap(session.engine.document.page(at: 0))
        say("AGAIN file \(mb(Double(data.count) / 1_048_576)) opened \(mb(Self.footprint()))")
        for round in 1...12 {
            autoreleasepool {
                let stroke = TestPDFs.stroke(from: CGPoint(x: 100, y: 100 + 20 * round), to: CGPoint(x: 300, y: 100 + 20 * round))
                session.inkDidChange(on: page, drawing: PKDrawing(strokes: session.ink.lift(page).strokes + [stroke]))
                let done = expectation(description: "saved")
                DispatchQueue.main.async { session.saveNow { done.fulfill() } }
                wait(for: [done], timeout: 60)
            }
            run(0.3)
            say("AGAIN \(round) \(mb(Self.footprint()))")
        }
        for round in 1...4 {
            autoreleasepool { _ = session.engine.serialized()?.count }
            say("AGAIN pages written out \(round) \(mb(Self.footprint()))")
        }
    }
}
