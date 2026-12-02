import AppKit
import Foundation
import SwiftData
import GrabKit

/// One video or audio file Grab fetches from one link.
@Model
final class Download {
    /// A stable id for rows, links, and the agent CLI.
    var uuid: UUID = UUID()
    var urlString: String = ""
    var title: String = ""
    var thumbnailURLString: String = ""
    var durationSeconds: Int = 0
    var kindRaw: String = MediaKind.video.rawValue
    var videoQualityRaw: String = VideoQuality.p1080.rawValue
    var audioFormatRaw: String = AudioFormat.mp3High.rawValue
    var stateRaw: String = DownloadState.queued.rawValue
    var progress: Double = 0
    var errorMessage: String = ""
    var filePath: String = ""
    var fileSize: Int64 = 0
    var createdAt: Date = Date.now
    var finishedAt: Date?

    /// Speed and time left, shown while a download runs.
    var statusLine: String = ""

    /// Downloads from one playlist share a batch. Empty for a single download.
    var batchID: String = ""
    var batchTitle: String = ""
    /// Place in the playlist, so a batch lists its items in order.
    var batchPosition: Int = 0

    init(url: URL, title: String, thumbnail: URL?, durationSeconds: Int?, options: DownloadOptions,
         batchID: String = "", batchTitle: String = "", batchPosition: Int = 0) {
        self.batchID = batchID
        self.batchTitle = batchTitle
        self.batchPosition = batchPosition
        self.urlString = url.absoluteString
        self.title = title
        self.thumbnailURLString = thumbnail?.absoluteString ?? ""
        self.durationSeconds = durationSeconds ?? 0
        self.options = options
    }

    var state: DownloadState {
        get { DownloadState(rawValue: stateRaw) ?? .failed }
        set { stateRaw = newValue.rawValue }
    }

    var options: DownloadOptions {
        get {
            DownloadOptions(
                kind: MediaKind(rawValue: kindRaw) ?? .video,
                videoQuality: VideoQuality(rawValue: videoQualityRaw) ?? .p1080,
                audioFormat: AudioFormat(rawValue: audioFormatRaw) ?? .mp3High
            )
        }
        set {
            kindRaw = newValue.kind.rawValue
            videoQualityRaw = newValue.videoQuality.rawValue
            audioFormatRaw = newValue.audioFormat.rawValue
        }
    }

    var thumbnailURL: URL? { thumbnailURLString.isEmpty ? nil : URL(string: thumbnailURLString) }
    var fileURL: URL? { filePath.isEmpty ? nil : URL(fileURLWithPath: filePath) }
    var fileExists: Bool { fileURL.map { FileManager.default.fileExists(atPath: $0.path) } ?? false }
}

/// The sidebar pages. Snapshot mode walks through every case.
enum SidebarItem: String, CaseIterable, Identifiable {
    case home, history

    var id: String { rawValue }

    var title: String {
        switch self {
        case .home: "Home"
        case .history: "History"
        }
    }

    var symbol: String {
        switch self {
        case .home: "arrow.down.circle"
        case .history: "clock"
        }
    }
}

/// App-wide state that menus, toolbars, and views share.
@Observable
final class AppModel {
    let container: ModelContainer
    let tools: ToolsManager
    let engine = DownloadEngine()
    let composer = Composer()
    var sidebar: SidebarItem? = .home
    /// The selected row, by `Download.uuid`.
    var selection: UUID?
    /// Snapshot mode shows the setup page on request.
    var showSetupPreview = false
    /// While true, nothing new starts and running downloads are held.
    private(set) var queuePaused = false
    /// Rows finished before this moment belong to History, not to Home.
    let launchedAt = Date.now
    /// Settings reopens on the last tab. Test and snapshot runs leave it alone.
    var settingsTab: SettingsTab = SettingsTab(rawValue: UserDefaults.standard.string(forKey: "settings.tab") ?? "") ?? .general {
        didSet { if !Store.isOverridden { UserDefaults.standard.set(settingsTab.rawValue, forKey: "settings.tab") } }
    }

    init(container: ModelContainer, tools: ToolsManager = ToolsManager()) {
        self.container = container
        self.tools = tools
        composer.tools = tools
        engine.onChange = { [weak self] in self?.pump() }
        markInterrupted()
    }

    var context: ModelContext { container.mainContext }

    /// A download that was running when the app quit has no process any more.
    @discardableResult
    func markInterrupted() -> Int {
        let all = (try? context.fetch(FetchDescriptor<Download>())) ?? []
        var count = 0
        for download in all where download.state.isActive {
            download.state = .interrupted
            download.statusLine = ""
            count += 1
        }
        if count > 0 { try? context.save() }
        return count
    }

    /// Saves what the composer shows as a new download and starts it.
    @discardableResult
    func startDownloadFromComposer() -> Download? {
        guard case .loaded(let link, let preview) = composer.lookup else { return nil }
        let download = Download(
            url: link.url, title: preview.title, thumbnail: preview.thumbnail,
            durationSeconds: preview.durationSeconds, options: composer.options
        )
        download.state = .queued
        context.insert(download)
        try? context.save()
        selection = download.uuid
        composer.clear()
        pump()
        return download
    }

    /// Saves the chosen playlist items as one batch of queued downloads.
    @discardableResult
    func startBatchFromComposer() -> Int {
        guard case .playlist(_, let info) = composer.lookup else { return 0 }
        let chosen = composer.chosenEntries
        guard !chosen.isEmpty else { return 0 }
        let batch = UUID().uuidString
        for (index, entry) in chosen.enumerated() {
            let item = Download(
                url: entry.url, title: entry.title, thumbnail: entry.thumbnail,
                durationSeconds: entry.durationSeconds, options: composer.options,
                batchID: batch, batchTitle: info.title, batchPosition: index
            )
            item.state = .queued
            context.insert(item)
        }
        try? context.save()
        composer.clear()
        pump()
        return chosen.count
    }

    /// The Download command: one video, or the chosen items of a playlist.
    func startFromComposer() {
        if case .playlist = composer.lookup { startBatchFromComposer() } else { startDownloadFromComposer() }
    }

    // MARK: Queue

    /// Starts as many waiting downloads as the limit allows.
    func pump() {
        let all = (try? context.fetch(FetchDescriptor<Download>(sortBy: [SortDescriptor(\.createdAt), SortDescriptor(\.batchPosition)]))) ?? []
        let states = all.map { (id: $0.uuid, state: $0.state) }
        let planner = QueuePlanner(limit: Preferences.concurrentDownloads)
        let ids = Set(planner.next(states: states, paused: queuePaused))
        for download in all where ids.contains(download.uuid) {
            engine.start(download, tools: tools, saveFolder: Preferences.saveFolder, context: context)
        }
    }

    func pauseQueue() {
        guard !queuePaused else { return }
        queuePaused = true
        let all = (try? context.fetch(FetchDescriptor<Download>())) ?? []
        for download in all {
            if download.state.isRunning, engine.suspend(download) {
                download.state = .paused
            } else if download.state == .queued {
                download.state = .paused
            }
        }
        try? context.save()
    }

    func resumeQueue() {
        guard queuePaused else { return }
        queuePaused = false
        let all = (try? context.fetch(FetchDescriptor<Download>())) ?? []
        for download in all where download.state == .paused {
            download.state = engine.resume(download) ? .downloading : .queued
        }
        try? context.save()
        pump()
    }

    /// Puts every failed item of a batch back in the queue.
    func retryFailed(batch: String) {
        let all = (try? context.fetch(FetchDescriptor<Download>())) ?? []
        let ids = all.filter { $0.batchID == batch }.map { (id: $0.uuid, state: $0.state) }
        let failed = Set(RetryPlanner.failed(in: ids))
        for download in all where failed.contains(download.uuid) {
            download.state = .queued
            download.progress = 0
            download.errorMessage = ""
        }
        try? context.save()
        pump()
    }

    /// Puts the clipboard's link in the field and looks it up.
    func pasteLink() {
        sidebar = .home
        guard let text = NSPasteboard.general.string(forType: .string) else { return }
        composer.text = text
        composer.lookUpNow()
    }

    var selectedDownload: Download? {
        guard let id = selection else { return nil }
        var descriptor = FetchDescriptor<Download>(predicate: #Predicate { $0.uuid == id })
        descriptor.fetchLimit = 1
        return try? context.fetch(descriptor).first
    }

    func revealSelected() {
        guard let url = selectedDownload?.fileURL, FileManager.default.fileExists(atPath: url.path) else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func retry(_ download: Download) {
        download.state = .queued
        download.progress = 0
        download.errorMessage = ""
        try? context.save()
        pump()
    }

    func cancel(_ download: Download) {
        engine.cancel(download)
    }
}

/// Where downloads go, and how many run together.
enum Preferences {
    static let concurrentRange = 1...4
    /// The self-test sets this to check the limit.
    static var testLimit: Int?

    /// How many downloads run at once. 2 unless changed in Settings. Tests leave the saved value alone.
    static var concurrentDownloads: Int {
        get {
            if let testLimit { return testLimit }
            let saved = Store.isOverridden ? 0 : UserDefaults.standard.integer(forKey: "downloads.concurrent")
            let value = saved == 0 ? 2 : saved
            return min(max(value, concurrentRange.lowerBound), concurrentRange.upperBound)
        }
        set { if !Store.isOverridden { UserDefaults.standard.set(newValue, forKey: "downloads.concurrent") } }
    }

    /// GRAB_SAVE_DIR overrides it for tests. Otherwise ~/Downloads/Grab.
    static var saveFolder: URL {
        if let path = ProcessInfo.processInfo.environment["GRAB_SAVE_DIR"], !path.isEmpty {
            return URL(fileURLWithPath: path, isDirectory: true)
        }
        return URL.downloadsDirectory.appending(path: "Grab", directoryHint: .isDirectory)
    }
}
