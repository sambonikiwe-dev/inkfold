import InkfoldCore
import PDFKit
import PencilKit
import XCTest
@testable import Inkfold

final class WordProbe: XCTestCase {
    func testWords() async throws {
        struct Line: Codable { let font: String; let level: Int; let text: String; let strokes: [[[Double]]]; let word: [Int] }
        let lines = try JSONDecoder().decode([Line].self, from: Data(contentsOf: URL(fileURLWithPath: "/tmp/pen/hand2.json")))
        var log = ""
        var totals: [String: [String: [Int]]] = [:]
        var times: [String: [Double]] = [:]
        func bare(_ s: String) -> String { s.lowercased().trimmingCharacters(in: .punctuationCharacters) }
        for line in lines {
            let truth = line.text.split(separator: " ").map { bare(String($0)) }
            let strokes = line.strokes.map { s -> PKStroke in
                let points = s.map { PKStrokePoint(location: CGPoint(x: $0[0], y: $0[1]), timeOffset: 0, size: CGSize(width: 2.2, height: 2.2), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2) }
                return PKStroke(ink: PKInk(.pen, color: .blue), path: PKStrokePath(controlPoints: points, creationDate: Date()))
            }
            var row = "\(line.font.prefix(9)) \(line.level) | \(line.text) |"
            for (name, back) in [("alone", 0), ("one", 1), ("two", 2), ("four", 4)] {
                var heard: [String] = []
                for n in truth.indices {
                    let mine = strokes.indices.filter { line.word[$0] == n }
                    let ctx = strokes.indices.filter { line.word[$0] < n && line.word[$0] >= n - back }
                    guard !mine.isEmpty else { continue }
                    let left = mine.map { line.strokes[$0].map { $0[0] }.min()! }.min()!
                    let begin = Date()
                    let words = await HandwritingReader.read((ctx + mine).map { strokes[$0] }, angle: 0, letterHeight: 11)
                    times[name, default: []].append(Date().timeIntervalSince(begin))
                    let own = words.filter { ($0.start + $0.end) / 2 > left - 2 }
                    let text = own.map(\.text).joined(separator: " ")
                    let isClear = !own.isEmpty && own.allSatisfy(\.isClear)
                    let isRight = bare(text) == truth[n]
                    heard.append((isClear ? "" : "?") + text)
                    var t = totals[name, default: [:]][line.font, default: [0, 0, 0]]
                    t[0] += 1; t[1] += isClear && isRight ? 1 : 0; t[2] += isClear && !isRight ? 1 : 0
                    totals[name, default: [:]][line.font] = t
                }
                row += " \(name): \(heard.joined(separator: " ")) |"
            }
            log += row + "\n"
        }
        for (name, fonts) in totals.sorted(by: { $0.key < $1.key }) {
            let sums = fonts.values.reduce([0, 0, 0]) { [$0[0] + $1[0], $0[1] + $1[1], $0[2] + $1[2]] }
            let t = times[name]!.sorted()
            log += "== \(name) words \(sums[0]) right \(sums[1]) wrong \(sums[2]) | ms median \(Int(t[t.count / 2] * 1000)) p90 \(Int(t[t.count * 9 / 10] * 1000)) | " + fonts.sorted { $0.key < $1.key }.map { "\($0.key.prefix(5)) \($0.value[1])/\($0.value[0]) w\($0.value[2])" }.joined(separator: ", ") + "\n"
        }
        let view = PKCanvasView(frame: CGRect(x: 0, y: 0, width: 612, height: 792))
        for count in [100, 500, 1500] {
            let many = (0..<count).map { n -> PKStroke in
                let points = (0..<20).map { PKStrokePoint(location: CGPoint(x: Double(n % 60) * 10 + Double($0) * 0.4, y: Double(n / 60) * 25 + Double($0 % 5) * 2 + 10), timeOffset: 0, size: CGSize(width: 2.6, height: 2.6), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2) }
                return PKStroke(ink: PKInk(.pen, color: .blue), path: PKStrokePath(controlPoints: points, creationDate: Date()))
            }
            let begin = Date()
            for _ in 0..<5 { await MainActor.run { view.drawing = PKDrawing(strokes: many) } }
            log += "setDrawing \(count) strokes: \(Date().timeIntervalSince(begin) / 5 * 1000) ms\n"
        }
        try FileManager.default.createDirectory(atPath: "/tmp/pen", withIntermediateDirectories: true)
        try log.write(toFile: "/tmp/pen/words.txt", atomically: true, encoding: .utf8)
    }
}
