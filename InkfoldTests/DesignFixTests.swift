import InkfoldCore
import PDFKit
import SwiftUI
import XCTest
@testable import Inkfold

final class DesignFixTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        UserDefaults.standard.removeObject(forKey: "snapsToText")
        UserDefaults.standard.removeObject(forKey: "lineMark")
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
    }

    private func openSession(pages: Int = 2) throws -> DocumentSession {
        let url = folder.appendingPathComponent("Notes.pdf")
        try TestPDFs.data(pages: pages).write(to: url)
        let file = DocumentFile(url: url)
        return try DocumentSession(file: file, data: file.read(), recordID: UUID(), startPage: 0)
    }

    private func types(on page: PDFPage) -> [String] {
        page.annotations.compactMap(\.type)
    }

    func testTheAppsBlueIsDarkerInLightModeOnly() throws {
        let accent = try XCTUnwrap(UIColor(named: "AccentColor"))
        for (style, hex) in [(UIUserInterfaceStyle.light, "#2457C5"), (.dark, "#346BF9")] {
            let shown = accent.resolvedColor(with: UITraitCollection(userInterfaceStyle: style))
            let expected = try XCTUnwrap(InkColour(hex: hex))
            var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0
            shown.getRed(&red, green: &green, blue: &blue, alpha: nil)
            XCTAssertEqual(Double(red), expected.red, accuracy: 0.004)
            XCTAssertEqual(Double(green), expected.green, accuracy: 0.004)
            XCTAssertEqual(Double(blue), expected.blue, accuracy: 0.004)
        }
    }

    /// The grey is the tool bar's own over a white page, read from a dark mode picture.
    func testToolBarIconsStandOutInDarkModeAndKeepTheAppsBlueInLight() {
        XCTAssertEqual(MarkupToolbar.blue(in: .light), .accentColor)
        let dark = UITraitCollection(userInterfaceStyle: .dark)
        let icon = luminance(UIColor(MarkupToolbar.blue(in: .dark)).resolvedColor(with: dark))
        let bar = luminance(UIColor(white: 83 / 255, alpha: 1))
        XCTAssertGreaterThan((icon + 0.05) / (bar + 0.05), 4)
    }

    private func luminance(_ colour: UIColor) -> Double {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0
        colour.getRed(&red, green: &green, blue: &blue, alpha: nil)
        let parts = [red, green, blue].map { part -> Double in
            let value = Double(part)
            return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * parts[0] + 0.7152 * parts[1] + 0.0722 * parts[2]
    }

    func testOneStrokeUnderTextMakesAnUnderline() throws {
        let session = try openSession()
        let page = try XCTUnwrap(session.engine.document.page(at: 0))
        session.tool = .underline
        let stroke = TestPDFs.stroke(from: CGPoint(x: 72, y: 104), to: CGPoint(x: 140, y: 104))
        let add = try XCTUnwrap(session.textSnap(for: stroke, on: page), "The stroke under \"Page 1\" didn't snap to the text")
        add()
        XCTAssertTrue(types(on: page).contains("Underline"), "Annotations: \(types(on: page))")
        XCTAssertEqual(session.saveState, .edited)
    }

    func testStrikeModeMakesAStrikethrough() throws {
        let session = try openSession()
        let page = try XCTUnwrap(session.engine.document.page(at: 0))
        session.tool = .underline
        session.lineMark = .strikeOut
        let stroke = TestPDFs.stroke(from: CGPoint(x: 72, y: 88), to: CGPoint(x: 140, y: 88))
        try XCTUnwrap(session.textSnap(for: stroke, on: page))()
        XCTAssertTrue(types(on: page).contains("StrikeOut"), "Annotations: \(types(on: page))")
    }

    func testHighlighterSnapsToTextUnlessSwitchedOff() throws {
        let session = try openSession()
        let page = try XCTUnwrap(session.engine.document.page(at: 0))
        session.tool = .highlighter
        XCTAssertTrue(session.snapsToText, "Snap to text should be on by default")
        let stroke = TestPDFs.stroke(from: CGPoint(x: 72, y: 86), to: CGPoint(x: 140, y: 86), width: 16, ink: .marker)
        session.snapsToText = false
        XCTAssertNil(session.textSnap(for: stroke, on: page))
        session.snapsToText = true
        try XCTUnwrap(session.textSnap(for: stroke, on: page))()
        XCTAssertTrue(types(on: page).contains("Highlight"), "Annotations: \(types(on: page))")
    }

    func testStrokesAwayFromTextOrWithThePenStayAsInk() throws {
        let session = try openSession()
        let page = try XCTUnwrap(session.engine.document.page(at: 0))
        session.tool = .underline
        XCTAssertNil(session.textSnap(for: TestPDFs.stroke(from: CGPoint(x: 72, y: 400), to: CGPoint(x: 300, y: 400)), on: page))
        XCTAssertNil(session.textSnap(for: TestPDFs.stroke(from: CGPoint(x: 80, y: 60), to: CGPoint(x: 120, y: 160)), on: page))
        session.tool = .pen
        XCTAssertNil(session.textSnap(for: TestPDFs.stroke(from: CGPoint(x: 72, y: 104), to: CGPoint(x: 140, y: 104)), on: page))
    }

    func testAddingSpaceMakesTheCurrentPageTaller() throws {
        let session = try openSession()
        let before = try XCTUnwrap(session.engine.document.page(at: 0)).bounds(for: .mediaBox).height
        session.addSpace(onPage: 0, atDisplayY: 300)
        let after = try XCTUnwrap(session.engine.document.page(at: 0)).bounds(for: .mediaBox).height
        XCTAssertEqual(session.pageCount, 2)
        XCTAssertEqual(after, before + 120, accuracy: 0.5)
        XCTAssertNotEqual(session.saveState, .saved)
    }

    func testCopiesSayWhereTheNotesAre() throws {
        let session = try openSession()
        XCTAssertEqual(session.copyState, .localOnly, "A file in the app's temporary folder is a copy")
        session.didSaveBack(to: URL(fileURLWithPath: "/private/var/mobile/Library/CloudStorage/GoogleDrive-me/My Drive/Notes.pdf"))
        XCTAssertEqual(session.copyState, .savedBack("Google Drive"))
        session.markEdited()
        XCTAssertEqual(session.copyState, .localOnly, "Edits after saving back are only on this iPad again")
        session.didSaveBack(to: URL(fileURLWithPath: "/private/var/mobile/Containers/Shared/AppGroup/X/File Provider Storage/Lectures/Notes.pdf"))
        XCTAssertEqual(session.copyState, .savedBack("Lectures"))
    }

    func testBundleIdentifierComesFromTheSigningConfig() {
        let identifier = Bundle.main.bundleIdentifier ?? ""
        XCTAssertFalse(identifier.isEmpty)
        XCTAssertFalse(identifier.contains("$"), "The bundle ID setting didn't resolve: \(identifier)")
    }

    func testWritingSpaceMenuHidesSplitting() {
        XCTAssertEqual(PagesSheet.writingSpaceModes, [.extendDown, .notesPageAfter])
        XCTAssertEqual(SplitMode.extendDown.title, "Add space below")
    }
}
