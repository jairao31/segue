import AppKit
import IOKit.pwr_mgt
import SwiftData
import SwiftUI
import SegueKit

/// Screenshot mode for agents.
///   APP_STORE=/tmp/test.store APP_SNAPSHOT=/tmp/shots ~/Applications/Segue.app/Contents/MacOS/Segue
/// writes <page>-light.png and <page>-dark.png for every sidebar page, and
/// settings-<tab>-light.png and settings-<tab>-dark.png for every Settings tab, then quits.
/// Each PNG gets a <page>-<mode>-layout.json with the grid probes (tools/check-layout.swift).
/// APP_SNAPSHOT_PAGES=home,tools-setup limits the pages. Add "settings" to include Settings.
/// APP_SEED=0 APP_SNAPSHOT_PAGES=first-download tools/snap.sh checks the first download of a fresh app.
/// Add APP_ACCENT=<id> to see the pages in another accent.
enum Snapshot {
    static func runIfRequested(model: AppModel, openSettings: OpenSettingsAction) {
        let env = ProcessInfo.processInfo.environment
        guard let dir = env["APP_SNAPSHOT"], !dir.isEmpty else { return }
        // Snapshots never run against the real database.
        guard Store.isOverridden else {
            print("SNAPSHOT refused: set APP_STORE to a file in /tmp")
            NSApp.terminate(nil)
            return
        }
        let only = env["APP_SNAPSHOT_PAGES"].map { Set($0.split(separator: ",").map(String.init)) }
        Task {
            // A sleeping display gives screencapture nothing. Declaring user
            // activity wakes it; the assertion keeps it on until the run quits.
            var activity: IOPMAssertionID = 0
            IOPMAssertionDeclareUserActivity("Snapshots" as CFString, kIOPMUserActiveLocal, &activity)
            var awake: IOPMAssertionID = 0
            IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
                                        IOPMAssertionLevel(kIOPMAssertionLevelOn), "Snapshots" as CFString, &awake)
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            try? await Task.sleep(for: .seconds(1.5))
            var before: NSRect?
            // APP_SNAPSHOT_SIZE=760x560 shows the pages in a small window.
            if let size = env["APP_SNAPSHOT_SIZE"]?.split(separator: "x").compactMap({ Double($0) }), size.count == 2 {
                // The window's size is saved for the next launch, the real app's too, so put it back at the end.
                let window = NSApp.windows.first { $0.isVisible && $0.canBecomeMain }
                if let window { before = window.frame }
                window?.setContentSize(NSSize(width: size[0], height: size[1]))
                try? await Task.sleep(for: .seconds(0.5))
            }
            // Needs an empty store (no APP_SEED): the first download of a fresh app, three times over.
            if only?.contains("first-download") == true {
                await firstDownload(model, dir: dir)
            }
            // A Crate of 1,800 songs, like a real one: search, select, and clear the search without a freeze.
            if only?.contains("crate-search") == true {
                await crateSearch(model, dir: dir)
            }
            if only?.contains("home-scroll") == true { await homeScroll(model, dir: dir) }
            // What the live name costs: the same page and song, with and without the sidebar.
            if only?.contains("name-cost") == true { await nameCost(model) }
            if only?.contains("deck-cost") == true { await deckCost(model) }
            if only?.contains("player-cost") == true { await playerCost(model) }
            if model.hasTracks { model.suggestions.setForTesting(sampleShelves) }
            // Takes the whole screen for a few seconds, so only when asked for by name.
            if only?.contains("full-screen") == true { await fullScreen(model, dir: dir) }
            for mode in ["light", "dark"] {
                NSApp.appearance = NSAppearance(named: mode == "light" ? .aqua : .darkAqua)
                for page in SidebarItem.allCases where only?.contains(page.rawValue) ?? true {
                    if page == .practice, let a = model.tracks.first(where: { $0.title == "Midnight Drive" }),
                       let b = model.tracks.first(where: { $0.title == "Glass Rooms" }) {
                        model.coach(a,b)
                        try? model.player.load(a, at: 86, autoPlay: false)
                    } else { model.player.close() }
                    model.sidebar = page
                    try? await Task.sleep(for: .seconds(page == .studio ? 2.8 : page == .practice ? 1.6 : 0.8))
                    capture(to: "\(dir)/\(page.rawValue)-\(mode).png")
                    if page == .home {
                        model.musicTab = .downloads
                        try? await Task.sleep(for: .seconds(0.8))
                        capture(to: "\(dir)/downloads-\(mode).png")
                        model.musicTab = .forYou
                        model.suggestions.setForTesting([], problem: "Unable to reach YouTube Music. Check your internet connection and try again.")
                        try? await Task.sleep(for: .seconds(0.8))
                        capture(to: "\(dir)/suggestions-offline-\(mode).png")
                        model.suggestions.setForTesting(sampleShelves)
                        if let song = sampleShelves.first?.songs[1] {
                            for (name, state) in [("song-playing", SongPreview.State.playing), ("song-unplayable", .failed("Unable to play this song. Check your internet connection and try again."))] {
                                model.songPreview.setForTesting(song, state, time: 74)
                                try? await Task.sleep(for: .seconds(0.8))
                                capture(to: "\(dir)/\(name)-\(mode).png")
                            }
                            if let running = ((try? model.context.fetch(FetchDescriptor<Download>())) ?? []).first(where: { $0.state == .downloading }) {
                                // A card and the player with a download that runs.
                                let link = running.urlString, made = running.createdAt
                                running.urlString = song.link.absoluteString
                                running.createdAt = .now.addingTimeInterval(60)
                                model.songPreview.setForTesting(song, .playing, time: 74)
                                try? await Task.sleep(for: .seconds(0.8))
                                capture(to: "\(dir)/song-downloading-\(mode).png")
                                running.urlString = link
                                running.createdAt = made
                            }
                            model.songPreview.setForTesting(song, .playing, time: 74)
                            for moved in [false, true] {
                                model.saveNotice = SaveNotice(downloads: [], title: "“Tala Wren - Night Ferry”", folder: URL(fileURLWithPath: "/Music/House", isDirectory: true), moved: moved)
                                try? await Task.sleep(for: .seconds(0.8))
                                capture(to: "\(dir)/save-\(moved ? "moved" : "notice")-\(mode).png")
                            }
                            model.saveNotice = nil
                            model.songPreview.close()
                        }
                    }
                    if page == .guide {
                        for topic in Guide.topics.dropFirst() {
                            model.showGuide(topic.id)
                            try? await Task.sleep(for: .seconds(0.5))
                            capture(to: "\(dir)/guide-\(topic.id)-\(mode).png")
                        }
                        for (name, words) in [("search", "folder"), ("nothing", "zebra")] {
                            model.guideSearch = words
                            try? await Task.sleep(for: .seconds(0.5))
                            capture(to: "\(dir)/guide-\(name)-\(mode).png")
                        }
                        model.showGuide(Guide.start)
                    }
                    if page == .learn {
                        for section in [LearnSection.drills, .glossary] {
                            model.learnSection = section
                            if section == .drills { model.learnDrill = "key-safe"; model.pickPracticePair(showCrate: false); model.sidebar = .learn }
                            try? await Task.sleep(for: .seconds(0.8))
                            capture(to: "\(dir)/learn-\(section.rawValue)-\(mode).png")
                        }
                        model.learnSection = .deck
                        // The controller in use: both decks play, a bass swap is half done, and pads and lights are on.
                        let deck = model.deckPanel
                        for id in ["left.play", "right.play", "left.exit", "right.sync", "left.pad1", "left.pad2", "right.padfx", "mixer.ch2.hpcue", "mixer.fxonoff"] { deck.press(id); deck.release(id) }
                        deck.set("mixer.ch1.trim", to: 1); deck.set("mixer.ch2.fader", to: 0.55); deck.set("mixer.crossfader", to: 0.3)
                        deck.set("right.tempo", to: 0.3); deck.set("mixer.ch2.cfx", to: 0.8); deck.set("mixer.ch1.low", to: 0.15)
                        try? await Task.sleep(for: .seconds(0.8))
                        capture(to: "\(dir)/learn-moved-\(mode).png")
                        deck.isShiftKeyDown = true; deck.choose("left.sync")
                        try? await Task.sleep(for: .seconds(0.8))
                        capture(to: "\(dir)/learn-shift-\(mode).png")
                        deck.isShiftKeyDown = false; deck.resetAll()
                    }
                }
                if only == nil || only?.contains("tools-setup") == true {
                    model.showSetupPreview = true
                    try? await Task.sleep(for: .seconds(0.8))
                    capture(to: "\(dir)/tools-setup-\(mode).png")
                    model.showSetupPreview = false
                    try? await Task.sleep(for: .seconds(0.5))
                }
            }
            if only == nil || only?.contains("playlist-sheet") == true, case .playlist = model.composer.lookup {
                model.sidebar = .home
                for mode in ["light", "dark"] {
                    NSApp.appearance = NSAppearance(named: mode == "light" ? .aqua : .darkAqua)
                    model.composer.showsItems = true
                    try? await Task.sleep(for: .seconds(1))
                    let main = NSApp.windows.first { $0.canBecomeMain && !$0.isSheet }
                    capture(to: "\(dir)/playlist-sheet-\(mode).png", window: main?.attachedSheet ?? main)
                    model.composer.showsItems = false
                    try? await Task.sleep(for: .seconds(0.6))
                }
            }
            if only == nil || only?.contains("duplicate-alert") == true {
                model.sidebar = .home
                for mode in ["light", "dark"] {
                    NSApp.appearance = NSAppearance(named: mode == "light" ? .aqua : .darkAqua)
                    for (name, place) in [("duplicate-alert", nil), ("duplicate-elsewhere", "House")] as [(String, String?)] {
                        model.duplicatePrompt = AppModel.DuplicatePrompt(total: 1, duplicates: 1, firstTitle: "Neon Harbour", folder: "Segue", place: place)
                        try? await Task.sleep(for: .seconds(1))
                        let main = NSApp.windows.first { $0.canBecomeMain && !$0.isSheet }
                        capture(to: "\(dir)/\(name)-\(mode).png", window: main)
                        model.duplicatePrompt = nil
                        try? await Task.sleep(for: .seconds(0.6))
                    }
                    model.duplicatePrompt = AppModel.DuplicatePrompt(total: 60, duplicates: 14, firstTitle: "Neon Harbour", folder: "Segue",
                                                                     places: [("Melodic", 9), ("Trance & Progressive", 4), ("House", 1)])
                    try? await Task.sleep(for: .seconds(1))
                    capture(to: "\(dir)/duplicate-list-\(mode).png", window: NSApp.windows.first { $0.canBecomeMain && !$0.isSheet })
                    model.duplicatePrompt = nil
                    try? await Task.sleep(for: .seconds(0.6))
                }
            }
            if only == nil || only?.contains("tidy-sheet") == true {
                model.sidebar = .crate
                for mode in ["light", "dark"] {
                    NSApp.appearance = NSAppearance(named: mode == "light" ? .aqua : .darkAqua)
                    for tab in TidyTab.allCases {
                        model.tidyTab = tab
                        model.showsTidy = true
                        try? await Task.sleep(for: .seconds(1))
                        let main = NSApp.windows.first { $0.canBecomeMain && !$0.isSheet }
                        capture(to: "\(dir)/tidy-\(tab.rawValue)-\(mode).png", window: main?.attachedSheet ?? main)
                        model.showsTidy = false
                        try? await Task.sleep(for: .seconds(0.6))
                    }
                }
            }
            // Sheets that open from a flag on the model.
            let sheets: [(String, SidebarItem, () -> Void, () -> Void)] = [
                ("track-picker", .practice, {
                    if let a = model.tracks.first(where: { $0.title == "Midnight Drive" }), let b = model.tracks.first(where: { $0.title == "Glass Rooms" }) { model.coach(a, b) }
                    model.pickingDeck = .b
                }, { model.pickingDeck = nil }),
                ("batch-editor", .crate, { model.crateMulti = Set(model.tracks.prefix(5).map(\.uuid)); model.showsBatchEditor = true },
                 { model.showsBatchEditor = false; model.crateMulti = [] }),
                ("crate-playing", .crate, { if let a = model.tracks.first(where: { $0.title == "Midnight Drive" }) { try? model.player.load(a, at: 86, autoPlay: false) } }, { model.player.close() }),
                // Suggested cues, one of the person's own, and the drop open for a new name.
                ("hot-cues", .crate, { sampleCues(model) }, { model.player.close(); clearCues(model) }),
                // The time under the pointer, up close and on the whole song: near the end its time stands at the left.
                ("hot-cues-pointer-close", .crate, { sampleCues(model); moveUnderPointer(x: 250, y: 330) }, { model.player.close(); clearCues(model); NSApp.windows.first { $0.canBecomeMain && !$0.isSheet }?.center() }),
                ("hot-cues-pointer", .crate, { sampleCues(model); moveUnderPointer(x: 30, y: 440) }, { model.player.close(); clearCues(model); NSApp.windows.first { $0.canBecomeMain && !$0.isSheet }?.center() }),
                // The question before suggestions replace the person's own cues.
                ("hot-cues-ask", .crate, { sampleCues(model); model.cueQuestion = model.selectedTrack.map { CueQuestion(song: $0.uuid, letters: ["B", "C"], places: []) } },
                 { model.cueQuestion = nil; model.player.close(); clearCues(model) }),
                // Every song with its cues in the list, without and with the panel beside it.
                ("crate-cues", .crate, { sampleListCues(model); model.showsMixFinder = false }, { model.showsMixFinder = true; clearCues(model) }),
                ("crate-cues-panel", .crate, { sampleListCues(model); sampleCues(model, changed: true) }, { model.player.close(); clearCues(model) }),
                ("crate-own-cues", .crate, { sampleListCues(model); model.shelf = .ownCues }, { model.shelf = .all; clearCues(model) }),
                ("hot-cues-empty", .crate, { model.crateSelection = model.tracks.first { $0.title == "Untitled 4" }?.uuid; model.finderTab = .cues; model.snapsCues = false }, { model.snapsCues = true; clearCues(model) }),
                ("export", .crate, { sampleCues(model); sampleRekordbox(model); model.rekordboxScope = .crate; model.showsRekordboxExport = true },
                 { model.showsRekordboxExport = false; Preferences.rekordboxLibrary = nil; model.player.close(); clearCues(model) }),
                ("export-first", .crate, { sampleFolders(model); model.crateFolder = "House"; model.beginRekordboxExport() },
                 { model.showsRekordboxExport = false; model.watched = nil; model.crateFolders = []; model.resetCrateFilter() }),
                ("export-done", .crate, { model.beginRekordboxExport(); model.rekordboxDone = Rekordbox.Done(songs: 1_248, cues: 6_934, left: 37, playlists: ["Segue - Melodic & Progressive Mix"]) },
                 { model.showsRekordboxExport = false; model.rekordboxDone = nil }),
                ("studio-playing", .studio, { if let a = model.tracks.first(where: { $0.title == "Midnight Drive" }) { try? model.player.load(a, at: 86, autoPlay: false) } }, { model.player.close() }),
                ("export-done-crate", .crate, { model.beginRekordboxExport(); model.rekordboxDone = Rekordbox.Done(songs: 158, cues: 919, left: 0, playlists: ["Hindi Mix", "Hip-Hop, R&B & Pop Mix", "House Mix", "Melodic & Progressive Mix"]) },
                 { model.showsRekordboxExport = false; model.rekordboxDone = nil }),
                ("export-crate", .crate, { sampleFolders(model); model.rekordboxScope = .crate; model.rekordboxDone = nil; model.showsRekordboxExport = true },
                 { model.showsRekordboxExport = false; model.watched = nil; model.crateFolders = []; model.resetCrateFilter() }),
                // Long titles must not push Your progress below the mix.
                ("studio-long-titles", .studio, { renameNext(model, "Kaz James - Sun Is Shining on the Longest Day of the Year (Extended Mix)", "Me Roar All Night Long (Format:B Remix, 2026 Remaster)") },
                 { renameNext(model, nil, nil) }),
                // The name moves only while a song plays, so this one really plays, without sound.
                ("name-live", .studio, { playMuted(model) }, { model.player.close(); model.player.volume = 0.7 }),
                ("full-player", .studio, { playMuted(model); model.fullPlayer.open() }, { model.player.close(); model.player.volume = 0.7 }),
                ("full-player-paused", .crate, {
                    guard let song = model.tracks.first(where: { $0.title == "Glass Rooms" }) else { return }
                    titles = [(song, song.title)]
                    song.title = "The Long Name Orchestra and Friends on the Longest Day of the Year (Extended Closing Mix)"
                    try? model.player.load(song, at: 86, autoPlay: false)
                    model.fullPlayer.open()
                }, { model.player.close(); renameNext(model, nil, nil) }),
                // The folders beside the songs, with a long name.
                ("crate-folder", .crate, {
                    sampleFolders(model); model.crateFolder = "House"
                    if let song = model.tracks.first(where: { $0.title == "Backseat" }) { try? model.player.load(song, at: 60, autoPlay: false) }
                }, { model.player.close(); model.watched = nil; model.crateFolders = []; model.resetCrateFilter() }),
                // Home without a link, for the whole Crate and for one folder.
                ("home-for-you", .home, { sampleFolders(model); model.composer.clear() }, { model.watched = nil; model.crateFolders = [] }),
                // What Refresh and the first load show.
                ("home-loading", .home, { sampleFolders(model); model.composer.clear(); model.suggestions.begin(for: nil) }, { model.suggestions.end(for: nil); model.watched = nil; model.crateFolders = [] }),
                ("home-folder", .home, {
                    sampleFolders(model); model.composer.clear()
                    var shelves = sampleShelves
                    shelves[0] = Suggestions.Shelf(id: "picked", title: "Goes with Your House Folder", detail: "New songs like the ones in it", songs: shelves[0].songs)
                    model.suggestions.setForTesting(shelves, folder: "House")
                    model.suggestions.folder = "House"
                }, { model.suggestions.folder = nil; model.watched = nil; model.crateFolders = [] }),
                ("crate-folders", .crate, { sampleFolders(model) }, { model.watched = nil; model.crateFolders = [] }),
                // The menu above the list has them when the column is hidden or has no room.
                ("crate-folder-menu", .crate, { sampleFolders(model); model.showsCrateFolders = false; model.crateFolder = model.crateFolders.last },
                 { model.watched = nil; model.crateFolders = []; model.showsCrateFolders = true; model.resetCrateFilter() }),
                ("more-like", .home, {
                    guard let track = model.tracks.first(where: { $0.title == "Midnight Drive" }) else { return }
                    var page = OpenPage(collection: FoundCollection(id: "like-seed", title: "More Like “Midnight Drive”", detail: track.artist))
                    page.songs = sampleShelves[0].songs
                    page.isLoading = false
                    page.track = track.uuid
                    page.cameFrom = .crate
                    model.composer.pages = [page]
                }, { model.composer.clear() }),
                ("crate-filters", .crate, { model.collection = "Stub Set at the Lake, Extended Closing Hours"; model.wheelKey = CamelotKey("8A") }, { model.resetCrateFilter() }),
                ("crate-today", .crate, {
                    let midnight = Calendar.current.startOfDay(for: .now)
                    for (index, track) in model.tracks.enumerated() where index % 3 != 0 { track.addedAt = midnight.addingTimeInterval(-3600) }
                    model.shelf = .today
                }, { model.tracks.forEach { $0.addedAt = .now }; model.resetCrateFilter() }),
                ("crate-today-empty", .crate, {
                    let midnight = Calendar.current.startOfDay(for: .now)
                    model.tracks.forEach { $0.addedAt = midnight.addingTimeInterval(-3600) }
                    model.shelf = .today
                }, { model.tracks.forEach { $0.addedAt = .now }; model.resetCrateFilter() }),
                ("crate-long-title", .crate, {
                    guard let track = model.tracks.first(where: { $0.title == "Untitled 4" }) else { return }
                    track.title = "“Church” Visualizer - The Long Name Orchestra and Friends (Extended Closing Mix)"
                    model.crateSelection = track.uuid
                }, { model.tracks.first { $0.title.hasPrefix("“Church”") }?.title = "Untitled 4"; model.crateSelection = model.tracks.first { $0.title == "Midnight Drive" }?.uuid }),
                ("crate-multi", .crate, { model.crateMulti = Set(model.tracks.prefix(5).map(\.uuid)); model.crateSelection = nil }, { model.crateMulti = [] }),
                ("missing-songs", .crate, { model.missing = MissingTracks(removable: Set(model.tracks.prefix(5).map(\.uuid)), kept: 2) }, { model.missing = MissingTracks() }),
                ("missing-removed", .crate, { model.removedMissing = model.tracks.prefix(5).map { $0.copy() } }, { model.removedMissing = [] }),
                ("missing-ask", .crate, { model.missing = MissingTracks(removable: Set(model.tracks.prefix(5).map(\.uuid)), kept: 2); model.asksToRemoveMissing = true },
                 { model.asksToRemoveMissing = false; model.missing = MissingTracks() }),
                ("crate-busy", .crate, { model.crateStatus = "Analysing 197 of 549…" }, { model.crateStatus = nil }),
                // The selected track stays in place while the matches under it scroll.
                ("crate-scrolled", .crate, { scrollMixFinder(to: 400) }, { scrollMixFinder(to: 0) }),
                // The button that brings the sidebar back sits over the page.
                ("sidebar-hidden", .home, { model.showsSidebar = false }, { model.showsSidebar = true }),
                ("crate-wide", .crate, { model.showsSidebar = false }, { model.showsSidebar = true }),
                ("name-playlist", .playlists, { model.beginNewPlaylist() }, { model.playlistNaming = nil }),
                ("track-editor", .crate, { model.editingTrack = model.tracks.first { $0.title == "Midnight Drive" } }, { model.editingTrack = nil }),
                ("playlist", .playlists, { model.playlistID = model.playlists.first?.uuid }, { model.playlistID = nil }),
                ("crate-good-mixes", .crate, { model.crateSelection = model.tracks.first { $0.title == "Midnight Drive" }?.uuid }, {}),
                ("good-with", .crate, { model.goodMixFor = model.selectedTrack }, { model.goodMixFor = nil }),
                // A name typed in the list, a folder that is there already, and the windows that ask for one.
                ("new-folder", .crate, { sampleFolders(model); model.newFolderPlace = .crate; typeWords("Afro House") }, { model.newFolderPlace = nil; model.watched = nil; model.crateFolders = [] }),
                ("new-folder-taken", .crate, { sampleFolders(model); model.newFolderPlace = .crate; typeWords(model.crateFolders.first ?? "") }, { model.newFolderPlace = nil; model.watched = nil; model.crateFolders = [] }),
                ("new-folder-save", .home, { sampleFolders(model); model.askForNewFolder(); typeWords("Afro House") }, { model.folderRequest = nil; model.watched = nil; model.crateFolders = [] }),
                ("move-songs", .crate, { sampleFolders(model); model.folderRequest = FolderRequest(job: .move(model.tracks.prefix(4).map(\.uuid))) }, { model.folderRequest = nil; model.watched = nil; model.crateFolders = [] }),
                ("moved-songs", .crate, {
                    sampleFolders(model)
                    model.movedSongs = MovedSongs(moves: model.tracks.prefix(4).map { MovedSongs.Move(song: $0.uuid, from: $0.path, to: $0.path) }, folder: model.crateFolders.last ?? "")
                }, { model.movedSongs = nil; model.watched = nil; model.crateFolders = [] }),
                ("watched-folders-new", .crate, {
                    sampleFolders(model)
                    model.showsWatchedFolders = true
                    // The button is pressed once the sheet is open.
                    Task { try? await Task.sleep(for: .milliseconds(500)); model.newFolderPlace = .watchedFolders; typeWords("Afro House") }
                }, { model.showsWatchedFolders = false; model.watched = nil; model.crateFolders = [] }),
                ("watched-folders", .crate, { model.showsWatchedFolders = true }, { model.showsWatchedFolders = false }),
                ("song-search", .home, {
                    let all = (try? model.context.fetch(FetchDescriptor<Download>())) ?? []
                    let running = all.first { $0.state == .downloading && LinkParser.parse($0.urlString)?.videoID != nil }
                    let owned = model.tracks.first { $0.title == "Midnight Drive" }
                    var songs = [FoundSong(id: "seedfound1", title: "Midnight Drive", artist: owned?.artist ?? "", album: "Night Label", seconds: owned?.durationSeconds)]
                    if let running, let id = LinkParser.parse(running.urlString)?.videoID { songs.append(FoundSong(id: id, title: running.title.components(separatedBy: " - ").last ?? "", artist: "Nova Lane", album: "Glass", seconds: 251)) }
                    songs += [
                        FoundSong(id: "seedfound3", title: "Midnight Drive (Extended Mix)", artist: "Nova Lane, Pier 9", album: "Midnight Drive (Remixes)", seconds: 384),
                        FoundSong(id: "seedfound4", title: "Midnight", artist: "Cassia Rowe", album: "Low Tide", seconds: 198, isExplicit: true),
                        FoundSong(id: "seedfound5", title: "Driving After Midnight With the Windows Down and the Radio Up All the Way to the Coast", artist: "The Long Name Orchestra", album: "An Album Title That Also Goes On for Quite Some Time", seconds: 3_725),
                        FoundSong(id: "seedfound6", title: "Title Only"),
                    ]
                    model.composer.setLookupForTesting(.songs("midnight drive", songs), text: "midnight drive")
                    model.composer.toggleSong("seedfound3")
                    model.composer.toggleSong("seedfound4")
                }, { model.composer.clear() }),
                ("album-search", .home, {
                    model.composer.searchKind = .albums
                    model.composer.setLookupForTesting(.collections("nova lane", sampleAlbums), text: "nova lane")
                }, { model.composer.clear(); model.composer.searchKind = .songs }),
                ("artist-page", .home, {
                    model.composer.searchKind = .artists
                    let artist = FoundCollection(id: "UCseed", title: "Nova Lane", detail: "Artist • 38M monthly audience")
                    model.composer.setLookupForTesting(.collections("nova lane", [artist]), text: "nova lane")
                    var page = OpenPage(collection: artist)
                    page.songs = sampleShelves[0].songs
                    page.albums = sampleAlbums
                    page.more = MoreResults(token: "seed", place: .browse)
                    page.isLoading = false
                    model.composer.pages = [page]
                }, { model.composer.clear(); model.composer.searchKind = .songs }),
                ("playlist-page", .home, {
                    model.composer.searchKind = .playlists
                    let list = FoundCollection(id: "VLseed", title: "Progressive House Party", detail: "YouTube Music • 12 songs")
                    model.composer.setLookupForTesting(.collections("house", [list]), text: "house")
                    var page = OpenPage(collection: list)
                    let mine = model.tracks.filter { ["Glass Rooms", "Low Tide", "Paper Planes"].contains($0.title) }
                    page.songs = Array(sampleShelves[0].songs.prefix(8))
                    for (index, track) in mine.enumerated() {
                        page.songs.insert(FoundSong(id: "seedmine\(index)", title: track.title, artist: track.artist, seconds: track.durationSeconds), at: index * 2)
                    }
                    page.songs.insert(FoundSong(id: "seedversion", title: "Midnight Drive (Extended Mix)", artist: "Nova Lane", seconds: 512), at: 3)
                    page.isLoading = false
                    model.composer.pages = [page]
                }, { model.composer.clear(); model.composer.searchKind = .songs }),
                ("owned-card", .home, {
                    let songs = ["Glass Rooms", "Low Tide"].compactMap { name in model.tracks.first { $0.title == name } }.enumerated().map {
                        FoundSong(id: "seedcard\($0.offset)", title: $0.element.title, artist: $0.element.artist, seconds: $0.element.durationSeconds)
                    }
                    model.composer.setLookupForTesting(.songs("glass", songs + sampleShelves[0].songs), text: "glass")
                    model.ownedCard = "seedcard0"
                }, { model.ownedCard = nil; model.composer.clear() }),
                ("set-finder", .home, {
                    model.composer.text = "https://www.youtube.com/watch?v=stubset01"
                    model.composer.lookUpNow()
                }, { model.setFinder.isOpen = false }),
            ]
            for (name, page, open, close) in sheets where only?.contains(name) ?? true {
                model.player.close()
                for mode in ["light", "dark"] {
                    NSApp.appearance = NSAppearance(named: mode == "light" ? .aqua : .darkAqua)
                    model.sidebar = page
                    try? await Task.sleep(for: .seconds(0.5))
                    open()
                    let main = NSApp.windows.first { $0.canBecomeMain && !$0.isSheet }
                    if name == "set-finder" {
                        for _ in 0..<50 where model.setInField == nil { try? await Task.sleep(for: .milliseconds(100)) }
                        capture(to: "\(dir)/set-link-\(mode).png", window: main)
                        model.findSetSongs()
                        for _ in 0..<80 where model.setFinder.isSearching { try? await Task.sleep(for: .milliseconds(100)) }
                    }
                    try? await Task.sleep(for: .seconds(1))
                    capture(to: "\(dir)/\(name)-\(mode).png", window: main?.attachedSheet ?? main)
                    close()
                    try? await Task.sleep(for: .seconds(0.6))
                }
            }
            if only == nil || only?.contains("clear-crate-alert") == true {
                model.sidebar = .crate
                for mode in ["light", "dark"] {
                    NSApp.appearance = NSAppearance(named: mode == "light" ? .aqua : .darkAqua)
                    model.asksToClearCrate = true
                    try? await Task.sleep(for: .seconds(1))
                    let main = NSApp.windows.first { $0.canBecomeMain && !$0.isSheet }
                    capture(to: "\(dir)/clear-crate-alert-\(mode).png", window: main)
                    model.asksToClearCrate = false
                    try? await Task.sleep(for: .seconds(0.6))
                }
            }
            if only == nil || only?.contains("settings") == true {
                let main = NSApp.windows.first { $0.canBecomeMain && !$0.isSheet }
                openSettings()
                try? await Task.sleep(for: .seconds(1))
                for mode in ["light", "dark"] {
                    NSApp.appearance = NSAppearance(named: mode == "light" ? .aqua : .darkAqua)
                    for tab in SettingsTab.allCases {
                        model.settingsTab = tab
                        try? await Task.sleep(for: .seconds(0.8))
                        let settings = NSApp.windows.first { $0.isVisible && $0 !== main && !$0.isSheet }
                        capture(to: "\(dir)/settings-\(tab.rawValue)-\(mode).png", window: settings)
                    }
                }
            }
            if let before { NSApp.windows.first { $0.isVisible && $0.canBecomeMain }?.setFrame(before, display: false) }
            print("SNAPSHOT done \(dir)")
            // An open sheet refuses terminate, and the run would wait forever.
            for window in NSApp.windows { if let sheet = window.attachedSheet { window.endSheet(sheet) } }
            NSApp.terminate(nil)
        }
    }

    private static func sampleCues(_ model: AppModel, changed: Bool = false) {
        guard let song = model.tracks.first(where: { $0.title == "Midnight Drive" }) else { return }
        model.crateSelection = song.uuid
        model.finderTab = .cues
        try? model.player.load(song, at: 86, autoPlay: false)
        Task {
            if let places = await model.waves.envelope(for: song)?.structure?.places, places.count > 3 { song.cues.suggest(places) }
            else { song.cues.suggest(zip(CuePlace.Kind.allCases, [0.2, 60, 86, 150, 210, 300]).map { CuePlace(kind: $0, time: $1) }) }
            model.setCue(6, in: song, at: 101)
            model.renameCue(6, in: song, to: "Vocal")
            if let drop = song.cues[2] { model.player.seek(drop.time); model.cuePad = 2 }
            // A suggestion the person moved has an arrow to put it back.
            if changed, let place = model.waves.known(song)?.structure?.places.last {
                model.moveCue(place.kind.pad, in: song, to: place.time + 6)
                model.player.seek(song.cues[place.kind.pad]?.time ?? 0)
            }
        }
    }

    /// Suggested cues in most songs, and some that the person set.
    /// Moves the window until a place in it, from its right and top edge, is under the pointer. The pointer itself stays where it is.
    private static func moveUnderPointer(x: CGFloat, y: CGFloat) {
        Task {
            try? await Task.sleep(for: .seconds(0.3))
            guard let window = NSApp.windows.first(where: { $0.canBecomeMain && !$0.isSheet }) else { return }
            let mouse = NSEvent.mouseLocation
            for step in [CGFloat(2), 0] {
                window.setFrameOrigin(NSPoint(x: mouse.x - window.frame.width + x - step, y: mouse.y - window.frame.height + y))
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
    }

    private static func sampleListCues(_ model: AppModel) {
        for (index, track) in model.tracks.enumerated() where index % 7 != 5 {
            let length = Double(track.durationSeconds), places = [0.001, 0.12, 0.21, 0.45, 0.58, 0.84]
            track.cues.suggest(zip(CuePlace.Kind.allCases, places).filter { ($0.0.rawValue + index) % 5 != 1 }.map { CuePlace(kind: $0, time: $1 * length) })
            if index % 4 == 0 { track.cues.set(2, at: 0.23 * length); track.cues.set(7, at: 0.7 * length, name: "Vocal") }
        }
    }

    /// A small library file from rekordbox: it knows one song, and another one in a folder that is gone.
    private static func sampleRekordbox(_ model: AppModel) {
        for track in model.tracks where track.cues.cues.isEmpty { track.cues.suggest([CuePlace(kind: .start, time: 1), CuePlace(kind: .drop, time: 60)]) }
        let moved = model.tracks.filter(\.fileExists).prefix(3).map { "/Old Music/" + ($0.path as NSString).lastPathComponent }
        let rows = moved.enumerated().map { "<TRACK TrackID=\"\($0.offset + 1)\" Location=\"\(RekordboxLibrary.location(of: $0.element))\"/>" }.joined()
        let url = Store.url.deletingLastPathComponent().appending(path: "rekordbox-sample.xml")
        try? Data("<DJ_PLAYLISTS Version=\"1.0.0\"><COLLECTION>\(rows)</COLLECTION></DJ_PLAYLISTS>".utf8).write(to: url)
        Preferences.rekordboxLibrary = try? url.bookmarkData()
    }

    private static func clearCues(_ model: AppModel) {
        model.tracks.forEach { $0.cueData = nil }
        model.finderTab = .safe; model.cuePad = nil
        model.crateSelection = model.tracks.first { $0.title == "Midnight Drive" }?.uuid
    }

    private static var sampleAlbums: [FoundCollection] {
        [("Glass", "Album • Nova Lane • 2026"), ("Midnight Drive (Remixes)", "EP • Nova Lane & Pier 9 • 2025"), ("Slow Orbit", "Single • Tala Wren & Nova Lane • 2025"),
         ("An Album Title That Also Goes On for Quite Some Time", "Album • The Long Name Orchestra • 2024"), ("Low Tide", "Album • Cassia Rowe • 2023")]
            .enumerated().map { FoundCollection(id: "MPREb_seed\($0.offset)", title: $0.element.0, detail: $0.element.1) }
    }

    private static var sampleShelves: [Suggestions.Shelf] {
        let names = [("Soft Signal", "Mira Vale"), ("Glass Rooms (Extended Mix)", "Nova Lane"), ("Every Window Lit on the Long Way Home", "The Long Name Orchestra, Cassia Rowe"), ("Undertow", "Kestrel"),
                     ("Low Season", "Pier 9"), ("Copper Sky", "Juno Hart"), ("Afterlight", "Cassia Rowe"), ("Two Rivers", "Ode North"), ("Static Bloom", "Nova Lane"), ("Slow Orbit", "Tala Wren")]
        func songs(_ shelf: Int, _ count: Int = 10) -> [FoundSong] {
            (0..<count).map { index in
                let name = names[(index + shelf * 3) % names.count]
                return FoundSong(id: "seedshelf\(shelf)\(index)", title: name.0, artist: name.1, seconds: 190 + index * 23 + shelf * 7)
            }
        }
        return [Suggestions.Shelf(id: "picked", title: "Picked for You", detail: "New songs that go with your Crate", songs: songs(0, 24)),
                Suggestions.Shelf(id: "releases", title: "New from Your Artists", detail: "The latest singles of artists in your Crate", songs: songs(3)),
                Suggestions.Shelf(id: "a", title: "More Like “Midnight Drive”", detail: "Nova Lane", songs: songs(1)),
                Suggestions.Shelf(id: "b", title: "More Like “Glass Rooms”", detail: "Cassia Rowe", songs: songs(2))]
    }

    /// Downloads one song into an empty list and prints the height of every row, so a row that is cut off shows up.
    private static func firstDownload(_ model: AppModel, dir: String) async {
        model.sidebar = .home
        for run in 1...3 {
            try? await Task.sleep(for: .seconds(0.6))
            model.composer.text = "https://\(run == 2 ? "www" : "music").youtube.com/watch?v=stubfirst\(run)"
            model.composer.lookUpNow()
            for _ in 0..<50 where !model.composer.canDownload { try? await Task.sleep(for: .milliseconds(100)) }
            guard let item = model.startDownloadFromComposer() else { print("SNAPSHOT first-download did not start"); return }
            func rows() -> [Int] {
                let list = NSApp.pageTable
                return (0..<(list?.numberOfRows ?? 0)).map { Int(list?.rect(ofRow: $0).height ?? 0) }
            }
            for _ in 0..<50 where item.state != .downloading { try? await Task.sleep(for: .milliseconds(20)) }
            try? await Task.sleep(for: .seconds(0.7))
            let during = rows(), stateThen = item.state
            capture(to: "\(dir)/first-downloading-\(run).png")
            for _ in 0..<100 where item.state != .done { try? await Task.sleep(for: .milliseconds(100)) }
            try? await Task.sleep(for: .seconds(1))
            let heights = rows()
            capture(to: "\(dir)/first-download-\(run).png")
            // The last row is the download. With a progress bar it needs 67 points.
            print("\(min(heights.last ?? 0, during.last ?? 0) >= 67 ? "PASS" : "FAIL") first-download \(run): row heights \(heights), \(stateThen) \(during)")
            model.remove(item, trashFile: true)
        }
    }

    /// Prints the longest freeze of the main thread for each step of searching a large Crate.
    private static func crateSearch(_ model: AppModel, dir: String) async {
        let keys = ["Am", "Em", "Dm", "C", "G", "F#m", "Bm", "Fm"]
        for n in 0..<1800 {
            let track = Track(TrackInfo(path: "/tmp/none/\(n).mp3", title: "Song \(n * 7919 % 1800)", artist: "Artist \(n % 90)", genre: "House",
                                        bpm: Double(110 + n % 30), key: CamelotKey(keys[n % keys.count]), durationSeconds: 200))
            track.smallWave = Data((0..<SmallWave.parts * 3).map { UInt8(($0 * 37 + n * 11) % 200 + 40) })
            track.cues.suggest(CuePlace.Kind.allCases.map { CuePlace(kind: $0, time: Double($0.rawValue * 32 + n % 20)) })
            if n % 9 == 0 { track.cues.set(6, at: 120) }
            model.context.insert(track)
        }
        try? model.context.save()
        let stuck = DispatchWorkItem { print("FAIL crate-search is stuck"); fflush(stdout); _exit(1) }
        DispatchQueue.global().asyncAfter(deadline: .now() + 25, execute: stuck)
        func step(_ name: String, limit: Duration = .seconds(1), _ change: () -> Void) async {
            let clock = ContinuousClock()
            var last = clock.now, longest = Duration.zero
            let end = last + .seconds(1.2)
            change()
            while clock.now < end {
                try? await Task.sleep(for: .milliseconds(5))
                longest = max(longest, clock.now - last)
                last = clock.now
            }
            print("\(longest < limit ? "PASS" : "FAIL") crate-search \(name): longest freeze \(longest.formatted(.units(allowed: [.milliseconds])))")
            fflush(stdout)
        }
        await step("open", limit: .seconds(2)) { model.sidebar = .crate }
        for (round, title) in ["Song 900", "Song 1790", "Song 5"].enumerated() {
            await step("search \(title)") { model.crateFilter.search = title }
            let song = model.tracks.first { $0.title == title }?.uuid
            await step("select") { model.crateSelection = song }
            await step("clear") { model.crateFilter.search = "" }
            let list = NSApp.pageTable
            let shows = list.map { $0.shows(row: $0.selectedRow) } ?? false
            print("\(shows ? "PASS" : "FAIL") crate-search shows \(title) after the search is cleared")
            capture(to: "\(dir)/crate-search-\(round + 1).png")
        }
        await step("shelf") { model.shelf = .unplayed }
        await step("own cues") { model.shelf = .ownCues }
        await step("all") { model.shelf = .all }
        // The song that plays lights the window.
        if let song = model.tracks.first(where: { $0.fileExists }) {
            await step("play") { model.preview(song) }
            await step("playing") {}
            // Scrolling under the glass player, while a song plays.
            if let list = NSApp.pageTable {
                let clock = ContinuousClock()
                var slow = 0, longest = Duration.zero
                for step in 1...240 {
                    let start = clock.now
                    list.scroll(NSPoint(x: 0, y: CGFloat(step) * 24))
                    list.window?.displayIfNeeded()
                    try? await Task.sleep(for: .milliseconds(8))
                    let took = clock.now - start
                    longest = max(longest, took)
                    if took > .milliseconds(33) { slow += 1 }
                }
                print("\(slow < 24 ? "PASS" : "FAIL") crate-search scroll: \(slow) of 240 steps over 33 ms, longest \(longest.formatted(.units(allowed: [.milliseconds])))")
            }
            capture(to: "\(dir)/crate-search-playing.png")
            model.player.close()
        }
        stuck.cancel()
    }

    private static var titles: [(Track, String)] = []

    /// Gives Studio's next pair other titles, and puts the old ones back with nil.
    private static func renameNext(_ model: AppModel, _ a: String?, _ b: String?) {
        guard let a, let b else { titles.forEach { $0.title = $1 }; titles = []; return }
        guard let due = model.duePairs.first, let first = model.track(due.a), let second = model.track(due.b) else { return }
        titles = [(first, first.title), (second, second.title)]
        first.title = a
        second.title = b
    }

    /// Types into the field that has the focus, a moment later.
    private static func typeWords(_ words: String) {
        Task {
            // Another app can have the front, so there may be no key window.
            for _ in 0..<8 {
                try? await Task.sleep(for: .milliseconds(100))
                guard let field = NSApp.windows.compactMap({ $0.firstResponder as? NSTextView }).first(where: \.isEditable) else { continue }
                field.insertText(words, replacementRange: NSRange(location: 0, length: 0))
                return
            }
        }
    }

    private static func sampleFolders(_ model: AppModel) {
        let watched = WatchedFolder(root: model.suggestedMusicFolder ?? "", skipped: ["Practice Loops"])
        model.watched = watched
        let used = AppModel.songs(model.tracks.map(\.path), perFolderOf: watched).keys
        model.crateFolders = watched.ticked(of: used + ["Trance & Progressive 2026 Extended"], hasLooseSongs: false)
    }

    private static func playMuted(_ model: AppModel) {
        guard let song = model.tracks.first(where: { $0.title == "Midnight Drive" }) else { return }
        model.player.volume = 0
        try? model.player.load(song, at: 20)
    }

    /// The work of the two wheels on the Learn page while they turn.
    private static func deckCost(_ model: AppModel) async {
        model.sidebar = .learn; model.learnSection = .deck
        let still = await cost("deck-cost", "wheels still")
        for id in ["left.play", "right.play"] { model.deckPanel.press(id) }
        let turning = await cost("deck-cost", "wheels turn") - still
        print("\(turning < 15 ? "PASS" : "FAIL") deck-cost: the wheels take \(turning.formatted(.number.precision(.fractionLength(1))))%")
        model.deckPanel.resetAll()
        fflush(stdout)
    }

    /// The work of the full player against the small one on the same page.
    private static func playerCost(_ model: AppModel) async {
        model.sidebar = .crate
        playMuted(model)
        let small = await cost("player-cost", "small player")
        model.fullPlayer.open()
        let full = await cost("player-cost", "full player")
        print("\(full < 30 ? "PASS" : "FAIL") player-cost: \((full - small).formatted(.number.precision(.fractionLength(1))))% more than the small player")
        model.player.toggle()
        _ = await cost("player-cost", "paused")
        model.player.close()
        model.player.volume = 0.7
        fflush(stdout)
    }

    /// Scrolls Home from top to bottom twice, with covers as large as YouTube Music's, and prints the freezes.
    private static func homeScroll(_ model: AppModel, dir: String) async {
        let folder = URL(fileURLWithPath: "/tmp/Segue-covers", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let covers = (0..<40).compactMap { n -> URL? in
            let file = folder.appending(path: "\(n).jpg")
            guard let context = CGContext(data: nil, width: 544, height: 544, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
            for _ in 0..<1500 {
                context.setFillColor(CGColor(red: .random(in: 0...1), green: .random(in: 0...1), blue: .random(in: 0...1), alpha: 0.5))
                context.fillEllipse(in: CGRect(x: .random(in: -40...544), y: .random(in: -40...544), width: .random(in: 4...90), height: .random(in: 4...90)))
            }
            guard let image = context.makeImage(), let data = NSBitmapImageRep(cgImage: image).representation(using: .jpeg, properties: [.compressionFactor: 0.9]) else { return nil }
            try? data.write(to: file)
            return file
        }
        let shelves = (0..<13).map { shelf in
            Suggestions.Shelf(id: "\(shelf)", title: "More Like “Song \(shelf)”", detail: "Artist \(shelf)", songs: (0..<24).map { n in
                FoundSong(id: String(format: "scroll%05d", shelf * 24 + n), title: "Song \(shelf * 24 + n) with a Longer Name", artist: "Artist \(n), Another Artist", seconds: 200 + n, cover: covers[(shelf * 24 + n) % covers.count])
            })
        }
        model.composer.clear()
        model.suggestions.setForTesting(shelves)
        model.sidebar = .home
        try? await Task.sleep(for: .seconds(2))
        func scrollViews(in view: NSView) -> [NSScrollView] { ((view as? NSScrollView).map { [$0] } ?? []) + view.subviews.flatMap(scrollViews) }
        guard let content = NSApp.windows.first(where: { $0.canBecomeMain && !$0.isSheet })?.contentView,
              let page = scrollViews(in: content).filter({ $0.frame.width > 400 }).max(by: { $0.frame.height < $1.frame.height }) else { print("FAIL home-scroll found no page"); return }
        for round in ["down", "up", "down again"] {
            let clock = ContinuousClock()
            var gaps: [Duration] = [], last = clock.now, y = page.contentView.bounds.minY
            let step: CGFloat = round == "up" ? -24 : 24
            for _ in 0..<600 {
                let end = max(0, (page.documentView?.frame.height ?? 0) - page.contentView.bounds.height)
                y = min(end, max(0, y + step))
                page.contentView.scroll(to: NSPoint(x: 0, y: y))
                page.reflectScrolledClipView(page.contentView)
                try? await Task.sleep(for: .milliseconds(6))
                gaps.append(clock.now - last)
                last = clock.now
                if step > 0 ? y >= end : y <= 0 { break }
            }
            let slow = gaps.count { $0 > .milliseconds(17) }, bad = gaps.count { $0 > .milliseconds(33) }, longest = gaps.max() ?? .zero
            // One or two long steps at places that change are the rest of the Mac. Before S-101 each new shelf made one: 7 to 9.
            print("\(bad <= 2 ? "PASS" : "FAIL") home-scroll \(round): \(slow) of \(gaps.count) steps over 17 ms, \(bad) over 33 ms, longest \(longest.formatted(.units(allowed: [.milliseconds]))), total \(gaps.reduce(.zero, +).formatted(.units(allowed: [.milliseconds])))")
            if round == "down" { capture(to: "\(dir)/home-scroll.png"); try? await Task.sleep(for: .seconds(1)) }
        }

        // Refresh with a Crate of 500 songs. The page must answer at once and never stop.
        for n in 0..<500 {
            let track = Track(TrackInfo(path: "/tmp/none/\(n).mp3", title: "Song \(n)", artist: "Artist \(n % 120), Another", genre: "House", bpm: 124, key: nil, durationSeconds: 200))
            track.source = "https://www.youtube.com/watch?v=stubscrl\(100 + n)"
            model.context.insert(track)
        }
        try? model.context.save()
        try? await Task.sleep(for: .seconds(2))
        model.suggestions.answer = { request in
            try? await Task.sleep(for: .milliseconds(400))
            let seed = ((request.httpBody.flatMap { try? JSONSerialization.jsonObject(with: $0) }) as? [String: Any])?["videoId"] as? String ?? ""
            let rows = (0..<45).map { #"{"playlistPanelVideoRenderer":{"videoId":"\#(seed.suffix(3))like\#(1000 + $0)","title":{"runs":[{"text":"Like \#(seed) \#($0)"}]},"longBylineText":{"runs":[{"text":"New Artist"}]},"lengthText":{"runs":[{"text":"3:00"}]}}}"# }
            return Data("[\(rows.joined(separator: ","))]".utf8)
        }
        let clock = ContinuousClock(), start = clock.now
        var last = start, longest = Duration.zero, shown: Duration?
        model.refreshSuggestions()
        while clock.now - start < .seconds(3) {
            try? await Task.sleep(for: .milliseconds(4))
            longest = max(longest, clock.now - last)
            last = clock.now
            if shown == nil, clock.now - start > .milliseconds(100), !model.suggestions.isLoading { shown = clock.now - start }
        }
        model.suggestions.answer = nil
        print("\(longest < .milliseconds(120) && shown != nil ? "PASS" : "FAIL") home-scroll refresh: longest freeze \(longest.formatted(.units(allowed: [.milliseconds]))), songs after \((shown ?? .zero).formatted(.units(allowed: [.milliseconds])))")
        fflush(stdout)
    }

    private static func cost(_ page: String, _ name: String) async -> Double {
        func used() -> Double {
            var usage = rusage()
            getrusage(RUSAGE_SELF, &usage)
            return Double(usage.ru_utime.tv_sec + usage.ru_stime.tv_sec) + Double(usage.ru_utime.tv_usec + usage.ru_stime.tv_usec) / 1_000_000
        }
        try? await Task.sleep(for: .seconds(2))
        let clock = ContinuousClock(), start = clock.now, before = used()
        try? await Task.sleep(for: .seconds(6))
        let percent = (used() - before) / ((clock.now - start) / .seconds(1)) * 100
        print("\(page) \(name): \(percent.formatted(.number.precision(.fractionLength(1))))% of one processor core")
        return percent
    }

    private static func nameCost(_ model: AppModel) async {
        func measure(_ name: String) async -> Double { await cost("name-cost", name) }
        model.sidebar = .crate
        _ = await measure("nothing plays")
        playMuted(model)
        let shown = await measure("plays, name shown")
        model.showsSidebar = false
        let hidden = await measure("plays, name hidden")
        model.showsSidebar = true
        print("\(shown - hidden < 10 ? "PASS" : "FAIL") name-cost: the live name takes \((shown - hidden).formatted(.number.precision(.fractionLength(1))))%")
        model.player.toggle()
        _ = await measure("paused")
        model.player.close()
        model.player.volume = 0.7
        fflush(stdout)
    }

    /// The pages in full screen. They must look as they do in a window, and be one window: macOS shows a toolbar there in a second one.
    private static func fullScreen(_ model: AppModel, dir: String) async {
        guard let window = NSApp.windows.first(where: { $0.canBecomeMain && !$0.isSheet }) else { return }
        NSApp.activate()
        window.toggleFullScreen(nil)
        try? await Task.sleep(for: .seconds(2.5))
        for mode in ["light", "dark"] {
            NSApp.appearance = NSAppearance(named: mode == "light" ? .aqua : .darkAqua)
            for page in [SidebarItem.home, .crate, .sets, .practice] {
                if page == .practice, let a = model.tracks.first(where: { $0.title == "Midnight Drive" }), let b = model.tracks.first(where: { $0.title == "Glass Rooms" }) { model.coach(a, b) }
                model.sidebar = page
                try? await Task.sleep(for: .seconds(1.2))
                capture(to: "\(dir)/full-\(page.rawValue)-\(mode).png", window: window)
                let extra = NSApp.windows.filter { $0 !== window && $0.isVisible && $0.alphaValue > 0 && String(describing: type(of: $0)).contains("FullScreen") }
                print("\(extra.isEmpty ? "PASS" : "FAIL") full-screen \(page.rawValue) is one window")
            }
        }
        window.toggleFullScreen(nil)
        try? await Task.sleep(for: .seconds(2))
    }

    /// Scrolls the list in the Mix Finder, which is the scroll view furthest to the right.
    private static func scrollMixFinder(to y: CGFloat) {
        func scrollViews(in view: NSView) -> [NSScrollView] {
            ((view as? NSScrollView).map { [$0] } ?? []) + view.subviews.flatMap(scrollViews)
        }
        guard let content = NSApp.windows.first(where: { $0.canBecomeMain && !$0.isSheet })?.contentView,
              let list = scrollViews(in: content).max(by: { $0.convert($0.bounds, to: nil).minX < $1.convert($1.bounds, to: nil).minX }) else { return }
        list.contentView.scroll(to: NSPoint(x: 0, y: y))
        list.reflectScrolledClipView(list.contentView)
    }

    /// Captures the real window with screencapture, so glass, sidebars, and
    /// materials look exactly as on screen. That needs Screen Recording
    /// permission for the app that started this one (your terminal, or Claude).
    /// Without it, falls back to drawing the view hierarchy, which leaves
    /// sidebars and glass blank.
    private static func capture(to path: String, window: NSWindow? = nil) {
        // Another app can hide this one while snapshots run (computer use hides
        // apps it does not control). Hidden windows cannot be captured.
        if NSApp.isHidden { NSApp.unhideWithoutActivation() }
        guard let window = window ?? NSApp.windows.first(where: { $0.canBecomeMain && !$0.isSheet }) else {
            print("SNAPSHOT no window")
            return
        }
        // Active, like a window someone is using: real accent colors and focus rings.
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        let size = window.contentView?.bounds.size ?? .zero
        GridProbes.shared.write(to: path.replacingOccurrences(of: ".png", with: "-layout.json"), window: size)
        try? FileManager.default.removeItem(atPath: path)
        // The first capture of a run sometimes misses the window. Try three times.
        for _ in 1...3 {
            let shot = Process()
            shot.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            shot.arguments = ["-x", "-o", "-l", String(window.windowNumber), path]
            try? shot.run()
            shot.waitUntilExit()
            if FileManager.default.fileExists(atPath: path) {
                print("SNAPSHOT \(path)")
                return
            }
            Thread.sleep(forTimeInterval: 0.5)
        }
        guard let view = window.contentView?.superview ?? window.contentView,
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        if let data = rep.representation(using: .png, properties: [:]) {
            try? data.write(to: URL(fileURLWithPath: path))
            print("SNAPSHOT \(path) (fallback: no Screen Recording permission, sidebars and glass are blank)")
        }
    }
}
