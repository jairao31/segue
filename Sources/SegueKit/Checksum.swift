import CryptoKit
import Foundation

/// SHA-256 checks for the tools Segue fetches.
public enum Checksum {
    /// The hash of a file, as lowercase hex. Reads in chunks, so big files stay out of memory.
    public static func sha256Hex(of file: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var hasher = SHA256()
        while let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty {
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// The hash for `name` in a SHA256SUMS-style list ("<hash>  <name>" per line).
    public static func expected(for name: String, in sums: String) -> String? {
        for line in sums.split(whereSeparator: \.isNewline) {
            let parts = line.split(whereSeparator: \.isWhitespace)
            guard parts.count >= 2 else { continue }
            let entry = parts[1].hasPrefix("*") ? String(parts[1].dropFirst()) : String(parts[1])
            if entry == name { return parts[0].lowercased() }
        }
        return nil
    }

    /// The hash in a file that holds only one ("<hash>" or "<hash>  <name>").
    public static func single(in text: String) -> String? {
        guard let first = text.split(whereSeparator: \.isWhitespace).first else { return nil }
        let value = String(first).lowercased()
        return value.count == 64 && value.allSatisfy(\.isHexDigit) ? value : nil
    }
}
