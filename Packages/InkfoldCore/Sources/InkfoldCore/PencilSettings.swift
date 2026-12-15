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

/// Decides when the page must hold still under the writing hand: while the
/// Pencil touches the screen, and while a palm-sized touch rests on it.
public struct ScrollLock: Equatable {
    public static let palmRadius: Double = 30

    public private(set) var pencilTouches = 0
    public private(set) var palmTouches = 0

    public init() {}

    public static func isPalm(majorRadius: Double) -> Bool {
        majorRadius >= palmRadius
    }

    public var isLocked: Bool { pencilTouches > 0 || palmTouches > 0 }

    public mutating func pencilDown() { pencilTouches += 1 }
    public mutating func pencilUp() { pencilTouches = max(pencilTouches - 1, 0) }
    public mutating func palmDown() { palmTouches += 1 }
    public mutating func palmUp() { palmTouches = max(palmTouches - 1, 0) }
    public mutating func reset() { self = ScrollLock() }
}
