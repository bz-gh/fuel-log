import Foundation

/// A daily copy of the whole log kept on this device, apart from iCloud Drive, so a bad import,
/// an accidental delete or an iCloud problem can always be undone.
public enum AutoBackup {
    public static let fileExtension = "fuellogbackup"

    public struct Entry: Identifiable, Hashable, Sendable {
        public let url: URL
        public let date: Date
        public let size: Int
        public var id: URL { url }
    }

    /// Application Support/Backups. Not in iCloud Drive (but included in the device's own backup).
    public static var defaultFolder: URL {
        URL.applicationSupportDirectory.appending(path: "Backups")
    }

    /// Saved backups, newest first.
    public static func list(in folder: URL = defaultFolder) -> [Entry] {
        let fm = FileManager.default
        let keys: [URLResourceKey] = [.contentModificationDateKey, .fileSizeKey]
        let urls = (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys)) ?? []
        return urls.filter { $0.pathExtension == fileExtension }.compactMap { url in
            let v = try? url.resourceValues(forKeys: Set(keys))
            return Entry(url: url, date: v?.contentModificationDate ?? .distantPast, size: v?.fileSize ?? 0)
        }
        .sorted { $0.date > $1.date }
    }

    /// "Fuel Log 2026-12-07"
    public static func name(for date: Date) -> String {
        "Fuel Log " + date.formatted(.verbatim("\(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits)",
                                               timeZone: .current, calendar: Calendar(identifier: .gregorian)))
    }

    /// Makes today's backup if there isn't one yet, then keeps only the newest `keep`.
    /// Returns the new file, or nil if none was needed.
    @MainActor @discardableResult
    public static func runIfDue(_ store: LogStore, folder: URL = defaultFolder, keep: Int = 7, now: Date = .now) async -> URL? {
        guard store.isLoaded, !store.vehicles.isEmpty else { return nil }
        let url = folder.appending(path: name(for: now)).appendingPathExtension(fileExtension)
        guard !FileManager.default.fileExists(atPath: url.path) else { return nil }
        let (data, _) = await store.makeBackup()
        return await Task.detached(priority: .utility) { () -> URL? in
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try data.write(to: url, options: [.atomic, .completeFileProtection])
            } catch {
                return nil
            }
            for old in list(in: folder).dropFirst(keep) { try? FileManager.default.removeItem(at: old.url) }
            return url
        }.value
    }
}
