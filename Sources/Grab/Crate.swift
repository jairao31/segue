import AppKit
import Foundation
import SwiftData
import GrabKit

/// The Crate: adding tracks, and what the Mix Finder needs from them.
extension AppModel {
    var tracks: [Track] {
        (try? context.fetch(FetchDescriptor<Track>(sortBy: [SortDescriptor(\.title)]))) ?? []
    }

    var selectedTrack: Track? {
        guard let id = crateSelection else { return nil }
        var descriptor = FetchDescriptor<Track>(predicate: #Predicate { $0.uuid == id })
        descriptor.fetchLimit = 1
        return try? context.fetch(descriptor).first
    }

    func track(_ id: UUID) -> Track? {
        var descriptor = FetchDescriptor<Track>(predicate: #Predicate { $0.uuid == id })
        descriptor.fetchLimit = 1
        return try? context.fetch(descriptor).first
    }

    // MARK: Adding

    /// Adds tracks that are not in the Crate yet (matched by file path). A track that is already there
    /// gets the key, tempo, or genre it was missing. Returns how many were new.
    @discardableResult
    func addTracks(_ infos: [TrackInfo]) -> Int {
        // The same file can be spelled two ways (/tmp and /private/tmp), so match on the resolved path.
        func resolved(_ path: String) -> String { URL(fileURLWithPath: path).resolvingSymlinksInPath().path }
        var byPath: [String: Track] = [:]
        for track in tracks { byPath[resolved(track.path)] = track }
        var added = 0
        for info in infos {
            if let existing = byPath[resolved(info.path)] {
                if existing.keyCode.isEmpty, let key = info.key { existing.keyCode = key.code }
                if existing.bpm == 0, let bpm = info.bpm { existing.bpm = bpm }
                if existing.genre.isEmpty { existing.genre = info.genre }
                if existing.artist.isEmpty { existing.artist = info.artist }
                continue
            }
            let track = Track(info)
            context.insert(track)
            byPath[resolved(info.path)] = track
            added += 1
        }
        try? context.save()
        return added
    }

    /// Reads the tags of each file with the Converter's probe tool, four at a time.
    func readTags(of paths: [String]) async -> [TrackInfo] {
        let ffprobe = tools.directory.appending(path: "ffprobe")
        let toolsPath = tools.directory.path
        var results: [TrackInfo] = []
        var next = 0
        await withTaskGroup(of: TrackInfo.self) { group in
            func launch() {
                guard next < paths.count else { return }
                let path = paths[next]
                next += 1
                group.addTask {
                    let result = await ProcessRunner.run(ffprobe, arguments: TrackTags.probeArguments(path), toolsPath: toolsPath, timeout: 30)
                    return TrackTags.parse(probeJSON: result.stdout, path: path)
                }
            }
            for _ in 0..<min(4, paths.count) { launch() }
            for await info in group {
                results.append(info)
                crateStatus = "Reading \(results.count) of \(paths.count)…"
                launch()
            }
        }
        crateStatus = nil
        return results
    }

    /// Every music file in a folder and the folders inside it.
    nonisolated static func audioFiles(in folder: URL) -> [String] {
        guard let walker = FileManager.default.enumerator(
            at: folder, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else { return [] }
        var found: [String] = []
        for case let url as URL in walker where TrackTags.isAudio(url.path) { found.append(url.path) }
        return found.sorted()
    }

    @discardableResult
    func addFolder(_ folder: URL) async -> Int {
        crateStatus = "Looking for music…"
        let files = Self.audioFiles(in: folder)
        let infos = await readTags(of: files)
        crateStatus = nil
        return addTracks(infos)
    }

    @discardableResult
    func importRekordbox(_ file: URL) -> Int {
        guard let data = try? Data(contentsOf: file) else { return 0 }
        return addTracks(RekordboxLibrary.parse(xml: data))
    }

    func chooseFolderToAdd() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.prompt = "Add"
        panel.message = "Choose a folder of music to add to the Crate"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task { await addFolder(url) }
    }

    func chooseRekordboxFile() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.xml]
        panel.prompt = "Import"
        panel.message = "Choose the XML file from rekordbox (File > Export Collection in xml format)"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        importRekordbox(url)
    }

    /// A finished audio download joins the Crate. Videos do not.
    func addDownloadToCrate(_ download: Download) {
        guard download.options.kind == .audio, !download.filePath.isEmpty else { return }
        let path = download.filePath
        Task {
            let infos = await readTags(of: [path])
            addTracks(infos)
        }
    }

    // MARK: Removing

    func removeFromCrate(_ track: Track) {
        if crateSelection == track.uuid { crateSelection = nil }
        context.delete(track)
        try? context.save()
    }

    func revealTrack(_ track: Track) {
        guard track.fileExists else { return }
        NSWorkspace.shared.activateFileViewerSelecting([track.fileURL])
    }

    // MARK: Filter and Mix Finder

    /// The list the Crate shows: the filters, plus the wheel's key when one is chosen.
    func visibleEntries(_ all: [Track]) -> [CrateEntry] {
        var filter = crateFilter
        if let wheelKey { filter.keys = MixFinder.compatibleKeys(of: wheelKey) }
        return filter.apply(to: all.map(\.entry))
    }

    func resetCrateFilter() {
        crateFilter = CrateFilter()
        wheelKey = nil
    }

    /// Clicking a key shows it and its safe neighbours. Clicking it again shows everything.
    func chooseWheelKey(_ key: CamelotKey) {
        wheelKey = (wheelKey == key) ? nil : key
    }

    func suggestions(for track: Track, includeAdvanced: Bool) -> [MixSuggestion] {
        MixFinder.suggestions(for: track.entry.candidate, in: tracks.map { $0.entry.candidate }, includeAdvanced: includeAdvanced)
    }

    /// Picks two tracks that are easy to practise on and selects the first.
    func pickPracticePair() {
        var generator = SystemRandomNumberGenerator()
        let all = tracks
        guard let pair = PracticePair.pick(from: all.map { $0.entry.candidate }, using: &generator),
              let a = UUID(uuidString: pair.0.id), let b = UUID(uuidString: pair.1.id) else {
            practicePair = nil
            practiceMessage = all.contains(where: { $0.key != nil && $0.bpmValue != nil })
                ? "No two tracks have close tempos and a safe key move. Add more music."
                : "Add tracks that have a key and a tempo first."
            return
        }
        practiceMessage = nil
        practicePair = (a, b)
        crateSelection = a
        sidebar = .crate
    }
}
