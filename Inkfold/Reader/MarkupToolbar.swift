import InkfoldCore
import SwiftUI

struct MarkupToolbar: View {
    @ObservedObject var session: DocumentSession

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 14) {
                ForEach(MarkupTool.allCases) { tool in
                    toolButton(tool)
                }
                if session.tool.hasColour {
                    Divider().frame(height: 28)
                    colourButtons
                    Divider().frame(height: 28)
                    widthButtons
                } else if session.tool == .eraser {
                    Divider().frame(height: 28)
                    Text("Erases whole strokes")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else if session.tool == .lasso {
                    Divider().frame(height: 28)
                    lassoControls
                } else if session.tool == .textMarkup {
                    Divider().frame(height: 28)
                    textMarkupButtons
                } else if session.tool == .note {
                    Divider().frame(height: 28)
                    Text("Tap the page to add a note, or tap a note to edit it")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
        .background(.bar)
    }

    private func toolButton(_ tool: MarkupTool) -> some View {
        Button {
            session.tool = tool
        } label: {
            Image(systemName: symbol(for: tool))
                .font(.title3)
                .frame(width: 40, height: 36)
                .background(session.tool == tool ? Color.accentColor.opacity(0.18) : .clear, in: RoundedRectangle(cornerRadius: 8))
        }
        .accessibilityLabel(tool.title)
    }

    private var colourButtons: some View {
        let tool = session.tool
        let selected = session.palette.setting(for: tool).colourIndex
        return HStack(spacing: 10) {
            ForEach(Array(ToolPalette.colours(for: tool).enumerated()), id: \.offset) { index, colour in
                Button {
                    session.palette.select(colourIndex: index, for: tool)
                } label: {
                    Circle()
                        .fill(colour.color)
                        .frame(width: 24, height: 24)
                        .overlay(Circle().stroke(Color.primary.opacity(index == selected ? 0.8 : 0.15), lineWidth: index == selected ? 2.5 : 1))
                        .padding(4)
                }
                .accessibilityLabel("Colour \(index + 1)")
            }
        }
    }

    private var widthButtons: some View {
        let tool = session.tool
        let selected = session.palette.setting(for: tool).widthIndex
        return HStack(spacing: 8) {
            ForEach(Array(ToolPalette.widths(for: tool).enumerated()), id: \.offset) { index, _ in
                Button {
                    session.palette.select(widthIndex: index, for: tool)
                } label: {
                    Circle()
                        .fill(Color.primary)
                        .frame(width: CGFloat(5 + index * 4), height: CGFloat(5 + index * 4))
                        .frame(width: 30, height: 30)
                        .background(index == selected ? Color.accentColor.opacity(0.18) : .clear, in: Circle())
                }
                .accessibilityLabel("Thickness \(index + 1)")
            }
        }
    }

    private var lassoControls: some View {
        HStack(spacing: 10) {
            Picker("Lasso action", selection: $session.lassoRecolours) {
                Text("Move").tag(false)
                Text("Recolour").tag(true)
            }
            .pickerStyle(.segmented)
            .frame(width: 190)
            if session.lassoRecolours {
                ForEach(Array(ToolPalette.penColours.enumerated()), id: \.offset) { index, colour in
                    Button {
                        session.recolourIndex = index
                    } label: {
                        Circle()
                            .fill(colour.color)
                            .frame(width: 24, height: 24)
                            .overlay(Circle().stroke(Color.primary.opacity(index == session.recolourIndex ? 0.8 : 0.15), lineWidth: index == session.recolourIndex ? 2.5 : 1))
                            .padding(4)
                    }
                    .accessibilityLabel("Recolour with colour \(index + 1)")
                }
                Text("Circle strokes to recolour them")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                Text("Circle strokes, then drag to move them")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var textMarkupButtons: some View {
        HStack(spacing: 10) {
            ForEach(TextMarkupKind.allCases) { kind in
                Button {
                    session.applyTextMarkup(kind)
                } label: {
                    Label(kind.title, systemImage: kind.systemImage)
                        .font(.subheadline)
                }
                .buttonStyle(.bordered)
                .disabled(!session.hasTextSelection)
            }
            Button {
                session.tagSelection()
            } label: {
                Label("Highlight and tag", systemImage: "tag")
                    .font(.subheadline)
            }
            .buttonStyle(.borderedProminent)
            .disabled(!session.hasTextSelection)
            if !session.hasTextSelection {
                Text("Select text on the page first")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func symbol(for tool: MarkupTool) -> String {
        switch tool {
        case .pen: return "pencil.tip"
        case .highlighter: return "highlighter"
        case .eraser: return "eraser"
        case .lasso: return "lasso"
        case .textMarkup: return "character.cursor.ibeam"
        case .note: return "note.text"
        }
    }
}
