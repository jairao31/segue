import AppKit
import Foundation
import SwiftData
import SegueKit

/// The Crate: adding tracks, and what the Mix Finder needs from them.
extension AppModel {
    var tracks: [Track] {
        (try? context.fetch(FetchDescriptor<Track>(sortBy: [SortDescriptor(\.title)]))) ?? []
    }

    var hasTracks: Bool { ((try? context.fetchCount(FetchDescriptor<Track>())) ?? 0) > 0 }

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
        let resolved = Self.resolved
        letIn(infos.map(\.path))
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
        analysePending()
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
                    var result = await ProcessRunner.run(ffprobe, arguments: TrackTags.probeArguments(path), toolsPath: toolsPath, timeout: 30)
                    if result.status != 0 { result = await ProcessRunner.run(ffprobe, arguments: TrackTags.probeArguments(path), toolsPath: toolsPath, timeout: 30) }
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
    func addFolder(_ folder: URL) async -> Int { await addMusic([folder]) }

    /// Adds files and folders: every music file inside a folder, and each file picked by itself.
    @discardableResult
    func addMusic(_ urls: [URL]) async -> Int {
        crateStatus = "Looking for music…"
        let paths = await Task.detached(priority: .utility) {
            var paths: [String] = []
            for url in urls {
                var isFolder: ObjCBool = false
                guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isFolder) else { continue }
                if isFolder.boolValue { paths += Self.audioFiles(in: url) } else if TrackTags.isAudio(url.path) { paths.append(url.path) }
            }
            return Array(Set(paths)).sorted()
        }.value
        let infos = await readTags(of: paths)
        crateStatus = nil
        return addTracks(infos)
    }

    func chooseMusicToAdd() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.prompt = "Add"
        panel.message = "Choose music files, or a folder of music, to add to the Crate"
        guard panel.runModal() == .OK else { return }
        let urls = panel.urls
        Task { await addMusic(urls) }
    }

    /// A finished download joins the Crate.
    func addDownloadToCrate(_ download: Download) {
        guard download.joinsCrate else { return }
        Task { _ = await crateTrack(adding: download) }
    }

    /// The track of a finished audio download, added to the Crate when it is not there.
    @discardableResult
    private func crateTrack(adding download: Download) async -> Track? {
        let path = download.filePath, source = download.urlString, collection = download.batchTitle
        let infos = await readTags(of: [path])
        // Moved to another folder in the meantime.
        if download.modelContext != nil, download.filePath != path { return await crateTrack(adding: download) }
        addTracks(infos)
        guard let saved = crateTrack(at: path) else { return nil }
        saved.source = source
        saved.collection = collection
        if download.modelContext != nil, download.title == LinkParser.parse(source)?.videoID,
           let name = infos.first?.title, !name.isEmpty { download.title = name }
        saveChanges()
        return saved
    }

    /// The track that uses this file, however its path is spelled.
    private func crateTrack(at path: String) -> Track? {
        let all = tracks
        if let same = all.first(where: { $0.path == path }) { return same }
        let resolved = URL(fileURLWithPath: path).resolvingSymlinksInPath().path
        return all.first { URL(fileURLWithPath: $0.path).resolvingSymlinksInPath().path == resolved }
    }

    // MARK: From a download to its track

    /// Opens the Crate with this download's track selected, so the Mix Finder shows what mixes with it.
    /// A track that was removed from the Crate comes back.
    func showInCrate(_ download: Download) async {
        guard download.joinsCrate else { return }
        var track = crateTrack(at: download.filePath)
        if track == nil, download.fileExists { track = await crateTrack(adding: download) }
        guard let track else { return }
        showCrate()
        reveal(track)
    }

    /// Opens the Crate with only the tracks of this playlist or DJ set.
    func showInCrate(batch: [Download]) async {
        let done = batch.filter(\.joinsCrate)
        guard let first = done.first else { return }
        guard let track = done.lazy.compactMap({ self.crateTrack(at: $0.filePath) }).first(where: { $0.collection == first.batchTitle }) else {
            return await showInCrate(first)
        }
        showCrate()
        collection = first.batchTitle
        reveal(track)
    }

    func showInCrate(_ track: Track) {
        showCrate()
        reveal(track)
    }

    /// The song in the player, when the Crate has more to show about it: not on Practice, where the pair plays,
    /// and not when the Crate shows it already.
    var songToShowInCrate: Track? {
        guard !playerShowsPair, let id = player.id, sidebar != .crate || crateSelection != id else { return nil }
        return track(id)
    }

    func showPlayingInCrate() {
        fullPlayer.close()
        if let song = songToShowInCrate { showInCrate(song) }
    }

    private func reveal(_ track: Track) {
        showsMixFinder = true
        crateSelection = track.uuid
        crateReveal = track.uuid
    }

    // MARK: Removing

    func removeFromCrate(_ track: Track) {
        let used = uses(of: track)
        guard used.isEmpty else {
            problem = "This track is used here. Remove it there first: " + used.joined(separator: ", ")
            return
        }
        letGo(of: track)
        missing.removable.remove(track.uuid)
        keepOut(track.path)
        context.delete(track)
        try? context.save()
    }

    /// Closes what still uses a track that is about to leave the Crate.
    func letGo(of track: Track) {
        if player.id == track.uuid { player.close() }
        if practicePair?.0 == track.uuid || practicePair?.1 == track.uuid { practicePair = nil }
        if crateSelection == track.uuid { crateSelection = nil }
        crateMulti.remove(track.uuid)
    }

    /// Keeps tracks in sets, playlists and Good Mixes, and stops any analysis. The music files stay where they are.
    func clearCrate() {
        // Watching would add everything again.
        setWatched(nil)
        analysisGeneration += 1
        analysisTask?.cancel()
        analysisTask = nil
        analysingIDs = []
        crateStatus = nil
        player.close()
        let keep = usedTrackIDs
        for track in tracks where !keep.contains(track.uuid) { context.delete(track) }
        try? context.save()
        missing = MissingTracks()
        removedMissing = []
        movedSongs = nil
        crateSelection = nil
        wheelKey = nil
        practicePair = nil
        practiceMessage = nil
        shelf = .all
        collection = ""
        crateFolder = nil
        crateFilter = CrateFilter()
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
        return filter.apply(to: all.map { t in
            CrateEntry(id: t.uuid.uuidString, title: t.title, artist: t.artist + " " + t.tags + " " + t.collection,
                       genre: t.shownGenre, key: t.key, bpm: t.bpmValue)
        })
    }

    func resetCrateFilter() {
        shelf = .all
        collection = ""
        crateFolder = nil
        crateFilter = CrateFilter()
        wheelKey = nil
    }

    /// Clicking a key shows it and its safe neighbours. Clicking it again shows everything.
    func chooseWheelKey(_ key: CamelotKey) {
        wheelKey = (wheelKey == key) ? nil : key
    }

    /// Pass `all` when the tracks are at hand: reading them again takes time in a large Crate.
    func suggestions(for track: Track, in all: [Track]? = nil, includeAdvanced: Bool) -> [MixSuggestion] {
        let all = all ?? tracks
        let found = MixFinder.suggestions(for: track.candidate, in: all.map(\.candidate), includeAdvanced: includeAdvanced)
        return mixMode.order(found, base: track, tracks: all)
    }

    /// Picks two tracks that are easy to practise on and selects the first.
    func pickPracticePair(showCrate: Bool = true) {
        var generator = SystemRandomNumberGenerator()
        let all = tracks.filter { $0.fileExists }
        // Prefer tracks whose key Segue is sure of: a wrong key makes a pair that clashes.
        let sure = all.filter { !$0.keyIsUnsure }
        guard let pair = PracticePair.pick(from: sure.map { $0.entry.candidate }, using: &generator)
                ?? PracticePair.pick(from: all.map { $0.entry.candidate }, using: &generator),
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
        if showCrate { sidebar = .crate }
    }
}

// MARK: Analysis

extension AppModel {
    /// Bumps when the analysis learns something new. Tracks with an older number are looked at once more.
    static let analysisVersion = 8

    /// Tracks that nobody has looked at yet, then the ones an older version of Segue analysed.
    var pendingTracks: [Track] {
        let all = tracks
        let new = all.filter { $0.analysisState == 0 && !$0.locked }.sorted { $0.addedAt < $1.addedAt }
        guard new.isEmpty else { return new }
        return all.filter { $0.analysisState != 2 && $0.analysisVersion < Self.analysisVersion && $0.fileExists }
    }

    /// Gives songs that failed before another chance, once per start: a song whose file could not be read is read
    /// again, and one that could not be analysed goes back in the queue. Names and values someone typed stay.
    func retryFailed() async {
        guard tools.isReady else { return }
        let unread = tracks.filter { $0.durationSeconds == 0 && $0.fileExists }
        if !unread.isEmpty {
            let byPath = Dictionary(unread.map { ($0.path, $0.uuid) }, uniquingKeysWith: { first, _ in first })
            for info in await readTags(of: Array(byPath.keys)) where info.durationSeconds > 0 {
                guard let id = byPath[info.path], let track = track(id), track.path == info.path else { continue }
                track.fillIn(info)
            }
        }
        for track in tracks where track.analysisState == 2 && !track.locked && track.fileExists { track.analysisState = 0 }
        try? context.save()
    }

    /// Starts analysing every track that still needs it, unless that is already going on.
    func analysePending() {
        guard analysisTask == nil, !pendingTracks.isEmpty, tools.isReady else { return }
        analysisTask = Task { @MainActor [weak self] in
            guard let self else { return }
            // New tracks can arrive while this runs, so keep going until none are left.
            while !Task.isCancelled {
                let batch = self.pendingTracks
                if batch.isEmpty { break }
                await self.analyse(batch, force: false)
            }
            if !Task.isCancelled { self.analysisTask = nil }
        }
    }

    /// Analyses the given tracks, two at a time. Without `force`, only the key or tempo a track lacks is filled in.
    func analyse(_ targets: [Track], force: Bool) async {
        let generation = analysisGeneration
        let work = targets.map { (id: $0.uuid, path: $0.path, duration: $0.durationSeconds, bpm: force && !$0.locked ? nil : $0.bpmValue) }
        let workPaths = Dictionary(uniqueKeysWithValues: work.map { ($0.id, $0.path) })
        let ffmpeg = tools.directory.appending(path: "ffmpeg")
        let toolsPath = tools.directory.path
        let custom = analyseFile
        var done = 0
        var next = 0
        analysingIDs.formUnion(work.map(\.id))
        // Every change to a track redraws the lists that show it. In a long run, write the answers in groups.
        var ready: [(UUID, AudioAnalysis.Result?)] = []
        func write() {
            for (id, result) in ready {
                if let track = track(id), track.path == workPaths[id] { apply(result, to: track, force: force) }
            }
            analysingIDs.subtract(ready.map(\.0))
            ready = []
        }
        let groupSize = work.count > 40 ? 20 : 1

        await withTaskGroup(of: (UUID, AudioAnalysis.Result?).self) { group in
            func launch() {
                guard next < work.count else { return }
                let item = work[next]
                next += 1
                group.addTask {
                    if let custom { return (item.id, await custom(item.path, item.duration)) }
                    return (item.id, await Self.decodeAndAnalyse(path: item.path, duration: item.duration, bpm: item.bpm, ffmpeg: ffmpeg, toolsPath: toolsPath))
                }
            }
            for _ in 0..<min(2, work.count) { launch() }
            for await (id, result) in group {
                done += 1
                if generation == analysisGeneration {
                    ready.append((id, result))
                    if ready.count >= groupSize { write() }
                    crateStatus = work.count > 1 ? "Analysing \(done) of \(work.count)…" : "Analysing…"
                }
                if generation != analysisGeneration || Task.isCancelled { group.cancelAll() } else { launch() }
            }
        }
        if generation == analysisGeneration { write() }
        if generation == analysisGeneration {
            analysingIDs.subtract(work.map(\.id))
            crateStatus = nil
            try? context.save()
        }
    }

    private func apply(_ result: AudioAnalysis.Result?, to track: Track, force: Bool) {
        let upgrade = track.analysisState == 1 && track.analysisVersion < Self.analysisVersion
        let version = track.analysisVersion
        track.analysisVersion = Self.analysisVersion
        guard let result else {
            if !upgrade || force { track.analysisState = 2 }
            return
        }
        // Energy never replaces a number someone chose.
        if track.energy == 0, let energy = result.energy { track.energy = energy }
        // Suggested cues only ever fill pads the person left alone, so a locked track gets them too.
        if let places = result.places {
            var cues = track.cues
            cues.suggest(places)
            if cues != track.cues { track.cues = cues }
        }
        if let wave = result.wave { track.smallWave = wave }
        guard !track.locked else { return }
        // A key is replaced when it is missing, when asked, or when an older Segue worked it out. One that was typed
        // or came with the file counts as sure (1), and stays.
        let isOldAnswer = upgrade && track.keyConfidence.map { $0 < 1 } == true
        if let key = result.key, force || track.keyCode.isEmpty || isOldAnswer {
            track.keyCode = key.code
            track.keyConfidence = result.keyConfidence
        }
        // The tempo has no such mark, so compare it with what the older Segue would have answered.
        let isOldTempo = upgrade && version < 3 && result.earlierBPM.map { abs($0 - track.bpm) < 0.011 } == true
        if let bpm = result.bpm, force || track.bpm == 0 || isOldTempo { track.bpm = bpm }
        track.analysisState = 1
    }

    /// Decodes the song, or the middle twelve minutes of a longer one, to plain audio, then finds its tempo, its key
    /// and the places for hot cues. `bpm` is the tempo the song keeps, or nil to use the one found here.
    nonisolated static func decodeAndAnalyse(path: String, duration: Int, bpm: Double?, ffmpeg: URL, toolsPath: String) async -> AudioAnalysis.Result? {
        let length = 720
        let start = duration > length ? (duration - length) / 2 : 0
        let arguments = ["-v", "error", "-nostdin", "-ss", String(start), "-t", String(length), "-i", path,
                         "-vn", "-ac", "1", "-ar", String(Int(AudioAnalysis.sampleRate)), "-f", "f32le", "pipe:1"]
        let output = await ProcessRunner.run(ffmpeg, arguments: arguments, toolsPath: toolsPath, timeout: 180)
        guard output.status == 0 else { return nil }
        let count = output.stdout.count / 4
        var samples = [Float](repeating: 0, count: count)
        samples.withUnsafeMutableBytes { _ = output.stdout.copyBytes(to: $0, count: count * 4) }
        return await Task.detached(priority: .utility) {
            var found = AudioAnalysis.analyse(samples)
            // Places in a part of a song would be counted from the wrong start.
            if start == 0, duration <= length {
                if let tempo = bpm ?? found.bpm { found.places = TrackStructure.find(samples, rate: AudioAnalysis.sampleRate, bpm: tempo)?.places ?? [] }
                found.wave = SmallWave.make(samples, rate: AudioAnalysis.sampleRate)
            }
            return found
        }.value
    }

    /// Adds new songs from the watched folders, then looks at every track once more and replaces its key and tempo.
    /// Tracks in folders that are switched off are left alone.
    func analyseAllAgain() {
        let running = analysisTask
        running?.cancel()
        analysisTask = Task { @MainActor [weak self] in
            // Let the run that was going on stop first, so two never write at once.
            await running?.value
            guard let self else { return }
            await self.addNewSongs()
            await self.findMissing()
            let all = self.tracks.filter { $0.fileExists && !$0.locked && self.watched?.skips(Self.resolved($0.path)) != true }
            await self.analyse(all, force: true)
            self.analysisTask = nil
        }
    }

    /// The Analyse Again command: look at the selected track once more and replace its key and tempo.
    func analyseAgain(_ track: Track) {
        Task { await analyse([track], force: true) }
    }
}
