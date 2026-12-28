import Foundation
import CryptoKit

/// Pure policies covered by the Foundation regression harness.
enum PlaybackPolicy {
    static func preferredHeight(available: [Int], preference: Int?, lowPower: Bool) -> Int? {
        let heights = Set(available.filter { $0 >= 0 })
        let fixed = heights.filter { $0 > 0 }
        if let preferred = preference, preferred > 0 {
            if heights.contains(preferred) { return preferred }
            if let fitting = fixed.filter({ $0 <= preferred }).max() { return fitting }
            if heights.contains(0) { return 0 }
            return fixed.min()
        }
        if heights.contains(0) { return 0 }
        let target = lowPower ? 480 : 720
        return fixed.filter { $0 <= target }.max() ?? fixed.min()
    }

    static func seekTarget(base: Double, delta: Double, duration: Double?) -> Double? {
        guard base.isFinite, delta.isFinite, (base + delta).isFinite else { return nil }
        let target = max(0, base + delta)
        if let duration = duration, duration.isFinite, duration > 0 { return min(target, duration) }
        return target
    }

    /// Avoid restoring to the credits/end or a negligible position.
    static func resumablePosition(_ seconds: Double, duration: Double?) -> Double? {
        guard seconds.isFinite, seconds >= 5 else { return nil }
        if let duration = duration, duration.isFinite, duration > 0 {
            guard seconds < duration - 4, seconds / duration < 0.98 else { return nil }
        }
        return seconds
    }
}

/// Small, purgeable local resume cache. No titles, URLs or raw IDs are retained.
/// The cache is excluded from backup; no viewing data is transmitted.
final class PlaybackResumeStore {
    private struct Entry: Codable {
        let seconds: Double
        let date: Date
    }

    static let shared = PlaybackResumeStore(directory: FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
        .appendingPathComponent("PlaybackResume-v1", isDirectory: true))

    private let directory: URL?
    private let queue = DispatchQueue(label: "ico.playback.resume")
    private let lifetime: TimeInterval = 7 * 24 * 60 * 60
    private let capacity = 64
    private var file: URL? { directory?.appendingPathComponent("positions.json") }

    init(directory: URL?) { self.directory = directory }

    private func key(_ identifier: String) -> String {
        SHA256.hash(data: Data(identifier.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    // nil means an existing file cannot be read (e.g. data protection); never overwrite it.
    private func read(now: Date) -> [String: Entry]? {
        guard let file = file else { return [:] }
        let data: Data
        do {
            if let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > 64 * 1024 { return nil }
            data = try Data(contentsOf: file)
        } catch let error as NSError where error.domain == NSCocoaErrorDomain &&
            (error.code == NSFileNoSuchFileError || error.code == NSFileReadNoSuchFileError) {
            return [:]
        } catch { return nil }
        guard data.count <= 64 * 1024,
              let rows = try? JSONDecoder().decode([String: Entry].self, from: data) else { return nil }
        return rows.filter { $0.value.date <= now && now.timeIntervalSince($0.value.date) <= lifetime && $0.value.seconds.isFinite && $0.value.seconds >= 5 }
    }

    func position(for identifier: String, now: Date = Date()) -> Double? {
        queue.sync { read(now: now)?[key(identifier)]?.seconds }
    }

    func record(identifier: String, position: Double?, now: Date = Date()) {
        queue.async {
            guard !identifier.isEmpty, let directory = self.directory, let file = self.file,
                  var entries = self.read(now: now) else { return }
            let key = self.key(identifier)
            if let seconds = PlaybackPolicy.resumablePosition(position ?? 0, duration: nil) {
                entries[key] = Entry(seconds: seconds, date: now)
            } else {
                entries.removeValue(forKey: key)
            }
            if entries.count > self.capacity {
                for entry in entries.sorted(by: { $0.value.date < $1.value.date }).prefix(entries.count - self.capacity) {
                    entries.removeValue(forKey: entry.key)
                }
            }
            do {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                var folder = directory
                var values = URLResourceValues()
                values.isExcludedFromBackup = true
                try? folder.setResourceValues(values)
                let data = try JSONEncoder().encode(entries)
                #if os(iOS)
                try data.write(to: file, options: [.atomic, .completeFileProtection])
                #else
                try data.write(to: file, options: .atomic)
                #endif
            } catch {
                // Optional resume data must never block playback.
            }
        }
    }

    func clear(completion: ((Bool) -> Void)? = nil) {
        queue.async {
            var success = true
            if let directory = self.directory {
                do { try FileManager.default.removeItem(at: directory) }
                catch let error as NSError where error.domain == NSCocoaErrorDomain &&
                    (error.code == NSFileNoSuchFileError || error.code == NSFileReadNoSuchFileError) {}
                catch { success = false }
            }
            let result = success
            if let completion = completion { DispatchQueue.main.async { completion(result) } }
        }
    }
}
