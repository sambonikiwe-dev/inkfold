import Foundation

/// How wide someone writes for their letters' height, learnt from the words read so
/// far. A word far from that was probably misread.
public struct HandWidth {
    private static let usual = -0.6..<0.7
    private static let reach = -0.6..<0.45
    private var recent: [Double] = []

    public init() {}

    /// Takes a word's `WritingRun.stretch`, which is 0 for a hand as wide as the font.
    public mutating func learn(_ stretch: Double) {
        recent = recent.suffix(15) + [stretch]
    }

    /// Whether a word is about as wide as this hand would write it. There is more room
    /// below, because a long tail on an "f" or "y" widens the ink.
    public func fits(_ stretch: Double) -> Bool {
        guard recent.count >= 4 else { return Self.usual.contains(stretch) }
        return Self.reach.contains(stretch - InkMath.median(recent))
    }
}
