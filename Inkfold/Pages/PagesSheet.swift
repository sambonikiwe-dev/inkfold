import InkfoldCore
import SwiftUI

struct PagesSheet: View {
    @ObservedObject var session: DocumentSession
    @Environment(\.dismiss) private var dismiss
    @AppStorage("newPageStyle") private var styleRaw = PaperStyle.lined.rawValue

    private var style: PaperStyle { PaperStyle(rawValue: styleRaw) ?? .lined }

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
    }

    private func row(_ index: Int) -> some View {
        HStack(spacing: 14) {
            Button {
                session.go(toPage: index)
                dismiss()
            } label: {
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
            }
            .buttonStyle(.plain)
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
        Section("Make writing space") {
            ForEach(SplitMode.allCases) { mode in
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
