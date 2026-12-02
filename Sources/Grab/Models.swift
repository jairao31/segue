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

    /// From YouTube Music: the picture is album art and shows square.
    var squareArt: Bool = false

    /// Downloads from one playlist share a batch. Empty for a single download.
    var batchID: String = ""
    var batchTitle: String = ""
    /// Place in the playlist, so a batch lists its items in order.
    var batchPosition: Int = 0
    /// A folder inside the Save folder, named after the playlist. Empty for none.
    var subfolder: String = ""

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
    /// Where downloads go now. Changing it here also saves the choice.
    private(set) var saveFolder = Preferences.saveFolder

    /// Asks for a folder and uses it for new downloads.
    func chooseSaveFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = "Choose"
        panel.message = "Choose where Grab saves downloads"
        panel.directoryURL = saveFolder
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Preferences.chooseSaveFolder(url)
        saveFolder = url
    }

    /// While true, nothing new starts and running downloads are held.
    private(set) var queuePaused = false
    /// Downloads finished after this moment count toward the Dock bar of the current run.
    private var dockRunStart = Date.now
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
        engine.onSiteChange = { [weak self] download in self?.updateAndRetry(download) }
        markInterrupted()
        Task { @MainActor [weak self] in
            while true {
                try? await Task.sleep(for: .milliseconds(500))
                self?.refreshDock()
            }
        }
    }

    /// Overall progress for the Dock icon: finished items count as done.
    func refreshDock() {
        let all = (try? context.fetch(FetchDescriptor<Download>())) ?? []
        let run = all.filter { $0.state.isActive || ($0.finishedAt ?? .distantPast) >= dockRunStart }
        let active = run.filter { $0.state.isActive }
        guard !active.isEmpty else {
            let finished = run.filter { $0.state == .done }.count
            DockProgress.shared.update(fraction: nil, finished: finished)
            dockRunStart = .now
            return
        }
        let summary = BatchSummary(items: run.map { (state: $0.state, progress: $0.progress) })
        DockProgress.shared.update(fraction: summary.fraction, finished: run.filter { $0.state == .done }.count)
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
        download.squareArt = composer.isMusic
        context.insert(download)
        try? context.save()
        selection = download.uuid
        composer.clear()
        pump()
        return download
    }

    /// Saves playlist items as one batch of queued downloads: the ticked ones, or every item when `all` is true.
    @discardableResult
    func startBatchFromComposer(all: Bool = false) -> Int {
        guard case .playlist(_, let info) = composer.lookup else { return 0 }
        let chosen = all ? info.availableEntries : composer.chosenEntries
        guard !chosen.isEmpty else { return 0 }
        let batch = UUID().uuidString
        for (index, entry) in chosen.enumerated() {
            let item = Download(
                url: entry.url, title: entry.title, thumbnail: entry.thumbnail,
                durationSeconds: entry.durationSeconds, options: composer.options,
                batchID: batch, batchTitle: info.title, batchPosition: index
            )
            item.state = .queued
            item.squareArt = composer.isMusic
            item.subfolder = Preferences.folderPerPlaylist ? FolderName.sanitize(info.title) : ""
            context.insert(item)
        }
        try? context.save()
        composer.clear()
        pump()
        return chosen.count
    }

    /// The Download command: one video, or the chosen items of a playlist.
    func startFromComposer() {
        if case .playlist = composer.lookup {
            // Nothing ticked yet: open the list so the person can choose.
            if composer.selection.count == 0 { composer.showsItems = true } else { startBatchFromComposer() }
        } else { startDownloadFromComposer() }
    }

    // MARK: Queue

    /// Starts as many waiting downloads as the limit allows.
    func pump() {
        guard !tools.isUpdating else { return }
        let all = (try? context.fetch(FetchDescriptor<Download>(sortBy: [SortDescriptor(\.createdAt), SortDescriptor(\.batchPosition)]))) ?? []
        let states = all.map { (id: $0.uuid, state: $0.state) }
        let planner = QueuePlanner(limit: Preferences.concurrentDownloads)
        let ids = Set(planner.next(states: states, paused: queuePaused))
        for download in all where ids.contains(download.uuid) {
            let base = Preferences.saveFolder
            let folder = download.subfolder.isEmpty ? base : base.appending(path: download.subfolder, directoryHint: .isDirectory)
            engine.start(download, tools: tools, saveFolder: folder, context: context)
        }
    }

    /// A site changed under the Downloader: update it once and try the download again.
    func updateAndRetry(_ download: Download) {
        guard Preferences.autoUpdate else { return }
        download.state = .queued
        download.errorMessage = ""
        Task {
            if await tools.updateDownloader() {
                pump()
            } else {
                download.state = .failed
                download.errorMessage = FailureMessage.generic
                try? context.save()
                pump()
            }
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

    /// Puts a link in the field and looks it up. Used by drop, the Dock icon, and the grab:// scheme.
    func addLink(_ text: String) {
        sidebar = .home
        composer.text = text
        composer.lookUpNow()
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

    /// Removes an entry from History. The file stays unless `trashFile` is true, and then it goes to the Trash.
    /// A download that is still active is left alone: cancel it first.
    func remove(_ download: Download, trashFile: Bool) {
        guard !download.state.isActive else { return }
        if trashFile, let url = download.fileURL, FileManager.default.fileExists(atPath: url.path) {
            try? FileManager.default.trashItem(at: url, resultingItemURL: nil)
        }
        if selection == download.uuid { selection = nil }
        context.delete(download)
        try? context.save()
    }

    /// Adds a new queued download for the same link and choices.
    @discardableResult
    func downloadAgain(_ download: Download) -> Download? {
        guard let url = URL(string: download.urlString) else { return nil }
        let again = Download(url: url, title: download.title, thumbnail: download.thumbnailURL,
                             durationSeconds: download.durationSeconds, options: download.options)
        again.state = .queued
        again.squareArt = download.squareArt
        context.insert(again)
        try? context.save()
        selection = again.uuid
        pump()
        return again
    }

    func cancel(_ download: Download) {
        engine.cancel(download)
    }
}

/// Where downloads go, and how many run together.
enum Preferences {
    static let concurrentRange = 1...4

    /// Put a playlist's downloads in a folder named after it. On unless switched off.
    static var folderPerPlaylist: Bool {
        get { Store.isOverridden ? testFolderPerPlaylist : (UserDefaults.standard.object(forKey: "playlist.folder") as? Bool ?? true) }
        set { if Store.isOverridden { testFolderPerPlaylist = newValue } else { UserDefaults.standard.set(newValue, forKey: "playlist.folder") } }
    }
    static var testFolderPerPlaylist = true

    /// Keep the Downloader up to date by itself. On unless switched off.
    static var autoUpdate: Bool {
        get { Store.isOverridden ? testAutoUpdate : (UserDefaults.standard.object(forKey: "tools.autoUpdate") as? Bool ?? true) }
        set { if Store.isOverridden { testAutoUpdate = newValue } else { UserDefaults.standard.set(newValue, forKey: "tools.autoUpdate") } }
    }
    static var testAutoUpdate = true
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

    /// A folder the person chose. Tests keep it in memory only.
    static var chosenFolder: URL? = Store.isOverridden ? nil
        : UserDefaults.standard.string(forKey: "saveFolder").map { URL(fileURLWithPath: $0, isDirectory: true) }

    static func chooseSaveFolder(_ url: URL?) {
        chosenFolder = url
        if !Store.isOverridden { UserDefaults.standard.set(url?.path, forKey: "saveFolder") }
    }

    /// The chosen folder, else GRAB_SAVE_DIR (tests), else ~/Downloads/Grab.
    static var saveFolder: URL {
        if let chosenFolder { return chosenFolder }
        if let path = ProcessInfo.processInfo.environment["GRAB_SAVE_DIR"], !path.isEmpty {
            return URL(fileURLWithPath: path, isDirectory: true)
        }
        return URL.downloadsDirectory.appending(path: "Grab", directoryHint: .isDirectory)
    }
}
