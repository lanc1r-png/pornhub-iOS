import Foundation

/// User-created local saves, not provider-side likes. Disk writes are atomic,
/// file-protected, and never replace an unreadable existing file or evict saves.
final class ReelLikesStore {
    enum StoreError: LocalizedError {
        case unavailable, capacity
        var errorDescription: String? {
            switch self {
            case .unavailable: return NSLocalizedString("Could not save liked reels", comment: "")
            case .capacity: return NSLocalizedString("Liked reels storage is full", comment: "")
            }
        }
    }

    static let shared = ReelLikesStore(directory: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
        .appendingPathComponent("ReelLikes-v1", isDirectory: true))

    private let directory: URL?
    private let queue = DispatchQueue(label: "ico.reels.likes")
    private var snapshot: [ReelElement]?
    private var identifiers = Set<String>()
    private let maxBytes = 16 * 1024 * 1024

    init(directory: URL?) { self.directory = directory }

    private func read() throws -> [ReelElement] {
        if let snapshot = snapshot { return snapshot }
        guard let file = directory?.appendingPathComponent("liked.json") else { throw StoreError.unavailable }
        let data: Data
        do {
            if let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > maxBytes { throw StoreError.capacity }
            data = try Data(contentsOf: file)
        } catch let error as NSError where error.domain == NSCocoaErrorDomain &&
            (error.code == NSFileNoSuchFileError || error.code == NSFileReadNoSuchFileError) {
            snapshot = []; identifiers = []; return []
        }
        guard data.count <= maxBytes else { throw StoreError.capacity }
        let rows = try JSONDecoder().decode([ReelElement].self, from: data)
        var seen = Set<String>()
        let unique = rows.filter { seen.insert($0.identifier).inserted }
        snapshot = unique
        identifiers = seen
        return unique
    }

    func items(filter: ContentFilter) throws -> [ReelElement] {
        try queue.sync { try read().filter { $0.isAllowed(by: filter) } }
    }

    func contains(_ identifier: String) -> Bool {
        queue.sync {
            guard (try? read()) != nil else { return false }
            return identifiers.contains(identifier)
        }
    }

    /// Commit only after the new file is successfully written.
    @discardableResult
    func setLiked(_ liked: Bool, item: ReelElement) throws -> Bool {
        try queue.sync {
            var rows = try read()
            let already = identifiers.contains(item.identifier)
            if already == liked { return liked }
            if liked {
                guard item.videoUrl != nil, rows.count < 5_000 else { throw StoreError.capacity }
                rows.insert(item, at: 0)
            } else {
                rows.removeAll { $0.identifier == item.identifier }
            }
            guard let directory = directory else { throw StoreError.unavailable }
            let data = try JSONEncoder().encode(rows)
            guard data.count <= maxBytes else { throw StoreError.capacity }
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            var folder = directory
            var values = URLResourceValues()
            // Stage 02 will provide the explicit backup/recovery flow.
            values.isExcludedFromBackup = true
            try? folder.setResourceValues(values)
            let file = directory.appendingPathComponent("liked.json")
            #if os(iOS)
            try data.write(to: file, options: [.atomic, .completeFileProtection])
            #else
            try data.write(to: file, options: .atomic)
            #endif
            snapshot = rows
            if liked { identifiers.insert(item.identifier) } else { identifiers.remove(item.identifier) }
            return liked
        }
    }
}
