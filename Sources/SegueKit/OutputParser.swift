import Foundation

/// One line of downloader output, read into what Segue shows.
public enum OutputEvent: Equatable, Sendable {
    case progress(fraction: Double?, bytesPerSecond: Double?, etaSeconds: Int?)
    case file(path: String)
    case converting
    case other
}

public enum OutputParser {
    public static func parse(_ line: String) -> OutputEvent {
        if line.hasPrefix(DownloadOptions.filePrefix) {
            let path = String(line.dropFirst(DownloadOptions.filePrefix.count))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return path.isEmpty ? .other : .file(path: path)
        }
        if line.hasPrefix(DownloadOptions.progressPrefix) {
            let fields = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            // GRAB, downloaded, total, estimate, speed, eta
            guard fields.count >= 6 else { return .other }
            let downloaded = number(fields[1])
            let total = number(fields[2]) ?? number(fields[3])
            var fraction: Double?
            if let downloaded, let total, total > 0 { fraction = min(max(downloaded / total, 0), 1) }
            return .progress(fraction: fraction, bytesPerSecond: number(fields[4]), etaSeconds: number(fields[5]).map { Int($0) })
        }
        for marker in ["[ExtractAudio]", "[Merger]", "[VideoConvertor]", "[VideoRemuxer]", "[Fixup"] where line.hasPrefix(marker) {
            return .converting
        }
        return .other
    }

    private static func number(_ text: String) -> Double? {
        Double(text.trimmingCharacters(in: .whitespaces))
    }
}

/// Splits a stream of bytes into lines, even when a line arrives in pieces.
public final class LineBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var pending = Data()

    public init() {}

    /// Adds bytes and returns every line that is now complete.
    public func append(_ data: Data) -> [String] {
        lock.lock()
        defer { lock.unlock() }
        pending.append(data)
        var lines: [String] = []
        while let index = pending.firstIndex(where: { $0 == 0x0A || $0 == 0x0D }) {
            let line = pending[pending.startIndex..<index]
            pending.removeSubrange(pending.startIndex...index)
            if !line.isEmpty { lines.append(String(decoding: line, as: UTF8.self)) }
        }
        return lines
    }

    /// Whatever is left when the stream ends.
    public func flush() -> String? {
        lock.lock()
        defer { lock.unlock() }
        defer { pending = Data() }
        return pending.isEmpty ? nil : String(decoding: pending, as: UTF8.self)
    }
}

/// Keeps the last part of the downloader's error output.
public final class TextCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var text = ""
    private let limit: Int

    public init(limit: Int = 32_768) { self.limit = limit }

    public func append(_ data: Data) {
        lock.lock()
        defer { lock.unlock() }
        text += String(decoding: data, as: UTF8.self)
        if text.count > limit { text = String(text.suffix(limit)) }
    }

    public var value: String {
        lock.lock()
        defer { lock.unlock() }
        return text
    }
}
