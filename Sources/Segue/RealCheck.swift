import AppKit
import Foundation
import SegueKit
import SwiftData

/// A hand check with the real tools and the real network. Not part of the self-test.
///   APP_STORE=/tmp/Segue-real.store SEGUE_TOOLS_DIR=/tmp/Segue-real-tools SEGUE_SAVE_DIR=/tmp/Segue-real-save \
///   ~/Applications/Segue.app/Contents/MacOS/Segue --realcheck <link>
/// It fetches the tools, looks the link up, and downloads it once as audio and once as 480p video.
/// Use a link you are allowed to download.
@MainActor
enum RealCheck {
    static var requested: Bool { CommandLine.arguments.contains("--realcheck") }

    static func runIfRequested(model: AppModel) {
        if let index = CommandLine.arguments.firstIndex(of: "--analyse"), Store.isOverridden, !StubTools.requested {
            // Hand check: analyse the given files (read-only) and print tempo and key next to any tags.
            setvbuf(stdout, nil, _IOLBF, 0)
            let files = Array(CommandLine.arguments[(index + 1)...])
            Task {
                let ffmpeg = model.tools.directory.appending(path: "ffmpeg")
                for path in files {
                    let tags = await model.readTags(of: [path]).first
                    let duration = tags?.durationSeconds ?? 0
                    let r = await AppModel.decodeAndAnalyse(path: path, duration: duration, ffmpeg: ffmpeg, toolsPath: model.tools.directory.path)
                    let name = URL(fileURLWithPath: path).lastPathComponent
                    print("ANALYSE \(name) | found \(r?.bpm.map { String(format: "%.1f", $0) } ?? "-") \(r?.key?.code ?? "-") conf \(String(format: "%.2f", r?.keyConfidence ?? 0)) | tags \(tags?.bpm.map { String($0) } ?? "-") \(tags?.key?.code ?? "-")")
                }
                SelfTest.finish(code: 0)
            }
            return
        }
        guard requested else { return }
        setvbuf(stdout, nil, _IOLBF, 0)
        guard Store.isOverridden, !StubTools.requested,
              let index = CommandLine.arguments.firstIndex(of: "--realcheck"),
              CommandLine.arguments.indices.contains(index + 1) else {
            print("REALCHECK refused: set APP_STORE to a file in /tmp, leave SEGUE_STUB_TOOLS unset, and pass a link")
            SelfTest.finish(code: 1)
            return
        }
        let link = CommandLine.arguments[index + 1]
        Task {
            await run(model, link: link)
            SelfTest.finish(code: 0)
        }
    }

    private static func run(_ model: AppModel, link: String) async {
        print("REALCHECK tools folder: \(model.tools.directory.path)")
        print("REALCHECK tools state: \(model.tools.state)")
        guard model.tools.isReady else { print("REALCHECK stop: the tools are not ready"); return }
        for name in ["yt-dlp", "ffmpeg", "ffprobe"] {
            let version = await ProcessRunner.run(
                model.tools.directory.appending(path: name),
                arguments: [name == "yt-dlp" ? "--version" : "-version"],
                toolsPath: model.tools.directory.path, timeout: 30
            )
            let first = String(decoding: version.stdout, as: UTF8.self).split(separator: "\n").first ?? ""
            print("REALCHECK \(name): exit \(version.status) \(first) \(version.stderr.prefix(200))")
        }

        let composer = model.composer
        if let browser = ProcessInfo.processInfo.environment["REALCHECK_BROWSER"],
           let session = YouTubeSession(rawValue: browser) { composer.youtubeSession = session }
        composer.text = link
        composer.lookUpNow()
        _ = await wait(120) {
            switch composer.lookup {
            case .loading, .loadingPlaylist, .idle: false
            default: true
            }
        }
        if case .failed(let message) = composer.lookup { print("REALCHECK failed: \(message)"); return }
        print("REALCHECK ready: \(composer.canDownload)")

        if case .playlist(_, let info) = composer.lookup {
            await runPlaylist(model, info: info)
            return
        }
        let all = [DownloadOptions(kind: .audio, audioFormat: .mp3High), DownloadOptions(kind: .video, videoQuality: .p480)]
        let only = ProcessInfo.processInfo.environment["REALCHECK_ONLY"]
        for options in all where only == nil || only == options.kind.rawValue {
            guard composer.canDownload || { composer.text = link; composer.lookUpNow(); return true }() else { continue }
            _ = await wait(60) { composer.canDownload }
            composer.options = options
            guard let download = model.startDownloadFromComposer() else { print("REALCHECK no download started"); continue }
            print("REALCHECK start \(options.kind.rawValue)")
            var lastPrinted = -1
            _ = await wait(900) {
                let percent = Int(download.progress * 100)
                if percent / 10 != lastPrinted / 10 || !download.state.isActive {
                    lastPrinted = percent
                    print("REALCHECK \(download.state.rawValue) \(percent)% \(download.statusLine)")
                }
                return !download.state.isActive
            }
            print("REALCHECK result \(options.kind.rawValue): \(download.state.rawValue) file=\(download.filePath) size=\(download.fileSize) error=\(download.errorMessage)")
            composer.text = ""
        }
        let left = ((try? FileManager.default.contentsOfDirectory(atPath: Preferences.saveFolder.path)) ?? [])
        print("REALCHECK save folder: \(left)")
    }

    /// A playlist link: reports the items, then downloads the first two as MP3 128 kbps.
    private static func runPlaylist(_ model: AppModel, info: PlaylistInfo) async {
        let composer = model.composer
        print("REALCHECK playlist \(info.title): \(info.entries.count) items, \(info.availableEntries.count) available")
        composer.options = DownloadOptions(kind: .audio, audioFormat: .mp3Low)
        composer.selection.selectNone()
        for entry in info.availableEntries.prefix(2) { composer.selection.toggle(entry.id) }
        let count = model.startBatchFromComposer()
        print("REALCHECK queued \(count) items")
        let context = model.context
        func items() -> [Download] { ((try? context.fetch(FetchDescriptor<Download>())) ?? []).filter { !$0.batchID.isEmpty } }
        _ = await wait(900) { items().allSatisfy { !$0.state.isActive } && !items().isEmpty }
        for item in items() {
            print("REALCHECK item \(item.state.rawValue): \(item.title) file=\(item.filePath) size=\(item.fileSize) error=\(item.errorMessage)")
        }
        let left = ((try? FileManager.default.contentsOfDirectory(atPath: Preferences.saveFolder.path)) ?? [])
        print("REALCHECK save folder: \(left)")
    }

    private static func wait(_ seconds: Double, _ condition: () -> Bool) async -> Bool {
        let end = Date.now.addingTimeInterval(seconds)
        while Date.now < end {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(500))
        }
        return condition()
    }
}
