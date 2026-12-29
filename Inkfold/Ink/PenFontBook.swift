import CoreText
import Foundation
import InkfoldCore

/// Sets words in a pen font. The font file picks and places the letters, joins
/// included, and its pen strokes draw them.
final class PenFontBook {
    let xHeight: Double
    private(set) var letterWidth = 0.0
    private let font: CTFont
    private let letters: PenLetters
    private static let lock = NSLock()
    private static var loaded: [PenFont: PenFontBook] = [:]

    /// The book for `font`, read from the app once and then kept.
    static func book(for font: PenFont) -> PenFontBook? {
        lock.lock()
        defer { lock.unlock() }
        if let known = loaded[font] { return known }
        let book = PenFontBook(font)
        loaded[font] = book
        return book
    }

    private init?(_ font: PenFont) {
        guard let fontFile = Bundle.main.url(forResource: font.fileName, withExtension: "ttf"),
              let lettersFile = Bundle.main.url(forResource: font.fileName, withExtension: "json"),
              let descriptors = CTFontManagerCreateFontDescriptorsFromURL(fontFile as CFURL) as? [CTFontDescriptor],
              let descriptor = descriptors.first,
              let data = try? Data(contentsOf: lettersFile),
              let letters = try? JSONDecoder().decode(PenLetters.self, from: data) else { return nil }
        self.font = CTFontCreateWithFontDescriptor(descriptor, CGFloat(letters.unitsPerEm), nil)
        self.letters = letters
        xHeight = letters.xHeight
        letterWidth = usualLetterWidth()
    }

    /// How wide this font's letters are on average, in x-heights.
    private func usualLetterWidth() -> Double {
        let sample = "thequickbrownfoxjumpsoverlazydog"
        return (word(sample)?.width ?? 0) / xHeight / Double(sample.count)
    }

    /// `text` split at its spaces, or nil if this font can't write all of it.
    func words(in text: String) -> [PenWord]? {
        let parts = text.split(whereSeparator: \.isWhitespace).map(String.init)
        let words = parts.compactMap(word)
        return words.count == parts.count && !words.isEmpty ? words : nil
    }

    private func word(_ text: String) -> PenWord? {
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font]))
        var strokes: [[CGPoint]] = []
        for run in (CTLineGetGlyphRuns(line) as? [CTRun]) ?? [] {
            guard isSetInThisFont(run) else { return nil }
            let count = CTRunGetGlyphCount(run)
            var glyphs = [CGGlyph](repeating: 0, count: count)
            var places = [CGPoint](repeating: .zero, count: count)
            CTRunGetGlyphs(run, CFRange(location: 0, length: 0), &glyphs)
            CTRunGetPositions(run, CFRange(location: 0, length: 0), &places)
            for (glyph, place) in zip(glyphs, places) {
                guard glyph != 0, let letter = letters.strokes(for: Int(glyph)) else { return nil }
                strokes += letter.map { stroke in stroke.map { CGPoint(x: $0.x + place.x, y: $0.y + place.y) } }
            }
        }
        let width = CTLineGetTypographicBounds(line, nil, nil, nil)
        return strokes.isEmpty ? nil : PenWord(strokes: strokes, width: width)
    }

    /// Letters the font lacks come back set in another font.
    private func isSetInThisFont(_ run: CTRun) -> Bool {
        let attributes = CTRunGetAttributes(run) as NSDictionary
        guard let used = attributes[kCTFontAttributeName as String] else { return false }
        return CTFontCopyPostScriptName(used as! CTFont) == CTFontCopyPostScriptName(font)
    }
}
