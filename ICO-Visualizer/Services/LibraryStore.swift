import Foundation

extension Notification.Name {
    static let libraryDidChange = Notification.Name("ico.library.didChange")
    static let viewingHistoryDidChange = Notification.Name("ico.library.historyDidChange")
    static let reelPlaybackPreferencesDidChange = Notification.Name("ico.reels.playbackPreferencesDidChange")
}

/// Keep existing preference keys and default behaviour. Viewing history is opt-in.
struct PlaybackPreferences {
    let defaults: UserDefaults
    static let current = PlaybackPreferences(defaults: .standard)

    var historyEnabled: Bool {
        get { defaults.bool(forKey: "library.historyEnabled") }
        nonmutating set { defaults.set(newValue, forKey: "library.historyEnabled") }
    }
    var rememberPosition: Bool {
        get { defaults.object(forKey: "playback.rememberPosition") as? Bool ?? true }
        nonmutating set { defaults.set(newValue, forKey: "playback.rememberPosition") }
    }
    var autoplay: Bool {
        get { defaults.object(forKey: "playback.autoplay") as? Bool ?? true }
        nonmutating set { defaults.set(newValue, forKey: "playback.autoplay") }
    }
    var pictureInPicture: Bool {
        get { defaults.object(forKey: "playback.pictureInPicture") as? Bool ?? true }
        nonmutating set { defaults.set(newValue, forKey: "playback.pictureInPicture") }
    }
    var seekInterval: Int {
        get {
            let value = defaults.integer(forKey: "playback.seekInterval")
            return [5, 10, 15, 30].contains(value) ? value : 10
        }
        nonmutating set { if [5, 10, 15, 30].contains(newValue) { defaults.set(newValue, forKey: "playback.seekInterval") } }
    }
    var preferredQuality: Int? {
        get { defaults.object(forKey: "preferredQuality") as? Int }
        nonmutating set {
            if let value = newValue { defaults.set(value, forKey: "preferredQuality") }
            else { defaults.removeObject(forKey: "preferredQuality") }
        }
    }
    var reelPreload: Bool {
        get { defaults.object(forKey: "reels.preloadNext") as? Bool ?? true }
        nonmutating set { defaults.set(newValue, forKey: "reels.preloadNext") }
    }
}

struct VideoCollection: Codable {
    let id: UUID
    var name: String
    var videos: [Video]
}

struct VideoMoment: Codable {
    let id: UUID
    let video: Video
    let seconds: Double
}

struct ViewingEntry: Codable {
    let video: Video
    let position: Double?
    let completed: Bool
    let date: Date
}

struct LibrarySnapshot: Codable {
    var collections: [VideoCollection] = []
    var watchLater: [Video] = []
    var moments: [VideoMoment] = []
}

/// New user-created data is independent of the legacy bookmark keys. History also
/// has its own file so frequent progress changes never rewrite saved collections.
final class LibraryStore {
    enum StoreError: LocalizedError {
        case unavailable, capacity, invalidName, duplicateName, invalidVideo
        var errorDescription: String? {
            switch self {
            case .unavailable: return NSLocalizedString("Could not read or save library", comment: "")
            case .capacity: return NSLocalizedString("Library storage is full", comment: "")
            case .invalidName: return NSLocalizedString("Enter a collection name", comment: "")
            case .duplicateName: return NSLocalizedString("Collection name already exists", comment: "")
            case .invalidVideo: return NSLocalizedString("Video is unavailable", comment: "")
            }
        }
    }

    static let shared = LibraryStore(
        directory: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("Library-v1", isDirectory: true),
        preferences: .current
    )

    private let directory: URL?
    private let preferences: PlaybackPreferences
    private let queue = DispatchQueue(label: "ico.library", qos: .userInitiated)
    private let maxBytes = 32 * 1024 * 1024
    private let maxHistoryBytes = 4 * 1024 * 1024
    private let historyLifetime: TimeInterval = 30 * 24 * 60 * 60
    private var library: LibrarySnapshot?
    private var history: [ViewingEntry]?

    init(directory: URL?, preferences: PlaybackPreferences) {
        self.directory = directory
        self.preferences = preferences
    }

    private func path(_ name: String) throws -> URL {
        guard let directory = directory else { throw StoreError.unavailable }
        return directory.appendingPathComponent(name)
    }

    private func read<T: Decodable>(_ type: T.Type, name: String, limit: Int, empty: T) throws -> T {
        let file = try path(name)
        do {
            let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard size <= limit else { throw StoreError.capacity }
            let bytes = try Data(contentsOf: file)
            guard bytes.count <= limit else { throw StoreError.capacity }
            return try JSONDecoder().decode(type, from: bytes)
        } catch let error as NSError where error.domain == NSCocoaErrorDomain &&
                 (error.code == NSFileNoSuchFileError || error.code == NSFileReadNoSuchFileError) {
            return empty
        }
    }

    private func write<T: Encodable>(_ value: T, name: String, limit: Int) throws {
        guard let directory = directory else { throw StoreError.unavailable }
        let bytes = try JSONEncoder().encode(value)
        guard bytes.count <= limit else { throw StoreError.capacity }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var folder = directory
        var resources = URLResourceValues()
        resources.isExcludedFromBackup = true // Stage 02 backup workflow remains deferred.
        try folder.setResourceValues(resources)
        let file = try path(name)
        #if os(iOS)
        try bytes.write(to: file, options: [.atomic, .completeFileProtection])
        #else
        try bytes.write(to: file, options: .atomic)
        #endif
    }

    private func currentLibrary() throws -> LibrarySnapshot {
        if let library = library { return library }
        let loaded = try read(LibrarySnapshot.self, name: "saved.json", limit: maxBytes, empty: LibrarySnapshot())
        library = loaded
        return loaded
    }

    private func currentHistory() throws -> [ViewingEntry] {
        if let history = history { return history }
        let loaded = try read([ViewingEntry].self, name: "history.json", limit: maxHistoryBytes, empty: [])
        history = loaded
        return loaded
    }

    func snapshot() throws -> LibrarySnapshot { try queue.sync { try currentLibrary() } }

    private func notify(_ name: Notification.Name) {
        DispatchQueue.main.async { NotificationCenter.default.post(name: name, object: nil) }
    }

    private func mutate(_ body: (inout LibrarySnapshot) throws -> Void) throws {
        try queue.sync {
            var next = try currentLibrary()
            try body(&next)
            try write(next, name: "saved.json", limit: maxBytes)
            library = next
        }
        notify(.libraryDidChange)
    }

    static func videoID(_ video: Video) -> String? {
        guard let id = video.videoID, !id.isEmpty else { return nil }
        return id
    }

    private func adding(_ items: [Video], to videos: inout [Video]) throws {
        var known = Set(videos.compactMap(Self.videoID))
        var fresh: [Video] = []
        for item in items {
            guard let id = Self.videoID(item) else { throw StoreError.invalidVideo }
            if known.insert(id).inserted { fresh.append(item) }
        }
        guard videos.count + fresh.count <= 5_000 else { throw StoreError.capacity }
        if !fresh.isEmpty { videos.insert(contentsOf: fresh.reversed(), at: 0) }
    }

    func addWatchLater(_ videos: [Video]) throws {
        try mutate { try adding(videos, to: &$0.watchLater) }
    }

    func removeWatchLater(_ ids: Set<String>) throws {
        try mutate { $0.watchLater.removeAll { Self.videoID($0).map(ids.contains) == true } }
    }

    private func cleanName(_ raw: String, excluding id: UUID?, in snapshot: LibrarySnapshot) throws -> String {
        let name = String(raw.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80))
        guard !name.isEmpty else { throw StoreError.invalidName }
        guard !snapshot.collections.contains(where: {
            $0.id != id && $0.name.compare(name, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
        }) else { throw StoreError.duplicateName }
        return name
    }

    @discardableResult
    func createCollection(name: String, videos: [Video] = []) throws -> UUID {
        let id = UUID()
        try mutate {
            guard $0.collections.count < 150 else { throw StoreError.capacity }
            let title = try cleanName(name, excluding: nil, in: $0)
            var collection = VideoCollection(id: id, name: title, videos: [])
            try adding(videos, to: &collection.videos)
            $0.collections.append(collection)
        }
        return id
    }

    func renameCollection(_ id: UUID, name: String) throws {
        try mutate {
            guard let index = $0.collections.firstIndex(where: { $0.id == id }) else { throw StoreError.unavailable }
            let title = try cleanName(name, excluding: id, in: $0)
            $0.collections[index].name = title
        }
    }

    func deleteCollection(_ id: UUID) throws {
        try mutate { $0.collections.removeAll { $0.id == id } }
    }

    func add(_ videos: [Video], to id: UUID) throws {
        try mutate {
            guard let index = $0.collections.firstIndex(where: { $0.id == id }) else { throw StoreError.unavailable }
            try adding(videos, to: &$0.collections[index].videos)
        }
    }

    func remove(_ ids: Set<String>, from id: UUID) throws {
        try mutate {
            guard let index = $0.collections.firstIndex(where: { $0.id == id }) else { throw StoreError.unavailable }
            $0.collections[index].videos.removeAll { Self.videoID($0).map(ids.contains) == true }
        }
    }

    func addMoment(video: Video, seconds: Double) throws {
        guard let id = Self.videoID(video), seconds.isFinite, seconds >= 0 else { throw StoreError.invalidVideo }
        try mutate {
            guard !$0.moments.contains(where: { Self.videoID($0.video) == id && abs($0.seconds - seconds) < 1 }) else { return }
            guard $0.moments.count < 2_000 else { throw StoreError.capacity }
            $0.moments.insert(VideoMoment(id: UUID(), video: video, seconds: seconds), at: 0)
        }
    }

    func removeMoments(_ ids: Set<UUID>) throws {
        try mutate { $0.moments.removeAll { ids.contains($0.id) } }
    }

    private func recent(_ entries: [ViewingEntry], now: Date) -> [ViewingEntry] {
        entries.filter { now.timeIntervalSince($0.date) >= 0 && now.timeIntervalSince($0.date) <= historyLifetime }
    }

    func historySnapshot(now: Date = Date()) throws -> [ViewingEntry] {
        try queue.sync {
            let previous = try currentHistory()
            let visible = recent(previous, now: now)
            if visible.count != previous.count {
                // Prune expired transient entries on next access, even if recording is disabled.
                if (try? write(visible, name: "history.json", limit: maxHistoryBytes)) != nil { history = visible }
            }
            return visible
        }
    }

    /// Called only for actual native playback. No background write if history is disabled.
    func recordHistory(video: Video, position: Double?, completed: Bool, now: Date = Date()) {
        guard preferences.historyEnabled, let id = Self.videoID(video),
              completed || (position.map { $0.isFinite && $0 >= 5 } == true) else { return }
        queue.async {
            guard self.preferences.historyEnabled, var next = try? self.currentHistory() else { return }
            next = self.recent(next, now: now)
            next.removeAll { Self.videoID($0.video) == id }
            next.insert(ViewingEntry(video: video, position: completed ? nil : position,
                                     completed: completed, date: now), at: 0)
            if next.count > 200 { next.removeLast(next.count - 200) }
            // Only transient history may be pruned. Never evict manually saved items.
            while !next.isEmpty {
                do {
                    try self.write(next, name: "history.json", limit: self.maxHistoryBytes)
                    self.history = next
                    self.notify(.viewingHistoryDidChange)
                    return
                } catch StoreError.capacity { next.removeLast() }
                catch { return }
            }
        }
    }

    func removeHistory(_ ids: Set<String>) throws {
        try queue.sync {
            var next = try currentHistory()
            next.removeAll { Self.videoID($0.video).map(ids.contains) == true }
            try write(next, name: "history.json", limit: maxHistoryBytes)
            history = next
        }
        notify(.viewingHistoryDidChange)
    }

    func clearHistory() throws {
        try queue.sync {
            let file = try path("history.json")
            do { try FileManager.default.removeItem(at: file) }
            catch let error as NSError where error.domain == NSCocoaErrorDomain &&
                (error.code == NSFileNoSuchFileError || error.code == NSFileReadNoSuchFileError) {}
            history = []
        }
        notify(.viewingHistoryDidChange)
    }
}
