import XCTest
import CoreGraphics
@testable import InkfoldCore

final class PageRecipeTests: XCTestCase {
    private let letter = CGRect(x: 0, y: 0, width: 612, height: 792)

    func testAddingAndRemovingLinesMakesThePageWholeAgainAtEveryRotation() throws {
        let box = CGRect(x: 10, y: 20, width: 600, height: 800)
        for rotation in [0, 90, 180, 270] {
            let open = GapPlanner.plan(pageBox: box, rotation: rotation, atDisplayY: 250, height: 120)
            let ruled = PageRecipe.whole(box).applying(open, style: .lined)
            XCTAssertEqual(ruled.parts.count, 2)
            XCTAssertEqual(ruled.rulings.count, 1)
            XCTAssertNil(ruled.wholeShift(of: box))
            let width = Double(open.mapper.displaySize.width)
            let space = try XCTUnwrap(GapPlanner.spaces([], afterOpeningAt: 250, height: 120, column: nil, columnEnd: nil, rotation: rotation, pageWidth: width).first)
            let closed = ruled.applying(GapPlanner.plan(removing: space, pageBox: open.pageBox), style: .blank)
            XCTAssertEqual(try XCTUnwrap(closed.wholeShift(of: box)).x, -10, accuracy: 1e-6)
            XCTAssertEqual(try XCTUnwrap(closed.wholeShift(of: box)).y, -20, accuracy: 1e-6)
        }
    }

    func testPartsNeverMultiplyWithRepeatedChanges() throws {
        var box = letter
        var recipe = PageRecipe.whole(letter)
        var spaces: [AddedSpace] = []
        func open(at y: Double, column: ClosedRange<Double>, end: Double) {
            let shared = GapPlanner.sharedEnd(end, below: y, among: spaces, pageWidth: 612)
            let plan = GapPlanner.plan(pageBox: box, rotation: 0, atDisplayY: y, height: 120, column: column, columnEnd: shared)
            recipe = recipe.applying(plan, style: .grid)
            spaces = GapPlanner.spaces(spaces, afterOpeningAt: y, height: 120, column: column, columnEnd: shared, rotation: 0, pageWidth: 612)
            box = plan.pageBox
        }
        open(at: 200, column: 306...612, end: 500)
        open(at: 250, column: 0...306, end: 620)
        open(at: 500, column: 306...612, end: 740)
        XCTAssertEqual(spaces.count, 3)
        XCTAssertLessThanOrEqual(recipe.parts.count, 8)
        let covered = recipe.parts.map { $0.source.width * $0.source.height }.reduce(0, +)
        XCTAssertEqual(covered, 612 * 792, accuracy: 1, "Part of the page is missing or shown twice")
        while let space = spaces.last {
            let plan = GapPlanner.plan(removing: space, pageBox: box)
            recipe = recipe.applying(plan, style: .blank)
            spaces = GapPlanner.spaces(spaces, afterRemoving: space, pageWidth: 612)
            box = plan.pageBox
        }
        XCTAssertEqual(recipe.wholeShift(of: letter), .zero)
        XCTAssertEqual(box, letter)
    }

    func testARecipeReadsBack() throws {
        let plan = GapPlanner.plan(pageBox: letter, rotation: 90, atDisplayY: 100, height: 120)
        let recipe = PageRecipe.whole(letter).applying(plan, style: .dotted)
        let read = try JSONDecoder().decode(PageRecipe.self, from: JSONEncoder().encode(recipe))
        XCTAssertEqual(read, recipe)
    }
}
