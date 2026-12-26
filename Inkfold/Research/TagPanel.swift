import InkfoldCore
import SwiftUI

/// The tags of the picked excerpt: its themes, subtopic and note.
struct TagPanel: View {
    @ObservedObject var model: ThemesPageModel
    var onSaved: () -> Void = {}
    @State private var editsPassage = false
    @State private var showsNewTheme = false
    @State private var asksToRemove = false

    var body: some View {
        Group {
            if let excerpt = model.current {
                form(excerpt)
            } else {
                ContentUnavailableView(
                    "No highlight picked",
                    systemImage: "tag",
                    description: Text("Tap a highlight to give it themes, a subtopic and a note.")
                )
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(BoardColours.surface)
        .onChange(of: model.selectedID) { editsPassage = false }
        .newThemeAlert(isPresented: $showsNewTheme) { name in
            guard let added = model.addTheme(named: name) else { return }
            model.setTheme(added.id, isOn: true)
        }
    }

    private func form(_ excerpt: Excerpt) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("Tag this highlight")
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                quote(excerpt)
                themeList(excerpt)
                subtopicField(excerpt)
                noteField
                if model.isSaved(excerpt) {
                    removeButton
                }
            }
            .padding(18)
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom, spacing: 0) { saveBar }
    }

    private func quote(_ excerpt: Excerpt) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if editsPassage {
                TextField("Passage", text: binding(\.text), axis: .vertical)
                    .font(.system(.body, design: .serif))
            } else {
                QuotedPassage(text: excerpt.passage)
            }
            Text(excerpt.shortSource)
                .font(.footnote)
                .foregroundStyle(.secondary)
            Button(editsPassage ? "Done" : "Edit text") { editsPassage.toggle() }
                .font(.footnote)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.systemGroupedBackground), in: RoundedRectangle(cornerRadius: 10))
    }

    private func themeList(_ excerpt: Excerpt) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            BoardHeading("Themes")
            ForEach(model.themes) { theme in
                checkbox(theme, isOn: excerpt.constructIDs.contains(theme.id))
            }
            Button {
                showsNewTheme = true
            } label: {
                Label("New theme", systemImage: "plus")
                    .font(.callout)
                    .frame(minHeight: 44)
            }
            .accessibilityIdentifier("New theme for this highlight")
        }
    }

    private func checkbox(_ theme: Construct, isOn: Bool) -> some View {
        Button {
            model.setTheme(theme.id, isOn: !isOn)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: isOn ? "checkmark.square.fill" : "square")
                    .font(.title3)
                    .foregroundStyle(isOn ? Color.accentColor : .secondary)
                Text(theme.name)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(theme.name)
        .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("Checkbox \(theme.name)")
    }

    private func subtopicField(_ excerpt: Excerpt) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            BoardHeading("Subtopic")
            field(TextField("Such as Measurement", text: binding(\.subtopic)))
                .accessibilityLabel("Subtopic")
            let choices = subtopicChoices(for: excerpt)
            if !choices.isEmpty {
                FlowLayout(spacing: 6) {
                    ForEach(choices, id: \.self) { choice in
                        Button(choice) { model.edit { $0.subtopic = choice } }
                            .font(.footnote)
                            .buttonStyle(.bordered)
                            .accessibilityLabel("Use subtopic \(choice)")
                    }
                }
            }
        }
    }

    private func subtopicChoices(for excerpt: Excerpt) -> [String] {
        var seen: Set<String> = [excerpt.subtopic]
        return model.themes
            .filter { excerpt.constructIDs.contains($0.id) }
            .flatMap(\.subtopics)
            .filter { seen.insert($0).inserted }
    }

    private var noteField: some View {
        VStack(alignment: .leading, spacing: 8) {
            BoardHeading("Note")
            field(TextField("Why this matters", text: binding(\.note), axis: .vertical).lineLimit(3...8))
                .accessibilityLabel("Note")
        }
    }

    private func field(_ content: some View) -> some View {
        content
            .padding(12)
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color(.systemGray4)))
    }

    private var removeButton: some View {
        Button("Remove tags and note", role: .destructive) { asksToRemove = true }
            .font(.callout)
            .frame(minHeight: 44)
            .confirmationDialog("Remove this highlight's tags and note?", isPresented: $asksToRemove, titleVisibility: .visible) {
                Button("Remove", role: .destructive) { model.removeCurrent() }
            } message: {
                Text("The highlight stays in the PDF.")
            }
    }

    private var saveBar: some View {
        VStack(spacing: 8) {
            if let message = model.savedMessage {
                Label(message, systemImage: "checkmark.circle.fill")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Button {
                model.save()
                onSaved()
            } label: {
                Text("Save tags")
                    .fontWeight(.semibold)
                    .frame(maxWidth: .infinity, minHeight: 34)
            }
            .buttonStyle(.borderedProminent)
            .disabled(!model.currentHasChanges)
        }
        .padding(18)
        .background(BoardColours.surface)
    }

    private func binding(_ key: WritableKeyPath<Excerpt, String>) -> Binding<String> {
        Binding(
            get: { model.current?[keyPath: key] ?? "" },
            set: { value in
                guard model.current?[keyPath: key] != value else { return }
                model.edit { $0[keyPath: key] = value }
            }
        )
    }
}
