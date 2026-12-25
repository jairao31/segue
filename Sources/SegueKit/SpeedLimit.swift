import Foundation

/// The cap on how fast downloads run, in kilobytes per second. 0 means no cap.
public enum SpeedLimit {
    /// The choices in Settings.
    public static let presets: [Int] = [0, 500, 1_000, 2_000, 5_000, 10_000]

    public static func title(_ kilobytesPerSecond: Int) -> String {
        switch kilobytesPerSecond {
        case ...0: "Unlimited"
        case ..<1_000: "\(kilobytesPerSecond) KB/s"
        default: "\(kilobytesPerSecond / 1_000) MB/s"
        }
    }

    /// The `--limit-rate` value for one download. The cap is shared by the downloads that run together,
    /// so each one gets an equal part (never under 50 KB/s). Nil when there is no cap.
    public static func argument(totalKilobytesPerSecond total: Int, parallel: Int) -> String? {
        guard total > 0 else { return nil }
        let share = max(total / max(parallel, 1), 50)
        return "\(share)K"
    }
}

/// Finds a file that a download would collide with, by its title.
/// The downloader makes the file name, so this compares letters and digits only.
public enum DuplicateFinder {
    /// Lowercase letters and digits, nothing else. Accents go, because a file name can spell "é" two ways.
    public static func normalize(_ text: String) -> String {
        String(text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil).lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.map(Character.init))
    }

    /// The first file in `fileNames` that has the right extension and carries `title`
    /// (a video is named after its title; audio is "Artist - Title").
    public static func existing(title: String, fileExtension: String, in fileNames: [String]) -> String? {
        Index(fileNames, fileExtension: fileExtension).existing(title: title)
    }

    /// The names of a folder's files, read once. A playlist asks about hundreds of titles,
    /// so the names are compared as plain bytes instead of being worked out again each time.
    public struct Index: Sendable {
        private let files: [(name: String, stem: [UInt8])]

        public init(_ fileNames: [String], fileExtension: String) {
            let ext = fileExtension.lowercased()
            files = fileNames.compactMap { name in
                guard !name.hasPrefix(".") else { return nil }
                let path = name as NSString
                guard path.pathExtension.lowercased() == ext else { return nil }
                return (name, Array(normalize(path.deletingPathExtension).utf8))
            }
        }

        public func existing(title: String) -> String? {
            let normal = normalize(title)
            guard !normal.isEmpty else { return nil }
            if normal.count <= 80 {
                let wanted = Array(normal.utf8)
                return files.first { $0.stem.count >= wanted.count && $0.stem.suffix(wanted.count).elementsEqual(wanted) }?.name
            }
            // The downloader cuts long titles short, so only the start can match.
            let wanted = Array(normal.prefix(80).utf8)
            return files.first { file in
                guard file.stem.count >= wanted.count else { return false }
                return (0...(file.stem.count - wanted.count)).contains { file.stem[$0..<($0 + wanted.count)].elementsEqual(wanted) }
            }?.name
        }
    }

    /// A name that is free in the folder: "Song.mp3" becomes "Song 2.mp3", then "Song 3.mp3".
    public static func uniqueName(_ name: String, taken: (String) -> Bool) -> String {
        guard taken(name) else { return name }
        let url = URL(fileURLWithPath: name)
        let ext = url.pathExtension
        let stem = url.deletingPathExtension().lastPathComponent
        var number = 2
        while true {
            let candidate = ext.isEmpty ? "\(stem) \(number)" : "\(stem) \(number).\(ext)"
            if !taken(candidate) { return candidate }
            number += 1
        }
    }
}
