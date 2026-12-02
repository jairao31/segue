import Foundation
import SwiftData
import GrabKit

/// Runs the downloader for each download and turns its output into progress.
@Observable
final class DownloadEngine {
    private struct Running {
        let process: Process
        let download: Download
        let context: ModelContext
        let saveFolder: URL
        let temp: URL
        let startedAt: Date
        let errors: TextCollector
        var file: String?
        var cancelled = false
    }

    private var running: [UUID: Running] = [:]
    /// Called when a download ends, so the queue can start the next one.
    var onChange: (() -> Void)?
    /// Called once per download when a failure looks like a site change. The handler updates and requeues.
    var onSiteChange: ((Download) -> Void)?
    private var updateGuard = AutoUpdateGuard()

    func isRunning(_ download: Download) -> Bool { running[download.uuid] != nil }

    // MARK: Start

    func start(_ download: Download, tools: ToolsManager, saveFolder: URL, context: ModelContext) {
        let id = download.uuid
        guard running[id] == nil else { return }

        let fm = FileManager.default
        let temp = saveFolder.appending(path: ".grab-\(id.uuidString)", directoryHint: .isDirectory)
        do {
            try fm.createDirectory(at: temp, withIntermediateDirectories: true)
        } catch {
            fail(download, "Grab can't write to the Save folder.", context)
            onChange?()
            return
        }

        download.state = .downloading
        download.progress = 0
        download.errorMessage = ""
        download.statusLine = ""
        download.filePath = ""
        download.finishedAt = nil

        let process = Process()
        process.executableURL = tools.ytDlp
        process.arguments = download.options.arguments(
            saveFolder: saveFolder.path, tempFolder: temp.path, ffmpegDirectory: tools.directory.path,
            squareCover: download.squareArt
        ) + [download.urlString]
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = tools.directory.path + ":" + (environment["PATH"] ?? "/usr/bin:/bin")
        environment["PYTHONUNBUFFERED"] = "1"
        process.environment = environment

        let out = Pipe(), err = Pipe()
        process.standardOutput = out
        process.standardError = err
        process.standardInput = FileHandle.nullDevice

        let lines = LineBuffer()
        let errors = TextCollector()
        out.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            if data.isEmpty { handle.readabilityHandler = nil; return }
            let complete = lines.append(data)
            if complete.isEmpty { return }
            Task { @MainActor in self?.handle(complete, for: id) }
        }
        err.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty { handle.readabilityHandler = nil; return }
            errors.append(data)
        }
        process.terminationHandler = { [weak self] finished in
            let status = finished.terminationStatus
            Task { @MainActor in
                // Let the last output lines arrive before reading the result.
                try? await Task.sleep(for: .milliseconds(300))
                self?.finish(id, status: status)
            }
        }

        running[id] = Running(
            process: process, download: download, context: context, saveFolder: saveFolder,
            temp: temp, startedAt: .now, errors: errors
        )
        do {
            try process.run()
        } catch {
            out.fileHandleForReading.readabilityHandler = nil
            err.fileHandleForReading.readabilityHandler = nil
            running[id] = nil
            try? fm.removeItem(at: temp)
            fail(download, "Unable to start the Downloader. Reopen Grab to get it again.", context)
            onChange?()
        }
    }

    // MARK: Output

    private func handle(_ lines: [String], for id: UUID) {
        guard var run = running[id] else { return }
        let download = run.download
        for line in lines {
            switch OutputParser.parse(line) {
            case .progress(let fraction, let speed, let eta):
                // A video and its sound arrive as two streams. Never go backwards.
                if let fraction { download.progress = max(download.progress, fraction) }
                download.statusLine = StatusText.line(speed: speed, eta: eta)
            case .file(let path):
                run.file = path
            case .converting:
                download.state = .converting
                download.statusLine = ""
            case .other:
                break
            }
        }
        running[id] = run
    }

    // MARK: End

    private func finish(_ id: UUID, status: Int32) {
        guard let run = running.removeValue(forKey: id) else { return }
        let download = run.download
        try? FileManager.default.removeItem(at: run.temp)
        download.statusLine = ""

        if run.cancelled {
            download.state = .cancelled
            download.progress = 0
        } else if status == 0 {
            let path = run.file ?? newestFile(in: run.saveFolder, since: run.startedAt)
            download.filePath = path ?? ""
            let size = path.flatMap { try? FileManager.default.attributesOfItem(atPath: $0)[.size] as? Int64 }
            download.fileSize = size ?? 0
            download.progress = 1
            download.finishedAt = .now
            download.state = .done
        } else {
            download.errorMessage = FailureMessage.from(run.errors.value)
            download.state = .failed
            if updateGuard.shouldUpdateAndRetry(id: id, errorText: run.errors.value), let onSiteChange {
                try? run.context.save()
                onSiteChange(download)
                return
            }
        }
        try? run.context.save()
        onChange?()
    }

    private func fail(_ download: Download, _ message: String, _ context: ModelContext) {
        download.errorMessage = message
        download.state = .failed
        download.statusLine = ""
        try? context.save()
    }

    /// Used only when the downloader reports no file name.
    private func newestFile(in folder: URL, since date: Date) -> String? {
        let keys: [URLResourceKey] = [.contentModificationDateKey, .isRegularFileKey]
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles]
        )) ?? []
        return urls
            .compactMap { url -> (URL, Date)? in
                guard let values = try? url.resourceValues(forKeys: Set(keys)), values.isRegularFile == true,
                      let modified = values.contentModificationDate, modified >= date else { return nil }
                return (url, modified)
            }
            .max { $0.1 < $1.1 }?.0.path
    }

    // MARK: Pause

    /// Holds a running download (and the converter it started). False when nothing runs.
    func suspend(_ download: Download) -> Bool { signal(SIGSTOP, download) }

    func resume(_ download: Download) -> Bool { signal(SIGCONT, download) }

    private func signal(_ sig: Int32, _ download: Download) -> Bool {
        guard let run = running[download.uuid], run.process.isRunning else { return false }
        let pid = run.process.processIdentifier
        let children = Process()
        children.executableURL = URL(fileURLWithPath: "/usr/bin/pkill")
        children.arguments = [sig == SIGSTOP ? "-STOP" : "-CONT", "-P", String(pid)]
        try? children.run()
        children.waitUntilExit()
        kill(pid, sig)
        return true
    }

    // MARK: Cancel

    func cancel(_ download: Download) {
        let id = download.uuid
        guard running[id] != nil else {
            // Nothing is running: a row that only waits just becomes cancelled.
            if download.state.isActive { download.state = .cancelled; download.statusLine = ""; onChange?() }
            return
        }
        running[id]?.cancelled = true
        _ = signal(SIGCONT, download)
        let process = running[id]!.process
        let pid = process.processIdentifier
        // Stop the converter and anything else the downloader started.
        let children = Process()
        children.executableURL = URL(fileURLWithPath: "/usr/bin/pkill")
        children.arguments = ["-TERM", "-P", String(pid)]
        try? children.run()
        children.waitUntilExit()
        process.terminate()
        // A stubborn process gets a hard stop.
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(3))
            if let live = self?.running[id]?.process, live.isRunning { kill(live.processIdentifier, SIGKILL) }
        }
    }
}
