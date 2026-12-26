import Foundation

/// What a double-tap or squeeze on Apple Pencil does.
public enum PencilAction: String, CaseIterable, Identifiable, Codable {
    case followSystem
    case eraser
    case previousTool
    case nothing

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .followSystem: return "Same as iPad Settings"
        case .eraser: return "Switch to eraser and back"
        case .previousTool: return "Switch to the last tool"
        case .nothing: return "Do nothing"
        }
    }
}

/// Remembers the tool to go back to when Pencil gestures flip between tools.
public struct PencilToolSwitch: Equatable {
    public private(set) var remembered: MarkupTool?

    public init(remembered: MarkupTool? = nil) {
        self.remembered = remembered
    }

    /// The tool to use after a gesture. `followSystem` must be resolved first;
    /// if it isn't, it acts like `eraser`.
    public mutating func tool(after action: PencilAction, current: MarkupTool) -> MarkupTool {
        switch action {
        case .nothing:
            return current
        case .previousTool:
            let previous = remembered ?? .pen
            remembered = current
            return previous
        case .eraser, .followSystem:
            if current == .eraser {
                let back = remembered ?? .pen
                remembered = nil
                return back
            }
            remembered = current
            return .eraser
        }
    }
}

/// Decides how much of the page's movement to hold back under the writing hand.
/// Everything stops while the Pencil or the flat of a hand touches the screen.
/// One wide touch alone may be the edge of a resting hand or a thumb laid flat,
/// so it only stops one-finger scrolling, and a second finger can still zoom.
public enum ScrollLock {
    public enum Hold: Equatable {
        case nothing
        case oneFingerScrolling
        case everything
    }

    /// Fingers and thumbs measure about 20 to 42 points across their widest
    /// radius, so only something wider can be part of a resting hand.
    public static let palmRadius: Double = 45
    public static let handRadius: Double = 60

    public static func isPalm(majorRadius: Double) -> Bool {
        majorRadius >= palmRadius
    }

    /// `touchRadii` holds the widest radius seen for each touch that isn't the
    /// Pencil. While `isZooming`, a finger that flattens doesn't stop the pinch.
    public static func hold(pencilTouches: Int, touchRadii: [Double], isZooming: Bool = false) -> Hold {
        if pencilTouches > 0 {
            return .everything
        }
        let wide = touchRadii.filter(isPalm)
        guard !isZooming, !wide.isEmpty else { return .nothing }
        if touchRadii.count > 2 || wide.contains(where: { $0 >= handRadius }) {
            return .everything
        }
        return touchRadii.count == 1 ? .oneFingerScrolling : .nothing
    }
}
