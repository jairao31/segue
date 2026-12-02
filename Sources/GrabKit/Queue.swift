import Foundation

/// Decides which waiting downloads start next. One rule in one place.
public struct QueuePlanner: Equatable, Sendable {
    public var limit: Int

    public init(limit: Int) {
        self.limit = max(1, limit)
    }

    /// The downloads to start now, in order. `states` is every download, oldest first.
    /// Nothing starts while paused, and never more than `limit` run at once.
    public func next(states: [(id: UUID, state: DownloadState)], paused: Bool) -> [UUID] {
        guard !paused else { return [] }
        let running = states.filter { $0.state.isRunning }.count
        let free = limit - running
        guard free > 0 else { return [] }
        return states.filter { $0.state == .queued }.prefix(free).map(\.id)
    }
}

/// How a batch (the downloads from one playlist) is doing, in words.
public struct BatchSummary: Equatable, Sendable {
    public var total: Int
    public var done: Int
    public var failed: Int
    public var active: Int
    /// Overall progress from 0 to 1.
    public var fraction: Double

    public init(items: [(state: DownloadState, progress: Double)]) {
        total = items.count
        done = items.filter { $0.state == .done }.count
        failed = items.filter { $0.state == .failed }.count
        active = items.filter { $0.state.isActive }.count
        let sum = items.reduce(0.0) { $0 + ($1.state == .done ? 1 : $1.progress) }
        fraction = total == 0 ? 0 : min(sum / Double(total), 1)
    }

    public var hasFailures: Bool { failed > 0 }
    public var hasActive: Bool { active > 0 }

    public var text: String {
        var text = "\(done) of \(total) done"
        if failed > 0 { text += " · \(failed) failed" }
        return text
    }
}

/// Which items of a batch to try again.
public enum RetryPlanner {
    /// Only failed items, in order. Finished and cancelled items stay as they are.
    public static func failed(in items: [(id: UUID, state: DownloadState)]) -> [UUID] {
        items.filter { $0.state == .failed }.map(\.id)
    }
}

/// Which playlist items are ticked. Keeps the playlist's order. Nothing is ticked at first.
public struct ItemSelection: Equatable, Sendable {
    public private(set) var ids: Set<String> = []
    private let order: [String]

    public init(entries: [PlaylistEntry]) {
        order = entries.filter(\.isAvailable).map(\.id)
    }

    public var count: Int { ids.count }
    public var total: Int { order.count }
    public var chosenIDs: [String] { order.filter(ids.contains) }

    public func contains(_ id: String) -> Bool { ids.contains(id) }

    public mutating func toggle(_ id: String) {
        guard order.contains(id) else { return }
        if ids.contains(id) { ids.remove(id) } else { ids.insert(id) }
    }

    /// Ticks or unticks several at once (a page, or a shift-click range). Unavailable ones are ignored.
    public mutating func set(_ items: [String], on: Bool) {
        let known = Set(order)
        for id in items where known.contains(id) {
            if on { ids.insert(id) } else { ids.remove(id) }
        }
    }

    public mutating func selectAll() { ids = Set(order) }
    public mutating func selectNone() { ids = [] }

    /// True when every one of these is ticked. Unavailable ones are skipped. False for an empty list.
    public func allSelected(in items: [String]) -> Bool {
        let known = Set(order)
        let relevant = items.filter(known.contains)
        return !relevant.isEmpty && relevant.allSatisfy(ids.contains)
    }

    /// "Download 3 Items", "Download 1 Item", or "Download" when nothing is ticked.
    public var buttonTitle: String {
        count == 0 ? "Download" : "Download \(count) \(count == 1 ? "Item" : "Items")"
    }
}

/// Splits a long list into pages.
public struct Pager: Equatable, Sendable {
    public let total: Int
    public let pageSize: Int

    public init(total: Int, pageSize: Int = 20) {
        self.total = max(0, total)
        self.pageSize = max(1, pageSize)
    }

    public var pageCount: Int { max(1, (total + pageSize - 1) / pageSize) }

    /// A page number outside 1...pageCount is moved to the nearest one.
    public func clamped(_ page: Int) -> Int { min(max(page, 1), pageCount) }

    /// The positions on a page, from 0.
    public func range(page: Int) -> Range<Int> {
        let start = (clamped(page) - 1) * pageSize
        return min(start, total)..<min(start + pageSize, total)
    }
}

/// Folder names made from playlist titles.
public enum FolderName {
    /// Safe on disk: no slashes or colons, no leading dots, trimmed, and not too long.
    public static func sanitize(_ title: String, fallback: String = "Playlist") -> String {
        let bad = CharacterSet(charactersIn: "/\\:\u{0}").union(.controlCharacters)
        var name = title.components(separatedBy: bad).joined(separator: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        while name.hasPrefix(".") { name.removeFirst() }
        name = String(name.prefix(100)).trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? fallback : name
    }
}
