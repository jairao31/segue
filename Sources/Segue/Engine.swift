import Foundation
import SwiftData
import SegueKit

/// Runs the downloader for each download and turns its output into progress.
@Observable
final class DownloadEngine {
    private struct Running {
        let process: Process
        let download: Download
        let context: ModelContext
        let tools: ToolsManager
        let saveFolder: URL
        let rateLimit: String?
        let temp: URL
        /// The file is made here first, then moved into the Save folder.
        let stage: URL
        let startedAt: Date
        let errors: TextCollector
        var file: String?
        var cancelled = false
        var drains = 0
        var exitStatus: Int32?
    }

    private var running: [UUID: Running] = [:]
    /// Called when a download ends, so the queue can start the next one.
    var onChange: (() -> Void)?
    /// Called before a finished file goes to its folder, which may have another name by now.
    var beforePlacing: (() -> Void)?
    /// Called when a download ends with a file.
    var onFinished: ((Download) -> Void)?
    /// Called once per download when a failure looks like a site change. The handler updates and requeues.
    var onSiteChange: ((Download) -> Void)?
    private var updateGuard = AutoUpdateGuard()
    /// How often YouTube refused each download so far.
    private var refusals: [UUID: Int] = [:]

    func isRunning(_ download: Download) -> Bool { running[download.uuid] != nil }

    // MARK: Start

    var runningCount: Int { running.count }

    /// `rateLimit` is the `--limit-rate` value for this download, or nil for no cap.
    func start(_ download: Download, tools: ToolsManager, saveFolder: URL, rateLimit: String? = nil, context: ModelContext) {
        let id = download.uuid
        guard running[id] == nil else { return }

        let fm = FileManager.default
        let temp = saveFolder.appending(path: ".segue-\(id.uuidString)", directoryHint: .isDirectory)
        let stage = temp.appending(path: "file", directoryHint: .isDirectory)
        let partial = temp.appending(path: "partial", directoryHint: .isDirectory)
        do {
            try fm.createDirectory(at: stage, withIntermediateDirectories: true)
            try fm.createDirectory(at: partial, withIntermediateDirectories: true)
        } catch {
            fail(download, "Segue can't write to the Save folder.", context)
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
            saveFolder: stage.path, tempFolder: partial.path, ffmpegDirectory: tools.directory.path,
            squareCover: download.squareArt, rateLimit: rateLimit,
            prefersParts: Refusal.usesParts(attempt: refusals[id] ?? 0)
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
            if data.isEmpty {
                handle.readabilityHandler = nil
                let last = lines.flush()
                DispatchQueue.main.async { [weak self] in
                    if let last { self?.handle([last], for: id) }
                    self?.ended(id)
                }
                return
            }
            let complete = lines.append(data)
            if complete.isEmpty { return }
            DispatchQueue.main.async { [weak self] in self?.handle(complete, for: id) }
        }
        err.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
                DispatchQueue.main.async { [weak self] in self?.ended(id) }
                return
            }
            errors.append(data)
        }
        process.terminationHandler = { [weak self] finished in
            let status = finished.terminationStatus
            DispatchQueue.main.async { [weak self] in self?.ended(id, status: status) }
        }

        running[id] = Running(
            process: process, download: download, context: context, tools: tools, saveFolder: saveFolder, rateLimit: rateLimit,
            temp: temp, stage: stage, startedAt: .now, errors: errors
        )
        do {
            try process.run()
        } catch {
            out.fileHandleForReading.readabilityHandler = nil
            err.fileHandleForReading.readabilityHandler = nil
            running[id] = nil
            try? fm.removeItem(at: temp)
            fail(download, "Unable to start the Downloader. Reopen Segue to get it again.", context)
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

    /// Only finalise once the process and both output pipes have finished.
    private func ended(_ id: UUID, status: Int32? = nil) {
        guard var run = running[id] else { return }
        if let status { run.exitStatus = status } else { run.drains += 1 }
        running[id] = run
        if let code = run.exitStatus, run.drains == 2 { finish(id, status: code) }
    }

    private func finish(_ id: UUID, status: Int32) {
        guard let run = running.removeValue(forKey: id) else { return }
        let download = run.download
        // Before anything else: another try uses the same place.
        defer { if running[id] == nil { try? FileManager.default.removeItem(at: run.temp) } }
        download.statusLine = ""
        // The Save folder got another name while this ran. The Downloader works with the old name, so it can fail
        // or make that folder again. Then the song starts once more, in the right place.
        beforePlacing?()
        let newTemp = download.folder.appending(path: run.temp.lastPathComponent, directoryHint: .isDirectory)
        let moved = newTemp.path != run.temp.path && FileManager.default.fileExists(atPath: newTemp.path) ? newTemp : nil
        defer { if let moved, running[id] == nil { try? FileManager.default.removeItem(at: moved) } }
        if let moved {
            try? FileManager.default.removeItem(at: run.temp)
            // Only empty folders go.
            if rmdir(run.saveFolder.path) == 0 { rmdir(run.saveFolder.deletingLastPathComponent().path) }
            if !run.cancelled, status != 0 || newestFile(in: moved.appending(path: "file", directoryHint: .isDirectory), since: run.startedAt) == nil {
                try? FileManager.default.removeItem(at: moved)
                start(download, tools: run.tools, saveFolder: download.folder, rateLimit: run.rateLimit, context: run.context)
                return
            }
        }
        if !run.cancelled, status != 0, Refusal.isRefused(run.errors.value), refusals[id, default: 0] < Refusal.retries {
            refusals[id, default: 0] += 1
            try? FileManager.default.removeItem(at: run.temp)
            start(download, tools: run.tools, saveFolder: run.saveFolder, rateLimit: run.rateLimit, context: run.context)
            return
        }
        refusals[id] = nil

        if run.cancelled {
            download.state = .cancelled
            download.progress = 0
        } else if status == 0 {
            let staged = moved.map { newestFile(in: $0.appending(path: "file", directoryHint: .isDirectory), since: run.startedAt) }
                ?? run.file ?? newestFile(in: run.stage, since: run.startedAt)
            if let staged, let placed = place(staged, into: download.folder, replace: download.replacesExisting) {
                download.filePath = placed
                download.fileSize = (try? FileManager.default.attributesOfItem(atPath: placed)[.size] as? Int64) ?? 0
                download.progress = 1
                download.finishedAt = .now
                download.state = .done
                try? run.context.save()
                onFinished?(download)
            } else if staged != nil {
                fail(download, "Segue can't write to the Save folder.", run.context)
                onChange?()
                return
            } else {
                fail(download, "No output file was produced. Retry the download.", run.context)
            }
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

    /// Moves a finished file into the Save folder. A file with the same name is replaced (the old one goes
    /// to the Trash) when `replace` is true, and otherwise the new one gets a free name like "Song 2.mp3".
    private func place(_ staged: String, into folder: URL, replace: Bool) -> String? {
        let fm = FileManager.default
        let name = (staged as NSString).lastPathComponent
        var destination = folder.appending(path: name)
        // The folder may have changed since the download started.
        try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
        if fm.fileExists(atPath: destination.path) {
            if replace {
                do { try fm.trashItem(at: destination, resultingItemURL: nil) } catch { return nil }
            } else {
                let free = DuplicateFinder.uniqueName(name) { fm.fileExists(atPath: folder.appending(path: $0).path) }
                destination = folder.appending(path: free)
            }
        }
        do {
            try fm.moveItem(atPath: staged, toPath: destination.path)
            return destination.path
        } catch {
            return nil
        }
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
