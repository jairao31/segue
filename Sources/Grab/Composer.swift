import Foundation
import GrabKit

/// Runs a tool to the end and returns what it printed. Used to look links up.
nonisolated enum ProcessRunner {
    struct Result: Sendable {
        var status: Int32
        var stdout: Data
        var stderr: String
    }

    private final class Box: @unchecked Sendable {
        let process = Process()
        var errorData = Data()
    }

    static func run(_ executable: URL, arguments: [String], toolsPath: String, timeout: TimeInterval) async -> Result {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let box = Box()
                let process = box.process
                process.executableURL = executable
                process.arguments = arguments
                var environment = ProcessInfo.processInfo.environment
                environment["PATH"] = toolsPath + ":" + (environment["PATH"] ?? "/usr/bin:/bin")
                process.environment = environment
                let out = Pipe(), err = Pipe()
                process.standardOutput = out
                process.standardError = err
                process.standardInput = FileHandle.nullDevice
                do { try process.run() } catch {
                    continuation.resume(returning: Result(status: -1, stdout: Data(), stderr: "\(error)"))
                    return
                }
                let watchdog = DispatchWorkItem { if box.process.isRunning { box.process.terminate() } }
                DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: watchdog)

                let group = DispatchGroup()
                group.enter()
                DispatchQueue.global().async {
                    box.errorData = err.fileHandleForReading.readDataToEndOfFile()
                    group.leave()
                }
                let output = out.fileHandleForReading.readDataToEndOfFile()
                group.wait()
                process.waitUntilExit()
                watchdog.cancel()
                continuation.resume(returning: Result(
                    status: process.terminationStatus, stdout: output,
                    stderr: String(decoding: box.errorData, as: UTF8.self)
                ))
            }
        }
    }
}

/// The paste field, the look-up of a link, and the choices made before Download.
@Observable
final class Composer {
    enum Lookup: Equatable {
        case idle
        case loading
        case loaded(ParsedLink, MediaPreview)
        case playlist(ParsedLink)
        case failed(String)
    }

    var text = "" {
        didSet { if text != oldValue { scheduleLookup() } }
    }
    private(set) var lookup: Lookup = .idle
    var options: DownloadOptions {
        didSet { if options != oldValue { saveOptions() } }
    }
    weak var tools: ToolsManager?

    private var generation = 0

    init() {
        if !Store.isOverridden,
           let data = UserDefaults.standard.data(forKey: "composer.options"),
           let saved = try? JSONDecoder().decode(DownloadOptions.self, from: data) {
            options = saved
        } else {
            options = DownloadOptions()
        }
    }

    private func saveOptions() {
        guard !Store.isOverridden, let data = try? JSONEncoder().encode(options) else { return }
        UserDefaults.standard.set(data, forKey: "composer.options")
    }

    var canDownload: Bool {
        if case .loaded = lookup { return true }
        return false
    }

    func clear() {
        generation += 1
        text = ""
        lookup = .idle
    }

    /// Snapshot and self-test runs set what the field shows without a look-up.
    func setLookupForTesting(_ lookup: Lookup, text: String) {
        generation += 1
        self.text = text
        generation += 1
        self.lookup = lookup
    }

    /// Looks the link up now, without the short wait that typing gets.
    func lookUpNow() {
        scheduleLookup(delay: .zero)
    }

    private func scheduleLookup(delay: Duration = .milliseconds(600)) {
        generation += 1
        let mine = generation
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { lookup = .idle; return }
        guard let link = LinkParser.parse(trimmed) else {
            lookup = .idle
            Task { @MainActor in
                try? await Task.sleep(for: delay)
                if mine == generation { lookup = .failed("This link isn't supported. Check it and try again.") }
            }
            return
        }
        if link.isPlaylist {
            lookup = .playlist(link)
            return
        }
        Task { @MainActor in
            try? await Task.sleep(for: delay)
            guard mine == generation else { return }
            await fetchPreview(for: link, generation: mine)
        }
    }

    private func fetchPreview(for link: ParsedLink, generation mine: Int) async {
        guard let tools, tools.isInstalled else {
            lookup = .failed("Grab is still getting ready. Try again in a moment.")
            return
        }
        lookup = .loading
        let result = await ProcessRunner.run(
            tools.ytDlp,
            arguments: DownloadOptions.lookupArguments() + [link.url.absoluteString],
            toolsPath: tools.directory.path,
            timeout: 40
        )
        guard mine == generation else { return }
        if result.status == 0, let preview = try? PreviewParser.parse(result.stdout) {
            lookup = .loaded(link, preview)
        } else {
            let message = FailureMessage.from(result.stderr)
            lookup = .failed(message == FailureMessage.generic ? "Unable to look up this link. Check it and try again." : message)
        }
    }
}
