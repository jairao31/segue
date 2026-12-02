import Foundation

/// The History filter menu.
public enum HistoryFilter: String, CaseIterable, Sendable {
    case all, video, audio, failed

    public var title: String {
        switch self {
        case .all: "All"
        case .video: "Video"
        case .audio: "Audio"
        case .failed: "Failed"
        }
    }

    public var symbol: String {
        switch self {
        case .all: "tray.full"
        case .video: "film"
        case .audio: "music.note"
        case .failed: "exclamationmark.triangle"
        }
    }

    public func accepts(kind: MediaKind, state: DownloadState) -> Bool {
        switch self {
        case .all: true
        case .video: kind == .video
        case .audio: kind == .audio
        case .failed: state == .failed
        }
    }
}

public enum HistorySearch {
    /// Ignores case and accents. An empty query matches everything.
    public static func matches(title: String, query: String) -> Bool {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return true }
        return title.range(of: needle, options: [.caseInsensitive, .diacriticInsensitive]) != nil
    }

    /// Search and filter together.
    public static func matches(title: String, kind: MediaKind, state: DownloadState, query: String, filter: HistoryFilter) -> Bool {
        filter.accepts(kind: kind, state: state) && matches(title: title, query: query)
    }
}
