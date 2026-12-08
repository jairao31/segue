import Foundation
import SegueKit

/// One tool Segue fetches: where it comes from and how to check it.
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
        case .checksum(let name): "The \(name) did not match its checksum, so Segue did not install it."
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

    enum UpdateState: Equatable {
        case idle, checking, updating, upToDate
        case available(String)
        case failed(String)
    }

    private(set) var state: State = .checking
    private(set) var updateState: UpdateState = .idle
    private(set) var ytDlpVersion: String?
    private(set) var ffmpegVersion: String?
    /// When Segue last asked for the newest release. Tests keep it in memory only.
    private(set) var lastChecked: Date? = Store.isOverridden ? nil : UserDefaults.standard.object(forKey: "tools.lastCheck") as? Date {
        didSet { if !Store.isOverridden { UserDefaults.standard.set(lastChecked, forKey: "tools.lastCheck") } }
    }
    /// Where the newest release is listed. Tests point it at a file.
    var latestURL = URL(string: "https://api.github.com/repos/yt-dlp/yt-dlp/releases/latest")!
    let directory: URL
    /// Tests swap these for file links.
    var sources: [ToolSource]

    /// SEGUE_TOOLS_DIR points the app at another tools folder (tests, snapshots).
    init(directory: URL? = nil, sources: [ToolSource]? = nil) {
        if let directory {
            self.directory = directory
        } else if let path = ProcessInfo.processInfo.environment["SEGUE_TOOLS_DIR"], !path.isEmpty {
            self.directory = URL(fileURLWithPath: path, isDirectory: true)
        } else {
            self.directory = URL.applicationSupportDirectory.appending(path: "Segue/tools", directoryHint: .isDirectory)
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
        if isInstalled { state = .ready; await refreshVersion(); return }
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
        await refreshVersion()
    }

    func retry() async {
        state = .checking
        await prepare()
    }

    // MARK: Updates

    var isUpdating: Bool { updateState == .updating }

    /// Asks the installed Downloader for its version.
    func refreshVersion() async {
        guard FileManager.default.isExecutableFile(atPath: ytDlp.path) else { ytDlpVersion = nil; return }
        let result = await ProcessRunner.run(ytDlp, arguments: ["--version"], toolsPath: directory.path, timeout: 30)
        let text = String(decoding: result.stdout, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        ytDlpVersion = result.status == 0 && !text.isEmpty ? text : nil
        if FileManager.default.isExecutableFile(atPath: ffmpeg.path) {
            let out = await ProcessRunner.run(ffmpeg, arguments: ["-version"], toolsPath: directory.path, timeout: 30)
            let first = String(decoding: out.stdout, as: UTF8.self).split(separator: "\n").first.map(String.init) ?? ""
            // "ffmpeg version 9.1-https://..." -> "9.1"
            let parts = first.split(separator: " ")
            ffmpegVersion = out.status == 0 && parts.count >= 3 ? String(parts[2].split(separator: "-").first ?? parts[2]) : nil
        }
    }

    /// Looks for a newer release. Returns its version, or nil when this one is current.
    @discardableResult
    func checkForUpdate() async -> String? {
        guard !isUpdating else { return nil }
        updateState = .checking
        await refreshVersion()
        do {
            let (data, response) = try await URLSession.shared.data(from: latestURL)
            try Self.checkStatus(response)
            guard let tag = VersionCompare.releaseTag(in: data) else { throw ToolError.http(0) }
            lastChecked = .now
            if let installed = ytDlpVersion, !VersionCompare.isNewer(tag, than: installed) {
                updateState = .upToDate
                return nil
            }
            updateState = .available(tag)
            return tag
        } catch {
            updateState = .failed("Unable to check for updates. Check your connection and try again.")
            return nil
        }
    }

    /// Downloads the newest Downloader, checks it, then replaces the old one. A failure keeps the old one.
    @discardableResult
    func updateDownloader() async -> Bool {
        guard !isUpdating, let source = sources.first(where: { $0.fileName == "yt-dlp" }) else { return false }
        updateState = .updating
        do {
            try await fetch(source, showsProgress: false)
            await refreshVersion()
            updateState = .upToDate
            return true
        } catch {
            updateState = .failed("Unable to update the Downloader. \(error.localizedDescription) The current one still works.")
            return false
        }
    }

    /// Once a day, and only when asked for: look, and install what is newer.
    func dailyUpdateIfDue(enabled: Bool) async {
        guard enabled, UpdatePolicy.shouldCheck(last: lastChecked), isInstalled else { return }
        if await checkForUpdate() != nil { await updateDownloader() }
    }

    // MARK: Fetch

    /// `showsProgress` is false for an update, which must not bring up the setup page.
    func fetch(_ source: ToolSource, showsProgress: Bool = true) async throws {
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)

        let delegate = ProgressDelegate { [weak self] fraction in
            guard showsProgress else { return }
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
