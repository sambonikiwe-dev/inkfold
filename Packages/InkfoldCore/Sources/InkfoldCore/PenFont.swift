import Foundation

/// The handwriting fonts the pen can write in.
public enum PenFont: String, CaseIterable, Identifiable, Codable {
    case playwrite
    case badScript

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .playwrite: return "Playwrite New Zealand"
        case .badScript: return "Bad Script"
        }
    }

    /// The name shared by the font's files: the font, its pen strokes and its licence.
    public var fileName: String {
        switch self {
        case .playwrite: return "PenPlaywrite"
        case .badScript: return "PenBadScript"
        }
    }
}

/// A font's letters as single pen strokes through the middle of each shape, in
/// font units with y running up. Letters go by their glyph number in the font.
public struct PenLetters: Decodable {
    public let unitsPerEm: Double
    public let xHeight: Double
    private let glyphs: [String: [[Double]]]

    /// The strokes of a glyph, or nil if this font can't write it.
    public func strokes(for glyph: Int) -> [[CGPoint]]? {
        glyphs[String(glyph)]?.map { numbers in
            stride(from: 0, to: numbers.count - 1, by: 2).map { CGPoint(x: numbers[$0], y: numbers[$0 + 1]) }
        }
    }
}

/// A word set in a pen font: its strokes and how far it reaches, in font units.
public struct PenWord {
    public let strokes: [[CGPoint]]
    public let width: Double

    public init(strokes: [[CGPoint]], width: Double) {
        self.strokes = strokes
        self.width = width
    }

    /// Several words side by side as one, `space` apart.
    public init(_ words: [PenWord], space: Double) {
        var strokes: [[CGPoint]] = []
        var x = 0.0
        for word in words {
            strokes += word.strokes.map { stroke in stroke.map { CGPoint(x: Double($0.x) + x, y: Double($0.y)) } }
            x += word.width + space
        }
        self.init(strokes: strokes, width: max(x - space, 0))
    }
}
