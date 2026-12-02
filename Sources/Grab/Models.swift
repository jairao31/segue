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

    init(url: URL, title: String, thumbnail: URL?, durationSeconds: Int?, options: DownloadOptions) {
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
        context.insert(download)
        try? context.save()
        selection = download.uuid
        engine.start(download, tools: tools, saveFolder: Preferences.saveFolder, context: context)
        composer.clear()
        return download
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
        engine.start(download, tools: tools, saveFolder: Preferences.saveFolder, context: context)
    }

    func cancel(_ download: Download) {
        engine.cancel(download)
    }
}

/// Where downloads go.
enum Preferences {
    /// GRAB_SAVE_DIR overrides it for tests. Otherwise ~/Downloads/Grab.
    static var saveFolder: URL {
        if let path = ProcessInfo.processInfo.environment["GRAB_SAVE_DIR"], !path.isEmpty {
            return URL(fileURLWithPath: path, isDirectory: true)
        }
        return URL.downloadsDirectory.appending(path: "Grab", directoryHint: .isDirectory)
    }
}
