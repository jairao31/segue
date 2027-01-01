import AppKit
import Foundation
import SwiftData
import SegueKit

/// One song Segue fetches from one link.
@Model
nonisolated final class Download {
    /// A stable id for rows, links, and the agent CLI.
    var uuid: UUID = UUID()
    var urlString: String = ""
    var title: String = ""
    var thumbnailURLString: String = ""
    var durationSeconds: Int = 0
    /// Older versions could save video too. A finished one from then says "video"; everything else is "audio".
    var kindRaw: String = "audio"
    var audioFormatRaw: String = AudioFormat.mp3High.rawValue
    var stateRaw: String = DownloadState.queued.rawValue
    var progress: Double = 0
    var errorMessage: String = ""
    var filePath: String = ""
    var fileSize: Int64 = 0
    /// The folder it goes to, fixed when Download is clicked. Empty in rows from older versions: the Save folder.
    var folderPath: String = ""
    var createdAt: Date = Date.now
    var finishedAt: Date?

    /// Speed and time left, shown while a download runs.
    var statusLine: String = ""

    /// From YouTube Music: the picture is album art and shows square.
    var squareArt: Bool = false

    /// When a file with the same name is already in the Save folder: true replaces it, false keeps both.
    var replacesExisting: Bool = false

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
            DownloadOptions(audioFormat: AudioFormat(rawValue: audioFormatRaw) ?? .mp3High)
        }
        set {
            audioFormatRaw = newValue.audioFormat.rawValue
        }
    }

    var thumbnailURL: URL? { thumbnailURLString.isEmpty ? nil : URL(string: thumbnailURLString) }
    @MainActor var folder: URL { folderPath.isEmpty ? Preferences.saveFolder : URL(fileURLWithPath: folderPath, isDirectory: true) }
    var fileURL: URL? { filePath.isEmpty ? nil : URL(fileURLWithPath: filePath) }
    var fileExists: Bool { fileURL.map { FileManager.default.fileExists(atPath: $0.path) } ?? false }
    /// A finished song has a track in the Crate. A video from an older version does not.
    var joinsCrate: Bool { state == .done && !isOldVideo && !filePath.isEmpty }
    var isOldVideo: Bool { kindRaw == "video" }
}

/// One music file in the Crate, with the BPM and key Segue could read for it.
@Model
nonisolated final class Track {
    var uuid: UUID = UUID()
    var path: String = ""
    var title: String = ""
    var artist: String = ""
    var genre: String = ""
    /// Beats per minute. 0 means unknown.
    var bpm: Double = 0
    /// The Camelot code, such as "9A". Empty means unknown.
    var keyCode: String = ""
    var durationSeconds: Int = 0
    var addedAt: Date = Date.now
    /// 0: not looked at yet. 1: analysed, or nothing was missing. 2: the file could not be read.
    var analysisState: Int = 0
    /// The title and artist before Clean Names changed them. Empty means the names were never cleaned.
    var originalTitle: String = ""
    var originalArtist: String = ""
    var namesCleaned: Bool = false
    var locked: Bool = false
    var keyConfidence: Double?
    var energy: Int = 0
    var stars: Int = 0
    var favourite: Bool = false
    var tags: String = ""
    var notes: String = ""
    var source: String = ""
    var collection: String = ""
    var lastPlayed: Date?
    /// Marks from before Hot Cues. `cues` reads them until the song gets a cue sheet.
    var markers: [Double] = []
    /// The hot cues, as `CueSheet` writes them. Nil until the first one is set or suggested.
    var cueData: Data?
    /// The waveform for the list, as `SmallWave` writes it. Nil until the song is analysed.
    var smallWave: Data?
    var codec: String = ""
    var bitrate: Int = 0
    var analysisVersion: Int = 0

    init(_ info: TrackInfo) {
        self.path = info.path
        self.codec = info.codec
        self.bitrate = info.bitrate
        self.title = info.title
        self.artist = info.artist
        self.genre = info.genre
        self.bpm = info.bpm ?? 0
        self.keyCode = info.key?.code ?? ""
        self.durationSeconds = info.durationSeconds
        // A key that came with the file was chosen by the seller or by DJ software, so it counts as sure.
        self.keyConfidence = info.key == nil ? nil : 1
        // Tags that already hold both values leave only the energy to work out.
        self.analysisState = (info.key != nil && info.bpm != nil) ? 1 : 0
    }

    /// Takes what the file says, for a track that was added when its file could not be read.
    func fillIn(_ info: TrackInfo) {
        let fileName = fileURL.deletingPathExtension().lastPathComponent
        if title == fileName, artist.isEmpty { title = info.title }
        if artist.isEmpty { artist = info.artist }
        if genre.isEmpty { genre = info.genre }
        durationSeconds = info.durationSeconds
        codec = info.codec
        bitrate = info.bitrate
        guard !locked else { return }
        // Without a length Segue listened to the intro, not the middle. So work the key and tempo out again.
        keyCode = info.key?.code ?? ""
        keyConfidence = info.key == nil ? nil : 1
        bpm = info.bpm ?? 0
        analysisState = (info.key != nil && info.bpm != nil) ? 1 : 0
        analysisVersion = 0
    }

    /// The genre without empty words like "Music".
    var shownGenre: String { TrackTags.usefulGenre(genre) }

    var key: CamelotKey? { keyCode.isEmpty ? nil : CamelotKey(keyCode) }
    var bpmValue: Double? { bpm > 0 ? bpm : nil }

    var cues: CueSheet {
        get { cueData.flatMap(CueSheet.init(data:)) ?? CueSheet(marks: markers) }
        set { cueData = newValue.data; markers = [] }
    }
    /// Quick enough for a filter over thousands of songs: it looks at the saved bytes and decodes nothing.
    var hasOwnCues: Bool { cueData.map { $0.range(of: Self.ownMark) != nil } ?? !markers.isEmpty }
    private static let ownMark = Data("\"isMine\":true".utf8)
    var fileURL: URL { URL(fileURLWithPath: path) }
    var fileExists: Bool { FileManager.default.fileExists(atPath: path) }

    /// The key is more likely wrong than right, so it needs a check by ear.
    var keyIsUnsure: Bool { !keyCode.isEmpty && (keyConfidence ?? 1) < AudioAnalysis.unsure }

    /// What the Mix Finder compares. Quicker than going through `entry`, which also works out the genre.
    var candidate: MixCandidate { MixCandidate(id: uuid.uuidString, key: key, bpm: bpmValue) }

    var entry: CrateEntry {
        CrateEntry(id: uuid.uuidString, title: title, artist: artist, genre: shownGenre, key: key, bpm: bpmValue)
    }
}

/// The sidebar pages. Snapshot mode walks through every case.
/// The two parts of Home.
enum MusicTab: String, CaseIterable, Identifiable {
    case forYou = "For You", downloads = "Downloads"
    var id: String { rawValue }
}

enum SidebarItem: String, CaseIterable, Identifiable {
    case home
    case studio, practice
    case crate
    case learn
    case sets
    case playlists
    case guide

    var id: String { rawValue }

    var title: String {
        switch self {
        case .studio: "Studio"
        case .practice: "Practice"
        case .home: "Home"
        case .crate: "Crate"
        case .learn: "Learn"
        case .sets: "Sets"
        case .playlists: "Playlists"
        case .guide: "Guide"
        }
    }

    var symbol: String {
        switch self {
        case .studio: "square.grid.2x2.fill"
        case .practice: "headphones"
        case .home: "house"
        case .crate: "music.note.list"
        case .learn: "graduationcap"
        case .sets: "list.number"
        case .playlists: "rectangle.stack"
        case .guide: "book"
        }
    }
}

/// An ordered plan of tracks to play, made from the Crate.
@Model
nonisolated final class MixSet {
    var uuid: UUID = UUID()
    var name: String = ""
    var createdAt: Date = Date.now
    /// `Track.uuid` strings, in play order.
    var trackIDs: [String] = []
    var bars: Int = 16
    var pins: [String] = []
    var previousOrder: [String] = []

    init(name: String) { self.name = name }
}

/// App-wide state that menus, toolbars, and views share.
@Observable
final class AppModel {
    let container: ModelContainer
    let tools: ToolsManager
    let engine = DownloadEngine()
    let composer = Composer()
    var sidebar: SidebarItem? = .home { didSet { if oldValue == .crate, sidebar != .crate { notePlayed() } } }
    /// Tracks played on the Crate page, until they are noted in the database.
    @ObservationIgnored var played: [UUID: Date] = [:]
    let player = Monitor()
    let decks = Decks()
    let journal = Journal()
    let waves = Waves()
    let setFinder = SetFinder()
    var editingTrack: Track?
    var problem: String?
    var shelf = Shelf.all
    /// One playlist or DJ set, after Show in Crate. "" shows all.
    var collection = ""
    /// One watched subfolder, or nil for all. "" is for songs directly in the main folder.
    var crateFolder: String?
    /// The ticked subfolders, for the Crate's folder menu (MusicFolder.swift).
    var crateFolders: [String] = []
    var showsBatch = false
    var batchText = ""
    var showsGenerator = false
    var mixMode = MixMode.easy
    var duplicateIDs: Set<UUID> = []
    var scanning = false
    /// The selected row, by `Download.uuid`.
    var selection: UUID?
    /// Snapshot mode shows the setup page on request.
    var showSetupPreview = false
    /// Where downloads go now. Changing it here also saves the choice.
    private(set) var saveFolder = Preferences.saveFolder

    /// Uses a folder for new downloads until another one is chosen (SaveFolder.swift).
    func useFolder(_ url: URL) {
        Preferences.recentFolders = FolderList.adding(url.path, to: FolderList.adding(saveFolder.path, to: Preferences.recentFolders))
        Preferences.chooseSaveFolder(url)
        saveFolder = url
    }
    /// The folder got another name or place in Finder (FolderTrail.swift).
    func saveFolderMoved(to url: URL) {
        Preferences.chooseSaveFolder(url)
        saveFolder = url
    }
    /// Set for a moment after Download, to say where the songs go.
    var saveNotice: SaveNotice?
    @ObservationIgnored var saveNoticeTask: Task<Void, Never>?

    /// Which part of Home is open, below the search field.
    var musicTab: MusicTab = .forYou
    let suggestions = Suggestions()
    /// Where downloads went before Home showed one folder.
    @ObservationIgnored var folderBefore: URL?
    /// Plays found songs before they are downloaded.
    let songPreview = SongPreview()
    /// The self-test looks at the address instead of opening a browser.
    @ObservationIgnored var openLink: (URL) -> Void = { Browser.open($0) }

    // MARK: Crate state (the logic is in Crate.swift)

    /// The selected Track, by `Track.uuid`.
    var crateSelection: UUID? { didSet { if let crateSelection { crateFocus = crateSelection } } }
    /// The song the person last played or selected. Its folder is marked beside the songs.
    var crateFocus: UUID?
    /// A Track the Crate should scroll to. The Crate clears it.
    var crateReveal: UUID?
    /// More than one selected Track, for editing them together.
    var crateMulti: Set<UUID> = []
    var showsBatchEditor = false
    /// The deck whose track is being changed on the Practice page.
    var pickingDeck: DeckSide?
    /// The track that gets a partner from the Good With window.
    var goodMixFor: Track?
    /// The open playlist, or nil for Good Mixes (Playlists.swift).
    var playlistID: UUID?
    /// While set, the window that names a playlist is open.
    var playlistNaming: PlaylistNaming?
    /// The Good Mix that was removed last, for Undo.
    var removedMix: (a: UUID, b: UUID, note: String, date: Date)?
    @ObservationIgnored var noticeTask: Task<Void, Never>?
    var crateFilter = CrateFilter()
    /// The key last clicked on the wheel. While set, the list shows it and its safe neighbours.
    var wheelKey: CamelotKey?
    /// The main music folder and its chosen subfolders, or nil when Segue watches nothing (MusicFolder.swift).
    var watched = Preferences.watchedFolder
    var showsWatchedFolders = false
    /// While set, the window that asks for a folder by name is open (NewFolder.swift).
    var folderRequest: FolderRequest?
    /// The list that shows a field for a new folder.
    var newFolderPlace: NewFolderPlace?
    /// Playlists in Downloads that show their songs (BatchRow.swift).
    var openBatches: Set<String> = []
    /// The songs that moved last, for Undo (SongMoves.swift).
    var movedSongs: MovedSongs?
    @ObservationIgnored var isMovingSongs = false
    /// Words that show for a moment after Check for New Songs.
    var crateNotice: String?
    /// Songs whose file was deleted (MissingTracks.swift).
    var missing = MissingTracks()
    /// Missing songs the person closed the line about.
    var hiddenMissing = Preferences.hiddenMissing
    var asksToRemoveMissing = false
    var isRemovingMissing = false
    /// What Remove took out last, for Undo.
    var removedMissing: [Track] = []
    /// Goes up when many tracks leave or join at once, so the Crate makes a new table and slides nothing.
    var crateEdition = 0
    @ObservationIgnored var watcher: FolderWatcher?
    @ObservationIgnored var folderCheck: Task<Void, Never>?
    @ObservationIgnored var folderChanged = false
    /// Goes up when songs come, go or move, so the marks in Home are read again.
    var ownedEdition = 0
    /// Words about a running import ("Reading 12 of 80…"), or nil.
    var crateStatus: String?
    /// The last Practice Pair, by `Track.uuid`.
    var practicePair: (UUID, UUID)?
    /// Said when a Practice Pair cannot be found.
    var practiceMessage: String?
    var showsMixFinder = true
    /// What the Mix Finder shows for the selected song.
    var finderTab = Preferences.finderTab { didSet { Preferences.finderTab = finderTab } }
    // Hot Cues (HotCues.swift)
    /// The pad whose cue is open for a new name or place.
    var cuePad: Int?
    /// The chosen moment in a song that is not in the player.
    var cueSpot: (song: UUID, time: Double)?
    var snapsCues = Preferences.snapsCues { didSet { Preferences.snapsCues = snapsCues } }
    /// The Export to rekordbox window, and what it starts with (RekordboxExport.swift).
    var showsRekordboxExport = false
    var rekordboxScope = RekordboxScope.song
    /// What the last export wrote. The window shows it as its last step.
    var rekordboxDone: Rekordbox.Done?
    /// The self-test looks at this instead of opening rekordbox.
    @ObservationIgnored var openRekordbox: () -> Void = { Rekordbox.open() }
    /// The cues before one was deleted or suggestions came back, for Undo, and what happened in words.
    var cuesBefore: (song: UUID, change: String, sheet: CueSheet)?
    /// Suggest Cues found cues the person set on the pads A to F, and asks what to do with them.
    var cueQuestion: CueQuestion?
    /// The folders beside the Crate's songs (FolderColumn.swift). Without room for them, a menu above the list has them.
    var showsCrateFolders = true
    var lacksFolderRoom = false
    var hasFolderColumn: Bool { showsCrateFolders && !lacksFolderRoom && !crateFolders.isEmpty }
    /// When a song from the Crate ends, the next one in the list plays (PlayNext.swift).
    var playsNext = Preferences.playsNext { didSet { Preferences.playsNext = playsNext } }
    /// The song in the player was started on the Crate page.
    @ObservationIgnored var followsCrate = false
    @ObservationIgnored let crateList = CrateList()
    var showsSidebar = true
    /// Goes up when a menu command asks for the Crate's search field.
    var crateSearchRequest = 0
    /// Too narrow for the Crate and the Mix Finder side by side.
    var lacksMixFinderRoom = false
    /// Too narrow for two decks side by side.
    var isNarrow = false
    /// The set open on the Sets page.
    var currentSetID: UUID?
    var asksToDeleteSet = false
    /// Name being typed for a new or renamed set. Nil when no alert is open.
    var setNameDraft: String?
    var setNameRenames = false
    var showsAddToSet = false
    var setStatus: String?
    /// Which part of the Learn page is open.
    var learnSection: LearnSection = .deck
    /// The open topic of the Guide, and what is searched there.
    var guideTopic = Guide.start
    var guideSearch = ""
    /// The controller on the Learn page. It keeps its positions while Segue is open.
    let deckPanel = DeckPanel()
    let fullPlayer = FullPlayer()
    /// The drill open on the Drills section, by `Drill.id`.
    var learnDrill: String? = Drills.all.first?.id
    /// Drills the person has marked as done, by `Drill.id`.
    var drillsDone: Set<String> = Set(Store.isOverridden ? [] : (UserDefaults.standard.stringArray(forKey: "learn.drillsDone") ?? [])) {
        didSet { if !Store.isOverridden { UserDefaults.standard.set(Array(drillsDone).sorted(), forKey: "learn.drillsDone") } }
    }
    /// Tracks being analysed right now, by `Track.uuid`.
    var analysingIDs: Set<UUID> = []
    /// Asks the person before the whole Crate is cleared.
    var asksToClearCrate = false
    /// The Tidy Crate window, and the tab it is on.
    var showsTidy = false
    var tidyTab: TidyTab = .names
    /// Words about a running genre search ("Looking up 3 of 12…"), or nil.
    var tidyStatus: String?
    var tidyTask: Task<Void, Never>?
    /// Answers a MusicBrainz search address with its JSON. Nil goes to the internet; the self-test swaps in a fake.
    var genreSearch: (@Sendable (URL) async -> Data?)?
    /// Reads a file and answers with its tempo and key. Nil uses the Converter; the self-test swaps in a fake.
    var analyseFile: (@Sendable (_ path: String, _ durationSeconds: Int) async -> AudioAnalysis.Result?)?
    var analysisTask: Task<Void, Never>?
    /// Bumps when the Crate is cleared, so a running analysis stops quietly.
    var analysisGeneration = 0

    /// While true, nothing new starts and running downloads are held.
    private(set) var queuePaused = false
    /// Downloads finished after this moment count toward the Dock bar of the current run.
    private var dockRunStart = Date.now
    /// Rows finished before this moment are not shown on Home again.
    let launchedAt = Date.now
    /// Settings reopens on the last tab. Test and snapshot runs leave it alone.
    var settingsTab: SettingsTab = SettingsTab(rawValue: UserDefaults.standard.string(forKey: "settings.tab") ?? "") ?? .general {
        didSet { if !Store.isOverridden { UserDefaults.standard.set(settingsTab.rawValue, forKey: "settings.tab") } }
    }

    init(container: ModelContainer, tools: ToolsManager = ToolsManager()) {
        self.container = container
        self.tools = tools
        composer.tools = tools
        player.waves = waves
        songPreview.tools = tools
        songPreview.onStart = { [weak self] in self?.player.close() }
        player.onStart = { [weak self] in self?.songPreview.close() }
        player.onEnd = { [weak self] in self?.playNext() }
        engine.onChange = { [weak self] in self?.pump() }
        engine.beforePlacing = { [weak self] in self?.followFolders() }
        engine.onFinished = { [weak self] download in self?.addDownloadToCrate(download) }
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
        // A video that never finished comes back as a song.
        for download in all where download.isOldVideo && download.state != .done { download.kindRaw = "audio" }
        if context.hasChanges { try? context.save() }
        // Nothing runs at launch, so half-made files from the last run are of no use.
        let fm = FileManager.default
        for folder in Set(all.map(\.folder.path) + [Preferences.saveFolder.path] + Preferences.recentFolders) {
            for name in (try? fm.contentsOfDirectory(atPath: folder)) ?? []
            where name.hasPrefix(".segue-") && UUID(uuidString: String(name.dropFirst(7))) != nil {
                try? fm.removeItem(atPath: folder + "/" + name)
            }
        }
        return count
    }

    // MARK: Duplicates

    /// What Segue found before it queued anything: songs that are on this Mac already, in any folder, or already waiting.
    struct DuplicatePrompt: Identifiable {
        let id = UUID()
        let total: Int
        let duplicates: Int
        /// A name to show when only one item is involved.
        let firstTitle: String
        var isSingle: Bool { total == 1 }
        /// The Save folder's name.
        var folder: String
        /// The Crate's copy of a single song in another folder, and that folder's name.
        var track: UUID?
        var place: String?
        /// Where the songs of a list are, the place with the most first.
        var places: [(name: String, count: Int)] = []
    }

    enum DuplicateChoice { case replace, keepBoth, skip }

    /// Set while the person decides. The Home page shows it as an alert.
    var duplicatePrompt: DuplicatePrompt?
    /// Off only in the self-test, which downloads the same stub file again and again.
    var asksAboutDuplicates = true

    private struct Candidate {
        let url: URL
        let title: String
        let thumbnail: URL?
        let duration: Int?
        let position: Int
        /// The title without the artist, when a search told them apart.
        var shortTitle: String?
        /// The artist, or who posted it.
        var artist = ""
    }

    private struct PendingStart {
        let candidates: [Candidate]
        let duplicates: Set<Int>
        let options: DownloadOptions
        let square: Bool
        let batchTitle: String?
        /// Search results stay up, so more songs can be picked.
        var keepsField = false
    }

    private var pending: PendingStart?

    /// What the marks in Home know. `refreshOwned` fills it.
    var ownedSongs = OwnedSongs()
    /// Answers from `ownedSongs`, so a long list is not looked up again each time it is drawn.
    /// The song whose card is open, by its id on the page.
    var ownedCard: String?
    @ObservationIgnored var ownedCopies: [String: OwnedSongs.Copy?] = [:]

    /// What is on this Mac already: finished downloads and every song in the Crate.
    func owned(in downloads: [Download]) -> OwnedSongs {
        Self.owned(tracks.map { ($0.uuid, $0.path, $0.source, $0.artist, $0.title, $0.durationSeconds) },
                   downloads.filter { $0.state == .done && !$0.isOldVideo }.map { ($0.urlString, $0.filePath) })
    }

    /// Takes waiting songs off the list when they are on this Mac already, or are waiting twice. Returns how many.
    @discardableResult
    func skipOwnedInQueue() -> Int {
        let all = (try? context.fetch(FetchDescriptor<Download>(sortBy: [SortDescriptor(\.createdAt), SortDescriptor(\.batchPosition)]))) ?? []
        let waiting = all.filter { [.queued, .paused, .interrupted].contains($0.state) && !engine.isRunning($0) }
        var skipped = 0
        let owned = owned(in: all)
        var seen = Set(all.filter { engine.isRunning($0) }.map(\.urlString))
        for item in waiting {
            let repeated = !seen.insert(item.urlString).inserted
            guard repeated || owned.contains(link: item.urlString, title: item.title, seconds: item.durationSeconds) else { continue }
            if selection == item.uuid { selection = nil }
            context.delete(item)
            skipped += 1
        }
        try? context.save()
        return skipped
    }

    /// Skip Duplicates, with a message about the result.
    func skipDuplicatesInQueue() {
        let count = skipOwnedInQueue()
        problem = count == 0 ? "No waiting download is on this Mac already."
            : "Skipped \(count) \(count == 1 ? "song" : "songs") you already have. The rest are still waiting."
    }

    /// Which candidates are on this Mac already, are waiting in the queue, or are in the list twice, and where each one is.
    private func duplicates(in candidates: [Candidate], options: DownloadOptions) -> [Int: OwnedSongs.Copy] {
        guard asksAboutDuplicates else { return [:] }
        let files = (try? FileManager.default.contentsOfDirectory(atPath: Preferences.saveFolder.path)) ?? []
        let all = (try? context.fetch(FetchDescriptor<Download>())) ?? []
        let active = Set(all.filter { $0.state.isActive }.map(\.urlString))
        var seen = active
        let owned = owned(in: all)
        let onDisk = DuplicateFinder.Index(files, fileExtension: options.outputExtension)
        var found: [Int: OwnedSongs.Copy] = [:]
        for (index, candidate) in candidates.enumerated() {
            let link = candidate.url.absoluteString
            let isNew = seen.insert(link).inserted
            if let copy = owned.copy(link: link, artist: candidate.artist, title: candidate.shortTitle ?? candidate.title, seconds: candidate.duration), copy.isSame {
                found[index] = copy
            } else if onDisk.existing(title: candidate.title) != nil {
                found[index] = OwnedSongs.Copy(place: Preferences.saveFolder.lastPathComponent, seconds: 0)
            } else if !isNew {
                found[index] = OwnedSongs.Copy(place: active.contains(link) ? "Waiting in Downloads" : "Twice in this list", seconds: 0)
            }
        }
        return found
    }

    /// Queues the candidates, or asks first when some already exist.
    @discardableResult
    private func begin(_ candidates: [Candidate], options: DownloadOptions, square: Bool, batchTitle: String?, keepsField: Bool = false) -> [Download] {
        followFolders()
        guard !isAway(saveFolder) else { problem = awayMessage; return [] }
        let duplicates = duplicates(in: candidates, options: options)
        let start = PendingStart(candidates: candidates, duplicates: Set(duplicates.keys), options: options, square: square, batchTitle: batchTitle, keepsField: keepsField)
        guard let first = duplicates.keys.min() else { return queue(start, choice: .keepBoth) }
        pending = start
        var prompt = DuplicatePrompt(
            total: candidates.count, duplicates: duplicates.count,
            firstTitle: candidates[first].title,
            folder: Preferences.saveFolder.lastPathComponent
        )
        if candidates.count == 1 {
            if let copy = duplicates[first]?.track.flatMap({ track($0) }) {
                let folder = URL(fileURLWithPath: copy.path).deletingLastPathComponent()
                if folder.standardizedFileURL.path != Preferences.saveFolder.standardizedFileURL.path {
                    prompt.track = copy.uuid
                    prompt.place = folder.lastPathComponent
                }
            }
        } else {
            prompt.places = Dictionary(grouping: duplicates.values, by: \.place).map { (name: $0.key, count: $0.value.count) }
                .sorted { ($1.count, $0.name) < ($0.count, $1.name) }
        }
        duplicatePrompt = prompt
        return []
    }

    /// Leaves the download and shows the copy that is here already.
    func showDuplicateInCrate() {
        let copy = duplicatePrompt?.track.flatMap { track($0) }
        cancelDuplicates()
        if let copy { showInCrate(copy) }
    }

    /// The person's answer to the duplicate alert. Cancel is `cancelDuplicates()`.
    func resolveDuplicates(_ choice: DuplicateChoice) {
        guard let start = pending else { return }
        pending = nil
        duplicatePrompt = nil
        let made = queue(start, choice: choice)
        if let only = made.first, made.count == 1 { selection = only.uuid }
    }

    /// Leaves everything as it was, with the link still in the field.
    func cancelDuplicates() {
        pending = nil
        duplicatePrompt = nil
    }

    @discardableResult
    private func queue(_ start: PendingStart, choice: DuplicateChoice) -> [Download] {
        let batch = start.batchTitle == nil ? "" : UUID().uuidString
        var made: [Download] = []
        for (index, candidate) in start.candidates.enumerated() {
            let isDuplicate = start.duplicates.contains(index)
            if isDuplicate && choice == .skip { continue }
            let item = Download(
                url: candidate.url, title: candidate.title, thumbnail: candidate.thumbnail,
                durationSeconds: candidate.duration, options: start.options,
                batchID: batch, batchTitle: start.batchTitle ?? "", batchPosition: candidate.position
            )
            item.state = .queued
            item.squareArt = start.square
            item.replacesExisting = isDuplicate && choice == .replace
            item.folderPath = Preferences.saveFolder.path
            context.insert(item)
            made.append(item)
        }
        try? context.save()
        announce(made)
        if start.keepsField { composer.untickSongs() } else { composer.clear(); musicTab = .downloads }
        pump()
        return made
    }

    /// Queues songs found for a set. They land in the Crate as a collection named after the set.
    @discardableResult
    func queueEntries(_ entries: [PlaylistEntry], name: String) -> Int {
        let candidates = entries.enumerated().map { index, entry in
            Candidate(url: LinkParser.parse(entry.url.absoluteString)?.url ?? entry.url, title: entry.title, thumbnail: entry.thumbnail,
                      duration: entry.durationSeconds, position: index, artist: entry.channel ?? "")
        }
        return begin(candidates, options: composer.options, square: false, batchTitle: name).count
    }

    func queueLinks(_ links: [ParsedLink], name: String) {
        let candidates = links.enumerated().map { index, link in
            Candidate(url: link.url, title: link.videoID ?? "Track", thumbnail: nil, duration: nil, position: index)
        }
        _ = begin(candidates, options: composer.options, square: true, batchTitle: name.isEmpty ? "Quick import" : name)
    }

    /// Saves what the composer shows as a new download and starts it.
    @discardableResult
    func startDownloadFromComposer() -> Download? {
        guard case .loaded(let link, let preview) = composer.lookup else { return nil }
        let candidate = Candidate(url: link.url, title: preview.title, thumbnail: preview.thumbnail,
                                  duration: preview.durationSeconds, position: 0)
        let made = begin([candidate], options: composer.options, square: composer.isMusic, batchTitle: nil)
        if let item = made.first { selection = item.uuid }
        return made.first
    }

    /// Saves playlist items as one batch of queued downloads: the ticked ones, or every item when `all` is true.
    /// Returns how many were queued. With duplicates it returns 0 and asks first.
    @discardableResult
    func startBatchFromComposer(all: Bool = false) -> Int {
        guard case .playlist(_, let info) = composer.lookup else { return 0 }
        let chosen = all ? info.availableEntries : composer.chosenEntries
        guard !chosen.isEmpty else { return 0 }
        let candidates = chosen.enumerated().map {
            Candidate(url: $0.element.url, title: $0.element.title, thumbnail: $0.element.thumbnail,
                      duration: $0.element.durationSeconds, position: $0.offset, artist: $0.element.channel ?? "")
        }
        return begin(candidates, options: composer.options, square: composer.isMusic, batchTitle: info.title).count
    }

    /// Downloads one song from the search results.
    func download(_ song: FoundSong) { downloadFound([song]) }

    /// Downloads songs from the search results. The results stay up.
    @discardableResult
    func downloadFound(_ songs: [FoundSong], batchTitle: String? = nil) -> [Download] {
        let candidates = songs.enumerated().map {
            Candidate(url: $0.element.link, title: $0.element.fullName, thumbnail: $0.element.cover,
                      duration: $0.element.seconds, position: $0.offset, shortTitle: $0.element.title, artist: $0.element.artist)
        }
        return begin(candidates, options: composer.options, square: true, batchTitle: batchTitle, keepsField: true)
    }

    /// Opens the page with the cursor in the search field.
    func beginSongSearch() {
        sidebar = .home
        composer.focusRequests += 1
    }

    /// The Download command: one song, the chosen items of a playlist, or the ticked songs. Words that are not searched yet are searched.
    func startFromComposer() {
        if composer.needsSearch { composer.lookUpNow(); return }
        if composer.hasResults { if composer.canDownload { downloadFound(composer.songsToDownload) }; return }
        if case .playlist = composer.lookup {
            // Nothing ticked yet: open the list so the person can choose.
            if composer.selection.count == 0 { composer.showsItems = true } else { startBatchFromComposer() }
        } else { startDownloadFromComposer() }
    }

    // MARK: Queue

    /// Starts as many waiting downloads as the limit allows.
    func pump() {
        guard !tools.isUpdating else { return }
        followFolders()
        let all = (try? context.fetch(FetchDescriptor<Download>(sortBy: [SortDescriptor(\.createdAt), SortDescriptor(\.batchPosition)]))) ?? []
        let states = all.map { (id: $0.uuid, state: $0.state) }
        let planner = QueuePlanner(limit: Preferences.concurrentDownloads)
        let ids = Set(planner.next(states: states, paused: queuePaused))
        // The cap is for all downloads together, so each running one gets an equal part.
        let parallel = engine.runningCount + all.filter { ids.contains($0.uuid) && !engine.isRunning($0) }.count
        let rate = SpeedLimit.argument(totalKilobytesPerSecond: Preferences.speedLimit, parallel: parallel)
        for download in all where ids.contains(download.uuid) {
            if isAway(download.folder) {
                download.state = .failed
                download.errorMessage = awayMessage
                continue
            }
            engine.start(download, tools: tools, saveFolder: download.folder, rateLimit: rate, context: context)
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

    /// Downloads that stopped because Segue quit.
    var interruptedDownloads: [Download] {
        let raw = DownloadState.interrupted.rawValue
        return (try? context.fetch(FetchDescriptor<Download>(predicate: #Predicate { $0.stateRaw == raw }))) ?? []
    }

    /// Downloads that would be lost by quitting now.
    var activeDownloadCount: Int {
        ((try? context.fetch(FetchDescriptor<Download>())) ?? []).filter { $0.state.isActive }.count
    }

    /// Puts every download that stopped when Segue quit back in the queue.
    func resumeInterrupted() {
        requeue(interruptedDownloads)
    }

    /// Puts every failed or interrupted item of a batch back in the queue.
    func resumeBatch(_ batch: String) {
        let items = ((try? context.fetch(FetchDescriptor<Download>())) ?? []).filter { $0.batchID == batch }
        let unfinished = Set(RetryPlanner.unfinished(in: items.map { (id: $0.uuid, state: $0.state) }))
        requeue(items.filter { unfinished.contains($0.uuid) })
    }

    private func requeue(_ downloads: [Download]) {
        for download in downloads {
            download.state = .queued
            download.progress = 0
            download.errorMessage = ""
        }
        try? context.save()
        pump()
    }

    /// Puts a link in the field and looks it up. Used by drop, the Dock icon, and the segue:// scheme.
    func addLink(_ text: String) {
        sidebar = .home
        composer.text = text
        composer.lookUpNow()
    }

    /// Puts the clipboard's link in the field and looks it up.
    func pasteLink() {
        sidebar = .home
        guard let text = NSPasteboard.general.string(forType: .string) else { return }
        if MusicLinks.batch(text).count > 1 { batchText = text; showsBatch = true; return }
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

    /// Removes an entry from the list. The file stays unless `trashFile` is true, and then it goes to the Trash.
    /// A download that is still active is left alone: cancel it first.
    func remove(_ download: Download, trashFile: Bool) {
        guard !download.state.isActive else { return }
        if trashFile, let url = download.fileURL, FileManager.default.fileExists(atPath: url.path) {
            if let match = tracks.first(where: { $0.path == url.path }),
               case let used = uses(of: match), !used.isEmpty {
                problem = "This file is used in \(used.joined(separator: ", ")). Remove it there before moving it to Trash."
                return
            }
            do { try FileManager.default.trashItem(at: url, resultingItemURL: nil) }
            catch { problem = error.localizedDescription; return }
        }
        if selection == download.uuid { selection = nil }
        context.delete(download)
        try? context.save()
    }

    /// Whether anything on the list has ended, so Clear Finished has something to do.
    var hasFinished: Bool {
        ((try? context.fetch(FetchDescriptor<Download>())) ?? []).contains { !$0.state.isActive }
    }

    /// Takes every ended download (done, failed, cancelled) off the list. Files stay where they are.
    /// Running and waiting downloads are left alone. Returns how many rows went.
    @discardableResult
    func clearFinished() -> Int {
        let ended = ((try? context.fetch(FetchDescriptor<Download>())) ?? []).filter { !$0.state.isActive }
        for download in ended {
            if selection == download.uuid { selection = nil }
            context.delete(download)
        }
        try? context.save()
        return ended.count
    }

    /// Adds a new queued download for the same link and choices.
    @discardableResult
    func downloadAgain(_ download: Download) -> Download? {
        guard let url = URL(string: download.urlString) else { return nil }
        let again = Download(url: url, title: download.title, thumbnail: download.thumbnailURL,
                             durationSeconds: download.durationSeconds, options: download.options)
        again.state = .queued
        again.squareArt = download.squareArt
        again.folderPath = Preferences.saveFolder.path
        context.insert(again)
        try? context.save()
        selection = again.uuid
        announce([again])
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

    /// Keep the Downloader up to date by itself. On unless switched off.
    static var autoUpdate: Bool {
        get { Store.isOverridden ? testAutoUpdate : (UserDefaults.standard.object(forKey: "tools.autoUpdate") as? Bool ?? true) }
        set { if Store.isOverridden { testAutoUpdate = newValue } else { UserDefaults.standard.set(newValue, forKey: "tools.autoUpdate") } }
    }
    static var testAutoUpdate = true
    /// Play Next in the Crate. On unless switched off. Tests leave the saved value alone.
    static var playsNext: Bool {
        get { Store.isOverridden ? true : (UserDefaults.standard.object(forKey: "crate.playsNext") as? Bool ?? true) }
        set { if !Store.isOverridden { UserDefaults.standard.set(newValue, forKey: "crate.playsNext") } }
    }
    /// The tab of the Mix Finder. Tests keep it in memory only.
    static var finderTab: FinderTab = Store.isOverridden ? .safe : FinderTab(rawValue: UserDefaults.standard.string(forKey: "mixFinder.tab") ?? "") ?? .safe {
        didSet { if !Store.isOverridden { UserDefaults.standard.set(finderTab.rawValue, forKey: "mixFinder.tab") } }
    }
    /// A hot cue goes on the nearest beat. On unless switched off.
    static var snapsCues: Bool = Store.isOverridden || UserDefaults.standard.object(forKey: "cues.snap") as? Bool ?? true {
        didSet { if !Store.isOverridden { UserDefaults.standard.set(snapsCues, forKey: "cues.snap") } }
    }
    /// The library file from rekordbox. A bookmark follows it after a rename. Tests keep it in memory only.
    static var rekordboxLibrary: Data? = Store.isOverridden ? nil : UserDefaults.standard.data(forKey: "rekordbox.library") {
        didSet { if !Store.isOverridden { UserDefaults.standard.set(rekordboxLibrary, forKey: "rekordbox.library") } }
    }
    /// Cues that Segue suggested go into the export too. On unless switched off.
    static var exportsSuggestions: Bool = Store.isOverridden || UserDefaults.standard.object(forKey: "rekordbox.suggestions") as? Bool ?? true {
        didSet { if !Store.isOverridden { UserDefaults.standard.set(exportsSuggestions, forKey: "rekordbox.suggestions") } }
    }
    /// The bundle id of the browser for links. Nil is the Mac's default. Tests keep it in memory only.
    static var browser: String? = Store.isOverridden ? nil : UserDefaults.standard.string(forKey: "links.browser") {
        didSet { if !Store.isOverridden { UserDefaults.standard.set(browser, forKey: "links.browser") } }
    }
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

    /// Watched Folders. Tests keep it in memory only.
    static var watchedFolder: WatchedFolder? = Store.isOverridden ? nil
        : UserDefaults.standard.data(forKey: "crate.watchedFolder").flatMap({ try? JSONDecoder().decode(WatchedFolder.self, from: $0) }) {
        didSet { if !Store.isOverridden { UserDefaults.standard.set(watchedFolder.flatMap { try? JSONEncoder().encode($0) }, forKey: "crate.watchedFolder") } }
    }

    /// Missing songs the person closed the line about. Tests keep them in memory only.
    static var hiddenMissing: Set<UUID> = Store.isOverridden ? []
        : Set((UserDefaults.standard.stringArray(forKey: "crate.hiddenMissing") ?? []).compactMap(UUID.init)) {
        didSet { if !Store.isOverridden { UserDefaults.standard.set(hiddenMissing.map(\.uuidString), forKey: "crate.hiddenMissing") } }
    }

    /// The most Segue downloads together, in KB/s. 0 is no cap.
    static var speedLimit: Int {
        get { Store.isOverridden ? testSpeedLimit : UserDefaults.standard.integer(forKey: "downloads.speedLimit") }
        set { if Store.isOverridden { testSpeedLimit = newValue } else { UserDefaults.standard.set(newValue, forKey: "downloads.speedLimit") } }
    }
    static var testSpeedLimit = 0

    /// A folder the person chose. Tests keep it in memory only.
    static var chosenFolder: URL? = Store.isOverridden ? nil
        : UserDefaults.standard.string(forKey: "saveFolder").map { URL(fileURLWithPath: $0, isDirectory: true) }

    static func chooseSaveFolder(_ url: URL?) {
        chosenFolder = url
        if !Store.isOverridden { UserDefaults.standard.set(url?.path, forKey: "saveFolder") }
    }

    /// Every folder in use with its bookmark, by path (FolderTrail.swift). Tests keep it in memory only.
    static var folderTrail: [String: FolderMark] = Store.isOverridden ? [:]
        : UserDefaults.standard.data(forKey: "folders.trail").flatMap({ try? JSONDecoder().decode([String: FolderMark].self, from: $0) }) ?? [:] {
        didSet { if !Store.isOverridden { UserDefaults.standard.set(try? JSONEncoder().encode(folderTrail), forKey: "folders.trail") } }
    }

    /// Folders used lately, newest first. Tests keep them in memory only.
    static var recentFolders: [String] = Store.isOverridden ? [] : (UserDefaults.standard.stringArray(forKey: "downloads.recentFolders") ?? []) {
        didSet { if !Store.isOverridden { UserDefaults.standard.set(recentFolders, forKey: "downloads.recentFolders") } }
    }

    /// The chosen folder, else SEGUE_SAVE_DIR (tests), else ~/Downloads/Segue.
    static var saveFolder: URL {
        if let chosenFolder { return chosenFolder }
        if let path = ProcessInfo.processInfo.environment["SEGUE_SAVE_DIR"], !path.isEmpty {
            return URL(fileURLWithPath: path, isDirectory: true)
        }
        return URL.downloadsDirectory.appending(path: "Segue", directoryHint: .isDirectory)
    }
}

enum LearnSection: String, CaseIterable, Identifiable {
    case deck, drills, glossary
    var id: String { rawValue }
    var title: String {
        switch self {
        case .deck: "Deck"
        case .drills: "Drills"
        case .glossary: "Glossary"
        }
    }
}
