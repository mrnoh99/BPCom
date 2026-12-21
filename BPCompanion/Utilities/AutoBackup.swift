import Foundation
import SwiftData

/// Safety copies kept on this device only (Application Support › AutoBackups): one a day
/// while the app is used, and one just before anything that can lose data (restoring a
/// backup, deleting imported data). The last 12 are kept. They use the normal backup
/// format, so Settings › Restore from Backup › Safety backups brings one back.
enum AutoBackup {
    private static let keep = 12
    private static let lastDailyKey = "autoBackupLastDaily"

    private static var folder: URL? {
        guard let base = try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                      appropriateFor: nil, create: true) else { return nil }
        let dir = base.appendingPathComponent("AutoBackups", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private static let stamp: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyyMMdd-HHmmss"
        return f
    }()

    /// Writes a safety backup; failures are ignored (it is a convenience, never a blocker).
    @MainActor
    static func save(context: ModelContext, reason: String, includePhotos: Bool = true) {
        guard let folder, let made = try? Backup.make(context: context, includePhotos: includePhotos) else { return }
        // Nothing worth keeping yet.
        guard made.readings + made.body + made.meals > 0 else { return }
        let name = "Auto-\(stamp.string(from: .now))-\(reason).json"
        try? made.data.write(to: folder.appendingPathComponent(name), options: .atomic)
        prune()
    }

    /// At most one a day, when the app becomes active.
    @MainActor
    static func dailyIfNeeded(context: ModelContext) {
        let last = UserDefaults.standard.object(forKey: lastDailyKey) as? Date ?? .distantPast
        guard !Calendar.current.isDateInToday(last) else { return }
        UserDefaults.standard.set(Date.now, forKey: lastDailyKey)
        // Without meal photos: twelve copies of every photo would fill the device.
        save(context: context, reason: "daily", includePhotos: false)
    }

    /// Newest first.
    static func list() -> [URL] {
        guard let folder,
              let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        else { return [] }
        return files.filter { $0.pathExtension == "json" && $0.lastPathComponent.hasPrefix("Auto-") }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
    }

    /// "Dec 21, 12:30 · before restore"
    static func label(_ url: URL) -> String {
        let parts = url.deletingPathExtension().lastPathComponent.split(separator: "-", maxSplits: 3).map(String.init)
        guard parts.count == 4, let date = stamp.date(from: parts[1] + "-" + parts[2]) else {
            return url.deletingPathExtension().lastPathComponent
        }
        let reason = parts[3].replacingOccurrences(of: "-", with: " ")
        return date.formatted(date: .abbreviated, time: .shortened) + " · " + reason
    }

    private static func prune() {
        for url in list().dropFirst(keep) { try? FileManager.default.removeItem(at: url) }
    }
}
