import CoreGraphics
import Foundation
import XCTest
@testable import InkfoldCore

/// A made-up page of 300 by 120 points to print on, with a line of writing at 60.
struct MadeUpPage {
    private(set) var shades = [Double](repeating: 1, count: 600 * 240)

    mutating func fill(_ rect: CGRect, shade: Double) {
        for y in max(Int(rect.minY * 2), 0)..<min(max(Int((rect.maxY * 2).rounded(.up)), 0), 240) {
            for x in max(Int(rect.minX * 2), 0)..<min(max(Int((rect.maxX * 2).rounded(.up)), 0), 600) {
                shades[y * 600 + x] = min(shades[y * 600 + x], shade)
            }
        }
    }

    mutating func rule(every spacing: Double, shade: Double = 0.6) {
        for y in stride(from: spacing, to: 120, by: spacing) {
            fill(CGRect(x: 0, y: y, width: 300, height: 0.5), shade: shade)
        }
    }

    mutating func square(every spacing: Double) {
        rule(every: spacing)
        for x in stride(from: spacing, to: 300, by: spacing) {
            fill(CGRect(x: x, y: 0, width: 0.5, height: 120), shade: 0.6)
        }
    }

    /// Upright strokes with bars between them, like small print.
    mutating func label(at x: Double, shade: Double = 0) {
        for letter in 0..<4 {
            let left = x + Double(letter) * 5
            fill(CGRect(x: left, y: 54, width: 1, height: 6), shade: shade)
            fill(CGRect(x: left, y: 56.5, width: 3.5, height: 0.8), shade: shade)
        }
    }

    mutating func border(at x: Double, shade: Double = 0, width: Double = 0.5) {
        fill(CGRect(x: x, y: 20, width: width, height: 80), shade: shade)
    }

    /// Grey, darker to one side, and grainy, the way a scan is.
    mutating func scan(noise: Double = 0.06) {
        var random: UInt64 = 7
        for index in shades.indices {
            random = random &* 6364136223846793005 &+ 1442695040888963407
            let grain = Double(random >> 33) / Double(UInt32.max >> 1) * 2 - 1
            let shadow = 0.12 * Double(index % 600) / 600
            shades[index] = min(max(0.86 - 0.7 * (1 - shades[index]) - shadow + noise * grain, 0), 1)
        }
    }

    var printed: PrintedPage {
        PrintedPage(pixels: shades.map { UInt8($0 * 255) }, width: 600, height: 240, scale: 2)!
    }

    func hasPrint(angle: Double = 0) -> Bool {
        [58.0, 60, 62].contains { printed.hasPrint(from: 130, to: 165, base: $0, size: 11, angle: angle) }
    }
}

final class PrintedPageTests: XCTestCase {
    private func page(_ build: (inout MadeUpPage) -> Void) -> MadeUpPage {
        var page = MadeUpPage()
        build(&page)
        return page
    }

    func testPaperIsNoPrint() {
        let papers: [(String, MadeUpPage)] = [
            ("blank", page { _ in }),
            ("ruled", page { $0.rule(every: 24) }),
            ("closely ruled", page { $0.rule(every: 10, shade: 0.3) }),
            ("squared", page { $0.square(every: 24) }),
            ("small squares", page { $0.square(every: 14) }),
            ("squares inside a margin", page { page in
                stride(from: 135.0, to: 300, by: 17).forEach { page.fill(CGRect(x: $0, y: 20, width: 0.5, height: 90), shade: 0.6) }
            }),
            ("tinted row", page { $0.fill(CGRect(x: 20, y: 45, width: 260, height: 22), shade: 0.85) }),
            ("dark row", page { $0.fill(CGRect(x: 0, y: 45, width: 300, height: 22), shade: 0.3) }),
            ("watermark", page { $0.fill(CGRect(x: 140, y: 10, width: 14, height: 100), shade: 0.9) }),
            ("line to write on", page { $0.fill(CGRect(x: 60, y: 60.5, width: 180, height: 1), shade: 0) })
        ]
        for (name, page) in papers {
            XCTAssertFalse(page.hasPrint(), name)
            XCTAssertFalse(page.hasPrint(angle: 0.02), "\(name), written at a slope")
            var scan = page
            scan.scan()
            XCTAssertFalse(scan.hasPrint(), "\(name), scanned")
        }
    }

    func testLabelsAndBordersArePrint() {
        let prints: [(String, MadeUpPage)] = [
            ("label", page { $0.label(at: 140) }),
            ("grey label", page { $0.label(at: 140, shade: 0.5) }),
            ("label on ruled paper", page { $0.rule(every: 24); $0.label(at: 140) }),
            ("label on squared paper", page { $0.square(every: 24); $0.label(at: 146) }),
            ("border", page { $0.border(at: 148) }),
            ("border on ruled paper", page { $0.rule(every: 24); $0.border(at: 148, shade: 0.2) }),
            ("border in a tinted row", page { $0.fill(CGRect(x: 20, y: 45, width: 260, height: 22), shade: 0.85); $0.border(at: 148, shade: 0.4) })
        ]
        for (name, page) in prints {
            XCTAssertTrue(page.hasPrint(), name)
            var scan = page
            scan.scan()
            XCTAssertTrue(scan.hasPrint(), "\(name), scanned")
        }
        XCTAssertTrue(page { $0.border(at: 148, shade: 0.8) }.hasPrint(), "faint border")
        XCTAssertFalse(page { $0.label(at: 100) }.hasPrint(), "label outside the gap")
        XCTAssertFalse(page { $0.fill(CGRect(x: 130, y: 66, width: 35, height: 8), shade: 0) }.hasPrint(), "print under the line")
    }
}
