import InkfoldCore
import SwiftUI

/// The themes page's colours. The tint is the app's accent, with a darker shade of
/// it for small text so it stays readable in light and dark mode.
enum BoardColours {
    static let surface = Color(.secondarySystemGroupedBackground)
    static let tint = Color.accentColor.opacity(0.14)
    static let tintedText = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.66, green: 0.76, blue: 1, alpha: 1)
            : UIColor(red: 0.11, green: 0.27, blue: 0.68, alpha: 1)
    })
    static let highlight = Color(red: 0.98, green: 0.91, blue: 0.65)
    static let highlightText = Color(red: 0.1, green: 0.1, blue: 0.12)
}

extension Construct {
    var colour: Color { InkColour(hex: colourHex)?.color ?? .accentColor }
}

struct BoardHeading: View {
    private let title: String

    init(_ title: String) {
        self.title = title
    }

    var body: some View {
        Text(title)
            .font(.footnote.weight(.semibold))
            .textCase(.uppercase)
            .foregroundStyle(.secondary)
            .accessibilityAddTraits(.isHeader)
    }
}

/// A quoted passage in a serif face on highlighter yellow. The text stays dark in
/// dark mode, because the yellow does too.
struct QuotedPassage: View {
    let text: String

    var body: some View {
        Text(marked)
            .font(.system(.body, design: .serif))
            .lineSpacing(5)
    }

    private var marked: AttributedString {
        var marked = AttributedString(text)
        marked.backgroundColor = BoardColours.highlight
        marked.foregroundColor = BoardColours.highlightText
        return marked
    }
}

/// A small label for a theme or subtopic on an excerpt card.
struct TagChip: View {
    let title: String

    var body: some View {
        Text(title)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(BoardColours.tintedText)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(BoardColours.tint, in: Capsule())
    }
}

/// An icon with its name beside it. Top bars show a plain `Label` as an icon only.
struct NamedBarLabel: View {
    let title: String
    let systemImage: String

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: systemImage)
            Text(title)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
    }
}

/// Lays its children out in rows, starting a new row when one is full.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(subviews, width: proposal.width ?? .infinity).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let frames = arrange(subviews, width: bounds.width).frames
        for (subview, frame) in zip(subviews, frames) {
            subview.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                proposal: ProposedViewSize(frame.size)
            )
        }
    }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> (frames: [CGRect], size: CGSize) {
        var frames: [CGRect] = []
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var widest: CGFloat = 0
        for subview in subviews {
            var size = subview.sizeThatFits(.unspecified)
            if size.width > width {
                size = subview.sizeThatFits(ProposedViewSize(width: width, height: nil))
            }
            if x > 0, x + size.width > width {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            frames.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
            widest = max(widest, x + size.width)
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return (frames, CGSize(width: widest, height: y + rowHeight))
    }
}

private struct NewThemeAlert: ViewModifier {
    @Binding var isPresented: Bool
    let onAdd: (String) -> Void
    @State private var name = ""

    func body(content: Content) -> some View {
        content.alert("New theme", isPresented: $isPresented) {
            TextField("Theme name", text: $name)
            Button("Add") {
                onAdd(name)
                name = ""
            }
            Button("Cancel", role: .cancel) { name = "" }
        }
    }
}

extension View {
    func newThemeAlert(isPresented: Binding<Bool>, onAdd: @escaping (String) -> Void) -> some View {
        modifier(NewThemeAlert(isPresented: isPresented, onAdd: onAdd))
    }
}
