import InkfoldCore
import PDFKit
import PencilKit
import XCTest
@testable import Inkfold

final class PaceProbe: XCTestCase {
    struct Line: Codable { let font: String; let level: Int; let text: String; let strokes: [[[Double]]]; let word: [Int] }

    override func tearDown() { UserDefaults.standard.removeObject(forKey: "changesWordByWord"); UserDefaults.standard.removeObject(forKey: "writesInPenFont") }

    func testParts() async throws {
        let lines = try JSONDecoder().decode([Line].self, from: Data(contentsOf: URL(fileURLWithPath: "/tmp/pen/hand2.json"))).filter { ["Nothi", "GiveY", "Gaegu", "Myner"].contains(String($0.font.prefix(5))) && $0.level == 1 }
        func ink(_ p: [[Double]]) -> PKStroke { PKStroke(ink: PKInk(.pen, color: .blue), path: PKStrokePath(controlPoints: p.map { PKStrokePoint(location: CGPoint(x: $0[0], y: $0[1]), timeOffset: 0, size: CGSize(width: 2.6, height: 2.6), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2) }, creationDate: Date())) }
        func bare(_ s: String) -> String { s.lowercased().trimmingCharacters(in: .punctuationCharacters) }
        var log = ""
        let c = Date(); await MainActor.run { _ = UITextChecker().rangeOfMisspelledWord(in: "people", range: NSRange(location: 0, length: 6), startingAt: 0, wrap: false, language: "en_GB") }; log += "first spell check \(Date().timeIntervalSince(c))\n"
        for back in [0, 1, 2] {
            var n = 0, right = 0, wrong = 0, times: [Double] = []
            for line in lines.prefix(12) {
                let s = line.strokes.map(ink), truth = line.text.split(separator: " ").map { bare(String($0)) }
                for w in truth.indices {
                    let mine = s.indices.filter { line.word[$0] <= w && line.word[$0] >= w - back }
                    let left = s.indices.filter { line.word[$0] == w }.map { line.strokes[$0].map { $0[0] }.min()! }.min()!
                    let a = Date(); let r = await HandwritingReader.read(mine.map { s[$0] }, angle: 0, letterHeight: 11); times.append(Date().timeIntervalSince(a))
                    let own = r.filter { ($0.start + $0.end) / 2 > left }
                    n += 1; if !own.isEmpty, own.allSatisfy(\.isClear) { if bare(own.map(\.text).joined(separator: " ")) == truth[w] { right += 1 } else { wrong += 1 } }
                }
            }
            times.sort()
            log += "context \(back): words \(n) right \(right) wrong \(wrong) median \(times[n / 2]) p90 \(times[n * 9 / 10])\n"
        }
        try log.write(toFile: "/tmp/pen/parts.txt", atomically: true, encoding: .utf8)
    }

    func testPace() throws {
        let lines = try JSONDecoder().decode([Line].self, from: Data(contentsOf: URL(fileURLWithPath: "/tmp/pen/hand2.json")))
        var log = "", all: [Double] = [], slowest = 0.0, slowAdd = 0.0
        for (old, chosen) in [(0, lines.filter { $0.level == 1 }.enumerated().filter { $0.offset % 12 < 1 }.map(\.element)), (1200, [lines[0]])] {
            for line in chosen {
                let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                let url = folder.appendingPathComponent("a.pdf")
                try TestPDFs.data(pages: 1).write(to: url)
                let file = DocumentFile(url: url)
                let session = try DocumentSession(file: file, data: file.read(), recordID: UUID(), startPage: 0)
                let page = try XCTUnwrap(session.engine.document.page(at: 0))
                session.tool = .pen; session.writesInPenFont = true; session.changesWordByWord = true
                func ink(_ p: [[Double]], dy: Double = 300) -> PKStroke {
                    PKStroke(ink: PKInk(.pen, color: .blue), path: PKStrokePath(controlPoints: p.map { PKStrokePoint(location: CGPoint(x: $0[0], y: $0[1] + dy), timeOffset: 0, size: CGSize(width: 2.6, height: 2.6), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2) }, creationDate: Date()))
                }
                if old > 0 {
                    let more = (0..<old).map { n in ink(line.strokes[n % line.strokes.count], dy: Double(n / 60) * 9 - 50) }
                    session.inkDidChange(on: page, drawing: PKDrawing(strokes: more))
                }
                var ends: [Int: Date] = [:], nextStart: [Int: Date] = [:], gone: [Int: Date] = [:], dates: [Int: Set<Date>] = [:]
                func spin(_ s: Double) {
                    let end = Date(timeIntervalSinceNow: s)
                    while Date() < end {
                        let a = Date(); RunLoop.main.run(until: min(end, Date(timeIntervalSinceNow: 0.01))); slowest = max(slowest, Date().timeIntervalSince(a) - 0.01)
                        let live = Set(session.ink.lift(page).strokes.map(\.path.creationDate))
                        for (w, d) in dates where gone[w] == nil && ends[w] != nil && !d.isEmpty && d.isDisjoint(with: live) { gone[w] = Date() }
                    }
                }
                for (n, s) in line.strokes.enumerated() {
                    let w = line.word[n]
                    session.autoTidy.penDown(); spin(0.1)
                    session.autoTidy.penUp()
                    let stroke = ink(s)
                    let a = Date()
                    let drawing = PKDrawing(strokes: session.ink.lift(page).strokes + [stroke])
                    session.autoTidy.strokesAdded([stroke], on: page)
                    session.inkDidChange(on: page, drawing: drawing)
                    slowAdd = max(slowAdd, Date().timeIntervalSince(a))
                    dates[w, default: []].insert(stroke.path.creationDate)
                    if n + 1 == line.strokes.count || line.word[n + 1] != w { ends[w] = Date() }
                    if n > 0, line.word[n - 1] != w { nextStart[w - 1] = Date() }
                    spin(0.09)
                }
                spin(5)
                let waits = dates.keys.sorted().map { w -> String in
                    guard let g = gone[w], let s = nextStart[w] ?? ends[w] else { return "own" }
                    if nextStart[w] != nil { all.append(g.timeIntervalSince(s)) }
                    return String(format: "%.2f", g.timeIntervalSince(s))
                }
                let count = session.ink.lift(page).strokes.count
                log += "\(line.font.prefix(8)) old \(old) | \(line.text) | \(waits.joined(separator: " ")) | strokes \(count) | slowest step \(slowest) add \(slowAdd)\n"; slowest = 0; slowAdd = 0
            }
        }
        let t = all.sorted()
        log += "== after the next word's first stroke: words \(t.count) median \(t[t.count / 2]) p90 \(t[t.count * 9 / 10]) max \(t.last!)\n"
        try log.write(toFile: "/tmp/pen/pace.txt", atomically: true, encoding: .utf8)
    }
}
