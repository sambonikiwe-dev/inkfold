import Foundation

/// A value kept in one JSON file. A file that is there but can't be read is never
/// written over: it's set aside at the first save, and tried again at each launch.
public final class SavedFile<Value: Codable> {
    public private(set) var isUnreadable = false
    private let url: URL

    public init(url: URL) {
        self.url = url
    }

    /// The saved value, or nil when there is none or it can't be read.
    public func load() -> Value? {
        let value = Self.value(at: url)
        isUnreadable = value == nil && FileManager.default.fileExists(atPath: url.path)
        return value
    }

    /// False when nothing was saved, which leaves the earlier file as it was.
    @discardableResult
    public func save(_ value: Value) -> Bool {
        do {
            let data = try JSONEncoder().encode(value)
            if isUnreadable {
                try FileManager.default.moveItem(at: url, to: folder.appendingPathComponent("\(asidePrefix)\(UUID().uuidString).json"))
                isUnreadable = false
            }
            try data.write(to: url, options: .atomic)
            return true
        } catch {
            return false
        }
    }

    /// The files set aside earlier that can be read now.
    public func readableAgain() -> [(url: URL, value: Value)] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return files
            .filter { $0.lastPathComponent.hasPrefix(asidePrefix) }
            .compactMap { file in Self.value(at: file).map { (url: file, value: $0) } }
    }

    private var folder: URL { url.deletingLastPathComponent() }

    private var asidePrefix: String { url.deletingPathExtension().lastPathComponent + "-kept-" }

    private static func value(at url: URL) -> Value? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(Value.self, from: data)
    }
}
