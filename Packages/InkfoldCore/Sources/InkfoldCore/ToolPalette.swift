import Foundation
import CoreGraphics

public enum MarkupTool: String, CaseIterable, Identifiable, Codable {
    case pen
    case highlighter
    case eraser
    case underline
    case lasso
    case textMarkup
    case note

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .pen: return "Pen"
        case .highlighter: return "Highlighter"
        case .eraser: return "Eraser"
        case .underline: return "Underline"
        case .lasso: return "Lasso"
        case .textMarkup: return "Select text"
        case .note: return "Sticky note"
        }
    }

    public var drawsInk: Bool { self == .pen || self == .highlighter || self == .underline || self == .eraser || self == .lasso }
    public var hasColour: Bool { self == .pen || self == .highlighter || self == .underline }
}

/// An RGBA colour as plain numbers so tool settings can be stored and tested.
public struct InkColour: Codable, Equatable, Hashable {
    public var red: Double
    public var green: Double
    public var blue: Double
    public var alpha: Double

    public init(red: Double, green: Double, blue: Double, alpha: Double = 1) {
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
    }

    public init?(hex: String) {
        var text = hex.trimmingCharacters(in: .whitespaces)
        if text.hasPrefix("#") { text.removeFirst() }
        guard text.count == 6, let value = UInt32(text, radix: 16) else { return nil }
        self.init(
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255
        )
    }
}

public struct ToolSetting: Codable, Equatable {
    public var colourIndex: Int
    public var widthIndex: Int
}

/// Four quick colours and three widths per drawing tool, with the last choice
/// remembered per tool.
public struct ToolPalette: Codable, Equatable {
    public static let penColours = ["#1C1C1E", "#1E5EFF", "#E5484D", "#2F9E44"].compactMap(InkColour.init(hex:))
    public static let highlighterColours = ["#FFD60A", "#7CF29A", "#FF8FC7", "#7CC4FF"].compactMap(InkColour.init(hex:))
    public static let penColourNames = ["Black", "Blue", "Red", "Green"]
    public static let highlighterColourNames = ["Yellow", "Green", "Pink", "Blue"]
    public static let widthNames = ["Fine", "Medium", "Bold"]
    public static let penWidths: [Double] = [0.88, 2.2, 3.6]
    public static let underlineWidths: [Double] = [1.2, 2.2, 3.6]
    public static let highlighterWidths: [Double] = [10, 16, 24]
    public static let eraserWidths: [Double] = [8, 16, 32]

    public var settings: [MarkupTool: ToolSetting]

    public init() {
        settings = [
            .pen: ToolSetting(colourIndex: 0, widthIndex: 1),
            .highlighter: ToolSetting(colourIndex: 0, widthIndex: 1),
            .underline: ToolSetting(colourIndex: 2, widthIndex: 0),
            .eraser: ToolSetting(colourIndex: 0, widthIndex: 1)
        ]
    }

    /// Spoken and shown names for a tool's colours, in the same order as `colours(for:)`.
    public static func colourNames(for tool: MarkupTool) -> [String] {
        tool == .highlighter ? highlighterColourNames : penColourNames
    }

    public static func colours(for tool: MarkupTool) -> [InkColour] {
        tool == .highlighter ? highlighterColours : penColours
    }

    public static func widths(for tool: MarkupTool) -> [Double] {
        switch tool {
        case .highlighter: return highlighterWidths
        case .eraser: return eraserWidths
        case .underline: return underlineWidths
        default: return penWidths
        }
    }

    public func setting(for tool: MarkupTool) -> ToolSetting {
        settings[tool] ?? ToolPalette().settings[tool] ?? ToolSetting(colourIndex: 0, widthIndex: 1)
    }

    public func colour(for tool: MarkupTool) -> InkColour {
        let list = ToolPalette.colours(for: tool)
        let index = min(max(setting(for: tool).colourIndex, 0), list.count - 1)
        return list[index]
    }

    public func width(for tool: MarkupTool) -> Double {
        let list = ToolPalette.widths(for: tool)
        let index = min(max(setting(for: tool).widthIndex, 0), list.count - 1)
        return list[index]
    }

    public mutating func select(colourIndex: Int, for tool: MarkupTool) {
        var current = setting(for: tool)
        current.colourIndex = min(max(colourIndex, 0), ToolPalette.colours(for: tool).count - 1)
        settings[tool] = current
    }

    public mutating func select(widthIndex: Int, for tool: MarkupTool) {
        var current = setting(for: tool)
        current.widthIndex = min(max(widthIndex, 0), ToolPalette.widths(for: tool).count - 1)
        settings[tool] = current
    }
}
