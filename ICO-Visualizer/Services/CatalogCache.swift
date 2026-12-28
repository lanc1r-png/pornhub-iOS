import Foundation

/// Only explicitly selected, non-personal catalog endpoints are persisted.
/// Never write search terms, viewing history, credentials or playable streams.
final class CatalogCache {
    enum Key: String, CaseIterable {
        case home, categories, stars
    }

    static let shared = CatalogCache(directory: FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
        .appendingPathComponent("CatalogCache-v1", isDirectory: true))

    private let directory: URL?
    private let queue = DispatchQueue(label: "ico.catalog.cache")
    private var revision = 0
    var generation: Int { queue.sync { revision } }
    private let maxBytes = 4 * 1024 * 1024
    private let lifetime: TimeInterval = 24 * 60 * 60

    init(directory: URL?) { self.directory = directory }

    func read(_ key: Key, now: Date = Date()) -> Data? {
        queue.sync {
            guard let url = directory?.appendingPathComponent(key.rawValue + ".json"),
                  let info = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey]),
                  let size = info.fileSize, size > 0, size <= maxBytes,
                  let date = info.contentModificationDate, date <= now,
                  now.timeIntervalSince(date) <= lifetime else {
                if let url = directory?.appendingPathComponent(key.rawValue + ".json") {
                    try? FileManager.default.removeItem(at: url)
                }
                return nil
            }
            return try? Data(contentsOf: url)
        }
    }

    func write(_ data: Data, for key: Key, ifGeneration expected: Int? = nil) {
        guard !data.isEmpty, data.count <= maxBytes else { return }
        queue.sync {
            guard expected == nil || expected == revision, let directory = directory else { return }
            do {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                var folder = directory
                var values = URLResourceValues()
                values.isExcludedFromBackup = true
                try? folder.setResourceValues(values)
                let destination = directory.appendingPathComponent(key.rawValue + ".json")
                #if os(iOS)
                try data.write(to: destination, options: [.atomic, .completeFileProtection])
                #else
                try data.write(to: destination, options: .atomic)
                #endif
            } catch {
                // A cache write is optional; the live response still succeeds.
            }
        }
    }

    @discardableResult
    func clear() -> Bool {
        queue.sync {
            revision += 1
            guard let directory = directory else { return true }
            do { try FileManager.default.removeItem(at: directory); return true }
            catch let error as NSError where error.domain == NSCocoaErrorDomain &&
                (error.code == NSFileNoSuchFileError || error.code == NSFileReadNoSuchFileError) { return true }
            catch { return false }
        }
    }
}
