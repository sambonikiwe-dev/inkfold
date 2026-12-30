import InkfoldCore
import SwiftUI

/// The floating tool bar at the top of the reader, away from the writing hand.
/// Colour and thickness open from the selected tool so the bar stays one row.
struct MarkupToolbar: View {
    @ObservedObject var session: DocumentSession
    @State private var showsStyle = false
    @Environment(\.colorScheme) private var colorScheme

    static let minimumTarget: CGFloat = 44

    /// The bar turns mid grey over a white page in dark mode, where the app's own
    /// blue is too dark to see.
    static func blue(in scheme: ColorScheme) -> Color {
        scheme == .dark ? BoardColours.tintedText : .accentColor
    }

    var body: some View {
        VStack(spacing: 8) {
            ViewThatFits(in: .horizontal) {
                toolRow
                ScrollView(.horizontal, showsIndicators: false) {
                    toolRow
                }
            }
            .overlay(alignment: .bottom) {
                Color.clear
                    .frame(height: 0)
                    .overlay(alignment: .topLeading) { drawingTip }
            }
            .animation(.easeOut(duration: 0.2), value: session.drawingTip)
            if let hint = contextControls {
                hint
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(.regularMaterial, in: Capsule())
                    .shadow(color: .black.opacity(0.08), radius: 6, y: 1)
            }
        }
        .padding(.top, 8)
        .padding(.horizontal, 12)
    }

    /// Hangs from the start of the bar's bottom edge, under the Pen button.
    @ViewBuilder
    private var drawingTip: some View {
        if let tip = session.drawingTip, session.spacePlacement == .idle {
            DrawingTipView(
                tip: tip,
                onDrawWithFinger: { session.allowsFingerDrawing = true },
                onClose: session.closeDrawingTip
            )
            .padding(.top, 4)
            .transition(.opacity)
        }
    }

    private var toolRow: some View {
        HStack(spacing: 2) {
            ForEach(MarkupTool.allCases) { tool in
                toolButton(tool)
            }
            if session.tool.hasColour {
                Divider().frame(height: 28).padding(.horizontal, 4)
                styleButton
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .background(.regularMaterial, in: Capsule())
        .overlay(Capsule().stroke(Color.primary.opacity(0.08)))
        .shadow(color: .black.opacity(0.12), radius: 8, y: 2)
    }

    private func toolButton(_ tool: MarkupTool) -> some View {
        Button {
            if session.tool == tool, tool.hasColour {
                showsStyle = true
            } else {
                session.tool = tool
            }
        } label: {
            Image(systemName: symbol(for: tool))
                .font(.title3)
                .foregroundStyle(Self.blue(in: colorScheme))
                .frame(width: Self.minimumTarget, height: Self.minimumTarget)
                .background(session.tool == tool ? Color.accentColor.opacity(0.18) : .clear, in: RoundedRectangle(cornerRadius: 10))
                .contentShape(Rectangle())
        }
        .accessibilityLabel(tool.title)
        .accessibilityAddTraits(session.tool == tool ? .isSelected : [])
    }

    private var styleButton: some View {
        let tool = session.tool
        let colour = session.palette.colour(for: tool)
        let width = session.palette.setting(for: tool).widthIndex
        return Button {
            showsStyle = true
        } label: {
            Circle()
                .fill(colour.color)
                .frame(width: CGFloat(14 + width * 4), height: CGFloat(14 + width * 4))
                .overlay(Circle().stroke(Color.primary.opacity(0.25)))
                .frame(width: Self.minimumTarget, height: Self.minimumTarget)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("\(tool.title) colour and thickness")
        .popover(isPresented: $showsStyle, arrowEdge: .top) {
            ToolStylePopover(session: session)
                .presentationCompactAdaptation(.popover)
        }
    }

    private var contextControls: AnyView? {
        switch session.spacePlacement {
        case .choosing:
            return AnyView(choosingSpaceControls)
        case .added(_, _, let lines):
            return AnyView(addedSpaceControls(lines: lines))
        case .removed(let lines):
            return AnyView(removedSpaceControls(lines: lines))
        case .idle:
            break
        }
        switch session.tool {
        case .eraser:
            return AnyView(hint("Erases whole strokes"))
        case .lasso:
            return AnyView(lassoControls)
        case .textMarkup:
            return AnyView(textMarkupButtons)
        case .note:
            return AnyView(hint("Tap the page to add a note, or tap a note to edit it"))
        case .highlighter:
            return AnyView(highlighterControls)
        case .pen, .underline:
            return nil
        }
    }

    private var highlighterControls: some View {
        HStack(spacing: 10) {
            if session.lastHighlight != nil {
                hint("Highlighted")
                Button {
                    session.tagLastHighlight()
                } label: {
                    Label("Add to a theme", systemImage: "tag")
                        .font(.subheadline)
                        .frame(minHeight: 32)
                }
                .buttonStyle(.borderedProminent)
            } else {
                hint("Draw down the margin beside a passage to highlight all of it")
            }
        }
    }

    private var choosingSpaceControls: some View {
        HStack(spacing: 10) {
            hint("Tap between paragraphs to add \(GapPlanner.linesPerStep) lines, or tap shaded lines to remove them")
            Button("Cancel") {
                session.finishAddingSpace()
            }
            .buttonStyle(.bordered)
            .tint(Self.blue(in: colorScheme))
        }
    }

    private func addedSpaceControls(lines: Int) -> some View {
        ViewThatFits(in: .horizontal) {
            addedSpaceRow(lines: lines)
            addedSpaceRow(lines: lines)
                .labelStyle(.iconOnly)
        }
    }

    private func addedSpaceRow(lines: Int) -> some View {
        HStack(spacing: 10) {
            hint("Added \(lines) lines")
            Button {
                session.addMoreSpace()
            } label: {
                Label("Add \(GapPlanner.linesPerStep) more lines", systemImage: "plus")
                    .font(.subheadline)
                    .frame(minHeight: 32)
            }
            .buttonStyle(.bordered)
            .tint(Self.blue(in: colorScheme))
            Button(role: .destructive) {
                session.removeSpace()
            } label: {
                Label("Remove lines", systemImage: "trash")
                    .font(.subheadline)
                    .frame(minHeight: 32)
            }
            .buttonStyle(.bordered)
            Button("Done") {
                session.finishAddingSpace()
            }
            .buttonStyle(.borderedProminent)
        }
    }

    private func removedSpaceControls(lines: Int) -> some View {
        HStack(spacing: 10) {
            hint("Removed \(lines) lines. Undo puts them back")
            Button("Done") {
                session.finishAddingSpace()
            }
            .buttonStyle(.borderedProminent)
        }
    }

    private func hint(_ text: String) -> some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(.secondary)
    }

    private var lassoControls: some View {
        HStack(spacing: 10) {
            Picker("Lasso action", selection: $session.lassoAction) {
                ForEach(LassoAction.allCases) { action in
                    Text(action.title).tag(action)
                }
            }
            .pickerStyle(.segmented)
            .frame(width: 250)
            switch session.lassoAction {
            case .recolour:
                ForEach(Array(ToolPalette.penColours.enumerated()), id: \.offset) { index, colour in
                    Button {
                        session.recolourIndex = index
                    } label: {
                        ColourSwatch(colour: colour, isSelected: index == session.recolourIndex)
                    }
                    .accessibilityLabel("Recolour with colour \(index + 1)")
                    .accessibilityValue(ToolPalette.penColourNames[index])
                }
                hint("Circle strokes to recolour them")
            case .tidy:
                hint(session.tidyMessage ?? "Circle writing to tidy it. To write, pick the pen")
            case .move:
                hint("Circle strokes, then drag to move them")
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
                        .frame(minHeight: 32)
                }
                .buttonStyle(.bordered)
                .tint(Self.blue(in: colorScheme))
                .disabled(!session.hasTextSelection)
            }
            Button {
                session.tagSelection()
            } label: {
                Label("Highlight and tag", systemImage: "tag")
                    .font(.subheadline)
                    .frame(minHeight: 32)
            }
            .buttonStyle(.borderedProminent)
            .disabled(!session.hasTextSelection)
            if !session.hasTextSelection {
                hint("Select text on the page first")
            }
        }
    }

    private func symbol(for tool: MarkupTool) -> String {
        switch tool {
        case .pen: return "pencil.tip"
        case .highlighter: return "highlighter"
        case .underline: return "underline"
        case .eraser: return "eraser"
        case .lasso: return "lasso"
        case .textMarkup: return "character.cursor.ibeam"
        case .note: return "note.text"
        }
    }
}

/// Colour, thickness and how strokes treat printed text, for the selected tool.
struct ToolStylePopover: View {
    @ObservedObject var session: DocumentSession

    var body: some View {
        ViewThatFits(in: .vertical) {
            options
            ScrollView { options }
        }
        .frame(width: 300)
    }

    private var options: some View {
        let tool = session.tool
        let setting = session.palette.setting(for: tool)
        let names = ToolPalette.colourNames(for: tool)
        return VStack(alignment: .leading, spacing: 14) {
            Text("Colour")
                .font(.subheadline.weight(.semibold))
            HStack(spacing: 4) {
                ForEach(Array(ToolPalette.colours(for: tool).enumerated()), id: \.offset) { index, colour in
                    Button {
                        session.palette.select(colourIndex: index, for: tool)
                    } label: {
                        ColourSwatch(colour: colour, isSelected: index == setting.colourIndex)
                    }
                    .accessibilityLabel(names[index])
                    .accessibilityAddTraits(index == setting.colourIndex ? .isSelected : [])
                }
            }
            Text("Thickness")
                .font(.subheadline.weight(.semibold))
            Picker("Thickness", selection: widthBinding(for: tool)) {
                ForEach(Array(ToolPalette.widthNames.enumerated()), id: \.offset) { index, name in
                    Text(name).tag(index)
                }
            }
            .pickerStyle(.segmented)
            if tool == .pen {
                PenFontPicker(session: session)
                Toggle("Tidy as I write", isOn: $session.tidiesAsYouWrite)
                Text("New handwriting is tidied at the angle you wrote it. Undo brings your original back.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                if session.changesWriting {
                    WritingChangePicker(session: session)
                }
            } else if tool == .highlighter {
                Toggle("Snap to text", isOn: $session.snapsToText)
                Text("A stroke across printed words becomes a real highlight. On scans it stays freehand.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else if tool == .underline {
                Picker("Line", selection: $session.lineMark) {
                    Text(TextLineMark.underline.title).tag(TextLineMark.underline)
                    Text(TextLineMark.strikeOut.title).tag(TextLineMark.strikeOut)
                }
                .pickerStyle(.segmented)
                Text("Draw one line under or through printed words. On scans the line stays as you drew it.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(16)
    }

    private func widthBinding(for tool: MarkupTool) -> Binding<Int> {
        Binding(
            get: { session.palette.setting(for: tool).widthIndex },
            set: { session.palette.select(widthIndex: $0, for: tool) }
        )
    }
}

struct ColourSwatch: View {
    let colour: InkColour
    let isSelected: Bool

    var body: some View {
        Circle()
            .fill(colour.color)
            .frame(width: 28, height: 28)
            .overlay(Circle().stroke(Color.primary.opacity(isSelected ? 0.8 : 0.15), lineWidth: isSelected ? 2.5 : 1))
            .frame(width: MarkupToolbar.minimumTarget, height: MarkupToolbar.minimumTarget)
            .contentShape(Rectangle())
    }
}
