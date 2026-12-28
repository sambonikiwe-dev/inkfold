import Foundation

/// The words of the tip at the Pen button, for someone with an Apple Pencil and
/// for someone without one.
public enum DrawingTip: Equatable, CaseIterable, Sendable {
    case pencilWrites
    case fingerDraws

    public static let actionTitle = "Draw with finger"

    public var title: String {
        switch self {
        case .pencilWrites: return "Apple Pencil writes. Your finger scrolls."
        case .fingerDraws: return "Draw with your finger"
        }
    }

    public var message: String {
        switch self {
        case .pencilWrites: return "Want to draw with your finger too?"
        case .fingerDraws: return "No Apple Pencil? Turn on finger drawing."
        }
    }
}

/// When the tip shows: with the first PDF, and once more if finger drags only
/// scroll and nothing has been written since the PDF opened.
public struct DrawingTipSchedule: Equatable, Sendable {
    public static let mostShows = 2
    public static let dragsBeforeRepeat = 3

    public private(set) var timesShown: Int
    private var drags = 0
    private var hasWritten = false

    public init(timesShown: Int = 0) {
        self.timesShown = timesShown
    }

    public var canRepeat: Bool {
        timesShown < Self.mostShows && !hasWritten
    }

    /// True when the tip is due as a PDF opens. The first PDF counts even if finger
    /// drawing is already on, so the tip never turns up on a later one.
    public mutating func pdfOpened(drawsWithFinger: Bool) -> Bool {
        guard timesShown == 0 else { return false }
        timesShown = 1
        return !drawsWithFinger
    }

    /// True when this drag makes the tip due again.
    public mutating func fingerDragged() -> Bool {
        guard canRepeat else { return false }
        drags += 1
        guard drags >= Self.dragsBeforeRepeat else { return false }
        timesShown = Self.mostShows
        return true
    }

    public mutating func wrote() {
        hasWritten = true
    }
}
