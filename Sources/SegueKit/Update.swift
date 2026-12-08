import Foundation

/// Compares downloader versions such as "2026.11.23" or "v2026.12.02.1".
public enum VersionCompare {
    private static func parts(_ version: String) -> [Int] {
        version.trimmingCharacters(in: .whitespacesAndNewlines)
            .drop { !$0.isNumber }
            .split(separator: ".")
            .map { Int($0.prefix { $0.isNumber }) ?? 0 }
    }

    /// True only when `latest` is higher than `installed`.
    public static func isNewer(_ latest: String, than installed: String) -> Bool {
        let a = parts(latest), b = parts(installed)
        guard !a.isEmpty else { return false }
        for index in 0..<max(a.count, b.count) {
            let x = index < a.count ? a[index] : 0
            let y = index < b.count ? b[index] : 0
            if x != y { return x > y }
        }
        return false
    }

    /// Reads the release tag from the release listing's JSON.
    public static func releaseTag(in data: Data) -> String? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tag = object["tag_name"] as? String, !tag.isEmpty else { return nil }
        return tag
    }
}

/// When Segue looks for a new Downloader, and when a failure should trigger an update.
public enum UpdatePolicy {
    public static let interval: TimeInterval = 24 * 60 * 60

    /// A daily check never runs twice within 24 hours.
    public static func shouldCheck(last: Date?, now: Date = .now) -> Bool {
        guard let last else { return true }
        return now.timeIntervalSince(last) >= interval
    }

    /// Error text that points at a site change the installed Downloader does not know yet.
    public static func looksLikeSiteChange(_ errorText: String) -> Bool {
        let text = errorText.lowercased()
        return ["unable to extract", "extraction failed", "please report this issue", "nsig", "signature extraction"]
            .contains { text.contains($0) }
    }
}

/// Lets a download trigger one update and one retry, never a loop.
public struct AutoUpdateGuard: Sendable {
    private var tried: Set<UUID> = []
    public init() {}

    /// True the first time a site-change failure is seen for this download.
    public mutating func shouldUpdateAndRetry(id: UUID, errorText: String) -> Bool {
        guard UpdatePolicy.looksLikeSiteChange(errorText) else { return false }
        return tried.insert(id).inserted
    }
}
