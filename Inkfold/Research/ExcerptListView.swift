import InkfoldCore
import SwiftUI

/// The middle of the themes page: what is chosen, its subtopic filters and a card
/// for each excerpt.
struct ExcerptListView: View {
    @ObservedObject var model: ThemesPageModel
    let coverage: String
    let isChecking: Bool
    let marksPicked: Bool
    let canOpen: (Excerpt) -> Bool
    let onChooseTheme: (() -> Void)?
    let onPick: (Excerpt) -> Void
    let onOpen: (Excerpt) -> Void
    let onExport: () -> Void

    private var isUntagged: Bool { model.selection == .untagged }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                if let onChooseTheme {
                    themeChooser(onChooseTheme)
                }
                header
                if !model.subtopics.isEmpty {
                    subtopicFilters
                }
                if isUntagged {
                    coverageNote
                }
                ForEach(model.visible) { excerpt in
                    ExcerptCard(
                        excerpt: excerpt,
                        themes: model.themes.filter { excerpt.constructIDs.contains($0.id) },
                        isPicked: marksPicked && excerpt.id == model.selectedID,
                        hasChanges: model.drafts[excerpt.id] != nil,
                        canOpen: canOpen(excerpt),
                        onPick: { onPick(excerpt) },
                        onOpen: { onOpen(excerpt) }
                    )
                }
                if model.visible.isEmpty {
                    emptyState
                }
            }
            .padding(20)
        }
    }

    private func themeChooser(_ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label("All themes", systemImage: "list.bullet")
                .frame(minHeight: 32)
        }
        .buttonStyle(.bordered)
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 10) { titles }
                VStack(alignment: .leading, spacing: 2) { titles }
            }
            Spacer(minLength: 0)
            if model.theme != nil, !model.listed.isEmpty {
                Button(action: onExport) {
                    Image(systemName: "square.and.arrow.up")
                        .frame(minWidth: 44, minHeight: 44)
                }
                .accessibilityLabel("Export \(model.theme?.name ?? "theme")")
            }
        }
    }

    @ViewBuilder
    private var titles: some View {
        Text(model.theme?.name ?? "Untagged highlights")
            .font(.title2.bold())
            .accessibilityAddTraits(.isHeader)
        Text(BoardText.summary(of: model.listed, noun: isUntagged ? "highlight" : "excerpt"))
            .font(.callout)
            .foregroundStyle(.secondary)
    }

    private var subtopicFilters: some View {
        FlowLayout(spacing: 8) {
            filterButton("All subtopics", subtopic: nil)
            ForEach(model.subtopics, id: \.self) { filterButton($0, subtopic: $0) }
        }
    }

    private func filterButton(_ title: String, subtopic: String?) -> some View {
        let isOn = model.subtopic == subtopic
        return Button {
            model.filter(by: subtopic)
        } label: {
            Text(title)
                .font(.callout)
                .foregroundStyle(isOn ? Color(.systemBackground) : .primary)
                .padding(.horizontal, 14)
                .frame(minHeight: 36)
                .background(isOn ? Color.primary : BoardColours.surface, in: Capsule())
                .overlay(Capsule().strokeBorder(Color(.separator), lineWidth: isOn ? 0 : 1))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .accessibilityIdentifier("Subtopic filter \(title)")
    }

    private var coverageNote: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            if isChecking {
                ProgressView()
                    .controlSize(.small)
                Text("Checking the PDFs in your Library…")
            } else {
                Text(coverage)
            }
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
    }

    @ViewBuilder
    private var emptyState: some View {
        if model.hasTaggedAnything && isUntagged {
            ContentUnavailableView(
                "Every highlight has a theme",
                systemImage: "checkmark.circle",
                description: Text("New highlights without a theme show up here.")
            )
        } else {
            ContentUnavailableView {
                Label(model.hasTaggedAnything ? "Nothing under this theme yet" : "Tag your first highlight", systemImage: "highlighter")
            } description: {
                Text("Open a PDF, pick the Highlighter and draw across a sentence, then tap Add to a theme. It shows up here with its page.")
            } actions: {
                if !isUntagged, !model.untagged.isEmpty {
                    Button("Show untagged highlights (\(model.untagged.count))") {
                        model.select(.untagged)
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
        }
    }
}

/// One excerpt: the passage, the note, its labels, where it came from and a way
/// back to that page.
struct ExcerptCard: View {
    let excerpt: Excerpt
    let themes: [Construct]
    let isPicked: Bool
    let hasChanges: Bool
    let canOpen: Bool
    let onPick: () -> Void
    let onOpen: () -> Void

    private var labels: [String] {
        themes.map(\.name) + (excerpt.subtopic.isEmpty ? [] : [excerpt.subtopic])
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            QuotedPassage(text: excerpt.passage)
                .lineLimit(10)
                .accessibilityAddTraits(isPicked ? [.isButton, .isSelected] : .isButton)
                .accessibilityHint("Shows its tags")
                .accessibilityAction(.default, onPick)
            if !excerpt.note.isEmpty {
                Text("My note: \(excerpt.note)")
                    .font(.callout)
            }
            if hasChanges {
                Label("Changes not saved yet", systemImage: "pencil.circle")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            footer
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(BoardColours.surface, in: RoundedRectangle(cornerRadius: 12))
        .overlay {
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(isPicked ? Color.accentColor : Color(.separator).opacity(0.5), lineWidth: isPicked ? 2 : 1)
        }
        .contentShape(RoundedRectangle(cornerRadius: 12))
        .onTapGesture(perform: onPick)
        .accessibilityElement(children: .contain)
    }

    private var footer: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                chips
                Spacer(minLength: 12)
                source
                openButton
            }
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    chips
                    Spacer(minLength: 12)
                    source
                }
                openButton
            }
            VStack(alignment: .leading, spacing: 8) {
                if !labels.isEmpty {
                    FlowLayout(spacing: 6) { chips }
                }
                source
                openButton
            }
        }
    }

    private var chips: some View {
        ForEach(Array(labels.enumerated()), id: \.offset) { TagChip(title: $0.element) }
    }

    private var source: some View {
        Text(excerpt.shortSource)
            .font(.footnote)
            .foregroundStyle(.secondary)
    }

    @ViewBuilder
    private var openButton: some View {
        if canOpen {
            Button(action: onOpen) {
                Text("Open in PDF")
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(BoardColours.tintedText)
                    .frame(minHeight: 32)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Open in PDF, \(excerpt.shortSource)")
            .accessibilityIdentifier("Open in PDF")
        } else {
            Text("This PDF isn't in your Library any more")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }
}
