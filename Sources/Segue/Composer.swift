import Foundation
import SegueKit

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
                // Weak, or the timer keeps the finished tool's pipes open until the time is up. With a thousand songs
                // in a row the Mac then runs out of open files, and every tool after that fails.
                let watchdog = DispatchWorkItem { [weak box] in
                    if let process = box?.process, process.isRunning { process.terminate() }
                }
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
                try? out.fileHandleForReading.close()
                try? err.fileHandleForReading.close()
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
        case loadingPlaylist
        case playlist(ParsedLink, PlaylistInfo)
        case searching
        /// The words that were searched, and the songs YouTube Music found.
        case songs(String, [FoundSong])
        /// The words that were searched, and the albums, artists, or playlists YouTube Music found.
        case collections(String, [FoundCollection])
        case failed(String)
    }

    var text = "" {
        didSet { if text != oldValue { scheduleLookup() } }
    }
    /// Only this class and its search part (MusicBrowser.swift) change it.
    var lookup: Lookup = .idle {
        didSet {
            if case .playlist(_, let info) = lookup { selection = ItemSelection(entries: info.entries) }
            // More songs of the same search leave the ticks alone.
            guard !isAddingMore else { return }
            if case .songs = lookup { foundAt = .now }
            chosenSongs = []
            more = nil
            pages = []
        }
    }
    /// Which playlist items are ticked.
    var selection = ItemSelection(entries: [])
    var showsItems = false

    /// Which found songs are ticked, by `FoundSong.id`.
    var chosenSongs: Set<String> = []
    /// When the results came. Rows show downloads made since then, and nothing about older ones.
    var foundAt = Date.distantPast
    /// What the search looks for: songs, albums, and so on.
    var searchKind = SearchKind.songs
    /// Where the rest of the results is. Nil when everything is here.
    var more: MoreResults?
    var isLoadingMore = false
    @ObservationIgnored var isAddingMore = false
    /// The album, artist, or playlist that is open, and the ones it was opened from.
    var pages: [OpenPage] = []
    /// Answers a question to YouTube Music. Nil goes to the internet; the self-test swaps in a fake.
    @ObservationIgnored var answer: (@Sendable (URLRequest) async -> Data?)?
    /// Leaves out the songs that are on this Mac.
    @ObservationIgnored var onlyNew: (([FoundSong]) async -> [FoundSong])?
    /// Bumps when the Search command wants the field focused.
    var focusRequests = 0

    func toggleSong(_ id: String) {
        if chosenSongs.remove(id) == nil { chosenSongs.insert(id) }
    }

    func untickSongs() { chosenSongs = [] }

    /// The ticked songs, in the order they are listed.
    var songsToDownload: [FoundSong] {
        shownSongs.filter { chosenSongs.contains($0.id) }
    }

    /// The field holds words that have not been searched yet.
    var needsSearch: Bool {
        guard let query = MusicSearch.query(from: text) else { return false }
        switch lookup {
        case .searching: return false
        case .songs(let shown, _), .collections(let shown, _): return shown != query
        default: return true
        }
    }

    /// The pasted link is from YouTube Music, so its pictures are album art.
    var isMusic: Bool {
        let raw = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let host = URLComponents(string: raw.contains("://") ? raw : "https://" + raw)?.host?.lowercased() ?? ""
        return host == "music.youtube.com"
    }
    var options: DownloadOptions {
        didSet { if options != oldValue { saveOptions() } }
    }
    weak var tools: ToolsManager?

    private(set) var generation = 0

    init() {
        if !Store.isOverridden,
           let data = UserDefaults.standard.data(forKey: "composer.options"),
           let saved = try? JSONDecoder().decode(DownloadOptions.self, from: data) {
            options = saved
        } else {
            options = DownloadOptions(audioFormat: .mp3High)
        }
    }

    private func saveOptions() {
        guard !Store.isOverridden, let data = try? JSONEncoder().encode(options) else { return }
        UserDefaults.standard.set(data, forKey: "composer.options")
    }

    var canDownload: Bool {
        switch lookup {
        case .loaded: true
        case .playlist: true
        case .songs, .collections: !chosenSongs.isEmpty
        // A list of songs like one song has no search above it.
        default: !pages.isEmpty && !chosenSongs.isEmpty
        }
    }

    /// The ticked playlist items, in playlist order.
    var chosenEntries: [PlaylistEntry] {
        guard case .playlist(_, let info) = lookup else { return [] }
        let chosen = Set(selection.chosenIDs)
        return info.entries.filter { chosen.contains($0.id) }
    }

    /// A song link that also names a playlist: switch to the whole playlist.
    func usePlaylist() {
        guard let url = link?.asPlaylist?.url else { return }
        text = url.absoluteString
        lookUpNow()
    }

    /// The link the field holds now, when it is one.
    var link: ParsedLink? {
        switch lookup {
        case .loaded(let link, _), .playlist(let link, _): link
        default: nil
        }
    }

    func clear() {
        generation += 1
        text = ""
        lookup = .idle
        showsItems = false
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
        if let query = MusicSearch.query(from: trimmed) {
            // Words wait for Return. Results stay up while the next search is typed.
            if delay == .zero {
                lookup = .searching
                Task { await search(query, generation: mine) }
            } else if !hasResults { lookup = .idle }
            return
        }
        guard let link = LinkParser.parse(trimmed) else {
            lookup = .idle
            Task { @MainActor in
                try? await Task.sleep(for: delay)
                if mine == generation { lookup = .failed("This link isn't supported. Check it and try again.") }
            }
            return
        }
        Task { @MainActor in
            try? await Task.sleep(for: delay)
            guard mine == generation else { return }
            if link.isPlaylist {
                await fetchPlaylist(for: link, generation: mine)
            } else {
                await fetchPreview(for: link, generation: mine)
            }
        }
    }

    private func search(_ query: String, generation mine: Int) async {
        guard searchKind.givesSongs else { await searchCollections(query, generation: mine); return }
        var found: [FoundSong] = []
        var rest: MoreResults?
        var reached = false
        let kind = searchKind
        if let data = await ask(MusicSearch.request(for: query, kind: kind)) {
            reached = true
            found = MusicSearch.parse(data)
            rest = MusicSearch.more(in: data, from: .search)
        }
        guard mine == generation else { return }
        // The page may have changed: ask the Downloader, which is kept up to date.
        if found.isEmpty, kind == .songs, let tools, tools.isInstalled {
            let result = await ProcessRunner.run(
                tools.ytDlp,
                arguments: DownloadOptions.playlistLookupArguments() + ["--playlist-end", "20", MusicSearch.fallbackLink(for: query)],
                toolsPath: tools.directory.path, timeout: 40
            )
            guard mine == generation else { return }
            if result.status == 0 {
                reached = true
                if let info = try? PlaylistParser.parse(result.stdout) { found = MusicSearch.songs(from: info) }
            }
        }
        lookup = !found.isEmpty ? .songs(query, found)
            : .failed(reached ? "No \(kind.noun) found for “\(query)”. Check the spelling, or paste a link."
                              : "Unable to search YouTube Music. Check your internet connection and try again.")
        more = rest
    }

    private func fetchPreview(for link: ParsedLink, generation mine: Int) async {
        guard let tools, tools.isInstalled else {
            lookup = .failed("Segue is still getting ready. Try again in a moment.")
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

    private func fetchPlaylist(for link: ParsedLink, generation mine: Int) async {
        guard let tools, tools.isInstalled else {
            lookup = .failed("Segue is still getting ready. Try again in a moment.")
            return
        }
        lookup = .loadingPlaylist
        let result = await ProcessRunner.run(
            tools.ytDlp,
            arguments: DownloadOptions.playlistLookupArguments() + [link.url.absoluteString],
            toolsPath: tools.directory.path,
            timeout: 120
        )
        guard mine == generation else { return }
        if result.status == 0, let info = try? PlaylistParser.parse(result.stdout), !info.availableEntries.isEmpty {
            lookup = .playlist(link, info)
        } else {
            let message = FailureMessage.from(result.stderr)
            lookup = .failed(message == FailureMessage.generic ? "Unable to read this playlist. It may be private or empty." : message)
        }
    }
}
