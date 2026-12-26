import AppKit
import SwiftData
import SwiftUI
import SegueKit

/// Says for a moment where new downloads go, so the folder can still be changed.
struct SaveNotice: Equatable, Identifiable {
    let id = UUID()
    let downloads: [UUID]
    let title: String
    var folder: URL
    /// The songs went to another folder after Download was clicked.
    var moved = false
}

/// Where downloads go, and moving them somewhere else.
extension AppModel {
    /// The folders to offer: the ones used last, then the ones in the main music folder.
    var recentFolders: [URL] {
        FolderList.adding(saveFolder.path, to: Preferences.recentFolders)
            .filter { $0 == FolderList.clean(saveFolder.path) || FileManager.default.fileExists(atPath: $0) }
            .map { URL(fileURLWithPath: $0, isDirectory: true) }
    }

    /// The main music folder and the folders in it that are not in the recent ones.
    var musicFolders: (name: String, folders: [URL])? {
        guard let root = watched?.root else { return nil }
        let main = URL(fileURLWithPath: root, isDirectory: true), recent = Set(recentFolders.map { FolderList.clean($0.path) })
        let inside = ((try? FileManager.default.contentsOfDirectory(at: main, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles, .skipsPackageDescendants])) ?? [])
            .filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        let folders = ([main] + inside).filter { !recent.contains(FolderList.clean($0.path)) }
        return folders.isEmpty ? nil : (main.lastPathComponent, folders)
    }

    func pickFolder(message: String) -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = "Choose"
        panel.message = message
        panel.directoryURL = saveFolder
        return panel.runModal() == .OK ? panel.url : nil
    }

    /// Asks for a folder and uses it for new downloads.
    func chooseSaveFolder() {
        if let url = pickFolder(message: "Choose where Segue saves downloads") { useFolder(url) }
    }

    /// Asks for a folder and moves the selected download there.
    func moveSelectedDownload() {
        guard let item = selectedDownload, let url = pickFolder(message: "Choose a folder for “\(item.title)”") else { return }
        Task { await move([item.uuid], to: url) }
    }

    // MARK: The message after Download

    func announce(_ made: [Download]) {
        guard let first = made.first else { return }
        let title = made.count == 1 ? "“\(first.title)”" : "\(made.count) songs"
        show(SaveNotice(downloads: made.map(\.uuid), title: title, folder: saveFolder))
    }

    private func show(_ notice: SaveNotice) {
        saveNotice = notice
        holdNotice(false)
    }

    /// The message stays while the pointer is on it, and goes some seconds later.
    func holdNotice(_ hold: Bool) {
        saveNoticeTask?.cancel()
        guard !hold, let id = saveNotice?.id else { return }
        saveNoticeTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(8))
            guard !Task.isCancelled, self?.saveNotice?.id == id else { return }
            self?.saveNotice = nil
        }
    }

    /// Change Folder in the message: these songs go there, and so do the next ones.
    func changeFolder(of notice: SaveNotice, to folder: URL) async {
        useFolder(folder)
        guard await move(notice.downloads, to: folder) else { return }
        show(SaveNotice(downloads: notice.downloads, title: notice.title, folder: folder, moved: true))
    }

    // MARK: Moving

    /// Sends downloads to another folder. Finished files move there, and their tracks keep their notes, cues and playlists.
    @discardableResult
    func move(_ ids: [UUID], to folder: URL) async -> Bool {
        let wanted = Set(ids)
        let items = ((try? context.fetch(FetchDescriptor<Download>())) ?? []).filter { wanted.contains($0.uuid) }
        do { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) } catch {
            problem = "Segue can't use “\(folder.lastPathComponent)”. Choose another folder."
            return false
        }
        // First, so one that finishes during the moves below goes to the new folder.
        for item in items {
            item.folderPath = folder.path
            // Replace was the answer for the other folder.
            item.replacesExisting = false
        }
        Preferences.recentFolders = FolderList.adding(folder.path, to: Preferences.recentFolders)
        var left = 0
        for item in items where item.state == .done && item.fileExists {
            let from = URL(fileURLWithPath: item.filePath)
            guard FolderList.clean(from.deletingLastPathComponent().path) != FolderList.clean(folder.path) else { continue }
            guard let to = await Task.detached(operation: { Self.moveFile(from, into: folder) }).value else { left += 1; continue }
            item.filePath = to.path
            let old = Self.resolved(from.path)
            if let track = tracks.first(where: { $0.path == from.path || Self.resolved($0.path) == old }) {
                track.path = to.path
                analyseAgainWhenFree(track)
            }
        }
        try? context.save()
        if left > 0 { problem = "Unable to move \(left == 1 ? "the file" : "\(left) files") to “\(folder.lastPathComponent)”. Check that you can write to that folder." }
        return left == 0
    }

    nonisolated private static func moveFile(_ from: URL, into folder: URL) -> URL? {
        let fm = FileManager.default
        let name = DuplicateFinder.uniqueName(from.lastPathComponent) { fm.fileExists(atPath: folder.appending(path: $0).path) }
        let to = folder.appending(path: name)
        do { try fm.moveItem(at: from, to: to); return to } catch { return nil }
    }

    /// An analysis that was running drops its answer when the file moves.
    private func analyseAgainWhenFree(_ track: Track) {
        let id = track.uuid
        guard track.analysisState == 0 || analysingIDs.contains(id) else { return }
        Task { [weak self] in
            while self?.analysingIDs.contains(id) == true { try? await Task.sleep(for: .milliseconds(300)) }
            self?.analysePending()
        }
    }
}

/// The folders to choose from, for menus.
struct FolderChoices: View {
    @Environment(AppModel.self) private var model
    let current: URL?
    let message: String
    let pick: (URL) -> Void

    var body: some View {
        let recent = model.recentFolders, music = model.musicFolders
        let all = (recent + (music?.folders ?? [])).map(\.path)
        Section("Recent") { ForEach(recent, id: \.path) { row($0, all) } }
        if let music {
            Section("In “\(music.name)”") { ForEach(music.folders, id: \.path) { row($0, all) } }
        }
        Divider()
        Button("Choose Other Folder…") { if let url = model.pickFolder(message: message) { pick(url) } }
    }

    private func row(_ folder: URL, _ all: [String]) -> some View {
        Toggle(FolderList.title(of: folder.path, among: all), isOn: Binding(
            get: { current.map { FolderList.clean($0.path) == FolderList.clean(folder.path) } ?? false },
            set: { _ in pick(folder) }
        )).toggleStyle(.automatic)
    }
}

/// "Save to [House]": the folder for new downloads.
struct SaveFolderMenu: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: Space.sm) {
            Text("Save to").foregroundStyle(.secondary)
            Menu {
                FolderChoices(current: model.saveFolder, message: "Choose where Segue saves downloads") { model.useFolder($0) }
            } label: {
                MenuName(model.saveFolder.shortName, symbol: "folder")
            }
            .menuIndicator(.hidden)
            .accessibilityLabel("Save to \(model.saveFolder.lastPathComponent)")
        }
        .fixedSize()
        .help("Every new download goes to \(model.saveFolder.path(percentEncoded: false)) until you choose another folder (⌃⌘O)")
    }
}

/// "Move To" in a download's menu.
struct MoveToMenu: View {
    @Environment(AppModel.self) private var model
    let downloads: [Download]

    var body: some View {
        Menu("Move To") {
            FolderChoices(current: downloads.first?.folder, message: "Choose a folder for \(downloads.count == 1 ? "this song" : "these songs")") { folder in
                let ids = downloads.map(\.uuid)
                Task { await model.move(ids, to: folder) }
            }
        }
    }
}

/// The message at the bottom after Download: where the song goes, with a way to change it.
struct SaveNoticeBar: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let notice = model.saveNotice {
            HStack(spacing: Space.md) {
                Image(systemName: notice.moved ? "checkmark.circle.fill" : "folder.fill").foregroundStyle(.tint).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: Space.xs) {
                        Text("\(notice.moved ? "Moved" : "Saving") \(notice.title)").lineLimit(1).truncationMode(.middle)
                        Text("to \(notice.folder.shortName)").fontWeight(.semibold).fixedSize()
                    }
                    if notice.moved { Text("New downloads go there too").font(.callout).foregroundStyle(.secondary) }
                }
                .help(notice.folder.path(percentEncoded: false))
                Menu("Change Folder") {
                    FolderChoices(current: notice.folder, message: "Choose a folder for \(notice.title) and the next downloads") { folder in
                        Task { await model.changeFolder(of: notice, to: folder) }
                    }
                }
                .fixedSize()
                .help("Move this somewhere else. The next downloads go there too")
                Button("Close", systemImage: "xmark") { model.saveNotice = nil }.labelStyle(.iconOnly).buttonStyle(.plain).help("Close this message")
            }
            .padding(.horizontal, Space.lg).padding(.vertical, Space.md)
            .floatingGlass()
            .frame(maxWidth: 640)
            .padding(.horizontal, Space.lg).padding(.bottom, Space.sm)
            .onHover { model.holdNotice($0) }
            .accessibilityElement(children: .contain)
            .onAppear { AccessibilityNotification.Announcement("Saving \(notice.title) to \(notice.folder.lastPathComponent)").post() }
        }
    }
}

extension URL {
    /// A folder's name, short enough for a button.
    var shortName: String {
        let name = lastPathComponent
        return name.count > 24 ? "\(name.prefix(12))…\(name.suffix(10))" : name
    }
}
