import InkfoldCore
import SwiftUI

struct PagesSheet: View {
    @ObservedObject var session: DocumentSession
    @Environment(\.dismiss) private var dismiss
    @AppStorage("newPageStyle") private var styleRaw = PaperStyle.lined.rawValue
    @State private var templateSourceIndex: Int?
    @State private var templateName = ""

    private var style: PaperStyle { PaperStyle(rawValue: styleRaw) ?? .lined }

    /// Splitting stays hidden until it has a line to drag and a preview, because a
    /// fixed cut can slice a chart or slide in half.
    static let writingSpaceModes: [SplitMode] = [.extendDown, .notesPageAfter]

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker("Paper for new pages and writing space", selection: $styleRaw) {
                        ForEach(PaperStyle.allCases) { style in
                            Text(style.title).tag(style.rawValue)
                        }
                    }
                }
                Section("Pages") {
                    ForEach(0..<session.pageCount, id: \.self) { index in
                        row(index)
                    }
                    .onMove { source, destination in
                        session.movePages(from: source, to: destination)
                    }
                }
            }
            .id(session.structureVersion)
            .alert("Save page as a template", isPresented: savingTemplate) {
                TextField("Template name", text: $templateName)
                Button("Save") {
                    if let index = templateSourceIndex {
                        session.saveTemplate(fromPageAt: index, name: templateName)
                    }
                    templateSourceIndex = nil
                }
                Button("Cancel", role: .cancel) {
                    templateSourceIndex = nil
                }
            } message: {
                Text("Saved templates appear when you insert a page, in any PDF.")
            }
            .navigationTitle("Pages")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    EditButton()
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .alert(session.notice ?? "", isPresented: noticeShown) {
            Button("OK", role: .cancel) {}
        }
    }

    private var savingTemplate: Binding<Bool> {
        Binding(
            get: { templateSourceIndex != nil },
            set: { if !$0 { templateSourceIndex = nil } }
        )
    }

    private var noticeShown: Binding<Bool> {
        Binding(
            get: { session.notice != nil },
            set: { if !$0 { session.notice = nil } }
        )
    }

    private func goToPage(_ index: Int) {
        session.go(toPage: index)
        dismiss()
    }

    /// A tap gesture rather than a button, so a long press for the page menu
    /// never also counts as a tap that closes the sheet.
    private func row(_ index: Int) -> some View {
        HStack(spacing: 14) {
            HStack(spacing: 14) {
                Image(uiImage: session.engine.thumbnail(ofPageAt: index, size: CGSize(width: 120, height: 160)))
                    .resizable()
                    .scaledToFit()
                    .frame(width: 60, height: 80)
                    .overlay(RoundedRectangle(cornerRadius: 3).stroke(Color.secondary.opacity(0.3)))
                Text("Page \(index + 1)")
                    .foregroundStyle(.primary)
                if index == session.currentPageIndex {
                    Text("Current")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { goToPage(index) }
            Spacer()
            Menu {
                pageMenu(index)
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.title3)
            }
            .accessibilityLabel("Actions for page \(index + 1)")
        }
        .contextMenu {
            pageMenu(index)
        }
        .swipeActions(edge: .trailing) {
            if session.pageCount > 1 {
                Button(role: .destructive) {
                    session.deletePage(at: index)
                } label: {
                    Label("Delete", systemImage: "trash")
                }
            }
        }
    }

    @ViewBuilder
    private func pageMenu(_ index: Int) -> some View {
        Button {
            session.insertPage(style: style, at: index, sizedLike: index)
        } label: {
            Label("Insert \(style.title.lowercased()) page before", systemImage: "doc.badge.plus")
        }
        Button {
            session.insertPage(style: style, at: index + 1, sizedLike: index)
        } label: {
            Label("Insert \(style.title.lowercased()) page after", systemImage: "doc.badge.plus")
        }
        if !session.templates.isEmpty {
            Menu {
                ForEach(session.templates) { template in
                    Button(template.name) {
                        session.insertTemplate(template, at: index + 1)
                    }
                }
            } label: {
                Label("Insert saved template after", systemImage: "doc.on.doc")
            }
        }
        Section("Make writing space") {
            ForEach(Self.writingSpaceModes) { mode in
                Button {
                    session.splitPage(at: index, mode: mode, style: style)
                } label: {
                    Label(mode.title, systemImage: "rectangle.split.1x2")
                }
            }
        }
        Button {
            session.duplicatePage(at: index)
        } label: {
            Label("Duplicate", systemImage: "plus.square.on.square")
        }
        Button {
            templateName = "Page \(index + 1) template"
            templateSourceIndex = index
        } label: {
            Label("Save as template", systemImage: "square.and.arrow.down")
        }
        if !session.templates.isEmpty {
            Menu {
                ForEach(session.templates) { template in
                    Button(template.name, role: .destructive) {
                        session.removeTemplate(template)
                    }
                }
            } label: {
                Label("Remove a saved template", systemImage: "trash.slash")
            }
        }
        Button {
            session.rotatePage(at: index, clockwise: false)
        } label: {
            Label("Rotate left", systemImage: "rotate.left")
        }
        Button {
            session.rotatePage(at: index, clockwise: true)
        } label: {
            Label("Rotate right", systemImage: "rotate.right")
        }
        if session.pageCount > 1 {
            Button(role: .destructive) {
                session.deletePage(at: index)
            } label: {
                Label("Delete page", systemImage: "trash")
            }
        }
    }
}
