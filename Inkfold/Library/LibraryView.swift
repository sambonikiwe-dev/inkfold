import InkfoldCore
import SwiftUI
import UniformTypeIdentifiers

struct LibraryView: View {
    static let documentWindowID = "document"

    var openingRecordID: UUID?

    @StateObject private var model = LibraryModel()
    @ObservedObject private var ads = AdsController.shared
    @State private var query = ""
    @State private var showsImporter = false
    @State private var showsThemes = false
    @State private var excerptPlace: ExcerptPlace?
    @State private var copyToRemove: DocumentRecord?
    private let links = AppLinks.current
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openURL) private var openURL
    @Environment(\.supportsMultipleWindows) private var supportsMultipleWindows

    var body: some View {
        NavigationStack {
            List {
                if !model.backups.isEmpty {
                    backupSection
                }
                if query.isEmpty {
                    if let current = model.index.continueReading {
                        Section("Continue where you left off") {
                            row(current)
                        }
                    }
                    if !model.index.pinned.isEmpty {
                        Section("Pinned") {
                            ForEach(model.index.pinned) { row($0) }
                        }
                    }
                    if !model.index.recents.isEmpty {
                        Section("Recent") {
                            ForEach(model.index.recents) { row($0) }
                        }
                    }
                } else {
                    Section("Results") {
                        ForEach(model.index.search(query)) { row($0) }
                    }
                }
            }
            .overlay {
                if model.index.records.isEmpty && query.isEmpty {
                    ContentUnavailableView {
                        Label("No PDFs yet", systemImage: "doc.richtext")
                    } description: {
                        Text("Open a PDF from this iPad, iCloud Drive, OneDrive or Google Drive to start marking it up.")
                    } actions: {
                        Button("Open PDF") { showsImporter = true }
                            .buttonStyle(.borderedProminent)
                    }
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if bannerEligible {
                    LibraryAdBanner(ads: ads)
                }
            }
            .searchable(text: $query, prompt: "Search file names")
            .navigationTitle("Inkfold")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        showsThemes = true
                    } label: {
                        NamedBarLabel(title: "Themes", systemImage: "books.vertical")
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        showsImporter = true
                    } label: {
                        Label("Open PDF", systemImage: "plus")
                    }
                }
                if ads.showsPrivacyOptions || !links.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) {
                        optionsMenu
                    }
                }
            }
            .fullScreenCover(isPresented: $showsThemes, onDismiss: openExcerptPlace) {
                ResearchBoardView(backTitle: "Library") { excerptPlace = $0 }
            }
            .fileImporter(isPresented: $showsImporter, allowedContentTypes: [.pdf]) { result in
                switch result {
                case .success(let url):
                    model.open(url: url)
                case .failure(let error):
                    model.errorMessage = error.localizedDescription
                }
            }
        }
        .overlay {
            if model.isOpening {
                ProgressView("Opening…")
                    .padding(24)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
            }
        }
        .fullScreenCover(item: $model.openSession, onDismiss: model.openNext) { session in
            ReaderView(session: session) {
                model.close(session)
            } onCloseWithoutSaving: {
                model.closeWithoutSaving(session)
            } onOpenOther: { place in
                model.close(session, thenOpen: place.recordID, page: place.page)
            }
        }
        .alert(
            "Something went wrong",
            isPresented: Binding(
                get: { model.errorMessage != nil },
                set: { if !$0 { model.errorMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.errorMessage ?? "")
        }
        .alert(
            "Delete this copy?",
            isPresented: Binding(
                get: { copyToRemove != nil },
                set: { if !$0 { copyToRemove = nil } }
            ),
            presenting: copyToRemove
        ) { record in
            Button("Delete copy", role: .destructive) { model.remove(record) }
            Button("Keep", role: .cancel) {}
        } message: { record in
            Text("\(record.displayName) is a copy that only Inkfold has. Taking it off the list deletes it with its notes, unless you've saved it back somewhere.")
        }
        .background(WindowReader { model.watch($0) })
        .onChange(of: consentFormMayAppear) {
            ads.libraryAppeared(bannerEligible: consentFormMayAppear)
        }
        .onOpenURL { url in
            model.open(url: url)
        }
        .task {
            if let openingRecordID {
                model.open(recordID: openingRecordID)
            }
            openSampleForScreenTests()
            ads.libraryAppeared(bannerEligible: consentFormMayAppear)
        }
    }

    /// True when this Library visit may show the banner, which is also when Google's consent form may appear.
    private var bannerEligible: Bool {
        AdPolicy.allowsBanner(on: .library) && ads.showsLibraryBanner(libraryIsEmpty: model.index.records.isEmpty)
    }

    /// The consent form waits until the Library itself is on screen, so it never covers a document.
    private var consentFormMayAppear: Bool {
        bannerEligible && model.openSession == nil && !model.isOpening && !showsThemes
    }

    private func openExcerptPlace() {
        guard let place = excerptPlace else { return }
        excerptPlace = nil
        model.open(recordID: place.recordID, page: place.page)
    }

    private func openSampleForScreenTests() {
        #if DEBUG
        if UITestFixture.isRequested, let url = UITestFixture.makeSample() {
            UITestFixture.clearBackups()
            UITestFixture.clearSamples(from: model)
            model.open(url: url)
        }
        #endif
    }

    private var optionsMenu: some View {
        Menu {
            if ads.showsPrivacyOptions {
                Button {
                    ads.presentPrivacyOptions()
                } label: {
                    Label("Ad privacy choices", systemImage: "hand.raised")
                }
            }
            if let policy = links.privacyPolicy {
                Button {
                    open(policy, orSay: "Inkfold couldn't open the privacy policy. It's at \(policy.absoluteString).")
                } label: {
                    Label("Privacy policy", systemImage: "doc.text")
                }
            }
            if let mail = links.supportMail, let address = links.supportEmail {
                Button {
                    open(mail, orSay: "Inkfold couldn't start an email. Write to \(address) from any mail app.")
                } label: {
                    Label("Contact support", systemImage: "envelope")
                }
            }
        } label: {
            Label("Library options", systemImage: "ellipsis.circle")
        }
    }

    private func open(_ link: URL, orSay problem: String) {
        openURL(link) { opened in
            if !opened {
                model.errorMessage = problem
            }
        }
    }

    /// A PDF that lives elsewhere just leaves the list. A copy only Inkfold has would
    /// be deleted, so that asks first.
    private func askToRemove(_ record: DocumentRecord) {
        if model.removingDeletes(record) {
            copyToRemove = record
        } else {
            model.remove(record)
        }
    }

    private var backupSection: some View {
        Section {
            ForEach(model.backups) { backup in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(backup.displayName)
                        Text("\(backup.kind) kept \(backup.createdAt.formatted(.relative(presentation: .named)))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    ShareLink(item: model.backupURL(backup)) {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .buttonStyle(.borderless)
                    Button("Discard", role: .destructive) {
                        model.discard(backup)
                    }
                    .buttonStyle(.borderless)
                }
            }
        } header: {
            Text("Backups")
        } footer: {
            Text("Inkfold keeps the original of each PDF until your changes are saved back. These were left after the app closed unexpectedly or a save failed. A name ending in (my edits) is your own version, with your notes in it.\(unnamedHint)")
        }
    }

    private var unnamedHint: String {
        guard model.backups.contains(where: { $0.isUnlisted == true }) else { return "" }
        return " Inkfold lost the name of an Unnamed PDF. It may hold your notes, so share it and look inside before you discard it."
    }

    /// Inside a button the secondary style is a faded blue, which nearly vanishes on
    /// dark mode's grey rows, so dark mode takes the system's grey instead.
    private var detailStyle: AnyShapeStyle {
        colorScheme == .dark ? AnyShapeStyle(Color(.secondaryLabel)) : AnyShapeStyle(.secondary)
    }

    private func row(_ record: DocumentRecord) -> some View {
        Button {
            model.open(record)
        } label: {
            HStack(spacing: 14) {
                Image(systemName: "doc.richtext")
                    .font(.title2)
                    .foregroundStyle(Color.accentColor)
                VStack(alignment: .leading, spacing: 3) {
                    Text(record.displayName)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(details(for: record))
                        .font(.caption)
                        .foregroundStyle(detailStyle)
                }
                Spacer()
                if record.isPinned {
                    Image(systemName: "pin.fill")
                        .foregroundStyle(detailStyle)
                }
            }
        }
        .swipeActions(edge: .leading) {
            Button {
                model.togglePin(record)
            } label: {
                Label(record.isPinned ? "Unpin" : "Pin", systemImage: record.isPinned ? "pin.slash" : "pin")
            }
            .tint(.orange)
        }
        .swipeActions(edge: .trailing) {
            Button(role: model.removingDeletes(record) ? nil : .destructive) {
                askToRemove(record)
            } label: {
                Label("Remove from list", systemImage: "minus.circle")
            }
            .tint(.red)
        }
        .contextMenu {
            if supportsMultipleWindows {
                Button {
                    openWindow(id: Self.documentWindowID, value: record.id)
                } label: {
                    Label("Open in new window", systemImage: "macwindow.badge.plus")
                }
            }
            Button {
                model.togglePin(record)
            } label: {
                Label(record.isPinned ? "Unpin" : "Pin", systemImage: record.isPinned ? "pin.slash" : "pin")
            }
            Button(role: .destructive) {
                askToRemove(record)
            } label: {
                Label("Remove from list", systemImage: "minus.circle")
            }
        }
    }

    private func details(for record: DocumentRecord) -> String {
        var parts = [FileSource.listLabel(for: record, appContainerPath: NSHomeDirectory()), record.lastOpened.formatted(.relative(presentation: .named))]
        if let progress = record.progressText {
            parts.append(progress)
        }
        return parts.joined(separator: " · ")
    }
}
