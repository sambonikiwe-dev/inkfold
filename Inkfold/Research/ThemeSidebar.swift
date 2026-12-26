import InkfoldCore
import SwiftUI

/// The list of themes with their colours and counts, then the highlights without one.
struct ThemeSidebar: View {
    @ObservedObject var model: ThemesPageModel
    var onPick: () -> Void = {}
    @State private var showsNewTheme = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                BoardHeading("Themes")
                    .padding(.horizontal, 10)
                    .padding(.bottom, 6)
                ForEach(model.themes) { theme in
                    row(theme.name, colour: theme.colour, count: model.count(for: theme.id), selection: .theme(theme.id))
                }
                row("Untagged highlights", colour: Color(.systemGray), count: model.untagged.count, selection: .untagged)
                newThemeButton
                    .padding(.top, 10)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 20)
        }
        .background(BoardColours.surface)
        .newThemeAlert(isPresented: $showsNewTheme) { name in
            guard let added = model.addTheme(named: name) else { return }
            model.select(.theme(added.id))
            onPick()
        }
    }

    private func row(_ name: String, colour: Color, count: Int, selection: BoardSelection) -> some View {
        let isSelected = model.selection == selection
        return Button {
            model.select(selection)
            onPick()
        } label: {
            HStack(spacing: 10) {
                Circle()
                    .fill(colour)
                    .frame(width: 10, height: 10)
                Text(name)
                    .fontWeight(isSelected ? .semibold : .regular)
                    .foregroundStyle(isSelected ? BoardColours.tintedText : .primary)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 8)
                Text("\(count)")
                    .font(.callout.weight(isSelected ? .semibold : .regular))
                    .monospacedDigit()
                    .foregroundStyle(isSelected ? BoardColours.tintedText : .secondary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(minHeight: 44)
            .background(isSelected ? BoardColours.tint : .clear, in: RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityValue(count == 1 ? "1 highlight" : "\(count) highlights")
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("Theme list \(name)")
    }

    private var newThemeButton: some View {
        Button {
            showsNewTheme = true
        } label: {
            Label("New theme", systemImage: "plus")
                .font(.body.weight(.semibold))
                .padding(.horizontal, 10)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .overlay {
                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(Color(.systemGray3), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(BoardColours.tintedText)
        .accessibilityIdentifier("New theme")
    }
}
