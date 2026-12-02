import Foundation
import GrabKit

/// One tool Grab fetches: where it comes from and how to check it.
struct ToolSource {
    enum Check {
        case none
        /// A list of "<hash>  <name>" lines, and the name to look for.
        case sums(URL, entry: String)
        /// A file that holds one hash.
        case single(URL)
        /// A hash file next to the final download address ("<address>.sha256"), after redirects.
        case sidecar
    }

    /// The file name the tool gets in the tools folder.
    var fileName: String
    /// What the person sees: "Downloader" or "Converter".
    var label: String
    var url: URL
    var check: Check
    var isZip: Bool
}

enum ToolError: LocalizedError {
    case http(Int)
    case checksum(String)
    case missingInZip(String)
    case unzip

    var errorDescription: String? {
        switch self {
        case .http(let code): "The server answered with error \(code)."
        case .checksum(let name): "The \(name) did not match its checksum, so Grab did not install it."
        case .missingInZip(let name): "The \(name) download did not contain the tool."
        case .unzip: "Unable to unpack the download."
        }
    }
}

/// Finds, fetches, and checks the downloader (yt-dlp) and the converter (ffmpeg, ffprobe).
@Observable
final class ToolsManager {
    enum State: Equatable {
        case checking
        case ready
        case fetching(label: String, fraction: Double)
        case failed(String)
    }

    private(set) var state: State = .checking
    let directory: URL
    let sources: [ToolSource]

    /// GRAB_TOOLS_DIR points the app at another tools folder (tests, snapshots).
    init(directory: URL? = nil, sources: [ToolSource]? = nil) {
        if let directory {
            self.directory = directory
        } else if let path = ProcessInfo.processInfo.environment["GRAB_TOOLS_DIR"], !path.isEmpty {
            self.directory = URL(fileURLWithPath: path, isDirectory: true)
        } else {
            self.directory = URL.applicationSupportDirectory.appending(path: "Grab/tools", directoryHint: .isDirectory)
        }
        self.sources = sources ?? Self.defaultSources
    }

    var ytDlp: URL { directory.appending(path: "yt-dlp") }
    var ffmpeg: URL { directory.appending(path: "ffmpeg") }
    var ffprobe: URL { directory.appending(path: "ffprobe") }

    var isInstalled: Bool {
        sources.allSatisfy { FileManager.default.isExecutableFile(atPath: directory.appending(path: $0.fileName).path) }
    }

    var isReady: Bool { state == .ready }

    // MARK: Sources

    static var defaultSources: [ToolSource] {
        let arch = ProcessInfo.processInfo.machineArchitecture == "arm64" ? "arm64" : "amd64"
        let release = "https://github.com/yt-dlp/yt-dlp/releases/latest/download"
        func ffmpegSource(_ name: String) -> ToolSource {
            let url = URL(string: "https://ffmpeg.martin-riedl.de/redirect/latest/macos/\(arch)/release/\(name).zip")!
            return ToolSource(fileName: name, label: "Converter", url: url, check: .sidecar, isZip: true)
        }
        return [
            ToolSource(
                fileName: "yt-dlp", label: "Downloader",
                url: URL(string: "\(release)/yt-dlp_macos")!,
                check: .sums(URL(string: "\(release)/SHA2-256SUMS")!, entry: "yt-dlp_macos"), isZip: false
            ),
            ffmpegSource("ffmpeg"),
            ffmpegSource("ffprobe"),
        ]
    }

    // MARK: Prepare

    /// Makes sure every tool exists. Fetches what is missing, one at a time.
    func prepare() async {
        if isInstalled { state = .ready; return }
        for source in sources where !FileManager.default.isExecutableFile(atPath: directory.appending(path: source.fileName).path) {
            do {
                state = .fetching(label: source.label, fraction: 0)
                try await fetch(source)
            } catch {
                state = .failed("Unable to get the \(source.label). \(error.localizedDescription) Check your connection, then try again.")
                return
            }
        }
        state = isInstalled ? .ready : .failed("Unable to get the tools. Try again.")
    }

    func retry() async {
        state = .checking
        await prepare()
    }

    // MARK: Fetch

    func fetch(_ source: ToolSource) async throws {
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)

        let delegate = ProgressDelegate { [weak self] fraction in
            Task { @MainActor in self?.state = .fetching(label: source.label, fraction: fraction) }
        }
        let (temp, response) = try await URLSession.shared.download(from: source.url, delegate: delegate)
        defer { try? fm.removeItem(at: temp) }
        try Self.checkStatus(response)

        if let expected = try await expectedHash(for: source, downloadedFrom: response.url ?? source.url) {
            guard try Checksum.sha256Hex(of: temp) == expected else { throw ToolError.checksum(source.label) }
        }

        // Stage next to the final place, then swap in, so a failure leaves nothing half-written.
        let staging = directory.appending(path: ".staging-\(UUID().uuidString)", directoryHint: .isDirectory)
        try fm.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: staging) }

        let staged = staging.appending(path: source.fileName)
        if source.isZip {
            try Self.unzip(temp, into: staging)
            guard fm.fileExists(atPath: staged.path) else { throw ToolError.missingInZip(source.fileName) }
        } else {
            try fm.moveItem(at: temp, to: staged)
        }
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: staged.path)

        let final = directory.appending(path: source.fileName)
        if fm.fileExists(atPath: final.path) { try fm.removeItem(at: final) }
        try fm.moveItem(at: staged, to: final)
    }

    private func expectedHash(for source: ToolSource, downloadedFrom final: URL) async throws -> String? {
        switch source.check {
        case .none:
            return nil
        case .sums(let url, let entry):
            let (data, response) = try await URLSession.shared.data(from: url)
            try Self.checkStatus(response)
            guard let hash = Checksum.expected(for: entry, in: String(decoding: data, as: UTF8.self)) else {
                throw ToolError.checksum(source.label)
            }
            return hash
        case .single, .sidecar:
            let url: URL
            if case .single(let explicit) = source.check { url = explicit } else { url = URL(string: final.absoluteString + ".sha256")! }
            let (data, response) = try await URLSession.shared.data(from: url)
            try Self.checkStatus(response)
            guard let hash = Checksum.single(in: String(decoding: data, as: UTF8.self)) else {
                throw ToolError.checksum(source.label)
            }
            return hash
        }
    }

    private static func checkStatus(_ response: URLResponse) throws {
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw ToolError.http(http.statusCode)
        }
    }

    private static func unzip(_ archive: URL, into folder: URL) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        process.arguments = ["-x", "-k", archive.path, folder.path]
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw ToolError.unzip }
    }
}

private extension ProcessInfo {
    var machineArchitecture: String {
        var size = 0
        sysctlbyname("hw.machine", nil, &size, nil, 0)
        var buffer = [CChar](repeating: 0, count: size)
        sysctlbyname("hw.machine", &buffer, &size, nil, 0)
        return String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }
}

/// Reports how much of a download has arrived.
nonisolated final class ProgressDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let onProgress: @Sendable (Double) -> Void
    private var observation: NSKeyValueObservation?

    init(onProgress: @escaping @Sendable (Double) -> Void) {
        self.onProgress = onProgress
    }

    func urlSession(_ session: URLSession, didCreateTask task: URLSessionTask) {
        observation = task.progress.observe(\.fractionCompleted) { [onProgress] progress, _ in
            onProgress(progress.fractionCompleted)
        }
    }
}
