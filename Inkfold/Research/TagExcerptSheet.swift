import InkfoldCore
import SwiftUI

/// Tags a passage with constructs, a subtopic and a note. New constructs can be
/// added on the spot, so the codebook can grow while reading.
struct TagExcerptSheet: View {
    @ObservedObject var store: ResearchStore = .shared
    @Environment(\.dismiss) private var dismiss
    @State private var excerpt: Excerpt
    @State private var newConstruct = ""
    private let projectID: UUID
    private let isNew: Bool

    init(draft: ExcerptDraft) {
        projectID = ResearchStore.shared.projectForTagging().id
        isNew = draft.isNew
        _excerpt = State(initialValue: draft.excerpt)
    }

    private var project: ResearchProject? {
        store.library.projects.first { $0.id == projectID }
    }

    private var subtopicChoices: [String] {
        let chosen = Set(excerpt.constructIDs)
        return (project?.constructs ?? []).filter { chosen.contains($0.id) }.flatMap(\.subtopics)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Passage") {
                    TextField("Text", text: $excerpt.text, axis: .vertical)
                        .lineLimit(2...8)
                    Text(excerpt.source)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Section {
                    ForEach(project?.constructs ?? []) { construct in
                        Toggle(isOn: binding(for: construct.id)) {
                            Label {
                                Text(construct.name)
                            } icon: {
                                Circle()
                                    .fill(InkColour(hex: construct.colourHex)?.color ?? .accentColor)
                                    .frame(width: 12, height: 12)
                            }
                        }
                    }
                    HStack {
                        TextField("New construct", text: $newConstruct)
                            .onSubmit(addConstruct)
                        Button("Add", action: addConstruct)
                            .disabled(newConstruct.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                } header: {
                    Text("Constructs in \(project?.name ?? "this project")")
                }
                Section("Subtopic") {
                    TextField("Subtopic", text: $excerpt.subtopic)
                    if !subtopicChoices.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack {
                                ForEach(subtopicChoices, id: \.self) { choice in
                                    Button(choice) { excerpt.subtopic = choice }
                                        .buttonStyle(.bordered)
                                }
                            }
                        }
                    }
                }
                Section("Note") {
                    TextField("Why this matters", text: $excerpt.note, axis: .vertical)
                        .lineLimit(2...6)
                }
                if !isNew {
                    Section {
                        Button("Remove from research", role: .destructive) {
                            store.updateProject(projectID) { $0.removeExcerpt(excerpt.id) }
                            dismiss()
                        }
                    }
                }
            }
            .navigationTitle(isNew ? "Tag for research" : "Excerpt")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                }
            }
        }
    }

    private func binding(for id: UUID) -> Binding<Bool> {
        Binding(
            get: { excerpt.constructIDs.contains(id) },
            set: { isOn in
                excerpt.constructIDs.removeAll { $0 == id }
                if isOn {
                    excerpt.constructIDs.append(id)
                }
            }
        )
    }

    private func addConstruct() {
        var added: Construct?
        store.updateProject(projectID) { added = $0.addConstruct(named: newConstruct) }
        if let added, !excerpt.constructIDs.contains(added.id) {
            excerpt.constructIDs.append(added.id)
        }
        newConstruct = ""
    }

    private func save() {
        let trimmedSubtopic = excerpt.subtopic.trimmingCharacters(in: .whitespacesAndNewlines)
        excerpt.subtopic = trimmedSubtopic
        store.updateProject(projectID) { project in
            project.save(excerpt)
            if !trimmedSubtopic.isEmpty {
                for id in excerpt.constructIDs {
                    project.addSubtopic(trimmedSubtopic, to: id)
                }
            }
        }
        dismiss()
    }
}
