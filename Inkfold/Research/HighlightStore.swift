import Foundation
import InkfoldCore
import PDFKit

/// The highlights in every Library PDF, saved on this device so the themes page
/// can list the ones without a theme.
final class HighlightStore: ObservableObject {
    static let shared = HighlightStore(folder: StoreLocation.folder)

    @Published private(set) var index: HighlightIndex
    @Published private(set) var unchecked: [UncheckedPDF] = []
    @Published private(set) var isChecking = false

    private let storeURL: URL
    private let queue = DispatchQueue(label: "Inkfold highlights", qos: .userInitiated)
    private var currentCheck = UUID()

    private enum Outcome {
        case unchanged
        case read([FoundHighlight], modified: Date?)
        case failed(UncheckedPDF.Reason)
    }

    init(folder: URL? = nil) {
        let base = folder ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        storeURL = base.appendingPathComponent("highlights.json")
        if let data = try? Data(contentsOf: storeURL), let saved = try? JSONDecoder().decode(HighlightIndex.self, from: data) {
            index = saved
        } else {
            index = HighlightIndex()
        }
    }

    /// Notes the highlights of a PDF that is open now, ahead of its next save.
    func record(_ document: PDFDocument, id: UUID, name: String) {
        let found = HighlightReader.highlights(in: document)
        change { $0.set(found, for: id, name: name, modified: nil) }
    }

    func forget(_ documentID: UUID) {
        change { index in
            index.keep(only: Set(index.documents.map(\.documentID)).subtracting([documentID]))
        }
    }

    /// Reads every PDF that changed since last time, newest first, away from the
    /// main thread but ahead of background work, since the page waits for it. Files that aren't on this iPad are left alone rather than
    /// downloaded, and keep the highlights found earlier.
    func check(_ records: [DocumentRecord], skipping openID: UUID? = nil, completion: (() -> Void)? = nil) {
        let check = UUID()
        currentCheck = check
        isChecking = true
        unchecked = []
        change { $0.keep(only: Set(records.map(\.id))) }
        for record in records.sorted(by: { $0.lastOpened > $1.lastOpened }) where record.id != openID {
            let known = index.highlights(in: record.id)
            queue.async { [weak self] in
                guard DispatchQueue.main.sync(execute: { self?.currentCheck == check }) else { return }
                let outcome = autoreleasepool { Self.outcome(for: record, knownDate: known?.modified) }
                DispatchQueue.main.async {
                    self?.apply(outcome, to: record, in: check)
                }
            }
        }
        queue.async { [weak self] in
            DispatchQueue.main.async {
                guard let self, self.currentCheck == check else { return }
                self.isChecking = false
                completion?()
            }
        }
    }

    func stopChecking() {
        currentCheck = UUID()
        isChecking = false
    }

    private func apply(_ outcome: Outcome, to record: DocumentRecord, in check: UUID) {
        guard currentCheck == check else { return }
        switch outcome {
        case .unchanged:
            break
        case .read(let found, let modified):
            change { $0.set(found, for: record.id, name: record.displayName, modified: modified) }
        case .failed(let reason):
            let earlier = index.highlights(in: record.id) != nil
            unchecked.append(UncheckedPDF(id: record.id, name: record.displayName, reason: reason, hasEarlierHighlights: earlier))
        }
    }

    private static func outcome(for record: DocumentRecord, knownDate: Date?) -> Outcome {
        guard let url = try? DocumentFile.resolve(bookmark: record.bookmark, name: record.displayName) else {
            return .failed(.missing)
        }
        let file = DocumentFile(url: url)
        let status = try? url.resourceValues(forKeys: [.isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey])
        if status?.isUbiquitousItem == true, status?.ubiquitousItemDownloadingStatus == .notDownloaded {
            return .failed(.notDownloaded)
        }
        let modified = file.modificationDate()
        if let modified, let knownDate, abs(modified.timeIntervalSince(knownDate)) < 0.001 {
            return .unchanged
        }
        guard let data = try? file.read() else {
            return .failed(modified == nil ? .missing : .unreadable)
        }
        guard let document = PDFDocument(data: data), !document.isLocked else {
            return .failed(.unreadable)
        }
        return .read(HighlightReader.highlights(in: document), modified: modified)
    }

    private func change(_ body: (inout HighlightIndex) -> Void) {
        var updated = index
        body(&updated)
        guard updated != index else { return }
        index = updated
        guard let data = try? JSONEncoder().encode(updated) else { return }
        try? data.write(to: storeURL, options: .atomic)
    }
}
