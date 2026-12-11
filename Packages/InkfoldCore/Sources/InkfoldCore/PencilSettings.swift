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
