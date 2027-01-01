import UniformTypeIdentifiers
import SwiftUI
import AVFoundation
import AppKit
import SwiftData
import SegueKit

/// Self-test for agents: runs the app's real functions on a test store with fake tools,
/// prints PASS or FAIL per check, and quits with exit code 0 or 1.
///   SEGUE_STUB_TOOLS=1 SEGUE_TOOLS_DIR=/tmp/Segue-stub-tools SEGUE_SAVE_DIR=/tmp/Segue-selftest-save \
///   APP_STORE=/tmp/Segue-self.store ~/Applications/Segue.app/Contents/MacOS/Segue --selftest
/// (tools/selftest.sh does this.) Add a check for every story with logic.
/// The fake tools never touch the network. Real downloads are checked by hand.
@MainActor
enum SelfTest {
    static var requested: Bool { CommandLine.arguments.contains("--selftest") }
    /// Read by AppDelegate.applicationWillTerminate.
    static var exitCode: Int32 = 0
    private static var failures = 0
    private static var inputs = 0
    private static var leftFront = false
    private static var count = 0

    static func runIfRequested(model: AppModel) {
        guard requested else { return }
        // Print each line at once, so a crash keeps the lines before it.
        setvbuf(stdout, nil, _IOLBF, 0)
        guard Store.isOverridden, StubTools.requested else {
            print("SELFTEST refused: set APP_STORE to a file in /tmp and SEGUE_STUB_TOOLS=1")
            finish(code: 1)
            return
        }
        // Someone who uses the Mac can click or type in the test's window as it opens.
        NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown]) { event in inputs += 1; return event }
        Task {
            try? await Task.sleep(for: .seconds(0.5))
            await run(model)
            print(failures == 0 ? "SELFTEST PASS \(count) checks" : "SELFTEST FAIL \(failures) of \(count) checks")
            finish(code: failures == 0 ? 0 : 1)
        }
    }

    private static func run(_ model: AppModel) async {
        let fm = FileManager.default
        let save = Preferences.saveFolder
        try? fm.removeItem(at: save)
        let context = model.context
        // The checks below download the same stub file many times: ask about duplicates only in their own block.
        model.asksAboutDuplicates = false
        func downloads() -> [Download] { (try? context.fetch(FetchDescriptor<Download>())) ?? [] }
        func leftovers() -> [String] {
            ((try? fm.contentsOfDirectory(atPath: save.path)) ?? []).filter { $0.hasPrefix(".segue-") || $0.hasSuffix(".part") }
        }

        check("Segue opens on Home, first in the sidebar", model.sidebar == .home && model.musicTab == .forYou && SidebarItem.home.title == "Home")
        func typing() -> Bool { NSApp.windows.contains { $0.canBecomeMain && $0.firstResponder is NSTextView } }
        func focus() -> String { "key: \(NSApp.keyWindow != nil), active: \(NSApp.isActive), clicks and keys: \(inputs)" }
        check("no field has the cursor when Segue opens", !typing(), focus())
        NSApp.activate(ignoringOtherApps: true)
        NSApp.windows.first { $0.canBecomeMain }?.makeKeyAndOrderFront(nil)
        try? await Task.sleep(for: .seconds(0.5))
        check("a window that comes to the front leaves the search field alone", !typing(), focus())
        model.sidebar = .studio
        try? await Task.sleep(for: .seconds(0.4))
        model.sidebar = .home
        try? await Task.sleep(for: .seconds(0.4))
        check("going to Home leaves the search field alone", !typing(), focus())
        // S-001 tools
        check("the tools are ready", model.tools.isReady && model.tools.isInstalled)
        await checkToolFetch()

        // S-002 paste and preview
        let composer = model.composer
        composer.text = "https://www.youtube.com/watch?v=aqz-KE-bpKQ&si=tracking"
        composer.lookUpNow()
        let found = await waitUntil(10) { composer.canDownload }
        check("a pasted link shows its title", found)
        if case .loaded(let link, let preview) = composer.lookup {
            check("the preview has the song's title", preview.title == "Stub Song")
            check("the link is cleaned to one form", link.url.absoluteString == "https://www.youtube.com/watch?v=aqz-KE-bpKQ")
        }
        composer.text = "https://not-a-link"
        composer.lookUpNow()
        let rejected = await waitUntil(5) { if case .failed = composer.lookup { return true } else { return false } }
        check("a bad link shows an error", rejected)

        // S-004 download
        composer.options = DownloadOptions(audioFormat: .mp3High)
        composer.text = "https://youtu.be/aqz-KE-bpKQ"
        composer.lookUpNow()
        _ = await waitUntil(10) { composer.canDownload }
        let song = model.startDownloadFromComposer()
        check("Download adds a row and clears the field", song != nil && composer.text.isEmpty)
        if let song {
            let done = await waitUntil(15) { song.state == .done }
            check("a download finishes", done)
            check("the file is an MP3 in the Save folder", song.filePath.hasPrefix(save.path) && song.filePath.hasSuffix(".mp3") && fm.fileExists(atPath: song.filePath))
            check("a finished download is at 100 percent with a size", song.progress == 1 && song.fileSize > 0)
            check("no partial files are left", leftovers().isEmpty, leftovers().joined(separator: ", "))
        }

        // S-005 cancel
        setenv("SEGUE_STUB_DELAY", "3", 1)
        composer.options = DownloadOptions()
        composer.text = "https://youtu.be/aqz-KE-bpKQ"
        composer.lookUpNow()
        _ = await waitUntil(10) { composer.canDownload }
        if let slow = model.startDownloadFromComposer() {
            let started = await waitUntil(10) { slow.progress > 0 }
            check("a running download shows progress", started)
            model.cancel(slow)
            let stopped = await waitUntil(10) { slow.state == .cancelled }
            check("Cancel stops the download", stopped)
            try? await Task.sleep(for: .seconds(0.5))
            check("Cancel leaves no partial file", leftovers().isEmpty, leftovers().joined(separator: ", "))
            check("Cancel leaves no tool running", !toolIsRunning(model.tools.directory))
        }
        unsetenv("SEGUE_STUB_DELAY")

        // S-006 failure and retry
        setenv("SEGUE_STUB", "private", 1)
        composer.text = "https://youtu.be/aqz-KE-bpKQ"
        composer.lookUpNow()
        _ = await waitUntil(10) { composer.canDownload }
        if let failing = model.startDownloadFromComposer() {
            let failed = await waitUntil(10) { failing.state == .failed }
            check("a failing download shows a short reason", failed && failing.errorMessage == "This song is private.", failing.errorMessage)
            unsetenv("SEGUE_STUB")
            model.retry(failing)
            let retried = await waitUntil(15) { failing.state == .done }
            check("Retry finishes the same row", retried && failing.errorMessage.isEmpty)
        }
        unsetenv("SEGUE_STUB")

        // S-009 to S-014 playlists
        await checkPlaylists(model, save: save)

        // S-015 to S-018 settings and tools
        await checkSettingsAndUpdates(model)

        // Duplicates and the speed limit
        await checkDuplicatesAndSpeed(model)

        // S-021 and S-022 history
        await checkHistory(model)

        // S-023 to S-026 polish
        await checkPolish(model)

        // S-007 Finder
        check("a finished row can show its file", downloads().contains { $0.state == .done && $0.fileExists })
        if let done = downloads().first(where: { $0.state == .done }), let url = done.fileURL {
            try? fm.removeItem(at: url)
            check("a removed file is reported as not found", !done.fileExists)
        }

        // S-008 persistence
        let fresh = ModelContext(model.container)
        let saved = (try? fresh.fetch(FetchDescriptor<Download>())) ?? []
        check("downloads are saved in the database", saved.count == downloads().count && saved.count >= 4, "\(saved.count)")
        check("saved rows keep their choices", saved.contains { $0.options.audioFormat == .mp3High })
        let running = Download(url: URL(string: "https://example.com/v")!, title: "Left running", thumbnail: nil, durationSeconds: nil, options: DownloadOptions())
        running.state = .downloading
        context.insert(running)
        try? context.save()
        check("a download left running comes back as Interrupted", model.markInterrupted() == 1 && running.state == .interrupted)

        // S-028 to S-035 the Crate
        await checkCrate(model)
        await checkTopBar(model)
        await checkHomeCards(model)
        await checkPlaylistRow(model)
        await checkController(model)
        await checkFullPlayer(model)

        // S-049 to S-051 Tidy Crate
        await checkTidy(model)

        // Clear Finished
        let finishedBefore = downloads().filter { !$0.state.isActive }.count
        let activeBefore = downloads().filter { $0.state.isActive }.count
        let filesBefore = ((try? fm.contentsOfDirectory(atPath: save.path)) ?? []).count
        let cleared = model.clearFinished()
        check("Clear Finished removes every ended row", finishedBefore > 0 && cleared == finishedBefore && downloads().allSatisfy { $0.state.isActive })
        check("Clear Finished leaves waiting and running rows", downloads().count == activeBefore)
        check("Clear Finished keeps the files", ((try? fm.contentsOfDirectory(atPath: save.path)) ?? []).count == filesBefore)
    }


    // MARK: Playlists

    private static func checkPlaylists(_ model: AppModel, save: URL) async {
        let fm = FileManager.default
        let composer = model.composer
        let context = model.context
        func batch(_ id: String) -> [Download] {
            ((try? context.fetch(FetchDescriptor<Download>())) ?? []).filter { $0.batchID == id }
        }
        func lookUpPlaylist() async -> Bool {
            composer.options = DownloadOptions()
            composer.text = "https://www.youtube.com/playlist?list=PLstub123"
            composer.lookUpNow()
            return await waitUntil(10) { if case .playlist = composer.lookup { return true } else { return false } }
        }
        func runningCount() -> Int {
            ((try? context.fetch(FetchDescriptor<Download>())) ?? []).filter { $0.state.isRunning }.count
        }
        defer { unsetenv("SEGUE_STUB_DELAY"); unsetenv("SEGUE_STUB_FAIL"); Preferences.testLimit = nil }

        // S-009 and S-010: recognize, count, choose
        check("a playlist link is read into items", await lookUpPlaylist())
        if case .playlist(_, let info) = composer.lookup {
            check("the playlist reports its title and items", info.title == "Stub Playlist" && info.entries.count == 4)
        }
        check("a private item cannot be ticked and nothing is ticked at first", composer.selection.total == 3 && composer.selection.count == 0)
        composer.selection.selectAll()
        composer.selection.toggle("stubitem3")
        check("unticking an item lowers the count", composer.selection.count == 2 && composer.selection.buttonTitle == "Download 2 Items")
        check("chosen items keep playlist order", composer.chosenEntries.map(\.id) == ["stubitem1", "stubitem2"])

        // S-011: bulk download
        let started = model.startBatchFromComposer()
        check("Download queues the chosen items", started == 2 && composer.text.isEmpty)
        let first = ((try? context.fetch(FetchDescriptor<Download>())) ?? []).first { !$0.batchID.isEmpty }?.batchID ?? ""
        let allDone = await waitUntil(30) { batch(first).count == 2 && batch(first).allSatisfy { $0.state == .done } }
        check("a playlist of 2 chosen items produces 2 files", allDone && batch(first).allSatisfy { fm.fileExists(atPath: $0.filePath) })
        check("a batch keeps the playlist title", batch(first).allSatisfy { $0.batchTitle == "Stub Playlist" })

        // S-012: never more than the limit
        Preferences.testLimit = 1
        setenv("SEGUE_STUB_DELAY", "0.3", 1)
        _ = await lookUpPlaylist()
        _ = model.startBatchFromComposer(all: true)
        var peak = 0
        let end = Date.now.addingTimeInterval(40)
        while Date.now < end {
            peak = max(peak, runningCount())
            let all = ((try? context.fetch(FetchDescriptor<Download>())) ?? []).filter { $0.state.isActive }
            if all.isEmpty { break }
            try? await Task.sleep(for: .milliseconds(50))
        }
        check("with a limit of 1, never more than 1 download runs", peak == 1, "peak \(peak)")
        let entire = ((try? context.fetch(FetchDescriptor<Download>())) ?? []).filter { $0.batchID != first && !$0.batchID.isEmpty && $0.state == .done }
        check("Download Entire Playlist queues every available item", entire.count >= 3)
        check("a playlist saves straight into the chosen Save folder", !entire.isEmpty && entire.allSatisfy { ($0.filePath as NSString).deletingLastPathComponent == Preferences.saveFolder.path })
        Preferences.testLimit = nil

        // S-013: pause and resume
        setenv("SEGUE_STUB_DELAY", "0.5", 1)
        _ = await lookUpPlaylist()
        _ = model.startBatchFromComposer(all: true)
        let latest = ((try? context.fetch(FetchDescriptor<Download>())) ?? []).filter { !$0.batchID.isEmpty }.max { $0.createdAt < $1.createdAt }?.batchID ?? ""
        _ = await waitUntil(10) { batch(latest).contains { $0.progress > 0 } }
        model.pauseQueue()
        let held = batch(latest).map(\.progress)
        try? await Task.sleep(for: .seconds(1.5))
        check("Pause holds every download", batch(latest).allSatisfy { $0.state == .paused } && batch(latest).map(\.progress) == held)
        model.resumeQueue()
        let finished = await waitUntil(40) { batch(latest).allSatisfy { $0.state == .done } }
        check("after Resume, paused downloads finish", finished && !model.queuePaused)
        unsetenv("SEGUE_STUB_DELAY")

        // S-014: retry only the failed items
        setenv("SEGUE_STUB_FAIL", "stubitem2", 1)
        _ = await lookUpPlaylist()
        _ = model.startBatchFromComposer(all: true)
        let retryID = ((try? context.fetch(FetchDescriptor<Download>())) ?? []).filter { !$0.batchID.isEmpty }.max { $0.createdAt < $1.createdAt }?.batchID ?? ""
        let settled = await waitUntil(30) { batch(retryID).count == 3 && batch(retryID).allSatisfy { !$0.state.isActive } }
        check("a failing item leaves the rest of the batch done", settled && batch(retryID).filter { $0.state == .done }.count == 2 && batch(retryID).filter { $0.state == .failed }.count == 1)
        let summary = BatchSummary(items: batch(retryID).map { (state: $0.state, progress: $0.progress) })
        check("the batch reports its failure", summary.text == "2 of 3 done · 1 failed")
        let doneTimes = Set(batch(retryID).filter { $0.state == .done }.map(\.finishedAt))
        unsetenv("SEGUE_STUB_FAIL")
        model.resumeBatch(retryID)
        let healed = await waitUntil(20) { batch(retryID).allSatisfy { $0.state == .done } }
        check("Retry Failed finishes the failed item", healed)
        check("Retry Failed leaves finished items alone", Set(batch(retryID).filter { $0.batchPosition != 1 }.map(\.finishedAt)) == doneTimes)
        // Quitting mid-playlist: the unfinished items come back together.
        let cut = batch(retryID)
        if cut.count == 3 {
            cut[1].state = .downloading
            cut[2].state = .queued
            let half = save.appending(path: ".segue-\(UUID().uuidString)", directoryHint: .isDirectory)
            try? fm.createDirectory(at: half, withIntermediateDirectories: true)
            let marked = model.markInterrupted()
            check("a quit marks unfinished items as interrupted", marked == 2 && model.interruptedDownloads.count >= 2)
            check("the next launch removes half-made files", !fm.fileExists(atPath: half.path))
            model.resumeBatch(retryID)
            let resumed = await waitUntil(20) { batch(retryID).allSatisfy { $0.state == .done } }
            check("Resume Playlist finishes every interrupted item", resumed)
        }
        check("a playlist leaves no partial files", ((try? fm.contentsOfDirectory(atPath: save.path)) ?? []).filter { $0.hasPrefix(".segue-") }.isEmpty)
    }


    // MARK: Settings and updates

    private static func checkSettingsAndUpdates(_ model: AppModel) async {
        let fm = FileManager.default
        let composer = model.composer
        func download(_ link: String) async -> Download? {
            composer.options = DownloadOptions()
            composer.text = link
            composer.lookUpNow()
            _ = await waitUntil(10) { composer.canDownload }
            return model.startDownloadFromComposer()
        }

        // S-015 save folder
        let chosen = URL(fileURLWithPath: "/tmp/Segue-chosen-folder", isDirectory: true)
        try? fm.removeItem(at: chosen)
        Preferences.chooseSaveFolder(chosen)
        if let item = await download("https://youtu.be/aqz-KE-bpKQ") {
            let done = await waitUntil(15) { item.state == .done }
            check("after choosing a folder, a download lands there", done && item.filePath.hasPrefix(chosen.path) && fm.fileExists(atPath: item.filePath))
        } else { check("a download starts in the chosen folder", false) }
        Preferences.chooseSaveFolder(nil)
        check("clearing the choice returns to the default folder", Preferences.saveFolder.path == Preferences.chosenFolder?.path ?? ProcessInfo.processInfo.environment["SEGUE_SAVE_DIR"])

        // S-017 version and update
        let root = URL(fileURLWithPath: "/tmp/Segue-update-test", isDirectory: true)
        try? fm.removeItem(at: root)
        try? fm.createDirectory(at: root, withIntermediateDirectories: true)
        func script(_ version: String) -> URL {
            let url = root.appending(path: "yt-dlp-\(version)")
            try? "#!/bin/bash\necho \(version)\n".write(to: url, atomically: true, encoding: .utf8)
            return url
        }
        func sums(for file: URL, good: Bool) -> URL {
            let url = root.appending(path: "sums-\(file.lastPathComponent)-\(good)")
            let hash = good ? ((try? Checksum.sha256Hex(of: file)) ?? "") : String(repeating: "0", count: 64)
            try? "\(hash)  \(file.lastPathComponent)\n".write(to: url, atomically: true, encoding: .utf8)
            return url
        }
        func release(_ tag: String) -> URL {
            let url = root.appending(path: "release-\(tag).json")
            try? "{\"tag_name\":\"\(tag)\"}".write(to: url, atomically: true, encoding: .utf8)
            return url
        }
        let toolsDir = root.appending(path: "tools", directoryHint: .isDirectory)
        try? fm.createDirectory(at: toolsDir, withIntermediateDirectories: true)
        let installed = toolsDir.appending(path: "yt-dlp")
        try? fm.copyItem(at: script("2026.01.01"), to: installed)
        try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: installed.path)
        let newer = script("2026.02.02")
        func source(good: Bool) -> ToolSource {
            ToolSource(fileName: "yt-dlp", label: "Downloader", url: newer, check: .sums(sums(for: newer, good: good), entry: newer.lastPathComponent), isZip: false)
        }
        let manager = ToolsManager(directory: toolsDir, sources: [source(good: true)])
        manager.latestURL = release("2026.02.02")
        await manager.refreshVersion()
        check("the installed Downloader reports its version", manager.ytDlpVersion == "2026.01.01", manager.ytDlpVersion ?? "nil")
        let found = await manager.checkForUpdate()
        check("a newer release is found and the check time is saved", found == "2026.02.02" && manager.lastChecked != nil)

        manager.sources = [source(good: false)]
        let badOK = await manager.updateDownloader()
        await manager.refreshVersion()
        check("a failed update keeps the old Downloader", !badOK && manager.ytDlpVersion == "2026.01.01", manager.ytDlpVersion ?? "nil")

        manager.sources = [source(good: true)]
        let goodOK = await manager.updateDownloader()
        check("an update replaces the Downloader", goodOK && manager.ytDlpVersion == "2026.02.02", manager.ytDlpVersion ?? "nil")
        let same = await manager.checkForUpdate()
        check("an equal release is not an update", same == nil && manager.updateState == .upToDate)

        // S-018 a site change updates once and retries
        let live = model.tools
        let liveSources = live.sources
        let current = (try? String(contentsOf: live.ytDlp, encoding: .utf8)) ?? ""
        let fixed = root.appending(path: "yt-dlp-fixed")
        try? ("#!/bin/bash\nunset SEGUE_STUB\n" + current.drop { $0 != "\n" }.dropFirst()).write(to: fixed, atomically: true, encoding: .utf8)
        live.sources = [ToolSource(fileName: "yt-dlp", label: "Downloader", url: fixed,
                                   check: .sums(sums(for: fixed, good: true), entry: fixed.lastPathComponent), isZip: false)]
        setenv("SEGUE_STUB", "sitechange", 1)
        composer.options = DownloadOptions()
        if let item = await download("https://youtu.be/aqz-KE-bpKQ") {
            // The lookup above ran with the old tool, which only fails downloads.
            let recovered = await waitUntil(30) { item.state == .done }
            check("a site-change failure updates the Downloader and the download finishes", recovered, "\(item.state) \(item.errorMessage)")
        }
        unsetenv("SEGUE_STUB")
        live.sources = liveSources
    }


    // MARK: History

    // MARK: Crate

    /// A finished download joins the Crate a moment later. Wait for that before counting tracks.
    private static func letDownloadsJoin(_ model: AppModel) async {
        _ = await waitUntil(20) { model.engine.runningCount == 0 }
        var last = -1
        while last != model.tracks.count {
            last = model.tracks.count
            try? await Task.sleep(for: .seconds(1))
        }
    }

    private static func checkCrate(_ model: AppModel) async {
        let fm = FileManager.default
        let context = model.context
        func tracks() -> [Track] { (try? context.fetch(FetchDescriptor<Track>())) ?? [] }
        func named(_ title: String) -> Track? { tracks().first { $0.title == title } }
        let folder = URL(fileURLWithPath: "/tmp/Segue-crate-test", isDirectory: true)
        try? fm.removeItem(at: folder)
        try? fm.createDirectory(at: folder.appending(path: "sub"), withIntermediateDirectories: true)
        for name in ["Ana - One [8A 126].mp3", "Ben - Two [9A 127].mp3", "Cy - Three [3B 90].flac", "sub/Di - Four [Em 128].m4a",
                     "Dee - Five.mp3", "notes.txt"] {
            fm.createFile(atPath: folder.appending(path: name).path, contents: Data("x".utf8))
        }
        await letDownloadsJoin(model)
        let before = tracks().count
        // A fake analyser: "Six" is a 5A track at 100 BPM; every other file cannot be read.
        model.analyseFile = { path, _ in
            path.contains("Six") ? AudioAnalysis.Result(bpm: 100, key: CamelotKey("5A"), keyConfidence: 0.9) : nil
        }

        // S-028 add a folder
        let added = await model.addFolder(folder)
        check("adding a folder lists its music, including subfolders", added == 5 && tracks().count == before + 5, "\(added)")
        check("the key and tempo come from the tags", named("One")?.keyCode == "8A" && named("One")?.bpm == 126 && named("Four")?.keyCode == "9A")
        check("a track without tags has no key and no tempo", named("Dee - Five")?.key == nil && named("Dee - Five")?.bpmValue == nil)
        let again = await model.addFolder(folder)
        check("adding the same folder again adds nothing", again == 0 && tracks().count == before + 5)

        // Analysis: a track with tags is left alone; one without gets its key and tempo; one that cannot be read is marked.
        _ = await waitUntil(10) { model.analysisTask == nil }
        check("tracks with both tags are not analysed", named("One")?.keyCode == "8A" && named("One")?.bpm == 126)
        check("a file that cannot be analysed is marked and left blank", named("Dee - Five")?.analysisState == 2 && named("Dee - Five")?.key == nil)
        let six = folder.appending(path: "Eve - Six.mp3")
        fm.createFile(atPath: six.path, contents: Data("x".utf8))
        let sixAdded = await model.addMusic([six])
        _ = await waitUntil(10) { named("Eve - Six")?.analysisState == 1 }
        check("adding a single file adds it and analyses it", sixAdded == 1 && named("Eve - Six")?.keyCode == "5A" && named("Eve - Six")?.bpm == 100)
        check("analysis leaves nothing marked as busy", model.analysingIDs.isEmpty && model.crateStatus == nil)
        if let six = named("Eve - Six") {
            six.keyCode = "1A"
            await model.analyse([six], force: false)
            check("analysis does not overwrite a key that is there", six.keyCode == "1A")
            await model.analyse([six], force: true)
            check("Analyse Again replaces the key and tempo", six.keyCode == "5A")
        }

        // Energy, and the second look at tracks an older version analysed
        if let one = named("One"), let six = named("Eve - Six") {
            let answer = AudioAnalysis.Result(bpm: 111, key: CamelotKey("7A"), keyConfidence: 0.9, energy: 6)
            let saved = model.analyseFile
            model.analyseFile = { _, _ in answer }
            func age(_ track: Track, key: String, sure: Double = 0.5, energy: Int) {
                track.keyCode = key; track.keyConfidence = sure; track.energy = energy
                track.analysisState = 1; track.analysisVersion = 0; track.locked = false
            }
            age(six, key: "2B", energy: 0)
            await model.analyse([six], force: false)
            check("a key the older Segue worked out is replaced by the better one", six.keyCode == "7A" && six.keyConfidence == 0.9, six.keyCode)
            check("energy is filled in", six.energy == 6)
            age(six, key: "11A", sure: 1, energy: 3)
            await model.analyse([six], force: false)
            check("a key and energy someone chose stay", six.keyCode == "11A" && six.energy == 3, "\(six.keyCode) \(six.energy)")
            check("a looked-at track is not queued again", !model.pendingTracks.contains { $0.uuid == six.uuid })

            // S-084 a better tempo replaces an old automatic one, and nothing else
            model.analyseFile = { _, _ in AudioAnalysis.Result(bpm: 140, energy: 6, earlierBPM: 139.68) }
            age(six, key: "5A", energy: 6)
            six.bpm = 139.68
            await model.analyse([six], force: false)
            check("a tempo the older Segue worked out is replaced by the better one", six.bpm == 140 && six.keyCode == "5A", "\(six.bpm)")
            age(six, key: "5A", energy: 6)
            six.bpm = 70
            await model.analyse([six], force: false)
            check("a tempo that came from somewhere else stays", six.bpm == 70, "\(six.bpm)")
            six.keyCode = "5A"; six.bpm = 100; six.energy = 0; one.energy = 0
            model.analyseFile = saved

            // S-084 songs that failed get another chance
            one.title = one.fileURL.deletingPathExtension().lastPathComponent
            one.artist = ""; one.durationSeconds = 0; one.keyCode = ""; one.bpm = 0; one.analysisState = 2
            let five = named("Dee - Five")
            await model.retryFailed()
            check("a song that came in without its details gets them", one.title == "One" && one.artist == "Ana" && one.durationSeconds == 200 && one.keyCode == "8A" && one.bpm == 126, "\(one.title) \(one.artist) \(one.durationSeconds)")
            check("a song that could not be analysed is tried again", five != nil && model.pendingTracks.contains { $0.uuid == five?.uuid })
            five?.analysisState = 2

            // A finished tool leaves no open files behind, even while its time limit still runs.
            func openFiles() -> Int { (try? FileManager.default.contentsOfDirectory(atPath: "/dev/fd").count) ?? 0 }
            let open = openFiles()
            for _ in 0..<40 { _ = await ProcessRunner.run(URL(fileURLWithPath: "/usr/bin/true"), arguments: [], toolsPath: "/usr/bin", timeout: 60) }
            check("tools that finished leave no open files", openFiles() < open + 20, "\(open) before, \(openFiles()) after")

            model.apply(TrackChanges(genre: "House", addTags: "opener, Sunset", energy: 7, stars: 4, favourite: true), to: [one, six])
            check("several tracks change together", [one, six].allSatisfy { $0.genre == "House" && $0.energy == 7 && $0.stars == 4 && $0.favourite && $0.tags.contains("Sunset") })
            let artist = one.artist
            model.apply(TrackChanges(addTags: "sunset, vocal"), to: [one])
            check("fields left empty stay, and a tag is not added twice", one.genre == "House" && one.artist == artist && one.tags == "opener, Sunset, vocal", one.tags)
            one.genre = ""; six.genre = ""
        } else { check("there are tracks to analyse again", false) }

        // Practice brings a badly rated pair back
        if let one = named("One"), let two = named("Two") {
            try? model.journal.add(PracticeLog(a: one.uuid, b: two.uuid, title: "One → Two", drill: "Bass swap", note: "", rating: 1, seconds: 60, date: .now.addingTimeInterval(-2 * 86_400)))
            check("a pair rated too hard is due again", model.duePairs.first?.a == one.uuid)
            model.practicePair = nil
            model.nextPracticePair()
            check("the next practice pair is the due one", model.practicePair?.0 == one.uuid && model.practicePair?.1 == two.uuid)
            try? model.journal.add(PracticeLog(a: one.uuid, b: two.uuid, title: "One → Two", drill: "Bass swap", note: "", rating: 4, seconds: 60))
            check("a pair rated well waits", model.duePairs.isEmpty)
            model.practicePair = nil
        }

        // The songs of a set
        model.composer.text = "https://www.youtube.com/watch?v=stubset01"
        model.composer.lookUpNow()
        _ = await waitUntil(10) { model.setInField != nil }
        check("a set's page lists its songs", model.setInField?.songs.count == 4, "\(model.setInField?.songs.count ?? 0)")
        model.findSetSongs()
        _ = await waitUntil(20) { !model.setFinder.isSearching }
        let rows = model.setFinder.rows
        check("each song is looked for, and unknown ones are marked", rows.map(\.match).filter { $0 == .missing }.count == 2 && model.setFinder.chosen.count == 2, "\(rows.map(\.match))")
        check("a cover version is not chosen", !model.setFinder.chosen.contains { $0.title.contains("cover") })
        if rows.count == 4 { model.setFinder.rows[0].chosen = false }
        let beforeSet = tracks().count
        model.downloadSetSongs()
        _ = await waitUntil(20) { tracks().count == beforeSet + 1 }
        check("only the chosen songs download, into a collection named after the set",
              tracks().filter { $0.collection == "Stub Set at the Lake" }.count == 1, "\(tracks().count - beforeSet)")
        let setItems = ((try? model.context.fetch(FetchDescriptor<Download>())) ?? []).filter { $0.batchTitle == "Stub Set at the Lake" }
        await model.showInCrate(batch: setItems)
        check("Show in Crate on a set shows only its songs", model.collection == "Stub Set at the Lake" && model.selectedTrack?.collection == model.collection)
        model.resetCrateFilter()
        for track in tracks() where track.collection == "Stub Set at the Lake" { model.removeFromCrate(track) }
        model.composer.clear()

        // S-064 search YouTube Music
        do {
            let composer = model.composer, kept = composer.options
            composer.options = DownloadOptions(audioFormat: .mp3High)
            func row(_ id: String, _ title: String, _ artist: String, _ time: String) -> String {
                #"{"musicResponsiveListItemRenderer":{"playlistItemData":{"videoId":"\#(id)"},"flexColumns":[{"musicResponsiveListItemFlexColumnRenderer":{"text":{"runs":[{"text":"\#(title)"}]}}},{"musicResponsiveListItemFlexColumnRenderer":{"text":{"runs":[{"text":"\#(artist)"},{"text":" • "},{"text":"Album"},{"text":" • "},{"text":"\#(time)"}]}}}]}}"#
            }
            let owned = tracks().first { $0.durationSeconds > 0 }
            if owned?.artist.isEmpty == true { owned?.artist = "Stub Artist" }
            let time = StatusText.duration(owned?.durationSeconds ?? 0)
            let page = Data("[\(row("stubsearch1", "New Song", "New Artist", "3:20")),\(row("stubsearch2", owned?.title ?? "", owned?.artist ?? "", time)),\(row("stubsearch3", "Third Song", "New Artist", "3:30"))]".utf8)
            composer.answer = { _ in page }
            composer.text = "new song"
            try? await Task.sleep(for: .milliseconds(800))
            check("words are not searched until Return", composer.lookup == .idle && composer.needsSearch)
            model.startFromComposer()
            func results() -> [FoundSong] { if case .songs(_, let songs) = composer.lookup { songs } else { [] } }
            _ = await waitUntil(10) { !results().isEmpty }
            check("a search lists songs with artist, album and length", results().count == 3 && results().first?.artist == "New Artist" && results().first?.album == "Album" && results().first?.seconds == 200)
            check("Download waits for a tick", !composer.canDownload)
            // S-088: marks for songs that are here.
            await model.refreshOwned()
            let folder = owned.map { URL(fileURLWithPath: $0.path).deletingLastPathComponent().lastPathComponent }
            let mark = results().count == 3 ? model.copy(of: results()[1]) : nil
            check("a song that is here is marked with its folder, a new one is not", mark?.isSame == true && mark?.place == folder && model.copy(of: results()[0]) == nil && model.ownedCount(results()) == 1, "\(String(describing: mark))")
            let remix = model.copy(of: FoundSong(id: "stubremix1", title: "\(owned?.title ?? "") (Extended Mix)", artist: owned?.artist ?? "", seconds: (owned?.durationSeconds ?? 0) + 90))
            check("another version has its own mark", remix?.isSame == false && remix?.track == owned?.uuid, "\(String(describing: remix)) for \(owned?.artist ?? "") - \(owned?.title ?? "")")
            if let owned {
                // The stub's songs are not real sound, so this one gets some.
                let sound = URL(fileURLWithPath: "/tmp/Segue-owned-card-test.wav"), stub = owned.path
                try? writeSilence(to: sound, seconds: 5)
                owned.path = sound.path
                model.sidebar = .home
                model.ownedCard = "stubsearch2"
                model.listen(to: owned)
                check("the card plays the file that is here, and the page stays", model.player.id == owned.uuid && model.player.playing && model.sidebar == .home && model.ownedCard != nil, model.problem ?? "")
                model.listen(to: owned)
                check("a second click pauses it", model.player.id == owned.uuid && !model.player.playing)
                model.player.close()
                owned.path = stub
                try? FileManager.default.removeItem(at: sound)
                model.openInCrate(owned)
            }
            check("Show in Crate on the card closes it and shows the song, and the results stay", model.ownedCard == nil && model.sidebar == .crate && model.crateSelection == owned?.uuid && results().count == 3)
            model.sidebar = .home
            let had = Set(((try? model.context.fetch(FetchDescriptor<Download>())) ?? []).map(\.uuid))
            func fresh() -> [Download] { ((try? model.context.fetch(FetchDescriptor<Download>())) ?? []).filter { !had.contains($0.uuid) } }
            if let first = results().first { model.download(first) }
            check("a song downloads from its row and the results stay", fresh().map(\.title) == ["New Artist - New Song"] && results().count == 3, "\(fresh().map(\.title))")
            composer.toggleSong("stubsearch3")
            check("a ticked song can be downloaded", composer.canDownload && composer.songsToDownload.map(\.id) == ["stubsearch3"])
            model.startFromComposer()
            check("the ticks clear after Download", composer.chosenSongs.isEmpty && fresh().count == 2)
            _ = await waitUntil(20) { fresh().allSatisfy { $0.state == .done } }
            check("found songs finish like any download", fresh().allSatisfy { $0.state == .done && $0.urlString.hasPrefix("https://www.youtube.com/watch?v=stubsearch") })
            let asks = model.asksAboutDuplicates
            model.asksAboutDuplicates = true
            model.download(results()[0])
            check("a song that is here already asks first", fresh().count == 2 && model.duplicatePrompt?.isSingle == true)
            model.cancelDuplicates()
            model.download(results()[1])
            let place = owned.map { URL(fileURLWithPath: $0.path).deletingLastPathComponent().lastPathComponent }
            check("a song in another folder asks first and names the folder", fresh().count == 2 && place != nil && model.duplicatePrompt?.place == place && model.duplicatePrompt?.track == owned?.uuid, "\(String(describing: model.duplicatePrompt))")
            model.showDuplicateInCrate()
            check("Show in Crate downloads nothing and selects the copy", fresh().count == 2 && model.duplicatePrompt == nil && model.crateSelection == owned?.uuid && results().count == 3)
            model.download(results()[1])
            model.resolveDuplicates(.skip)
            check("Skip downloads nothing and the results stay", fresh().count == 2 && results().count == 3)
            model.asksAboutDuplicates = asks
            composer.text = "another song"
            check("results stay while the next search is typed", results().count == 3 && composer.needsSearch)

            composer.answer = { _ in nil }
            composer.lookUpNow()
            _ = await waitUntil(10) { results().count == 2 }
            check("the Downloader searches when the page does not answer", results().map(\.title) == ["Found One", "Found Two"], "\(composer.lookup)")
            composer.text = "nothing here"
            composer.lookUpNow()
            _ = await waitUntil(10) { if case .failed = composer.lookup { true } else { false } }
            check("a search without results says so", composer.lookup == .failed("No songs found for “nothing here”. Check the spelling, or paste a link."), "\(composer.lookup)")
            composer.answer = nil
            composer.clear()
            composer.options = kept
            let links = Set(fresh().map(\.urlString))
            _ = await waitUntil(10) { tracks().contains { links.contains($0.source) } }
            try? await Task.sleep(for: .milliseconds(500))
            for track in tracks() where links.contains(track.source) { model.removeFromCrate(track) }
            for item in fresh() { model.remove(item, trashFile: false) }
        }

        // S-068 more results, and albums, artists, and playlists
        do {
            let composer = model.composer, kept = composer.options
            composer.options = DownloadOptions(audioFormat: .mp3High)
            func song(_ id: String, _ title: String) -> String {
                #"{"musicResponsiveListItemRenderer":{"playlistItemData":{"videoId":"\#(id)"},"flexColumns":[{"musicResponsiveListItemFlexColumnRenderer":{"text":{"runs":[{"text":"\#(title)"}]}}},{"musicResponsiveListItemFlexColumnRenderer":{"text":{"runs":[{"text":"New Artist"}]}}}]}}"#
            }
            func shelf(_ rows: [String], next: String? = nil) -> Data {
                let rest = next.map { #","continuations":[{"nextContinuationData":{"continuation":"\#($0)"}}]"# } ?? ""
                return Data(#"{"musicShelfRenderer":{"contents":[\#(rows.joined(separator: ","))]\#(rest)}}"#.utf8)
            }
            let first = shelf([song("stubmore001", "More One"), song("stubmore002", "More Two")], next: "page2")
            let second = shelf([song("stubmore002", "More Two"), song("stubmore003", "More Three")])
            let albums = shelf([#"{"musicResponsiveListItemRenderer":{"navigationEndpoint":{"browseEndpoint":{"browseId":"MPREb_stub"}},"flexColumns":[{"musicResponsiveListItemFlexColumnRenderer":{"text":{"runs":[{"text":"Stub Album"}]}}}]}}"#])
            let album = shelf([song("stubalbum01", "Album One")], next: "page2"), rest = shelf([song("stubalbum02", "Album Two")])
            let albumCode = String(decoding: MusicSearch.request(for: "x", kind: .albums).httpBody ?? Data(), as: UTF8.self).contains("EgWKAQIYAWoMEA4QChADEAQQCRAF")
            composer.answer = { request in
                let address = request.url?.absoluteString ?? "", body = String(decoding: request.httpBody ?? Data(), as: UTF8.self)
                if address.contains("/browse") { return address.contains("ctoken") ? rest : album }
                if address.contains("ctoken") { return second }
                return body.contains("EgWKAQIYAWoMEA4QChADEAQQCRAF") ? albums : first
            }
            composer.text = "more"
            composer.lookUpNow()
            // The page may be on screen, and then its last row asks for more by itself.
            _ = await waitUntil(10) { composer.shownSongs.count >= 2 }
            composer.toggleSong("stubmore001")
            await composer.loadMore()
            _ = await waitUntil(5) { composer.shownSongs.count == 3 }
            check("scrolling adds songs, none twice, and keeps the ticks", composer.shownSongs.map(\.title) == ["More One", "More Two", "More Three"] && composer.chosenSongs == ["stubmore001"] && composer.more == nil, "\(composer.shownSongs.map(\.title)) \(composer.chosenSongs)")
            composer.show(.albums)
            _ = await waitUntil(10) { if case .collections = composer.lookup { true } else { false } }
            var found: [FoundCollection] = []
            if case .collections(_, let list) = composer.lookup { found = list }
            check("another kind searches with the same words", albumCode && found.map(\.title) == ["Stub Album"] && composer.chosenSongs.isEmpty, "\(composer.lookup)")
            if let one = found.first { composer.open(one) }
            _ = await waitUntil(10) { composer.shownSongs.count >= 1 }
            let every = await composer.allSongsOfPage()
            check("an album opens into all its songs", every?.map(\.title) == ["Album One", "Album Two"] && every?.first?.album == "Stub Album", "\(every?.map(\.title) ?? [])")
            func fresh() -> [Download] { ((try? model.context.fetch(FetchDescriptor<Download>())) ?? []).filter { $0.batchTitle == "Stub Album" } }
            model.downloadFound(every ?? [], batchTitle: "Stub Album")
            check("Download All makes one group and the album stays open", fresh().count == 2 && composer.pages.count == 1)
            _ = await waitUntil(20) { fresh().allSatisfy { $0.state == .done } }
            composer.closePage()
            check("Back returns to the results", composer.pages.isEmpty && composer.hasResults)
            composer.answer = nil
            composer.clear()
            composer.searchKind = .songs
            composer.options = kept
            await letDownloadsJoin(model)
            let links = Set(fresh().map(\.urlString))
            _ = await waitUntil(10) { tracks().filter { links.contains($0.source) }.count == 2 }
            for track in tracks() where links.contains(track.source) { model.removeFromCrate(track) }
            for item in fresh() { model.remove(item, trashFile: false) }
        }

        // S-069 always know where a song goes
        do {
            let composer = model.composer, kept = composer.options, before = model.saveFolder, recent = Preferences.recentFolders
            composer.options = DownloadOptions(audioFormat: .mp3High)
            let first = URL(fileURLWithPath: "/tmp/Segue-folder-first", isDirectory: true), second = URL(fileURLWithPath: "/tmp/Segue-folder-second", isDirectory: true)
            for folder in [first, second] { try? FileManager.default.removeItem(at: folder) }
            func inside(_ folder: URL) -> [String] { ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).filter { !$0.hasPrefix(".") } }
            model.useFolder(first)
            check("a chosen folder heads the recent ones", model.recentFolders.first?.path == first.path && model.recentFolders.contains { FolderList.clean($0.path) == FolderList.clean(before.path) })
            let one = model.downloadFound([FoundSong(id: "stubfolder1", title: "Folder One", artist: "New Artist", seconds: 61)]).first
            check("Download says where the song goes", model.saveNotice?.folder == first && model.saveNotice?.downloads == one.map { [$0.uuid] })
            // Before it is finished: the file must not land in the first folder.
            if let notice = model.saveNotice { await model.changeFolder(of: notice, to: second) }
            _ = await waitUntil(20) { one?.state == .done }
            check("Change Folder moves a running download and is kept for the next", one?.filePath.hasPrefix(second.path) == true && inside(first).isEmpty && model.saveFolder == second && model.saveNotice?.moved == true, one?.filePath ?? "-")
            await letDownloadsJoin(model)
            _ = await waitUntil(10) { tracks().contains { $0.source == one?.urlString } }
            if let one, let track = tracks().first(where: { $0.source == one.urlString }) {
                track.notes = "keep me"
                let count = tracks().count, id = track.uuid
                await model.move([one.uuid], to: first)
                check("a finished song moves and its track keeps its notes", one.filePath.hasPrefix(first.path) && one.fileExists && inside(second).isEmpty
                      && model.track(id)?.path == one.filePath && model.track(id)?.notes == "keep me" && tracks().count == count, one.filePath)
                check("moving one song leaves the Save folder alone", model.saveFolder == second)
                // A file with the same name is kept.
                try? Data("x".utf8).write(to: second.appending(path: (one.filePath as NSString).lastPathComponent))
                await model.move([one.uuid], to: second)
                check("moving never replaces a file", inside(second).count == 2 && one.fileExists, "\(inside(second))")
                let file = one.filePath
                await model.move([one.uuid], to: URL(fileURLWithPath: "/dev/null/nowhere", isDirectory: true))
                check("a folder that cannot be used says so and moves nothing", model.problem != nil && one.filePath == file && one.fileExists)
                model.problem = nil
                model.removeFromCrate(track)
            } else { check("the moved song is in the Crate", false) }
            let two = model.downloadFound([FoundSong(id: "stubfolder2", title: "Folder Two", artist: "New Artist", seconds: 61)]).first
            model.useFolder(first)
            _ = await waitUntil(20) { two?.state == .done }
            check("a song goes where Segue said, also when the folder changes later", two?.filePath.hasPrefix(second.path) == true, two?.filePath ?? "-")
            await letDownloadsJoin(model)
            _ = await waitUntil(10) { tracks().contains { $0.source == two?.urlString } }
            for track in tracks() where track.source == two?.urlString { model.removeFromCrate(track) }
            for item in [one, two].compactMap({ $0 }) { model.remove(item, trashFile: false) }
            for folder in [first, second] { try? FileManager.default.removeItem(at: folder) }
            model.useFolder(before)
            Preferences.recentFolders = recent
            model.saveNotice = nil
            composer.options = kept
        }

        // S-070 YouTube refuses an address now and then
        do {
            let file = "/tmp/Segue-stub-refuse"
            setenv("SEGUE_STUB_REFUSE", file, 1)
            func one(_ id: String, refusals: Int) async -> Download? {
                try? String(repeating: "x\n", count: refusals).write(toFile: file, atomically: true, encoding: .utf8)
                let item = model.downloadFound([FoundSong(id: id, title: "Refused \(refusals)", artist: "New Artist", seconds: 61)]).first
                _ = await waitUntil(30) { item?.state.isActive == false }
                return item
            }
            let some = await one("stubrefuse1", refusals: 3)
            check("a refused download tries again by itself", some?.state == .done && some?.fileExists == true, some?.errorMessage ?? "-")
            let never = await one("stubrefuse2", refusals: 50)
            let left = (try? String(contentsOfFile: file, encoding: .utf8))?.count { $0 == "\n" }
            check("it gives up in the end and says why", never?.state == .failed && left == 50 - Refusal.retries - 1 && never?.errorMessage.hasPrefix("YouTube refused") == true, "\(left ?? -1) \(never?.errorMessage ?? "-")")
            unsetenv("SEGUE_STUB_REFUSE")
            try? FileManager.default.removeItem(atPath: file)
            await letDownloadsJoin(model)
            _ = await waitUntil(10) { tracks().contains { $0.source == some?.urlString } }
            for track in tracks() where track.source == some?.urlString { model.removeFromCrate(track) }
            for item in [some, never].compactMap({ $0 }) { model.remove(item, trashFile: true) }
            model.saveNotice = nil
        }

        // S-066 suggestions from the Crate
        do {
            func found(_ id: String, _ title: String, _ artist: String) -> String {
                #"{"musicResponsiveListItemRenderer":{"playlistItemData":{"videoId":"\#(id)"},"flexColumns":[{"musicResponsiveListItemFlexColumnRenderer":{"text":{"runs":[{"text":"\#(title)"}]}}},{"musicResponsiveListItemFlexColumnRenderer":{"text":{"runs":[{"text":"\#(artist)"}]}}}]}}"#
            }
            func radio(_ id: String, _ title: String, _ time: String = "3:00") -> String {
                #"{"playlistPanelVideoRenderer":{"videoId":"\#(id)","title":{"runs":[{"text":"\#(title)"}]},"longBylineText":{"runs":[{"text":"New Artist"}]},"lengthText":{"runs":[{"text":"\#(time)"}]}}}"#
            }
            let suggestions = model.suggestions, here = tracks().first { $0.durationSeconds > 0 }
            let search = Data("[\(tracks().prefix(5).enumerated().map { found("stubseed00\($0.offset)", $0.element.title, $0.element.artist) }.joined(separator: ","))]".utf8)
            let rows = (1...9).map { radio("stubradio0\($0)", "Suggested \($0)") } + [radio("stubowned01", here?.title ?? "", StatusText.duration(here?.durationSeconds ?? 0))]
            let list = Data("[\(rows.joined(separator: ","))]".utf8)
            suggestions.answer = { request in request.url?.path().hasSuffix("/next") == true ? list : search }
            await model.loadSuggestions()
            let songs = suggestions.shelves.flatMap(\.songs)
            check("For You suggests songs that go with the Crate", suggestions.shelves.first?.id == "picked" && songs.count >= 9 && suggestions.problem == nil, "\(suggestions.shelves.map(\.title)) \(suggestions.problem ?? "")")
            check("a song in the Crate is not suggested, and none comes twice", here != nil && !songs.contains { $0.id == "stubowned01" } && Set(songs.map(\.id)).count == songs.count)
            // Slow enough to see the loading page.
            suggestions.answer = { _ in try? await Task.sleep(for: .milliseconds(400)); return nil }
            let refresh = Task { await model.loadSuggestions() }
            let answers = await waitUntil(1) { suggestions.isLoading }
            await refresh.value
            check("Refresh shows the loading page, and it ends", answers && !suggestions.isLoading)
            check("a refresh without internet keeps the shelves and says why", suggestions.shelves.flatMap(\.songs) == songs && suggestions.problem?.hasPrefix("Unable to reach YouTube Music") == true)
            let had = Set(((try? model.context.fetch(FetchDescriptor<Download>())) ?? []).map(\.uuid)), kept = model.composer.options
            model.composer.options = DownloadOptions(audioFormat: .mp3High)
            model.musicTab = .forYou
            if let first = songs.first { model.download(first) }
            func fresh() -> [Download] { ((try? model.context.fetch(FetchDescriptor<Download>())) ?? []).filter { !had.contains($0.uuid) } }
            check("a suggestion downloads from its card and For You stays open", fresh().count == 1 && model.musicTab == .forYou && fresh().latest(of: songs, since: suggestions.loadedAt).count == 1)
            _ = await waitUntil(20) { fresh().allSatisfy { $0.state == .done } }
            let links = Set(fresh().map(\.urlString))
            _ = await waitUntil(10) { tracks().contains { links.contains($0.source) } }
            for track in tracks() where links.contains(track.source) { model.removeFromCrate(track) }
            for item in fresh() { model.remove(item, trashFile: false) }
            model.composer.options = kept
            suggestions.answer = nil
            suggestions.setForTesting([])

            // S-100 Home: suggestions for one folder, new singles, and more shelves
            do {
                let watched = model.watched, folders = model.crateFolders, save = model.saveFolder, recent = Preferences.recentFolders
                let root = AppModel.resolved("/tmp") + "/Segue-home"
                let made = (0..<16).map { n in
                    let track = Track(TrackInfo(path: "\(root)/\(n < 14 ? "House" : "Hindi")/\(n).mp3", title: "Home \(n)", artist: "Home Artist \(n)", genre: "", bpm: nil, key: nil, durationSeconds: 200))
                    track.source = "https://www.youtube.com/watch?v=stubhome\(100 + n)"
                    model.context.insert(track)
                    return track
                }
                try? model.context.save()
                model.watched = WatchedFolder(root: root)
                model.crateFolders = ["Empty", "Hindi", "House"]
                suggestions.answer = { HomeReplies.answer($0) }
                model.suggest(for: "House")
                await model.loadSuggestions()
                let first = suggestions.shelves, all = first.flatMap(\.songs)
                let seeds = Set(all.filter { !$0.id.hasPrefix("new") }.compactMap { Int($0.id.prefix(3)) })
                check("a folder's suggestions come from its own songs only", first.first?.title == "Goes with Your House Folder" && seeds.count == Suggestions.seedCount && seeds.allSatisfy { $0 < 114 }, "\(first.map(\.title)) \(seeds)")
                check("a folder's chip saves new downloads there", model.saveFolder.path == root + "/House" && model.musicTab == .forYou, model.saveFolder.path)
                let singles = first.first { $0.id == "releases" }?.songs ?? []
                check("the newest singles of its artists have a shelf", singles.count == Suggestions.artistCount && singles.allSatisfy { $0.artist.hasPrefix("Home Artist") }, "\(singles.map(\.artist))")
                await model.addSuggestions()
                let more = suggestions.shelves
                check("the end of the page brings more shelves, and no song comes twice", more.count > first.count && more.prefix(first.count).map(\.id) == first.map(\.id)
                      && Set(more.flatMap(\.songs).map(\.id)).count == more.flatMap(\.songs).count, "\(first.count) \(more.count)")
                for _ in 0..<6 { await model.addSuggestions() }
                check("it ends when every song of the folder was used", !suggestions.canAdd && !suggestions.isAdding)
                model.suggest(for: "Empty")
                await model.loadSuggestions()
                check("a folder without songs says so", suggestions.shelves.isEmpty && suggestions.problem?.contains("Empty") == true)
                model.stepSuggestionFolder(2)
                check("a folder keeps its suggestions", suggestions.folder == "House" && suggestions.shelves.count >= more.count)
                model.suggest(for: nil)
                check("For You saves where downloads went before", model.saveFolder == save && suggestions.folder == nil, model.saveFolder.path)
                model.suggest(for: "Hindi")
                let other = URL(fileURLWithPath: root + "/House", isDirectory: true)
                model.useFolder(other)
                model.suggest(for: nil)
                check("a folder chosen by hand stays", model.saveFolder == other, model.saveFolder.path)
                model.showMusic(.downloads)
                check("Downloads opens on Home", model.sidebar == .home && model.musicTab == .downloads)
                model.showMusic(.forYou)
                suggestions.answer = nil
                for track in made { model.context.delete(track) }
                try? model.context.save()
                for name in ["House", "Hindi", "Empty"] { suggestions.setForTesting([], folder: name) }
                model.watched = watched
                model.crateFolders = folders
                model.useFolder(save)
                Preferences.recentFolders = recent
            }

            // S-093 songs like one song
            func loaded() async { _ = await waitUntil(10) { model.composer.pages.last?.isLoading == false } }
            if let here {
                model.composer.clear()
                model.composer.answer = { request in request.url?.path().hasSuffix("/next") == true ? list : search }
                model.sidebar = .crate
                model.crateSelection = here.uuid
                model.moreLikeThis()
                await loaded()
                let page = model.composer.pages.last
                check("More Like This opens songs like the selected track", model.sidebar == .home && model.composer.showsSearch && page?.songs.count == 9 && page?.collection.title == "More Like “\(here.title)”",
                      "\(page?.songs.map(\.title) ?? []) \(page?.problem ?? "")")
                check("a song that is here is not among them", page?.songs.contains { $0.id == "stubowned01" } == false)
                if let first = page?.songs.first {
                    model.composer.toggleSong(first.id)
                    check("a ticked song can be downloaded", model.composer.canDownload && model.composer.songsToDownload == [first])
                    model.moreLike(first)
                    await loaded()
                    check("a song in that list opens its own list, without itself", model.composer.pages.count == 2 && model.composer.pages.last?.songs.contains { $0.id == first.id } == false && model.composer.chosenSongs.isEmpty)
                    model.closeMusicPage()
                    check("Back goes to the first list", model.sidebar == .home && model.composer.pages.count == 1)
                }
                model.closeMusicPage()
                check("Back goes to the track in the Crate", model.sidebar == .crate && model.crateSelection == here.uuid && !model.composer.showsSearch)
                model.composer.answer = { _ in nil }
                model.moreLike(here)
                await loaded()
                check("without internet the list says why", model.composer.pages.last?.problem?.hasPrefix("Unable to reach YouTube Music") == true)
                model.composer.answer = nil
                model.composer.clear()
                model.crateSelection = nil
            }
        }

        // S-094 the next song in the Crate's list
        do {
            let page = model.sidebar, volume = model.player.volume
            var made: [Track] = [], files: [URL] = []
            for (index, name) in ["Next A", "Next B", "Next C", "Next D", "Other"].enumerated() {
                let file = URL(fileURLWithPath: AppModel.resolved("/tmp")).appending(path: "Segue-next/\(index == 0 ? "Hindi" : "House")/\(index).wav")
                try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? writeSilence(to: file, seconds: 2)
                let track = Track(TrackInfo(path: file.path, title: name, artist: "Play Next Test", genre: "House", bpm: name == "Other" ? 90 : 124, key: CamelotKey("8A"), durationSeconds: 2))
                model.context.insert(track)
                made.append(track); files.append(file)
            }
            try? model.context.save()
            // The third song's file is gone.
            try? FileManager.default.removeItem(at: files[2])
            model.player.volume = 0
            model.resetCrateFilter()
            model.crateFilter.search = "Play Next Test"
            model.crateFilter.minBPM = 120
            model.sidebar = .crate
            let listed = await waitUntil(5) { model.crateList.tracks.map(\.title) == ["Next A", "Next B", "Next C", "Next D"] }
            check("Play Next follows the search and filters of the Crate", listed, "\(model.crateList.tracks.map(\.title))")
            model.sidebar = .home
            try? await Task.sleep(for: .milliseconds(400))
            model.sidebar = .crate
            try? await Task.sleep(for: .milliseconds(600))
            check("the Crate keeps its search while another page is open", model.crateFilter.search == "Play Next Test" && model.crateList.tracks.count == 4)
            model.crateSelection = made[0].uuid
            model.preview(made[0])
            check("the name moves for a song from the Crate", model.nameMoves)
            let second = await waitUntil(6) { model.player.id == made[1].uuid && model.player.playing }
            check("when a song ends, the one below it plays and is selected", second && model.crateSelection == made[1].uuid)
            let fourth = await waitUntil(6) { model.player.id == made[3].uuid && model.player.playing }
            check("a song without its file is skipped", fourth && model.problem == nil, model.problem ?? "")
            let ended = await waitUntil(6) { model.player.id == made[3].uuid && !model.player.playing }
            try? await Task.sleep(for: .milliseconds(300))
            check("the end of the list is the end", ended && model.player.id == made[3].uuid && !model.player.playing)
            // S-099 the folder of the song that plays, beside the one of a selected song
            let watched = model.watched, folders = model.crateFolders
            model.watched = WatchedFolder(root: AppModel.resolved("/tmp") + "/Segue-next")
            model.crateFolders = ["Hindi", "House"]
            var marked: String? { model.folderSong.flatMap(model.crateFolder(of:)) }
            model.playsNext = false
            model.crateSelection = made[1].uuid
            check("selecting a song marks its folder", marked == "House", marked ?? "none")
            model.preview(made[0])
            check("playing a song marks its folder, with another song still selected", marked == "Hindi" && model.crateSelection == made[1].uuid, marked ?? "none")
            model.crateSelection = made[3].uuid
            check("selecting a song while another plays marks the selected one", marked == "House", marked ?? "none")
            model.crateFolder = "Hindi"
            check("in an open folder the mark is on the song that plays there, not on a selected one elsewhere", marked == "Hindi", marked ?? "none")
            model.player.close()
            check("in an open folder nothing is marked for a song that is not on screen", marked == nil, marked ?? "none")
            model.crateFolder = nil
            model.playsNext = true
            model.preview(made[0])
            let along = await waitUntil(6) { model.player.id == made[1].uuid }
            check("the mark goes along to the next song", along && marked == "House" && model.crateSelection == made[3].uuid, marked ?? "none")
            model.player.close()
            model.watched = watched
            model.crateFolders = folders
            model.playsNext = false
            model.preview(made[0])
            _ = await waitUntil(6) { !model.player.playing }
            try? await Task.sleep(for: .milliseconds(300))
            check("switched off, the player stops after the song", model.player.id == made[0].uuid && !model.player.playing)
            model.playsNext = true
            model.sidebar = .home
            model.preview(made[0])
            _ = await waitUntil(6) { !model.player.playing }
            try? await Task.sleep(for: .milliseconds(300))
            check("a song from another page has no next one", model.player.id == made[0].uuid && !model.player.playing)
            model.player.close()
            model.player.volume = volume
            model.resetCrateFilter()
            model.crateSelection = nil
            model.crateList.tracks = []
            for track in made { model.context.delete(track) }
            try? model.context.save()
            for file in files { try? FileManager.default.removeItem(at: file) }
            model.crateFocus = nil
            model.sidebar = page
        }

        // S-067 play a song before downloading it
        do {
            let preview = model.songPreview, song = FoundSong(id: "stubplay001", title: "Heard First", artist: "New Artist", seconds: 2)
            let before = tracks().count, rows = (try? model.context.fetchCount(FetchDescriptor<Download>())) ?? 0
            preview.toggle(song)
            check("a song that is on its way says so", preview.state(of: song) == .loading)
            _ = await waitUntil(10) { preview.state != .loading }
            let failed = preview.state
            preview.setForTesting(song, .playing, time: 1)
            check("the name stays still for a song that is not downloaded", !model.nameMoves)
            preview.setForTesting(song, failed)
            check("a song that cannot play says why", { if case .failed = preview.state { true } else { false } }(), "\(preview.state)")
            let file = URL(fileURLWithPath: "/tmp/Segue-preview-test.wav"), shortFile = URL(fileURLWithPath: "/tmp/Segue-preview-short.wav")
            do {
                let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)!
                let audio = try AVAudioFile(forWriting: file, settings: [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 44_100, AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 16])
                let silence = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 44_100 * 4)!
                silence.frameLength = silence.frameCapacity
                try audio.write(from: silence)
                let short = try AVAudioFile(forWriting: shortFile, settings: audio.fileFormat.settings)
                silence.frameLength = 44_100 * 3 / 2
                try short.write(from: silence)
            } catch { check("the test sound is made", false, "\(error)") }
            setenv("SEGUE_STUB_STREAM", file.absoluteString, 1)
            preview.toggle(song)
            _ = await waitUntil(10) { preview.state == .playing }
            check("a song plays before it is downloaded, with YouTube's length", preview.state == .playing && preview.duration == 2, "\(preview.state) \(preview.duration)")
            preview.toggle(song)
            check("a second click pauses", preview.state == .paused && preview.song == song)
            // S-096 its page in the browser
            let opens = model.openLink
            var opened: [String] = []
            model.openLink = { opened.append($0.absoluteString) }
            preview.toggle()
            model.openInYouTubeMusic(song)
            check("Open in YouTube Music opens the song's page and pauses it here", opened == ["https://music.youtube.com/watch?v=stubplay001"] && preview.state == .paused && preview.song == song, "\(opened) \(preview.state)")
            model.openInYouTubeMusic(song)
            check("a paused song stays paused", opened.count == 2 && preview.state == .paused)
            model.openLink = opens
            // S-098 the browser for links
            let browsers = Browser.installed()
            check("the Mac's browsers are found, each one once", !browsers.isEmpty && Set(browsers.map(\.id)).count == browsers.count && !browsers.contains { $0.app.path.contains("/Caches/") }, browsers.map(\.name).joined(separator: ", "))
            check("links go to the Mac's default until a browser is picked", Browser.chosen == nil)
            Preferences.browser = browsers.last?.id
            check("a picked browser gets the links", Browser.chosen == browsers.last && Browser.chosen != nil)
            Preferences.browser = "com.example.removed"
            check("a browser that is gone gives way to the Mac's default", Browser.chosen == nil)
            Preferences.browser = nil
            preview.toggle()
            _ = await waitUntil(8) { preview.state == .paused }
            check("a song stops at its end and can start again", preview.state == .paused && preview.time == 0, "\(preview.state) \(preview.time)")
            setenv("SEGUE_STUB_STREAM", shortFile.absoluteString, 1)
            preview.toggle(FoundSong(id: "stubplay002", title: "Ends Early", seconds: 2))
            _ = await waitUntil(10) { preview.state == .playing }
            _ = await waitUntil(8) { preview.state == .paused }
            check("a song shorter than YouTube says still ends", preview.state == .paused && preview.time == 0 && preview.duration < 1.6, "\(preview.state) \(preview.duration)")
            preview.close()
            check("playing saves nothing", preview.song == nil && tracks().count == before && ((try? model.context.fetchCount(FetchDescriptor<Download>())) ?? 0) == rows)
            unsetenv("SEGUE_STUB_STREAM")
            try? FileManager.default.removeItem(at: file)
            try? FileManager.default.removeItem(at: shortFile)
        }

        // S-031 and S-032 filters and wheel
        let all = tracks()
        model.resetCrateFilter()
        check("an empty filter shows every track", model.visibleEntries(all).count == all.count)
        model.chooseWheelKey(CamelotKey("8A")!)
        let wheel = model.visibleEntries(all).map(\.title).sorted()
        check("choosing 8A lists 8A, 7A, 9A, and 8B only", wheel == ["Four", "One", "Two"], wheel.joined(separator: ", "))
        model.chooseWheelKey(CamelotKey("8A")!)
        check("choosing the same key again shows everything", model.wheelKey == nil && model.visibleEntries(all).count == all.count)
        model.crateFilter.minBPM = 127
        model.crateFilter.search = "FOUR"
        check("filters and search combine", model.visibleEntries(all).map(\.title) == ["Four"])
        model.resetCrateFilter()

        // S-102 songs added today
        if let one = named("One"), let two = named("Two") {
            let before = (one.addedAt, two.addedAt), midnight = Calendar.current.startOfDay(for: .now)
            one.addedAt = midnight
            two.addedAt = midnight.addingTimeInterval(-60)
            check("Added today has the songs since midnight and none from last night", Shelf.today.includes(one, model: model) && !Shelf.today.includes(two, model: model) && Shelf.recent.includes(two, model: model))
            (one.addedAt, two.addedAt) = before
        }

        // S-033 Mix Finder
        if let one = named("One") {
            let found = model.suggestions(for: one, includeAdvanced: true)
            let titles = found.compactMap { suggestion in all.first { $0.uuid.uuidString == suggestion.id }?.title }
            check("the Mix Finder puts the nearest safe tempo first", titles.first == "Two" && found.first?.move == .oneStepUp && found.first?.bpmDifference == 1, titles.joined(separator: ", "))
            check("the Mix Finder leaves out keys that do not fit", !titles.contains("Three"))
        } else { check("the Mix Finder has a track to start from", false) }

        // S-034 practice pair
        model.pickPracticePair()
        let pair = model.practicePair
        let pairTitles = [pair?.0, pair?.1].compactMap { id in id.flatMap { model.track($0)?.title } }
        check("a Practice Pair is two different tracks that fit", pair != nil && pair?.0 != pair?.1 && !pairTitles.contains("Three"), pairTitles.joined(separator: ", "))
        check("the Practice Pair selects its first track", model.crateSelection == pair?.0)

        // S-071 the two decks
        if let pair, let other = tracks().first(where: { $0.uuid != pair.0 && $0.uuid != pair.1 }) {
            model.refreshDecks()
            check("the Practice Pair is on the decks", model.decks.a?.id == pair.0 && model.decks.b?.id == pair.1)
            check("the decks light the window in their key colors", ThemeStore.shared.deckA == model.track(pair.0)?.key && ThemeStore.shared.deckB == model.track(pair.1)?.key)
            model.swapDecks()
            check("Swap Decks puts each song on the other deck", model.decks.a?.id == pair.1 && model.decks.b?.id == pair.0)
            model.load(other, on: .b)
            check("a track goes on one deck and the other deck stays", model.decks.a?.id == pair.1 && model.decks.b?.id == other.uuid && model.practicePair?.1 == other.uuid)
            let key = other.keyCode
            other.keyCode = key == "3B" ? "4B" : "3B"
            model.saveChanges()
            check("a changed key shows on the deck", model.decks.b?.key == other.key && ThemeStore.shared.deckB == other.key)
            other.keyCode = key
            model.practicePair = nil
            model.refreshDecks()
            check("the decks are empty without a pair or a song", model.decks.a == nil && model.decks.b == nil)
            model.practicePair = pair
            model.refreshDecks()

            // S-071 waveforms show how loud a part is, not its loudest moment
            let shape = URL(fileURLWithPath: "/tmp/Segue-shape-test.wav")
            try? writeLoudThenQuiet(to: shape)
            let wave = try? Envelope.read(shape)
            let loud = WaveDrawing.sample(wave, at: 0.1, over: 0.3, of: 1), quiet = WaveDrawing.sample(wave, at: 0.6, over: 0.3, of: 1)
            check("a quiet part is drawn lower than a loud one, even with a loud click in it", loud > 0.9 && quiet < 0.3, "\(loud) \(quiet)")
            // S-086 lows, mids and highs
            let bands = WaveDrawing.bands(wave, at: 0.1, over: 0.3), soft = WaveDrawing.bands(wave, at: 0.6, over: 0.3)
            check("the bands of a quiet part are lower too, and none goes past the top", bands.max() > 0.8 && bands.max() <= 1 && soft.max() < 0.3, "\(bands) \(soft)")
            try? FileManager.default.removeItem(at: shape)

            // S-087 the moving waves hit when the song does
            let beats = URL(fileURLWithPath: "/tmp/Segue-beats-test.wav")
            try? writeKicks(to: beats, bpm: 120, seconds: 70)
            if let wave = try? Envelope.read(beats, bpm: 120), wave.structure != nil {
                let (start, step) = wave.steps
                let kicks = (30..<60).map { 0.1 + Double($0) * 0.5 }
                let away = kicks.map { abs((($0 - start) / step).rounded() * step + start - $0) }.max() ?? 1
                check("a bar stands on every kick", away < 0.03, "\(away)")
                check("the bar of a kick is taller than the one after it", kicks.allSatisfy { wave.bar(at: $0, length: step).max() > 1.5 * wave.bar(at: $0 + step, length: step).max() })
                let on = kicks.map { wave.kick(at: $0 + 0.04) }.sorted()[15], before = kicks.map { wave.kick(at: $0 - 0.04) }.sorted()[15]
                check("the ring around the wheel jumps on the kick and rests before it", on > 0.5 && before < on / 2, "\(on) \(before)")
                check("the wave and the ring rest outside the song", wave.kick(at: -1) == 0 && wave.kick(at: 1e6) == 0 && wave.bar(at: 1e6, length: step) == .zero)
            } else { check("a song with beats for the moving waves", false) }
            try? FileManager.default.removeItem(at: beats)

            // S-078 the heart beats with the song
            if let wave {
                let high = wave.pulse(at: 0.1, of: 1), low = wave.pulse(at: 0.6, of: 1)
                check("the heart grows with a loud part and rests outside the song", high > low && high <= 1 && wave.pulse(at: 2, of: 1) == 0 && wave.pulse(at: -1, of: 1) == 0, "\(high) \(low)")
            }

            // S-077 light or dark mode for Segue alone
            check("Segue follows the Mac at first", ThemeStore.shared.mode == .system && NSApp.appearance == nil)
            ThemeStore.shared.mode = .light
            let light = NSApp.effectiveAppearance.name
            ThemeStore.shared.mode = .dark
            check("light and dark change the whole app", light == .aqua && NSApp.effectiveAppearance.name == .darkAqua, "\(light.rawValue) \(NSApp.effectiveAppearance.name.rawValue)")
            ThemeStore.shared.mode = .system
            check("System follows the Mac again", NSApp.appearance == nil)

            // S-076 the font of titles is in the app, with its license
            let fonts = Bundle.main.resourceURL?.appending(path: "Fonts")
            check("the font for titles loads from the app", NSFont(name: Font.titleFamily, size: 20)?.familyName == Font.titleFamily)
            if let title = NSFont(name: Font.titleFamily, size: 20) {
                let others = ["Привет", "あい", "अआ"].map { CTFontCopyPostScriptName(CTFontCreateForString(title, $0 as CFString, CFRange(location: 0, length: $0.utf16.count))) as String }
                check("titles in other alphabets have letters", !others.contains { $0.contains("LastResort") || $0.contains(Font.titleFamily) }, others.joined(separator: " "))
            }
            check("the font's license is in the app", fonts.map { FileManager.default.fileExists(atPath: $0.appending(path: "OFL.txt").path) } == true)

            // S-073 one song in the player, two only on the Practice page
            let before = model.sidebar
            let sound = URL(fileURLWithPath: "/tmp/Segue-player-test.wav")
            if let mate = model.track(pair.0), (try? writeSilence(to: sound)) != nil {
                let alone = other, paths = (mate.path, other.path)
                mate.path = sound.path; alone.path = sound.path
                defer { mate.path = paths.0; other.path = paths.1; try? FileManager.default.removeItem(at: sound) }
                for page in [SidebarItem.crate, .studio, .home, .sets] {
                    model.sidebar = page
                    try? model.player.load(mate, at: 0, autoPlay: false)
                    model.refreshDecks()
                    check("the player has one song on \(page.title)", !model.playerShowsPair && ThemeStore.shared.deckA == mate.key && ThemeStore.shared.deckB == nil)
                }
                // S-079 from the player to what mixes with the song
                model.sidebar = .studio
                model.crateSelection = nil
                model.crateFilter.search = "zzz"
                model.showsMixFinder = false
                check("the player offers its song on Studio", model.songToShowInCrate?.uuid == mate.uuid)
                model.showPlayingInCrate()
                check("Show in Crate from the player selects the song and opens the Mix Finder",
                      model.sidebar == .crate && model.crateSelection == mate.uuid && model.showsMixFinder && !model.crateFilter.isActive && model.player.id == mate.uuid)
                check("the Crate offers it only for another song", model.songToShowInCrate == nil)
                model.crateSelection = alone.uuid
                check("with another song selected, the player offers its song again", model.songToShowInCrate?.uuid == mate.uuid)
                model.sidebar = .practice
                model.refreshDecks()
                check("the pair on Practice has no Show in Crate", model.playerShowsPair && model.songToShowInCrate == nil)
                model.toggleFullPlayer()
                check("the pair on Practice does not fill the window", !model.canFillWindow && !model.fullPlayer.isOpen)
                check("the player has the page's pair on Practice", model.playerShowsPair && model.decks.a?.id == pair.0 && model.decks.b?.id == pair.1)
                try? model.player.load(alone, at: 0, autoPlay: false)
                model.refreshDecks()
                check("a song from outside the pair plays on its own on Practice", !model.playerShowsPair && model.decks.a?.id == pair.0 && model.practicePair?.0 == pair.0)
                model.player.close()
                model.refreshDecks()
                check("the pair is back when that song is closed", model.playerShowsPair)
            } else { check("there are songs to play for the player checks", false) }
            model.sidebar = before
            model.refreshDecks()

            // A song played on the Crate page is noted when the page closes.
            let page = model.sidebar
            model.sidebar = .crate
            other.lastPlayed = nil
            model.played[other.uuid] = .now
            check("playing in the Crate does not change the list at once", other.lastPlayed == nil)
            model.sidebar = .studio
            check("the play is noted when the Crate closes", other.lastPlayed != nil && model.played.isEmpty)
            model.sidebar = page
        } else { check("there are tracks for the decks", false) }

        // S-035 a finished audio download joins the Crate
        let composer = model.composer
        composer.options = DownloadOptions(audioFormat: .mp3High)
        composer.text = "https://youtu.be/crate-dl-01"
        composer.lookUpNow()
        _ = await waitUntil(10) { composer.canDownload }
        let countBefore = tracks().count
        if let item = model.startDownloadFromComposer() {
            _ = await waitUntil(15) { item.state == .done }
            _ = await waitUntil(10) { tracks().count == countBefore + 1 }
            check("a finished audio download joins the Crate", tracks().contains { $0.path == item.filePath })
            check("adding the same file again does not duplicate it", model.addTracks([TrackInfo(path: item.filePath)]) == 0)
            // S-059 from a finished download to its track
            model.crateFilter.search = "nothing has this name"
            model.crateSelection = nil
            model.showsMixFinder = false
            model.sidebar = .home
            await model.showInCrate(item)
            check("Show in Crate selects the downloaded track, clears the filters and opens the Mix Finder",
                  model.sidebar == .crate && model.selectedTrack?.path == item.filePath && !model.crateFilter.isActive && model.showsMixFinder)
            if let track = model.selectedTrack { model.removeFromCrate(track) }
            await model.showInCrate(item)
            check("Show in Crate brings back a removed track", model.selectedTrack?.path == item.filePath && tracks().count == countBefore + 1)
            item.kindRaw = "video"
            check("a video from an older version has no Show in Crate", !item.joinsCrate)
            item.state = .failed
            model.markInterrupted()
            check("a video that never finished comes back as a song", !item.isOldVideo)
            item.state = .done
        } else { check("an audio download starts for the Crate", false) }

        // Remove
        if let five = named("Dee - Five") {
            let count = tracks().count
            model.crateSelection = five.uuid
            model.removeFromCrate(five)
            check("Remove from Crate takes the track out and keeps the file", tracks().count == count - 1 && model.crateSelection == nil && fm.fileExists(atPath: folder.appending(path: "Dee - Five.mp3").path))
        }

        // Learn: drills can be ticked off, and a drill that needs two tracks gets the Practice Pair
        model.drillsDone.insert("beat")
        check("a drill can be marked as done", model.drillsDone.contains("beat"))
        model.drillsDone.remove("beat")
        check("a drill can be marked as not done", !model.drillsDone.contains("beat"))
        model.sidebar = .crate
        model.pickPracticePair(showCrate: false)
        check("picking tracks for a drill does not change the page", model.sidebar == .crate && (model.practicePair != nil || model.practiceMessage != nil))

        // Sets
        let setTracks = tracks().filter { ["One", "Two", "Three", "Four"].contains($0.title) }
        check("the Crate has tracks to plan a set with", setTracks.count == 4)
        model.addToCurrentSet([setTracks[0]])
        check("adding a track makes Set 1 when there is none", model.sets.count == 1 && model.currentSet?.name == "Set 1" && model.currentSet?.trackIDs.count == 1)
        model.addToCurrentSet(setTracks)
        check("a track already in the set is not added twice", model.currentSet?.trackIDs.count == 4)
        if let set = model.currentSet {
            let before = model.items(of: set).map(\.title)
            model.moveTracks(in: set, from: IndexSet(integer: 0), to: 4)
            check("a track can be moved to the end of the set", model.items(of: set).map(\.title) == Array(before.dropFirst()) + [before[0]])
            model.suggestOrderForCurrentSet()
            let ordered = model.items(of: set).map(\.setItem)
            check("Suggest Order keeps every track and starts with the slowest",
                  ordered.count == 4 && ordered.first?.bpm == ordered.compactMap(\.bpm).min())
            let file = URL(fileURLWithPath: "/tmp/Segue-set-test.m3u8")
            try? fm.removeItem(at: file)
            check("a set exports as a playlist file", model.writePlaylist(for: set, to: file))
            let text = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
            check("the playlist lists every track in order", text.hasPrefix("#EXTM3U") && ordered.allSatisfy { text.contains($0.path) })
            // Export as a folder: copies in set order, a playlist beside them, originals untouched.
            for item in ordered {
                try? fm.createDirectory(atPath: (item.path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
                if !fm.fileExists(atPath: item.path) { fm.createFile(atPath: item.path, contents: Data("audio".utf8)) }
            }
            let outParent = URL(fileURLWithPath: "/tmp/Segue-set-folder-test")
            try? fm.removeItem(at: outParent)
            try? fm.createDirectory(at: outParent, withIntermediateDirectories: true)
            let exported = await model.exportSetAsFolder(set, into: outParent, reveal: false)
            check("a set exports as a folder with every track", exported?.copied == ordered.count && exported?.skipped == 0)
            if let folder = exported?.folder {
                let names = ((try? fm.contentsOfDirectory(atPath: folder.path)) ?? []).sorted()
                check("the folder holds numbered copies and a playlist",
                      names.filter { !$0.hasSuffix(".m3u8") }.count == ordered.count && names.contains { $0.hasSuffix(".m3u8") } && names.first?.hasPrefix("01 ") == true)
                let list = (try? String(contentsOf: folder.appendingPathComponent("\(set.name).m3u8"), encoding: .utf8)) ?? ""
                check("the folder playlist points at the copies", list.contains(folder.path) && !ordered.contains { list.contains($0.path) })
                check("the originals are untouched", ordered.allSatisfy { fm.fileExists(atPath: $0.path) })
            } else {
                check("the folder export returned a folder", false)
            }
            let again = await model.exportSetAsFolder(set, into: outParent, reveal: false)
            check("exporting twice makes a second folder", again != nil && again?.folder != exported?.folder)
            if let first = ordered.first, let track = model.track(UUID(uuidString: first.id)!) {
                model.remove(track, from: set)
                check("a track can be removed from a set and stays in the Crate", set.trackIDs.count == 3 && model.track(track.uuid) != nil)
            }
            model.currentSetID = set.uuid
            model.deleteCurrentSet()
            check("deleting a set keeps the tracks", model.sets.isEmpty && tracks().count > 4)
        }

        await checkPlaylistsAndGoodMixes(model)
        await checkWatchedFolders(model)
        await checkMissingSongs(model)
        await checkRenamedFolders(model)
        await checkNewFolders(model)
        await checkHotCues(model)

        // Clear Crate
        model.asksToClearCrate = true
        check("Clear Crate asks first and removes nothing yet", model.asksToClearCrate && !tracks().isEmpty)
        model.asksToClearCrate = false
        model.chooseWheelKey(CamelotKey("8A")!)
        model.clearCrate()
        check("Clear Crate empties the Crate and its filters", tracks().isEmpty && model.wheelKey == nil && !model.crateFilter.isActive)
        check("Clear Crate keeps the music files", fm.fileExists(atPath: folder.appending(path: "Ana - One [8A 126].mp3").path))
        model.analyseFile = nil
    }

    // MARK: Playlists and Good Mixes (S-061, S-062)

    private static func checkPlaylistsAndGoodMixes(_ model: AppModel) async {
        let songs = Array(model.tracks.prefix(3))
        guard songs.count == 3 else { check("there are songs for a playlist", false); return }
        let (a, b, c) = (songs[0], songs[1], songs[2])

        func views(_ view: NSView?) -> [NSView] { (view?.subviews ?? []).flatMap { [$0] + views($0) } }
        model.beginNewPlaylist(with: [a])
        let opened = await waitUntil(5) { NSApp.windows.contains { $0.attachedSheet != nil } }
        let parts = views(NSApp.windows.compactMap(\.attachedSheet).first?.contentView)
        check("New Playlist asks for a name", opened && parts.contains { ($0 as? NSTextField)?.isEditable == true }, "\(opened)")
        model.playlistNaming?.name = "  Sunset "
        model.commitPlaylistName()
        let list = model.playlists.first
        check("a new playlist starts with the song", model.playlists.count == 1 && list?.name == "Sunset" && list?.trackIDs == [a.uuid] && model.playlistNaming == nil)
        guard let list else { return }
        check("a song joins an existing playlist", model.add([b], to: list) == 1 && list.trackIDs == [a.uuid, b.uuid])
        check("a song is in a playlist once", model.add([b], to: list) == 0 && list.trackIDs.count == 2)
        model.beginNewPlaylist(with: [c])
        model.playlistNaming?.name = "sunset"
        model.commitPlaylistName()
        check("a name that is taken adds to that playlist", model.playlists.count == 1 && list.trackIDs.count == 3)
        model.beginNewPlaylist(with: [c])
        model.playlistNaming?.name = "  "
        model.commitPlaylistName()
        check("a playlist without a name is not made", model.playlists.count == 1)
        model.remove([c.uuid], from: list)
        check("a song leaves the playlist and stays in the Crate", list.trackIDs == [a.uuid, b.uuid] && model.track(c.uuid) != nil)

        model.saveGoodMix(a, b, note: " Swap the bass at the drop ")
        check("two songs are saved as a Good Mix with a note", model.goodMix(a.uuid, b.uuid)?.note == "Swap the bass at the drop")
        model.saveGoodMix(b, a)
        check("the same two songs are saved once, and the note stays", model.goodMixes.count == 1 && model.goodMixes.first?.note.isEmpty == false)
        check("a song has no Good Mix with itself", model.saveGoodMix(a, a) == nil)
        model.toggleGoodMix(a, b)
        check("the thumb never removes a mix with a note", model.goodMixes.count == 1 && model.sidebar == .playlists)
        model.toggleGoodMix(b, c)
        model.toggleGoodMix(b, c)
        check("the thumb saves and takes out a mix without a note", model.goodMixes.count == 1)

        model.problem = nil
        model.removeFromCrate(b)
        check("a song in a playlist or Good Mix stays in the Crate", model.track(b.uuid) != nil && model.problem?.contains("Sunset") == true && model.problem?.contains("Good Mixes") == true)
        model.problem = nil
        if let mix = model.goodMixes.first { model.remove(mix) }
        check("a Good Mix can be removed", model.goodMixes.isEmpty)
        model.undoRemoveMix()
        check("Undo brings a Good Mix back with its note", model.goodMixes.first?.note == "Swap the bass at the drop")
        if let mix = model.goodMixes.first { model.remove(mix) }
        model.removedMix = nil
        model.delete(list)
        check("deleting a playlist keeps the songs", model.playlists.isEmpty && model.track(a.uuid) != nil && model.track(b.uuid) != nil)
        model.sidebar = .crate
    }

    // MARK: Watched Folders (S-060)

    private static func checkWatchedFolders(_ model: AppModel) async {
        let fm = FileManager.default
        let root = URL(fileURLWithPath: "/tmp/Segue-selftest-watched", isDirectory: true)
        try? fm.removeItem(at: root)
        func put(_ path: String) {
            let url = root.appending(path: path)
            try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? Data(count: 500).write(to: url)
        }
        func inside() -> [Track] { model.tracks.filter { $0.path.contains("Segue-selftest-watched") } }
        func titles() -> [String] { inside().map(\.title).sorted() }
        put("House/Zed - Alpha [Am 124].mp3")
        put("House/Deeper/Zed - Beta [Em 125].mp3")
        put("Stems/Zed - Kick [Am 124].wav")
        let place = AppModel.resolved(root.path)
        let choices = await model.subfolders(of: place)
        check("Watched Folders lists each subfolder with its new songs", choices.map(\.name) == ["House", "Stems"] && choices.map(\.newSongs) == [2, 1], "\(choices)")

        model.setWatched(WatchedFolder(root: place, skipped: ["Stems"]))
        _ = await waitUntil(15) { inside().count == 2 }
        check("songs in ticked folders join the Crate, subfolders inside them too", titles() == ["Alpha", "Beta"], titles().joined(separator: ", "))

        try? await Task.sleep(for: .seconds(1))
        put("Added Later/Zed - Gamma [Dm 126].mp3")
        let noticed = await waitUntil(20) { titles().contains("Gamma") }
        check("a new song in a new folder is noticed by itself", noticed && !titles().contains("Kick"), titles().joined(separator: ", "))

        // S-074 one watched folder in the Crate
        put("Empty Now/readme.txt")
        let listed = await waitUntil(20) { model.crateFolders == ["Added Later", "Empty Now", "House"] }
        check("the folder menu has every ticked folder and no other", listed, "\(model.crateFolders)")
        model.crateFolder = "House"
        check("the folders beside the songs count them", AppModel.songs(model.tracks.map(\.path), perFolderOf: model.watched ?? WatchedFolder(root: ""))["House"] == 2)
        check("a folder shows its songs and the ones in its subfolders", model.tracks.filter(model.isInCrateFolder).map(\.title).sorted() == ["Alpha", "Beta"])
        model.crateFolder = nil
        if let beta = model.tracks.first(where: { $0.title == "Beta" }), let loose = model.tracks.first(where: { model.crateFolder(of: $0) == nil }) {
            // S-099 the folder of a song
            check("a song in a deeper folder names its watched folder", model.crateFolder(of: beta) == "House", "\(model.crateFolder(of: beta) ?? "none")")
            check("a song outside the watched folders has none", !loose.path.contains("/House/"))
            model.openFolder(of: beta)
            check("Show Folder of Song shows that folder and keeps the song", model.crateFolder == "House" && model.selectedTrack == beta && model.crateReveal == beta.uuid)
        } else { check("a song in House and one outside are there", false, model.tracks.map(\.path).joined(separator: ", ")) }
        model.crateFolder = "Empty Now"
        check("an empty folder shows no songs", !model.tracks.contains(where: model.isInCrateFolder))
        try? fm.removeItem(at: root.appending(path: "Empty Now"))
        let gone = await waitUntil(20) { !model.crateFolders.contains("Empty Now") }
        check("a folder that is deleted leaves the menu, and the Crate shows all tracks", gone && model.crateFolder == nil)
        model.crateFolder = "House"
        model.showCrate()
        check("Show in Crate is not limited to the last folder", model.crateFolder == nil)

        if let beta = inside().first(where: { $0.title == "Beta" }) {
            beta.notes = "keep me"
            try? fm.moveItem(at: root.appending(path: "House/Deeper/Zed - Beta [Em 125].mp3"), to: root.appending(path: "Added Later/Zed - Beta [Em 125].mp3"))
            let followed = await waitUntil(20) { beta.fileExists }
            check("a song that moves to another folder keeps its notes", followed && beta.notes == "keep me" && titles() == ["Alpha", "Beta", "Gamma"], titles().joined(separator: ", "))
        } else { check("the moved song is in the Crate", false) }

        if let alpha = inside().first(where: { $0.title == "Alpha" }) {
            let path = alpha.path
            model.removeFromCrate(alpha)
            await model.addNewSongs()
            check("a song removed from the Crate stays out", !titles().contains("Alpha"))
            await model.addMusic([URL(fileURLWithPath: path)])
            check("adding it by hand brings it back", titles().contains("Alpha"))
        }

        // Analyse All Tracks Again
        await model.folderCheck?.value
        await model.analysisTask?.value
        await model.addMusic([root.appending(path: "Stems")])
        await model.analysisTask?.value
        model.watcher?.stop()
        put("House/Zed - Delta [Am 128].mp3")
        var looked: [String] = []
        let analyseBefore = model.analyseFile
        let seen = PathLog()
        model.analyseFile = { path, _ in await seen.add(path); return nil }
        model.analyseAllAgain()
        await model.analysisTask?.value
        looked = await seen.paths.filter { $0.contains("Segue-selftest-watched") }.map { URL(fileURLWithPath: $0).lastPathComponent }.sorted()
        model.analyseFile = analyseBefore
        check("Analyse All adds new songs first and leaves unticked folders alone",
              looked.contains { $0.contains("Delta") } && looked.contains { $0.contains("Alpha") } && !looked.contains { $0.contains("Kick") }, looked.joined(separator: ", "))
        model.setWatched(nil)
        put("House/Zed - Epsilon [Am 128].mp3")
        check("without watched folders the folder menu is empty", model.crateFolders.isEmpty)
        check("Stop Watching adds nothing more", await model.addNewSongs() == 0 && !titles().contains("Epsilon"))
        for track in inside() { model.removeFromCrate(track) }
        try? fm.removeItem(at: root)
    }

    // MARK: Missing songs (S-082)

    private static func checkMissingSongs(_ model: AppModel) async {
        let fm = FileManager.default
        let root = URL(fileURLWithPath: "/tmp/Segue-selftest-missing", isDirectory: true)
        let away = URL(fileURLWithPath: "/tmp/Segue-selftest-missing-away", isDirectory: true)
        try? fm.removeItem(at: root)
        try? fm.removeItem(at: away)
        func file(_ path: String) -> URL { root.appending(path: path) }
        func put(_ path: String) {
            try? fm.createDirectory(at: file(path).deletingLastPathComponent(), withIntermediateDirectories: true)
            try? Data(count: 500).write(to: file(path))
        }
        func song(_ title: String) -> Track? { model.tracks.first { $0.title == title && $0.path.contains("Segue-selftest-missing") } }
        func isMissing(_ title: String) -> Bool { song(title).map { model.missing.removable.contains($0.uuid) } ?? false }
        let files = ["House/Yan - Ash [Am 124].mp3", "House/Yan - Birch [Em 125].mp3", "House/Yan - Cedar [Dm 126].mp3", "House/Yan - Dogwood [Am 127].mp3", "House/Yan - Elm [Am 128].mp3"]
        files.forEach(put)
        model.setWatched(WatchedFolder(root: AppModel.resolved(root.path)))
        _ = await waitUntil(15) { ["Ash", "Birch", "Cedar", "Dogwood", "Elm"].allSatisfy { song($0) != nil } }
        await model.folderCheck?.value
        guard let ash = song("Ash"), let cedar = song("Cedar") else { check("the songs for the missing check are in the Crate", false); return }
        check("songs with a file are not missing", !["Ash", "Birch", "Cedar", "Dogwood", "Elm"].contains(where: isMissing))
        ash.notes = "keep me"; ash.stars = 4; ash.energy = 7; ash.cues.set(0, at: 12, name: "In"); ash.cues.set(1, at: 48); ash.favourite = true
        let ashID = ash.uuid
        let list = Playlist(name: "Missing check")
        model.context.insert(list)
        list.trackIDs = [cedar.uuid]
        model.saveChanges()

        let before = model.missing.kept
        for path in files.prefix(3) { try? fm.removeItem(at: file(path)) }
        try? fm.createDirectory(at: file("Later"), withIntermediateDirectories: true)
        try? fm.moveItem(at: file(files[3]), to: file("Later/Yan - Dogwood [Am 127].mp3"))
        let noticed = await waitUntil(20) { isMissing("Ash") && isMissing("Birch") }
        await model.folderCheck?.value
        check("deleted songs are noticed by themselves", noticed && model.showsMissing)
        check("a song in a playlist is counted but stays", !isMissing("Cedar") && model.missing.kept == before + 1, "\(model.missing.kept)")
        check("a song that only moved is not missing", !isMissing("Dogwood") && song("Dogwood")?.fileExists == true)

        model.hideMissing()
        check("the line about missing songs can be closed", !model.showsMissing)
        try? fm.removeItem(at: file(files[4]))
        check("another missing song opens it again", await waitUntil(20) { isMissing("Elm") && model.showsMissing })
        await model.folderCheck?.value

        model.watcher?.stop()
        // As if on a drive that is not connected. Without its mark Segue cannot follow the folder.
        Preferences.folderTrail = [:]
        try? fm.moveItem(at: root, to: away)
        await model.findMissing()
        check("nothing is missing while the music folder is away", model.missing == MissingTracks())
        await model.removeMissing()
        check("and Remove takes nothing out then", song("Ash") != nil && song("Dogwood") != nil && model.removedMissing.isEmpty)
        try? fm.moveItem(at: away, to: root)
        await model.findMissing()

        model.crateSelection = ashID
        await model.removeMissing()
        check("Remove takes out every missing song at once", song("Ash") == nil && song("Birch") == nil && song("Elm") == nil && !model.showsMissing && model.crateSelection == nil)
        check("songs with a file and songs in a playlist stay", song("Cedar") != nil && song("Dogwood") != nil)
        await model.undoRemoveMissing()
        let back = song("Ash")
        check("Undo brings them back with notes, cues and rating",
              back?.uuid == ashID && back?.notes == "keep me" && back?.stars == 4 && back?.energy == 7 && back?.cues.cues.map(\.time) == [12, 48] && back?.cues[0]?.name == "In" && back?.favourite == true
              && back?.keyCode == "8A" && song("Birch") != nil && song("Elm") != nil && model.removedMissing.isEmpty)
        let properties = Schema([Track.self]).entities.first { $0.name == "Track" }?.attributes.count ?? 0
        check("Undo copies every property of a track", properties == Track.copiedProperties, "\(properties)")

        await model.removeMissing()
        put(files[0])
        await model.addNewSongs()
        check("a removed song joins again when its file comes back", song("Ash") != nil)
        await model.undoRemoveMissing()
        check("Undo does not add a song twice", model.tracks.filter { $0.title == "Ash" && $0.path.contains("Segue-selftest-missing") }.count == 1)

        model.setWatched(nil)
        model.delete(list)
        for title in ["Ash", "Birch", "Cedar", "Dogwood", "Elm"] { if let track = song(title) { model.removeFromCrate(track) } }
        model.hiddenMissing = []
        try? fm.removeItem(at: root)
    }

    // MARK: Folders with a new name (S-092)

    private static func checkRenamedFolders(_ model: AppModel) async {
        let fm = FileManager.default
        let home = URL(fileURLWithPath: "/tmp/Segue-selftest-renamed", isDirectory: true), saveBefore = model.saveFolder, recent = Preferences.recentFolders
        try? fm.removeItem(at: home)
        let place = AppModel.resolved(home.path)
        func put(_ path: String) {
            let url = home.appending(path: path)
            try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? Data(count: 500).write(to: url)
        }
        func rename(_ old: String, _ new: String) { try? fm.moveItem(at: home.appending(path: old), to: home.appending(path: new)) }
        func inside() -> [Track] { model.tracks.filter { $0.path.contains("Segue-selftest-renamed") } }
        func titles() -> [String] { inside().map(\.title).sorted() }
        func song(_ title: String) -> Track? { inside().first { $0.title == title } }
        /// Every check of the folders, also the one a rename starts by itself, is over.
        func settle() async {
            try? await Task.sleep(for: .seconds(3))
            while let check = model.folderCheck { await check.value; await Task.yield() }
        }
        let all = ["Beech", "Fir", "Larch", "Maple", "Oak"]
        put("Main/House/Yan - Oak [Am 124].mp3"); put("Main/House/Late/Yan - Fir [Am 124].mp3"); put("Main/House/Yan - Beech [Am 124].mp3")
        put("Main/Melodic/Yan - Maple [Em 125].mp3"); put("Main/Random/Yan - Larch [Dm 126].mp3"); put("Main/Practice/Yan - Click [Am 120].mp3")
        model.setWatched(WatchedFolder(root: place + "/Main", skipped: ["Practice"]))
        _ = await waitUntil(15) { inside().count == all.count }
        await settle()
        guard titles() == all, let oak = song("Oak") else { check("the songs for the rename check are in the Crate", false, "\(titles())"); return }
        oak.notes = "keep me"
        let id = oak.uuid

        // A folder in the main folder. No waiting: the look before a download must find it.
        model.crateFolder = "House"
        let edition = model.ownedEdition
        rename("Main/House", "Main/Deep House")
        model.followFolders()
        check("songs follow a renamed folder at once, with their notes", inside().allSatisfy(\.fileExists) && model.track(id)?.path == place + "/Main/Deep House/Yan - Oak [Am 124].mp3" && oak.notes == "keep me"
              && song("Fir")?.path == place + "/Main/Deep House/Late/Yan - Fir [Am 124].mp3", oak.path)
        let copy = model.owned(in: []).copy(link: "x", artist: oak.artist, title: oak.title, seconds: oak.durationSeconds)
        check("the question and the marks have the new name", copy?.place == "Deep House" && model.ownedEdition > edition, copy?.place ?? "-")
        check("the Crate still shows that folder", model.crateFolder == "Deep House")
        await settle()
        check("a renamed folder adds no song twice", titles() == all && model.crateFolders == ["Deep House", "Melodic", "Random"], "\(titles()) \(model.crateFolders)")

        rename("Main/Deep House", "Main/deep house")
        await settle()
        check("a name that changes only in its capitals counts too", oak.path == place + "/Main/deep house/Yan - Oak [Am 124].mp3" && titles() == all, oak.path)

        rename("Main/Practice", "Main/Rehearsal")
        await settle()
        check("Save to offers the ticked folders and no other", model.watchedChoices.map(\.lastPathComponent) == ["deep house", "Melodic", "Random"], "\(model.watchedChoices.map(\.lastPathComponent))")
        check("an unticked folder stays unticked under its new name", model.watched?.skipped == ["Rehearsal"] && titles() == all, "\(model.watched?.skipped ?? []) \(titles())")

        // Save to, and a download that is on its way.
        model.useFolder(home.appending(path: "Main/Random", directoryHint: .isDirectory))
        await model.rememberFolders()
        rename("Main/Random", "Main/New Finds")
        let item = model.downloadFound([FoundSong(id: "stubrename1", title: "Renamed Save", artist: "New Artist", seconds: 61)]).first
        check("Save to follows its folder", model.saveFolder.lastPathComponent == "New Finds" && Preferences.recentFolders.contains(place + "/Main/New Finds"), model.saveFolder.path)
        await model.rememberFolders()
        rename("Main/New Finds", "Main/Finds")
        _ = await waitUntil(20) { item?.state == .done || item?.state == .failed }
        check("a running download lands in the renamed folder, and the old one is not made again",
              item?.state == .done && item?.fileExists == true && item?.filePath.contains("/Main/Finds/") == true && !fm.fileExists(atPath: place + "/Main/New Finds") && !fm.fileExists(atPath: place + "/Main/Random"), "\(item?.filePath ?? "-") \(item?.errorMessage ?? "")")
        let left = ((try? fm.contentsOfDirectory(atPath: place + "/Main/Finds")) ?? []).filter { $0.hasPrefix(".segue-") }
        check("nothing half-made stays behind", left.isEmpty, "\(left)")
        await letDownloadsJoin(model)
        _ = await waitUntil(10) { song("Renamed Save") != nil }
        await settle()

        // The main folder itself.
        rename("Main", "Music")
        await settle()
        check("the main folder is followed, with its songs, its ticks and Save to",
              model.watched == WatchedFolder(root: place + "/Music", skipped: ["Rehearsal"]) && inside().allSatisfy(\.fileExists) && oak.path.hasPrefix(place + "/Music/") && model.saveFolder.path.hasSuffix("/Music/Finds")
              && item?.fileExists == true && song("Click") == nil && inside().count == all.count + 1, "\(model.watched?.root ?? "-") \(titles())")
        put("Music/Melodic/Yan - Willow [Am 124].mp3")
        check("and new songs in it are still noticed", await waitUntil(20) { song("Willow") != nil })
        await settle()

        // The rename happened before Segue remembered folders, and a download made the old one again.
        model.watcher?.stop()
        Preferences.folderTrail = [:]
        let count = inside().count
        rename("Music", "#DJ")
        put("Music/Finds/Yan - Stray [Am 124].mp3")
        model.startWatching()
        await settle()
        check("a main folder renamed earlier is found by its songs", model.watched == WatchedFolder(root: place + "/#DJ", skipped: ["Rehearsal"]) && inside().count == count && inside().allSatisfy(\.fileExists)
              && model.track(id)?.notes == "keep me" && model.saveFolder.path.hasSuffix("/#DJ/Finds") && !model.showsMissing, "\(model.watched?.root ?? "-") \(titles()) \(model.saveFolder.path)")

        // Gone for real: no empty copy of the main folder.
        model.watcher?.stop()
        Preferences.folderTrail = [:]
        try? fm.moveItem(at: home.appending(path: "#DJ"), to: URL(fileURLWithPath: "/tmp/Segue-selftest-renamed-away", isDirectory: true))
        let none = model.downloadFound([FoundSong(id: "stubrename2", title: "Nowhere", artist: "New Artist", seconds: 61)])
        check("while the main folder is away, Download says so and makes no new one", none.isEmpty && model.problem != nil && !fm.fileExists(atPath: place + "/#DJ"))
        model.problem = nil

        model.setWatched(nil)
        check("without Watched Folders, Save to offers the folders used last", model.watchedChoices.isEmpty && !model.recentFolders.isEmpty)
        model.saveFolderMoved(to: saveBefore)
        Preferences.recentFolders = recent
        for track in inside() { model.removeFromCrate(track) }
        if let item { model.remove(item, trashFile: false) }
        for url in [home, URL(fileURLWithPath: "/tmp/Segue-selftest-renamed-away", isDirectory: true)] { try? fm.removeItem(at: url) }
    }

    // MARK: New folders, and moving songs (S-109, S-110)

    private static func checkNewFolders(_ model: AppModel) async {
        let fm = FileManager.default
        let home = URL(fileURLWithPath: "/tmp/Segue-selftest-newfolder", isDirectory: true), saveBefore = model.saveFolder, recent = Preferences.recentFolders
        try? fm.removeItem(at: home)
        let place = AppModel.resolved(home.path)
        func file(_ path: String) -> String { place + "/" + path }
        func put(_ path: String) {
            let url = URL(fileURLWithPath: file(path))
            try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? Data(count: 500).write(to: url)
        }
        func inside() -> [Track] { model.tracks.filter { $0.path.contains("Segue-selftest-newfolder") } }
        func song(_ title: String) -> Track? { inside().first { $0.title == title } }
        func settle() async {
            try? await Task.sleep(for: .seconds(3))
            while let check = model.folderCheck { await check.value; await Task.yield() }
        }
        func name(_ made: Result<String, FolderProblem>) -> String? { try? made.get() }
        put("House/Zed - Iris [Am 124].wav")
        // A real one, to play while it moves.
        if let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1), let silence = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 44_100 * 30),
           let sound = try? AVAudioFile(forWriting: URL(fileURLWithPath: file("House/Zed - Iris [Am 124].wav")), settings: [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 44_100, AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 16]) {
            silence.frameLength = silence.frameCapacity
            try? sound.write(from: silence)
        }
        put("House/Zed - Rose [Am 124].mp3"); put("House/Zed - Lily [Am 124].mp3")
        put("Melodic/Zed - Rose [Am 124].mp3"); put("Practice/Zed - Tick [Am 120].mp3")
        model.setWatched(WatchedFolder(root: place, skipped: ["Practice"]))
        _ = await waitUntil(15) { inside().count == 4 }
        await settle()
        guard let iris = song("Iris"), let lily = song("Lily"), inside().count == 4 else { check("the songs for the folder check are in the Crate", false, "\(inside().map(\.path))"); return }

        check("a new folder is on the disk, in the Crate and in Save to at once", name(model.makeWatchedFolder(" Afro House ")) == "Afro House" && fm.fileExists(atPath: file("Afro House"))
              && model.crateFolders == ["Afro House", "House", "Melodic"] && model.watchedChoices.contains { $0.lastPathComponent == "Afro House" }, "\(model.crateFolders)")
        let folders = AppModel.folderNames(in: place).count
        check("a name that is there gives that folder and makes no second one", name(model.makeWatchedFolder("afro house")) == "Afro House" && AppModel.folderNames(in: place).count == folders)
        check("a name with a slash is refused", name(model.makeWatchedFolder("Hip-Hop/R&B")) == nil && AppModel.folderNames(in: place).count == folders)
        check("an unticked folder with that name is ticked again", name(model.makeWatchedFolder("practice")) == "Practice" && model.watched?.skipped == [])
        check("and its songs join the Crate", await waitUntil(15) { song("Tick") != nil })
        await settle()

        // Moving, with everything Segue knows about the songs.
        iris.notes = "keep me"
        iris.cues.set(0, at: 12)
        let id = iris.uuid
        model.beginNewPlaylist(with: [iris])
        model.playlistNaming?.name = "Movers"
        model.commitPlaylistName()
        let list = model.currentPlaylist
        let item = Download(url: URL(string: "https://youtu.be/movedsong01")!, title: "Iris", thumbnail: nil, durationSeconds: 60, options: DownloadOptions(audioFormat: .m4a))
        item.state = .done; item.filePath = iris.path; item.folderPath = file("House")
        model.context.insert(item)
        try? model.player.load(iris, at: 0)
        let edition = model.ownedEdition
        let rose = inside().first { $0.path == file("House/Zed - Rose [Am 124].mp3") }
        await model.moveSongs([id, rose?.uuid ?? id], to: "Melodic")
        check("songs move with their files, and one with a name that is taken gets a number", iris.path == file("Melodic/Zed - Iris [Am 124].wav") && iris.fileExists && !fm.fileExists(atPath: file("House/Zed - Iris [Am 124].wav"))
              && rose?.path == file("Melodic/Zed - Rose [Am 124] 2.mp3") && rose?.fileExists == true && fm.fileExists(atPath: file("Melodic/Zed - Rose [Am 124].mp3")), "\(iris.path) \(rose?.path ?? "-")")
        check("notes, cues, playlists, the player and the download go along", iris.notes == "keep me" && iris.cues[0]?.time == 12 && list?.trackIDs == [id] && model.player.id == id
              && item.filePath == iris.path && item.folderPath == file("Melodic") && model.crateFolder(of: iris) == "Melodic" && model.ownedEdition > edition, "\(item.filePath)")
        let time = model.player.time
        check("a song that plays goes on while its file moves", await waitUntil(5) { model.player.playing && model.player.time > time + 0.5 })
        await settle()
        check("a move adds no song twice and none looks missing", inside().count == 5 && !model.showsMissing, "\(inside().map(\.path))")
        await model.moveSongs([id], to: "Melodic")
        check("a song that is there already stays", iris.path == file("Melodic/Zed - Iris [Am 124].wav") && model.movedSongs?.moves.count == 2)
        await model.undoMoveSongs()
        check("Undo puts them back under their old names", iris.path == file("House/Zed - Iris [Am 124].wav") && iris.fileExists && rose?.path == file("House/Zed - Rose [Am 124].mp3") && rose?.fileExists == true
              && item.filePath == iris.path && model.movedSongs == nil, "\(iris.path) \(rose?.path ?? "-")")
        await model.moveSongs([lily.uuid], to: "Afro House")
        try? fm.moveItem(atPath: file("Afro House"), toPath: file("Afro"))
        model.followFolders()
        await model.undoMoveSongs()
        check("Undo works after the folder got another name", lily.path == file("House/Zed - Lily [Am 124].mp3") && lily.fileExists, lily.path)
        try? fm.removeItem(atPath: lily.path)
        await model.moveSongs([lily.uuid], to: "Melodic")
        check("a song without a file is named, not moved", model.problem?.contains("no file to move") == true && model.movedSongs == nil, model.problem ?? "-")
        model.problem = nil
        model.crateMulti = [id, lily.uuid]
        check("a drag on a selected song takes all selected ones, on another only that", Set(model.songs(dragged: [id])) == [id, lily.uuid] && model.songs(dragged: [rose?.uuid ?? id]) == [rose?.uuid ?? id])
        model.crateMulti = []
        await settle()
        await checkFolderColumn(model, song: iris, file: file)

        model.player.close()
        if let list { model.delete(list) }
        model.context.delete(item)
        model.movedSongs = nil
        model.setWatched(nil)
        model.saveFolderMoved(to: saveBefore)
        Preferences.recentFolders = recent
        for track in inside() { model.removeFromCrate(track) }
        model.missing = MissingTracks()
        try? fm.removeItem(at: home)
    }

    /// The field beside the songs with real keys, and a song dropped on a folder.
    private static func checkFolderColumn(_ model: AppModel, song: Track, file: (String) -> String) async {
        guard let window = NSApp.windows.first(where: { $0.canBecomeMain && !$0.isSheet }) else { return check("the window is there", false) }
        model.showCrate()
        guard await waitUntil(5, { model.hasFolderColumn && NSApp.pageTable != nil }) else { return print("SKIP the folders beside the songs: the window has no room") }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        if await waitUntil(3, { window.isKeyWindow }) {
            func key(_ letters: String, _ code: UInt16) {
                if let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                                context: nil, characters: letters, charactersIgnoringModifiers: letters, isARepeat: false, keyCode: code) { NSApp.sendEvent(event) }
            }
            func type(_ words: String) async {
                model.askForNewFolder()
                _ = await waitUntil(3) { (window.firstResponder as? NSTextView)?.isEditable == true }
                (window.firstResponder as? NSTextView)?.insertText(words, replacementRange: NSRange(location: 0, length: 0))
                try? await Task.sleep(for: .milliseconds(300))
            }
            // An empty field closes when another app comes to the front, so that says nothing about the keys.
            leftFront = false
            let watch = NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: window, queue: .main) { _ in MainActor.assumeIsolated { leftFront = true } }
            defer { NotificationCenter.default.removeObserver(watch) }
            await type("Tech House 2")
            key("\r", 36)
            let made = await waitUntil(3) { model.newFolderPlace == nil }
            if leftFront { print("SKIP the field for a new folder: another app came to the front") } else {
                check("a name typed beside the songs makes the folder with Return", made && model.crateFolders.contains("Tech House 2") && model.crateFolder == nil, "\(model.crateFolders)")
                await type("Nothing")
                key("\u{1b}", 53)
                let closed = await waitUntil(3) { model.newFolderPlace == nil }
                if leftFront { print("SKIP Escape in the field for a new folder: another app came to the front") } else { check("Escape closes the field and makes nothing", closed && !FileManager.default.fileExists(atPath: file("Nothing"))) }
            }
        } else { print("SKIP the field for a new folder: another app keeps the front") }

        // The list hands out its songs, and a folder takes them. macOS moves the pointer in between, so that part is left out.
        let table = NSApp.pageTable, outline = table as? NSOutlineView
        guard let table, table.numberOfRows > 0,
              let writer = outline.flatMap({ view in view.item(atRow: 0).flatMap { view.dataSource?.outlineView?(view, pasteboardWriterForItem: $0) } }) ?? table.dataSource?.tableView?(table, pasteboardWriterForRow: 0) else {
            return check("a row of the Crate can be dragged", false, "\(table.map { "\(type(of: $0)) \(String(describing: $0.dataSource)) \($0.numberOfRows)" } ?? "no table")")
        }
        let board = NSPasteboard(name: NSPasteboard.Name("Segue-selftest-drag"))
        board.clearContents()
        check("a row of the Crate can be dragged, as a song and nothing else", writer.writableTypes(for: board).contains { $0.rawValue == UTType.segueSong.identifier } && !writer.writableTypes(for: board).contains(.fileURL),
              "\(writer.writableTypes(for: board).map(\.rawValue))")
        let dragged = NSPasteboardItem()
        if let data = try? JSONEncoder().encode(DraggedSong(id: song.uuid)) { dragged.setData(data, forType: .init(UTType.segueSong.identifier)) }
        board.writeObjects([dragged])
        // SwiftUI puts one view for drops over each folder, from top to bottom.
        func targets(in view: NSView) -> [NSView] { (view.registeredDraggedTypes.isEmpty || view.bounds.height != 32 ? [] : [view]) + view.subviews.flatMap(targets) }
        let rows = (window.contentView.map(targets) ?? []).sorted { $0.convert($0.bounds, to: nil).minY > $1.convert($1.bounds, to: nil).minY }
        let place = model.crateFolders.firstIndex(of: "Melodic") ?? 0
        guard rows.count == model.crateFolders.count else { return check("every folder takes songs", false, "\(rows.count) of \(model.crateFolders.count)") }
        let frame = rows[place].convert(rows[place].bounds, to: nil)
        let drop = TestDrop(board: board, window: window, place: NSPoint(x: frame.midX, y: frame.midY))
        let welcome = !rows[place].draggingEntered(drop).isEmpty
        try? await Task.sleep(for: .milliseconds(200))
        let taken = welcome && rows[place].prepareForDragOperation(drop) && rows[place].performDragOperation(drop)
        rows[place].concludeDragOperation(drop)
        let took = await waitUntil(5) { song.path == file("Melodic/Zed - Iris [Am 124].wav") }
        check("a song dropped on a folder moves there", took && song.fileExists && model.movedSongs?.moves.map(\.song) == [song.uuid], "\(welcome) \(taken) \(song.path)")
        if took {
            let moved = ContinuousClock.now
            try? await Task.sleep(for: .seconds(7))
            let stayed = model.movedSongs?.showsLine == true
            let closed = await waitUntil(8) { model.movedSongs?.showsLine == false }
            check("the line about moved songs closes by itself after ten seconds", stayed && closed, "\(stayed) \(closed) \(moved.duration(to: .now))")
            await model.undoMoveSongs()
            check("Undo in the menu still works after the line closed", song.path == file("House/Zed - Iris [Am 124].wav") && song.fileExists && model.movedSongs == nil, song.path)
        }
        board.releaseGlobally()
    }

    /// Stands in for macOS while a song is held over a folder.
    private final class TestDrop: NSObject, NSDraggingInfo {
        let draggingPasteboard: NSPasteboard
        let draggingDestinationWindow: NSWindow?
        let draggingLocation: NSPoint
        init(board: NSPasteboard, window: NSWindow, place: NSPoint) { draggingPasteboard = board; draggingDestinationWindow = window; draggingLocation = place }
        var draggingSourceOperationMask: NSDragOperation { [.copy, .move, .generic] }
        var draggedImageLocation: NSPoint { draggingLocation }
        var draggedImage: NSImage? { nil }
        var draggingSource: Any? { nil }
        let draggingSequenceNumber = Int.random(in: 1...1_000_000)
        var draggingFormation = NSDraggingFormation.default
        var animatesToDestination = false
        var numberOfValidItemsForDrop = 1
        var springLoadingHighlight: NSSpringLoadingHighlight { .none }
        func slideDraggedImage(to screenPoint: NSPoint) {}
        func resetSpringLoading() {}
        func enumerateDraggingItems(options: NSDraggingItemEnumerationOptions, for view: NSView?, classes: [AnyClass], searchOptions: [NSPasteboard.ReadingOptionKey: Any], using block: (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void) {}
    }

    private actor PathLog {
        var paths: [String] = []
        func add(_ path: String) { paths.append(path) }
    }

    // MARK: Tidy Crate

    private static func checkTidy(_ model: AppModel) async {
        func all() -> [Track] { model.tracks }
        func add(_ title: String, _ artist: String, _ seconds: Int, genre: String = "") {
            model.context.insert(Track(TrackInfo(path: "/tmp/Segue-tidy/\(title).mp3", title: title, artist: artist, genre: genre, durationSeconds: seconds)))
        }
        for track in all() { model.context.delete(track) }
        add("04_Nova_Lane_-_Midnight_Drive_[FREE DL]_320kbps", "", 372)
        add("Midnight Drive", "Nova Lane", 372, genre: "Tech House")
        add("Glue (Radio Edit)", "Bicep", 200)
        add("Glue (Extended Mix)", "Bicep", 400)
        add("99 Problems", "Jay-Z", 235)
        try? model.context.save()

        // Names
        check("Tidy finds the track with a messy name", model.nameChanges.count == 1)
        check("Tidy Crate asks nothing and changes nothing until told", all().contains { $0.title.hasPrefix("04_") })
        check("Clean Names changes one track", model.cleanNames() == 1)
        let cleaned = all().first { $0.namesCleaned }
        check("the name is split into artist and title", cleaned?.artist == "Nova Lane" && cleaned?.title == "Midnight Drive")
        check("the old name is kept", cleaned?.originalTitle.hasPrefix("04_") == true)
        check("a title that starts with a number is left alone", all().contains { $0.title == "99 Problems" })
        check("the music file's name is untouched", cleaned?.path.hasSuffix("[FREE DL]_320kbps.mp3") == true)
        check("Clean Names finds nothing left to do", model.nameChanges.isEmpty && model.cleanNames() == 0)

        // Duplicates
        let groups = model.duplicateGroups
        check("the cleaned copy and the original are one duplicate group", groups.count == 1 && groups[0].count == 2)
        check("a Radio Edit and an Extended Mix are not duplicates", !groups.joined().contains { $0.title.hasPrefix("Glue") })
        if let extra = groups.first?.first(where: { $0.namesCleaned }) {
            let path = extra.path
            model.removeFromCrate(extra)
            check("removing a copy keeps the other and leaves the file path alone", model.duplicateGroups.isEmpty && all().contains { $0.title == "Midnight Drive" } && !path.isEmpty)
        } else {
            check("a duplicate group has a cleaned copy", false)
        }

        // Restore
        add("07_Pier_9_-_Static_[PROMO]", "", 412)
        try? model.context.save()
        model.cleanNames()
        check("Restore Names brings the old names back", model.restoreNames() == 1 && all().contains { $0.title == "07_Pier_9_-_Static_[PROMO]" } && !model.hasCleanedNames)

        // Genres
        add("Strobe", "deadmau5", 480)
        add("Untitled", "Unknown", 100)
        try? model.context.save()
        check("only tracks with an artist and no genre are looked up", model.tracksMissingGenre.map(\.title).contains("Strobe") && !model.tracksMissingGenre.contains { $0.artist == "Unknown" })
        final class Seen: @unchecked Sendable { nonisolated(unsafe) var urls: [URL] = [] }
        let seen = Seen()
        model.genreSearch = { url in
            seen.urls.append(url)
            return Data(#"{"recordings":[{"score":100,"title":"Strobe","artist-credit":[{"name":"deadmau5"}],"tags":[{"count":4,"name":"progressive house"}]}]}"#.utf8)
        }
        model.findGenres()
        let finished = await waitUntil(10) { model.tidyTask == nil }
        check("the genre search finishes", finished)
        check("a genre is filled in", all().first { $0.title == "Strobe" }?.genre == "Progressive House")
        check("a genre already on a track is not replaced", all().first { $0.title == "Midnight Drive" }?.genre == "Tech House")
        check("only the artist and title are sent", !seen.urls.isEmpty && seen.urls.allSatisfy { $0.host == "musicbrainz.org" && !$0.absoluteString.contains("tmp") && !$0.absoluteString.contains("mp3") } && seen.urls.contains { $0.absoluteString.contains("deadmau5") })
        model.genreSearch = { _ in nil }
        add("Faxing Berlin", "deadmau5", 320)
        try? model.context.save()
        model.findGenres()
        let gaveUp = await waitUntil(10) { model.tidyTask == nil }
        check("a failed lookup says so instead of finding nothing", gaveUp && model.tidyStatus?.hasPrefix("Couldn’t reach MusicBrainz") == true)
        model.genreSearch = nil
        model.tidyStatus = nil
        for track in all() { model.context.delete(track) }
        try? model.context.save()
    }

    /// Half a second of loud sound, then half a second of quiet sound with one full-scale click in it.
    private static func writeLoudThenQuiet(to url: URL) throws {
        try? FileManager.default.removeItem(at: url)
        let audio = try AVAudioFile(forWriting: url, settings: [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 44_100, AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 16])
        guard let buffer = AVAudioPCMBuffer(pcmFormat: audio.processingFormat, frameCapacity: 44_100), let data = buffer.floatChannelData else { throw CocoaError(.fileWriteUnknown) }
        buffer.frameLength = buffer.frameCapacity
        for i in 0..<44_100 { data[0][i] = i == 33_000 ? 1 : Float(sin(Double(i) * 0.05)) * (i < 22_050 ? 0.9 : 0.2) }
        try audio.write(from: buffer)
    }

    /// A kick on every beat, from a tenth of a second on, over a soft bass that never stops.
    private static func writeKicks(to url: URL, bpm: Double, seconds: Int) throws {
        try? FileManager.default.removeItem(at: url)
        let audio = try AVAudioFile(forWriting: url, settings: [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 44_100, AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 16])
        guard let buffer = AVAudioPCMBuffer(pcmFormat: audio.processingFormat, frameCapacity: AVAudioFrameCount(44_100 * seconds)), let data = buffer.floatChannelData else { throw CocoaError(.fileWriteUnknown) }
        buffer.frameLength = buffer.frameCapacity
        for i in 0..<Int(buffer.frameLength) {
            let time = Double(i) / 44_100, since = (time - 0.1 + 60 / bpm).truncatingRemainder(dividingBy: 60 / bpm)
            data[0][i] = Float(0.8 * sin(2 * .pi * 60 * since) * exp(-since / 0.06) + 0.1 * sin(2 * .pi * 90 * time))
        }
        try audio.write(from: buffer)
    }

    /// Kicks with a noise over them, louder in some parts: a quiet start, a drop on beat 64, a breakdown on 128, a drop on 160, and an end from 224.
    static func writeSongWithParts(to url: URL) throws {
        let rate = 22_050, bpm = 120, seconds = 128
        let format = AVAudioFormat(standardFormatWithSampleRate: Double(rate), channels: 1)!
        let file = try AVAudioFile(forWriting: url, settings: format.settings)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(rate * seconds))!
        buffer.frameLength = buffer.frameCapacity
        var noise: UInt32 = 7
        for i in 0..<Int(buffer.frameLength) {
            let place = Double(i) / Double(rate) * Double(bpm) / 60, beat = Int(place), since = (place - Double(beat)) * 60 / Double(bpm)
            let isFull = (64..<128).contains(beat) || (160..<224).contains(beat)
            noise = noise &* 1_664_525 &+ 1_013_904_223
            let kick = exp(-since * 30) * sin(2 * .pi * 60 * since) * (beat % 4 == 0 ? 0.6 : 0.5)
            buffer.floatChannelData![0][i] = Float(kick * (isFull ? 1 : 0.15) + (Double(noise >> 16) / 32_768 - 1) * (isFull ? 0.2 : 0.01))
        }
        try file.write(from: buffer)
    }

    // S-104, S-105 hot cues.
    /// A bare kick reads up to 40 ms late: the beat finder is set for real songs, where the kick stands in other sound.
    private static func checkHotCues(_ model: AppModel) async {
        let file = URL(fileURLWithPath: "/tmp/Segue-cues-test.wav")
        guard (try? writeSongWithParts(to: file)) != nil else { check("a song for the hot cues", false); return }
        defer { try? FileManager.default.removeItem(at: file) }
        let song = Track(TrackInfo(path: file.path, title: "Cue Test", artist: "Zed", bpm: 120, key: CamelotKey("8A"), durationSeconds: 128))
        song.analysisVersion = AppModel.analysisVersion
        song.analysisState = 1
        song.markers = [12, 48]
        model.context.insert(song)
        model.saveChanges()
        let snaps = model.snapsCues
        model.showHotCues()
        model.crateSelection = song.uuid
        check("marks from before are cues G and H", song.cues.cues.map(\.letter) == ["G", "H"] && song.cues[6]?.time == 12 && song.cues[6]?.isMine == true)

        await model.suggestCues(for: song)
        func time(_ pad: Int) -> Double { song.cues[pad]?.time ?? -1 }
        check("Suggest Cues finds the start, the drops and the breakdown on the beat",
              time(0) < 2.1 && abs(time(2) - 32) < 0.05 && abs(time(3) - 64) < 0.05 && abs(time(4) - 80) < 0.05, song.cues.cues.map { "\($0.letter) \($0.time)" }.joined(separator: ", "))
        check("suggested cues are not marked as the person's own", song.cues[2]?.isMine == false && song.cues[6]?.isMine == true)

        model.goTo(20.2, in: song)
        model.press(pad: 7, of: song)
        check("a pad with a cue plays from it", await waitUntil(3) { model.player.id == song.uuid && model.player.playing && model.player.time >= 48 } && model.cuePad == 7)
        model.player.toggle()
        model.cuePad = 1
        model.deleteCue()
        check("a cue can be deleted", song.cues[1] == nil && model.cuesBefore?.change == "Cue B deleted")
        model.goTo(20.2, in: song)
        model.press(pad: 1, of: song)
        check("an empty pad takes the place of the song, on the nearest beat", abs(time(1) - 20) < 0.05 && song.cues[1]?.isMine == true, "\(time(1))")
        model.nudgeCue(1)
        check("an arrow moves the cue one beat", abs(time(1) - 20.5) < 0.05 && abs(model.player.time - time(1)) < 0.001, "\(time(1))")
        model.snapsCues = false
        model.setCue(1, in: song, at: 20.2)
        check("without Snap to Beat a cue goes exactly there", time(1) == 20.2)
        model.snapsCues = snaps
        model.moveCue(2, in: song, to: 40.1)
        model.renameCue(2, in: song, to: "Big drop")

        // S-107 bring back what Segue suggested
        await model.suggestCues(for: song)
        check("Suggest Cues asks before it replaces cues of the person", model.cueQuestion?.letters == ["B", "C"] && song.cues[2]?.name == "Big drop" && time(1) == 20.2)
        if let question = model.cueQuestion {
            model.cueQuestion = nil
            model.bringBackCues(question.places, for: song, replacing: true)
        }
        check("Replace puts A to F back and leaves G and H", abs(time(2) - 32) < 0.05 && song.cues[2]?.isMine == false && song.cues[2]?.name == "Drop" && time(6) == 12 && song.cues[6]?.isMine == true)
        model.undoCueChange()
        check("Undo brings the person's cues back", abs(time(2) - 40) < 0.05 && song.cues[2]?.name == "Big drop" && time(1) == 20.2)
        let changed = song.cues
        check("a changed cue knows its suggestion", model.suggestion(for: 2, of: song).map { abs($0.time - 32) < 0.05 } == true && model.suggestion(for: 0, of: song) == nil && model.suggestion(for: 6, of: song) == nil)
        model.useSuggestion(for: 2, of: song)
        check("one cue goes back to its suggestion", abs(time(2) - 32) < 0.05 && song.cues[2]?.isMine == false && time(1) == 20.2)
        song.cues = changed
        check("My cues shows songs with a cue of the person", Shelf.ownCues.includes(song, model: model) && song.hasOwnCues == song.cues.cues.contains(where: \.isMine))
        let plain = Track(TrackInfo(path: file.path + "-plain", title: "Plain", durationSeconds: 100))
        plain.cues.suggest([CuePlace(kind: .drop, time: 30)])
        check("and none with only suggestions", !plain.hasOwnCues)
        plain.markers = [3]; plain.cueData = nil
        check("a mark from before counts as one", plain.hasOwnCues)
        model.beginRekordboxExport(fromList: true)
        check("Export over the list starts with what the list shows", model.rekordboxScope == (model.crateFolder == nil ? .crate : .folder))
        model.showsRekordboxExport = false

        // S-106 export to rekordbox
        let folder = URL(fileURLWithPath: "/tmp/Segue-rekordbox"), opener = model.openRekordbox
        try? FileManager.default.removeItem(at: folder)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var opened = 0
        model.openRekordbox = { opened += 1 }
        let export = folder.appending(path: "library.xml")
        try? Data("""
        <DJ_PLAYLISTS Version="1.0.0"><COLLECTION><TRACK TrackID="5" Name="Cue Test" Rating="153" Location="\(RekordboxLibrary.location(of: file.path))">
        <POSITION_MARK Name="Mine" Type="0" Start="9.000" Num="7"/></TRACK></COLLECTION></DJ_PLAYLISTS>
        """.utf8).write(to: export)
        Preferences.rekordboxLibrary = try? export.bookmarkData()
        let renamed = folder.appending(path: "my library.xml")
        try? FileManager.default.moveItem(at: export, to: renamed)
        let library = try? await model.rekordboxLibrary()
        check("the library file is still found after a rename", library?.content.count == 1 && library?.url.lastPathComponent == "my library.xml")
        let bare = Track(TrackInfo(path: file.path + "-bare", title: "Cue Test Bare", durationSeconds: 100)), gone = Track(TrackInfo(path: "/tmp/Segue-cues-gone.wav", title: "Cue Test Gone", durationSeconds: 100))
        gone.cues.set(0, at: 1)
        [bare, gone].forEach(model.context.insert)
        let list = Playlist(name: "Cue list")
        model.context.insert(list)
        list.trackIDs = [gone.uuid, song.uuid, bare.uuid]
        model.saveChanges()
        check("a playlist's songs go in its order", model.songs(for: .playlist, folder: nil, playlist: list.uuid).map(\.uuid) == [gone.uuid, song.uuid, bare.uuid]
              && model.songs(for: .crate, folder: nil, playlist: nil).count == model.tracks.count)
        let plan = await model.rekordboxPlan(for: model.songs(for: .playlist, folder: nil, playlist: list.uuid), suggestions: true, library: library?.content)
        check("songs without cues or a file are counted, not sent", plan.songs.count == 1 && plan.withoutCues == 1 && plan.missing == 1 && plan.moved.isEmpty)
        let own = await model.rekordboxPlan(for: [song], suggestions: false, library: nil)
        check("suggestions can stay out", own.songs.first?.cues.allSatisfy(\.isMine) == true && own.songs[0].cues.count < plan.songs[0].cues.count)
        let sent = await model.exportToRekordbox(plan.songs, left: 2, playlists: model.rekordboxPlaylists(of: plan.songs, scope: .playlist, folder: "", playlist: list.uuid), library: library?.content)
        let written = (try? String(contentsOf: Rekordbox.file, encoding: .utf8)) ?? ""
        check("the export writes the cues, keeps what rekordbox has, and opens rekordbox",
              sent?.songs == 1 && opened == 1 && written.contains("Big drop") && written.contains("Rating=\"153\"") && written.contains("Segue - Cue list") && (try? RekordboxLibrary(data: Data(written.utf8)))?.count == 1)
        // S-114 the whole Crate keeps its folders
        let oldWatched = model.watched, oldFolders = model.crateFolders
        model.watched = WatchedFolder(root: "/Music/DJ")
        model.crateFolders = ["House", "Techno"]
        song.path = "/Music/DJ/House/song.mp3"
        var outside = plan.songs
        outside[0].path = song.path
        if var other = plan.songs.first { other.path = "/Elsewhere/song.mp3"; outside.append(other) }
        let lists = model.rekordboxPlaylists(of: outside, scope: .crate, folder: "", playlist: nil)
        song.path = file.path
        check("the whole Crate has a playlist for each folder", lists.map(\.name) == ["House", "Other Songs"] && lists.first?.paths == ["/Music/DJ/House/song.mp3"])
        let all = await model.exportToRekordbox(outside, left: 0, playlists: lists, library: nil)
        let crateFile = (try? String(contentsOf: Rekordbox.file, encoding: .utf8)) ?? ""
        check("and they are all in the one file", all?.playlists == lists.map(\.name) && lists.allSatisfy { crateFile.contains("Name=\"\($0.name)\"") })
        model.watched = oldWatched; model.crateFolders = oldFolders
        Preferences.rekordboxLibrary = nil
        model.openRekordbox = opener
        [bare, gone].forEach(model.context.delete)
        model.context.delete(list)
        try? FileManager.default.removeItem(at: folder)

        // S-105 every analysis sets the cues, and never touches the person's own
        let saved = model.analyseFile
        model.analyseFile = { _, _ in
            var found = AudioAnalysis.Result(bpm: 120, key: CamelotKey("8A"), keyConfidence: 0.9, energy: 5, places: [CuePlace(kind: .start, time: 1), CuePlace(kind: .drop, time: 33), CuePlace(kind: .mixOut, time: 100)])
            found.wave = Data(repeating: 90, count: SmallWave.parts * 3)
            return found
        }
        model.cuePad = 3
        model.deleteCue()
        await model.analyse([song], force: true)
        check("the analysis keeps the small waveform for the list", song.smallWave?.count == SmallWave.parts * 3)
        check("analysing again brings new suggestions", time(0) == 1 && time(5) == 100 && song.cues[4] == nil)
        check("and keeps the cues someone set, moved or named", abs(time(2) - 40) < 0.05 && song.cues[2]?.name == "Big drop" && time(1) == 20.2 && time(6) == 12)
        check("a suggestion that was deleted stays away", song.cues[3] == nil)
        let new = Track(TrackInfo(path: file.path + "2", title: "Cue Test New", durationSeconds: 128))
        model.context.insert(new)
        await model.analyse([new], force: false)
        check("a new song gets its cues with its first analysis", new.cues.cues.map(\.letter) == ["A", "C", "F"] && new.bpm == 120)
        model.context.delete(new)
        model.analyseFile = saved

        // The number keys press the pads, on this tab only.
        func presses(_ letter: String, _ code: UInt16) -> Bool {
            NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: 0,
                             context: nil, characters: letter, charactersIgnoringModifiers: letter, isARepeat: false, keyCode: code).map { PadKeys.take($0, for: model) } ?? false
        }
        model.player.seek(5)
        check("the 7 key plays cue G, and 9 does nothing", presses("7", 26) && !presses("9", 25) && model.cuePad == 6 && model.player.time >= 12, "\(model.player.time)")
        if model.player.playing { model.player.toggle() }
        model.finderTab = .bold
        check("on another tab the number keys do nothing", !presses("4", 21))
        model.finderTab = .cues
        let alone = NSApp.mainMenu.map { menu in !menu.items.flatMap { $0.submenu?.items ?? [] }.contains { "12345678".contains($0.keyEquivalent) && !$0.keyEquivalent.isEmpty && $0.keyEquivalentModifierMask.isEmpty } }
        check("no menu command takes a bare number away from a field", alone == true)
        // In a field they write a number.
        if let window = NSApp.windows.first(where: { $0.canBecomeMain && !$0.isSheet }) {
            NSApp.activate()
            window.makeKeyAndOrderFront(nil)
            window.makeFirstResponder(nil)
            if await waitUntil(3, { NSApp.isActive && window.isKeyWindow }) {
                func type(_ letter: String, _ code: UInt16) async {
                    if let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                                    context: nil, characters: letter, charactersIgnoringModifiers: letter, isARepeat: false, keyCode: code) { NSApp.sendEvent(event) }
                    try? await Task.sleep(for: .milliseconds(200))
                }
                let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 80, height: 20))
                window.contentView?.addSubview(field)
                window.makeFirstResponder(field)
                await type("3", 20)
                check("in a field, 3 is a number", field.stringValue == "3" || field.currentEditor()?.string == "3")
                model.finderTab = .safe
                try? await Task.sleep(for: .milliseconds(300))
                await type("4", 21)
                check("also when another tab is open", field.currentEditor()?.string == "34", field.currentEditor()?.string ?? "")
                window.makeFirstResponder(nil)
                field.removeFromSuperview()
            } else { print("SKIP number keys in a field: another app keeps the front") }
        }
        model.finderTab = .safe
        model.player.close()
        model.cuePad = nil
        model.crateSelection = nil
        model.context.delete(song)
        model.saveChanges()
    }

    private static func writeSilence(to url: URL, seconds: Int = 1) throws {
        try? FileManager.default.removeItem(at: url)
        let audio = try AVAudioFile(forWriting: url, settings: [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 44_100, AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 16])
        guard let silence = AVAudioPCMBuffer(pcmFormat: audio.processingFormat, frameCapacity: 44_100) else { throw CocoaError(.fileWriteUnknown) }
        silence.frameLength = silence.frameCapacity
        for _ in 0..<seconds { try audio.write(from: silence) }
    }

    // MARK: Window

    /// S-081 the player that fills the window.
    private static func checkFullPlayer(_ model: AppModel) async {
        let sound = URL(fileURLWithPath: "/tmp/Segue-full-player-test.wav"), before = model.sidebar
        guard (try? writeSilence(to: sound, seconds: 30)) != nil else { check("there is a song for the full player", false); return }
        let song = Track(TrackInfo(path: sound.path, title: "Full Player Test", artist: "Nobody", genre: "House", bpm: 126, key: CamelotKey("8A"), durationSeconds: 30))
        model.context.insert(song)
        try? model.context.save()
        defer {
            model.player.close()
            model.crateSelection = nil
            model.context.delete(song)
            try? model.context.save()
            model.sidebar = before
            try? FileManager.default.removeItem(at: sound)
        }

        model.player.close()
        model.toggleFullPlayer()
        check("without a song there is no full player", !model.fullPlayer.isOpen)
        model.sidebar = .studio
        try? model.player.load(song, at: 0)
        // A new page closes the player, a moment after the change.
        try? await Task.sleep(for: .milliseconds(500))
        let window = NSApp.windows.first { $0.canBecomeMain && !$0.isSheet }, frame = window?.frame, style = window?.styleMask
        model.toggleFullPlayer()
        try? await Task.sleep(for: .seconds(1.5))
        check("the player fills the window and the song goes on", model.fullPlayer.isOpen && model.player.playing)
        check("the window keeps its size and does not go to full screen", window != nil && window?.frame == frame && window?.styleMask == style)
        model.toggleFullPlayer()
        check("the same command brings the page back", !model.fullPlayer.isOpen && model.sidebar == .studio && model.player.playing)

        model.fullPlayer.open()
        model.crateSelection = nil
        model.showPlayingInCrate()
        check("Show in Crate leaves the full player", !model.fullPlayer.isOpen && model.sidebar == .crate && model.crateSelection == song.uuid)
        try? await Task.sleep(for: .milliseconds(300))
        model.fullPlayer.open()
        model.sidebar = .studio
        let isBack = await waitUntil(2) { !model.fullPlayer.isOpen }
        check("going to another page leaves the full player", isBack)

        NSApp.activate(ignoringOtherApps: true)
        if let window {
            window.makeKeyAndOrderFront(nil)
            if await waitUntil(3, { window.isKeyWindow }) {
                model.fullPlayer.open()
                try? await Task.sleep(for: .seconds(1))
                if let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                                context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53) { NSApp.sendEvent(event) }
                let isShut = await waitUntil(2) { !model.fullPlayer.isOpen }
                check("Escape brings the page back, and the song goes on", isShut && model.player.playing)
            } else { print("SKIP Escape in the full player: another app keeps the front") }
        }
        model.fullPlayer.open()
        model.player.close()
        let isGone = await waitUntil(2) { !model.fullPlayer.isOpen }
        check("closing the song closes the full player", isGone)
    }

    /// Uses the controller on the Learn page with a real mouse and real keys.
    private static func checkController(_ model: AppModel) async {
        model.sidebar = .learn; model.learnSection = .deck
        let panel = model.deckPanel
        guard let window = NSApp.windows.first(where: { $0.canBecomeMain && !$0.isSheet }), let height = window.contentView?.bounds.height,
              await waitUntil(5, { DeckDrawing.frame.width > 300 }) else { check("the controller is on the Learn page", false); return }
        try? await Task.sleep(for: .milliseconds(500))
        let frame = DeckDrawing.frame

        func point(_ id: String, _ x: Double = 0.5, _ y: Double = 0.5) -> CGPoint {
            guard let c = DeckLayout.control(id) else { return .zero }
            return CGPoint(x: frame.minX + (c.x + c.width * x) * frame.width, y: frame.minY + (c.y + c.height * y) * frame.height)
        }
        func send(_ type: NSEvent.EventType, _ at: CGPoint, clicks: Int = 1) async {
            if let event = NSEvent.mouseEvent(with: type, location: NSPoint(x: at.x, y: height - at.y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                              windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: clicks, pressure: type == .leftMouseUp ? 0 : 1) {
                window.sendEvent(event)
            }
            try? await Task.sleep(for: .milliseconds(16))
        }
        func drag(_ from: CGPoint, _ to: CGPoint, steps: Int = 12) async {
            await send(.leftMouseDown, from)
            for step in 1...steps {
                let part = CGFloat(step) / CGFloat(steps)
                await send(.leftMouseDragged, CGPoint(x: from.x + (to.x - from.x) * part, y: from.y + (to.y - from.y) * part))
            }
            await send(.leftMouseUp, to)
        }
        func press(_ key: Int, _ code: UInt16) async {
            for type in [NSEvent.EventType.keyDown, .keyUp] {
                let letters = String(UnicodeScalar(UInt32(key)).map(Character.init) ?? " ")
                if let event = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                                context: nil, characters: letters, charactersIgnoringModifiers: letters, isARepeat: false, keyCode: code) { window.sendEvent(event) }
                try? await Task.sleep(for: .milliseconds(30))
            }
        }
        func value(_ id: String) -> Double { panel.part(id)?.value ?? -1 }

        panel.resetAll()
        let low = point("mixer.ch1.low")
        // macOS ignores a click on a window behind others, except to bring it forward.
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        guard await waitUntil(3, { window.isKeyWindow }) else { print("SKIP the controller's mouse and keys: another app keeps the front"); return }
        // The person can go to another app halfway. The window then gets no mouse or keys, which says nothing about the controller.
        var lostFront = false
        let watch = NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: window, queue: .main) { _ in MainActor.assumeIsolated { lostFront = true } }
        defer { NotificationCenter.default.removeObserver(watch) }
        func test(_ name: String, _ passed: Bool, _ detail: String = "") async {
            // macOS can say it a moment after the first lost click.
            if !passed { try? await Task.sleep(for: .milliseconds(300)) }
            if !passed, lostFront || !window.isKeyWindow { print("SKIP \(name): another app came to the front") } else { check(name, passed, detail) }
        }
        await drag(low, CGPoint(x: low.x, y: low.y + 40))
        await test("dragging a knob down turns it down", abs(value("mixer.ch1.low") - 0.25) < 0.02 && panel.chosen == "mixer.ch1.low", "\(value("mixer.ch1.low"))")
        await drag(point("mixer.ch2.fader", 0.5, 0.1), point("mixer.ch2.fader", 0.5, 0.5))
        await test("a fader follows the mouse", abs(value("mixer.ch2.fader") - 0.5) < 0.08, "\(value("mixer.ch2.fader"))")
        await drag(point("mixer.crossfader"), point("mixer.crossfader", -0.5))
        await test("the crossfader stops at its end", value("mixer.crossfader") == 0, "\(value("mixer.crossfader"))")
        await drag(point("left.jog", 0.5, 0.15), point("left.jog", 0.85, 0.5))
        await test("dragging a wheel turns it", abs((panel.part("left.jog")?.angle ?? 0) - 90) < 3, "\(panel.part("left.jog")?.angle ?? 0)")

        await send(.leftMouseDown, point("left.pad4"))
        let isHeld = panel.part("left.pad4")?.isHeld == true
        await send(.leftMouseUp, point("left.pad4"))
        await test("a pad is held while the mouse is down", isHeld && panel.part("left.pad4")?.isHeld == false)
        await drag(point("right.play"), point("right.play"), steps: 1)
        await test("Play turns the wheel of its deck", panel.part("right.jog")?.spinsSince != nil && panel.part("left.jog")?.spinsSince == nil)

        await drag(low, low, steps: 1)
        let before = value("mixer.ch1.low")
        await press(NSUpArrowFunctionKey, 126)
        await test("the up arrow turns the chosen knob up", value("mixer.ch1.low") > before, "\(before) to \(value("mixer.ch1.low"))")
        await press(NSRightArrowFunctionKey, 124)
        await test("the right arrow goes to the next control", panel.chosen == "mixer.ch1.cfx", panel.chosen)

        for clicks in 1...2 { await send(.leftMouseDown, low, clicks: clicks); await send(.leftMouseUp, low, clicks: clicks) }
        await test("a double-click puts a knob back", await waitUntil(1) { value("mixer.ch1.low") == 0.5 }, "\(value("mixer.ch1.low"))")
        panel.resetAll()
        await test("Reset Controls puts everything back", panel.isAtStart && panel.part("right.jog")?.spinsSince == nil)
    }

    /// S-101 A card on Home shows its buttons as a picture until the pointer is on it. A click must work there too.
    private static func checkHomeCards(_ model: AppModel) async {
        let page = model.sidebar
        defer { model.sidebar = page }
        guard let window = NSApp.windows.first(where: { $0.canBecomeMain && !$0.isSheet }), let content = window.contentView else { return check("Home has a window", false) }
        let height = content.bounds.height
        let songs = (0..<12).map { FoundSong(id: "stubcard\(100 + $0)", title: "Card \($0)", artist: "New Artist", seconds: 61) }
        model.composer.clear()
        model.musicTab = .forYou
        model.suggestions.setForTesting([Suggestions.Shelf(id: "picked", title: "Picked for You", detail: "New songs", songs: songs)])
        model.sidebar = .home
        // The covers grow when the sidebar goes away. They must make room again when it comes back, and when the window gets smaller.
        func scrollViews(in view: NSView) -> [NSScrollView] { ((view as? NSScrollView).map { [$0] } ?? []) + view.subviews.flatMap(scrollViews) }
        func fits() -> Bool {
            guard let shelves = scrollViews(in: content).filter({ $0.frame.width > Shell.sidebarWidth + 100 }).max(by: { $0.frame.height < $1.frame.height }) else { return false }
            let place = shelves.convert(shelves.bounds, to: content), left = model.showsSidebar ? Shell.sidebarWidth : 0
            return place.minX >= left - 1 && place.maxX <= content.bounds.maxX + 1
        }
        let hadSidebar = model.showsSidebar, frame = window.frame
        model.showsSidebar = false
        try? await Task.sleep(for: .seconds(1))
        let alone = fits()
        model.showsSidebar = true
        try? await Task.sleep(for: .seconds(1))
        check("Home makes room when the sidebar comes back", alone && fits())
        window.setFrame(NSRect(x: frame.minX, y: frame.minY, width: frame.width - 200, height: frame.height), display: true)
        try? await Task.sleep(for: .seconds(0.6))
        check("Home follows a window that gets smaller", fits())
        window.setFrame(frame, display: true)
        model.showsSidebar = hadSidebar
        try? await Task.sleep(for: .seconds(0.6))

        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        guard await waitUntil(3, { window.isKeyWindow }) else { print("SKIP clicks on Home: another app keeps the front"); return }
        try? await Task.sleep(for: .seconds(0.6))
        func click(_ x: CGFloat, _ y: CGFloat) async {
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                if let event = NSEvent.mouseEvent(with: type, location: NSPoint(x: x, y: height - y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                  windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1) { window.sendEvent(event) }
                try? await Task.sleep(for: .milliseconds(30))
            }
        }
        let left = (model.showsSidebar ? Shell.sidebarWidth : 0) + Space.margin
        await click(left + 80, 300)
        let playing = await waitUntil(2) { model.songPreview.song != nil }
        if !playing, !window.isKeyWindow { print("SKIP clicks on Home: another app came to the front"); return }
        check("a click on a cover at rest plays that song", playing && model.songPreview.song == songs[0], model.songPreview.song?.title ?? "none")
        model.songPreview.close()
        model.suggestions.setForTesting([])
    }

    /// A playlist in Downloads opens with every click on its left side, and stays open while its songs come and go.
    private static func checkPlaylistRow(_ model: AppModel) async {
        let page = model.sidebar, tab = model.musicTab
        guard let window = NSApp.windows.first(where: { $0.canBecomeMain && !$0.isSheet }), let content = window.contentView else { return check("Downloads has a window", false, "\(NSApp.windows.map { "\(type(of: $0)) main \($0.canBecomeMain) sheet \($0.isSheet) visible \($0.isVisible)" })") }
        let songs = (1...12).compactMap { n in
            URL(string: "https://www.youtube.com/watch?v=row\(n)").map { Download(url: $0, title: "Row \(n)", thumbnail: nil, durationSeconds: 60, options: DownloadOptions(), batchID: "rows", batchTitle: "Rows", batchPosition: n) }
        }
        for (n, song) in songs.enumerated() { song.stateRaw = (n < 3 ? DownloadState.downloading : .queued).rawValue; model.context.insert(song) }
        model.sidebar = .home
        model.musicTab = .downloads
        // Like a real download: three songs report how far they are, many times a second.
        let ticking = Task { while !Task.isCancelled { for song in songs where song.state == .downloading { song.progress = (song.progress + 0.01).truncatingRemainder(dividingBy: 1); song.statusLine = "\(song.progress)" }; try? await Task.sleep(for: .milliseconds(50)) } }
        defer {
            ticking.cancel()
            for song in songs { model.context.delete(song) }
            try? model.context.save()
            model.sidebar = page; model.musicTab = tab
        }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        guard await waitUntil(3, { window.isKeyWindow && NSApp.pageTable != nil }), let table = NSApp.pageTable else { print("SKIP the arrow of a playlist: another app keeps the front"); return }
        try? await Task.sleep(for: .seconds(0.6))
        let closed = table.numberOfRows
        // The headings over the sections come and go, so a row or two more or less says nothing.
        func isOpen() -> Bool { table.numberOfRows > closed + songs.count / 2 }
        /// Presses at a place from the left edge of the playlist's row, 80 ms long like a finger does.
        func click(_ x: CGFloat) async {
            let row = table.convert(table.rect(ofRow: 1), to: nil)
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                if let event = NSEvent.mouseEvent(with: type, location: NSPoint(x: row.minX + x, y: row.midY), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                  windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1) { window.sendEvent(event) }
                try? await Task.sleep(for: .milliseconds(80))
            }
        }
        var missed: [Int] = []
        for x in stride(from: 18, through: 240, by: 6) {
            let before = isOpen()
            await click(CGFloat(x))
            if await !waitUntil(1, { isOpen() != before }) { missed.append(x) }
            try? await Task.sleep(for: .milliseconds(300))
        }
        check("every click on the arrow, the cover or the name opens or closes a playlist that downloads", missed.isEmpty, "missed at \(missed), \(closed) rows, \(content.bounds)")
        if !isOpen() { await click(25); _ = await waitUntil(1) { isOpen() } }
        // Between two songs nothing runs for a moment, and at the end the playlist goes to Finished.
        for song in songs where song.state == .downloading { song.stateRaw = DownloadState.done.rawValue; song.finishedAt = .now }
        try? await Task.sleep(for: .seconds(0.6))
        check("an open playlist stays open between two songs", isOpen(), "\(table.numberOfRows) rows")
        for song in songs { song.stateRaw = DownloadState.done.rawValue; song.finishedAt = .now }
        try? await Task.sleep(for: .seconds(0.6))
        check("an open playlist stays open when it is finished", isOpen(), "\(table.numberOfRows) rows")
    }

    private static func checkTopBar(_ model: AppModel) async {
        let previousPage = model.sidebar
        defer { model.sidebar = previousPage }
        // A system toolbar becomes a gray window of its own in full screen. Every page must do without one.
        for page in SidebarItem.allCases {
            model.sidebar = page
            try? await Task.sleep(for: .milliseconds(200))
            let window = NSApp.windows.first { $0.canBecomeMain && !$0.isSheet }
            check("\(page.title) has no system toolbar", window != nil && window?.toolbar == nil)
        }
        // The title bar lies over Segue's own bar. A click there must reach the page, or no button in the bar works.
        if let window = NSApp.windows.first(where: { $0.canBecomeMain && !$0.isSheet }), let content = window.contentView, let frame = content.superview {
            let blocked = stride(from: CGFloat(120), to: frame.bounds.width - 20, by: 20).filter { x in
                let hit = frame.hitTest(NSPoint(x: x, y: frame.bounds.height - Shell.barHeight / 2))
                return hit.map { !$0.isDescendant(of: content) } ?? true
            }
            check("clicks in the top bar reach the page", blocked.isEmpty)
            // macOS can lay out its bar at any moment, and Segue puts the buttons back right after.
            func off() -> CGFloat? {
                window.standardWindowButton(.closeButton).map { abs($0.convert($0.bounds, to: nil).midY - (frame.bounds.height - Shell.barHeight / 2)) }
            }
            // The test's window opens in full screen when a full screen app is in front. macOS hides the buttons there.
            guard !window.styleMask.contains(.fullScreen) else { print("SKIP the close button's place: the window is in full screen"); return }
            let first = off()
            for _ in 0..<20 where (off() ?? 99) >= 2 { try? await Task.sleep(for: .milliseconds(50)) }
            check("the close button is in the middle of the top bar", (off() ?? 99) < 2, "off by \(first ?? -1), then \(off() ?? -1)")
        }
    }

    // MARK: Duplicates and speed limit

    private static func checkDuplicatesAndSpeed(_ model: AppModel) async {
        let fm = FileManager.default
        let composer = model.composer
        let context = model.context
        let folder = URL(fileURLWithPath: "/tmp/Segue-duplicate-test", isDirectory: true)
        try? fm.removeItem(at: folder)
        try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
        Preferences.chooseSaveFolder(folder)
        model.asksAboutDuplicates = true
        defer {
            model.asksAboutDuplicates = false
            Preferences.chooseSaveFolder(nil)
            Preferences.speedLimit = 0
            unsetenv("SEGUE_STUB_ARGS")
        }
        func all() -> [Download] { (try? context.fetch(FetchDescriptor<Download>())) ?? [] }
        func saved() -> [String] { ((try? fm.contentsOfDirectory(atPath: folder.path)) ?? []).filter { $0.hasSuffix(".mp3") }.sorted() }
        func lookUp() async {
            composer.options = DownloadOptions()
            composer.text = "https://youtu.be/aqz-KE-bpKQ"
            composer.lookUpNow()
            _ = await waitUntil(10) { composer.canDownload }
        }

        // Earlier checks saved the same song in other folders, and those count now.
        await letDownloadsJoin(model)
        let earlier = all().map { ($0, $0.urlString) }
        for (old, _) in earlier { old.urlString = "" }
        defer { for (old, link) in earlier where old.modelContext != nil { old.urlString = link } }
        for old in model.tracks { context.delete(old) }
        try? context.save()

        // The first download has nothing to collide with.
        await lookUp()
        let first = model.startDownloadFromComposer()
        check("a new file starts without asking", first != nil && model.duplicatePrompt == nil)
        _ = await waitUntil(15) { first?.state == .done }
        check("the first file is saved under its own name", saved() == ["Stub Song.mp3"], saved().joined(separator: ", "))
        let before = all().count

        // The same file again: ask, and keep the link in the field.
        await lookUp()
        let asked = model.startDownloadFromComposer()
        check("a file that already exists asks first", asked == nil && model.duplicatePrompt?.isSingle == true && model.duplicatePrompt?.duplicates == 1)
        check("asking leaves the link in the field", composer.canDownload)
        model.cancelDuplicates()
        check("Cancel adds nothing", all().count == before && model.duplicatePrompt == nil && composer.canDownload)

        // Keep Both.
        _ = model.startDownloadFromComposer()
        model.resolveDuplicates(.keepBoth)
        _ = await waitUntil(15) { all().filter { $0.state == .done }.count == before + 1 }
        check("Keep Both saves the new file with a number", saved() == ["Stub Song 2.mp3", "Stub Song.mp3"], saved().joined(separator: ", "))
        check("Keep Both clears the field", composer.text.isEmpty)

        // Replace.
        await lookUp()
        _ = model.startDownloadFromComposer()
        model.resolveDuplicates(.replace)
        _ = await waitUntil(15) { all().filter { $0.state == .done }.count == before + 2 }
        let replaced = all().first { $0.replacesExisting }
        check("Replace keeps the original name and adds no third file", replaced?.state == .done && replaced?.filePath.hasSuffix("/Stub Song.mp3") == true && saved().count == 2, saved().joined(separator: ", "))

        // Skip.
        await lookUp()
        _ = model.startDownloadFromComposer()
        let count = all().count
        model.resolveDuplicates(.skip)
        check("Skip adds nothing and clears the field", all().count == count && composer.text.isEmpty)

        // A playlist where one item is already on disk.
        fm.createFile(atPath: folder.appending(path: "Stub One.mp3").path, contents: Data("old".utf8))
        composer.options = DownloadOptions()
        composer.text = "https://www.youtube.com/playlist?list=PLstub123"
        composer.lookUpNow()
        _ = await waitUntil(10) { if case .playlist = composer.lookup { return true } else { return false } }
        let queuedNow = model.startBatchFromComposer(all: true)
        check("a playlist with an existing item asks before queuing", queuedNow == 0 && model.duplicatePrompt?.duplicates == 1 && model.duplicatePrompt?.isSingle == false)
        let batchesBefore = Set(all().map(\.batchID))
        model.resolveDuplicates(.skip)
        _ = await waitUntil(20) { all().filter { !batchesBefore.contains($0.batchID) }.allSatisfy { $0.state == .done } }
        let fresh = all().filter { !batchesBefore.contains($0.batchID) }
        check("Download New gets only the other songs", fresh.count == 2 && fresh.allSatisfy { $0.state == .done }, "\(fresh.count) items")

        // The same link already waiting in the queue counts too.
        setenv("SEGUE_STUB_DELAY", "1", 1)
        await letDownloadsJoin(model)
        for old in model.tracks { context.delete(old) }
        try? context.save()
        composer.options = DownloadOptions(audioFormat: .m4a)
        composer.text = "https://youtu.be/queued-one1"
        composer.lookUpNow()
        _ = await waitUntil(10) { composer.canDownload }
        let waiting = model.startDownloadFromComposer()
        composer.text = "https://youtu.be/queued-one1"
        composer.lookUpNow()
        _ = await waitUntil(10) { composer.canDownload }
        let again = model.startDownloadFromComposer()
        check("a link already in the queue asks first", waiting != nil && again == nil && model.duplicatePrompt != nil, "waiting \(waiting != nil) again \(again != nil) prompt \(model.duplicatePrompt != nil) state \(String(describing: waiting?.state))")
        model.cancelDuplicates()
        if let waiting { model.cancel(waiting) }
        unsetenv("SEGUE_STUB_DELAY")
        composer.clear()
        _ = await waitUntil(10) { model.engine.runningCount == 0 }

        // S-063: a song in another folder counts, by link or by name and length.
        let elsewhere = URL(fileURLWithPath: "/tmp/Segue-owned-test", isDirectory: true)
        try? fm.createDirectory(at: elsewhere, withIntermediateDirectories: true)
        let mine = elsewhere.appending(path: "Kay - Ten.mp3")
        fm.createFile(atPath: mine.path, contents: Data("x".utf8))
        let byLink = Download(url: URL(string: "https://www.youtube.com/watch?v=ownedlink01")!, title: "Ten", thumbnail: nil, durationSeconds: 187,
                              options: DownloadOptions())
        byLink.state = .done
        byLink.filePath = mine.path
        context.insert(byLink)
        let track = Track(TrackInfo(path: mine.path, title: "Other Name", artist: "Kay", genre: "", bpm: nil, key: nil, durationSeconds: 200))
        context.insert(track)
        func entry(_ id: String, _ title: String, _ seconds: Int) -> PlaylistEntry {
            PlaylistEntry(id: id, title: title, url: URL(string: "https://www.youtube.com/watch?v=\(id)")!, durationSeconds: seconds)
        }
        let list = [entry("ownedlink01", "Ten", 187), entry("ownedname01", "Other name", 201), entry("newsong0001", "Other Name", 300), entry("newsong0002", "Fresh", 100)]
        model.pauseQueue()
        model.queueEntries(list, name: "Owned")
        check("songs in other folders count as duplicates", model.duplicatePrompt?.duplicates == 2 && model.duplicatePrompt?.total == 4, "\(String(describing: model.duplicatePrompt?.duplicates))")
        check("the question names the folders and how many songs each has", model.duplicatePrompt?.places.map(\.name) == ["Segue-owned-test"] && model.duplicatePrompt?.places.first?.count == 2, "\(String(describing: model.duplicatePrompt?.places))")
        model.resolveDuplicates(.skip)
        func queued() -> [Download] { all().filter { $0.batchTitle == "Owned" } }
        check("Download New leaves out songs in other folders", Set(queued().map(\.title)) == ["Other Name", "Fresh"])
        model.queueEntries(list, name: "Owned")
        model.resolveDuplicates(.keepBoth)
        check("Skip Duplicates cleans a list that is waiting", queued().count == 6 && model.skipOwnedInQueue() == 4 && Set(queued().map(\.title)) == ["Other Name", "Fresh"], "\(queued().count)")
        check("skipping leaves the files alone", fm.fileExists(atPath: mine.path) && byLink.state == .done)
        for item in queued() + [byLink] { context.delete(item) }
        context.delete(track)
        try? context.save()
        model.resumeQueue()
        try? fm.removeItem(at: elsewhere)

        // Speed limit reaches the downloader, shared by downloads that run together.
        model.asksAboutDuplicates = false
        let log = "/tmp/Segue-stub-args.txt"
        try? fm.removeItem(atPath: log)
        setenv("SEGUE_STUB_ARGS", log, 1)
        Preferences.speedLimit = 1_000
        await lookUp()
        let capped = model.startDownloadFromComposer()
        _ = await waitUntil(15) { capped?.state == .done }
        let args = (try? String(contentsOfFile: log, encoding: .utf8)) ?? ""
        check("a speed limit is passed to the downloader", args.contains("--limit-rate 1000K"), args)
        try? fm.removeItem(atPath: log)
        Preferences.speedLimit = 0
        await lookUp()
        let free = model.startDownloadFromComposer()
        _ = await waitUntil(15) { free?.state == .done }
        check("no limit means no flag", !((try? String(contentsOfFile: log, encoding: .utf8)) ?? "").contains("--limit-rate"))
    }

    private static func checkHistory(_ model: AppModel) async {
        let fm = FileManager.default
        let context = model.context
        func all() -> [Download] { (try? context.fetch(FetchDescriptor<Download>())) ?? [] }
        func fileRow(_ name: String) -> Download {
            let url = Preferences.saveFolder.appending(path: name)
            try? fm.createDirectory(at: Preferences.saveFolder, withIntermediateDirectories: true)
            try? Data(count: 10).write(to: url)
            let row = Download(url: URL(string: "https://youtu.be/aqz-KE-bpKQ")!, title: name, thumbnail: nil, durationSeconds: 1,
                               options: DownloadOptions(audioFormat: .m4a))
            row.state = .done
            row.filePath = url.path
            context.insert(row)
            try? context.save()
            return row
        }

        let keep = fileRow("history-keep-\(UUID().uuidString).m4a")
        let keepPath = keep.filePath
        let before = all().count
        model.remove(keep, trashFile: false)
        check("Remove from List deletes the entry and keeps the file", all().count == before - 1 && fm.fileExists(atPath: keepPath))
        try? fm.removeItem(atPath: keepPath)

        let trash = fileRow("history-trash-\(UUID().uuidString).m4a")
        let trashPath = trash.filePath
        let name = (trashPath as NSString).lastPathComponent
        model.remove(trash, trashFile: true)
        let inTrash = fm.fileExists(atPath: NSHomeDirectory() + "/.Trash/" + name)
        check("Remove and Move File to Trash puts the file in the Trash", !fm.fileExists(atPath: trashPath) && inTrash)
        try? fm.removeItem(atPath: NSHomeDirectory() + "/.Trash/" + name)

        let busy = Download(url: URL(string: "https://example.com/x")!, title: "busy", thumbnail: nil, durationSeconds: nil, options: DownloadOptions())
        busy.state = .downloading
        context.insert(busy)
        model.remove(busy, trashFile: false)
        check("an active download cannot be removed", all().contains { $0.uuid == busy.uuid })
        busy.state = .cancelled
        context.delete(busy)
        try? context.save()

        let source = fileRow("history-again-\(UUID().uuidString).m4a")
        let count = all().count
        let again = model.downloadAgain(source)
        check("Download Again adds a row with the same link and options",
              again != nil && all().count == count + 1 && again?.urlString == source.urlString && again?.options == source.options)
        if let again { _ = await waitUntil(20) { again.state == .done } ; check("the new row finishes", again.state == .done) }
        try? fm.removeItem(atPath: source.filePath)
        context.delete(source)
        try? context.save()
    }


    // MARK: Polish

    private static func checkPolish(_ model: AppModel) async {
        let composer = model.composer
        let board = NSPasteboard.general
        let saved = board.string(forType: .string)
        board.clearContents()
        board.setString("https://youtu.be/aqz-KE-bpKQ?si=x", forType: .string)
        composer.clear()
        model.pasteLink()
        let filled = await waitUntil(10) { composer.canDownload }
        check("Paste Link fills the field and loads the preview", filled && composer.text.contains("youtu.be"))
        board.clearContents()
        if let saved { board.setString(saved, forType: .string) }

        composer.clear()
        model.addLink("https://youtu.be/aqz-KE-bpKQ")
        check("a dropped or opened link fills the field", await waitUntil(10) { composer.canDownload })

        setenv("SEGUE_STUB_DELAY", "0.4", 1)
        composer.options = DownloadOptions()
        if let item = model.startDownloadFromComposer() {
            model.refreshDock()
            let showed = await waitUntil(10) { model.refreshDock(); return DockProgress.shared.isShowing }
            check("the Dock icon shows progress while a download runs", showed)
            _ = await waitUntil(20) { item.state == .done }
            let hidden = await waitUntil(5) { model.refreshDock(); return !DockProgress.shared.isShowing }
            check("the Dock progress goes away when downloads end", hidden)
        }
        unsetenv("SEGUE_STUB_DELAY")

        func titles(_ menu: NSMenu?) -> Set<String> {
            var found = Set<String>()
            for item in menu?.items ?? [] { found.insert(item.title); found.formUnion(titles(item.submenu)) }
            return found
        }
        let all = titles(NSApp.mainMenu)
        let wanted = ["Paste Link", "Download", "Cancel Download", "Show in Finder", "Show in Crate", "Good With…", "Save Decks as Good Mix", "Put on Deck A", "Put on Deck B", "Swap Decks", "New Playlist…", "Show Playlists", "Watched Folders…", "Show Folder of Song", "Check for New Songs", "Remove Missing Songs…", "Undo Remove Missing Songs", "Download Again", "Update Downloader"]
        check("the menus hold every action", wanted.allSatisfy(all.contains), wanted.filter { !all.contains($0) }.joined(separator: ", "))
        await checkGuide(model)
    }

    // MARK: Guide

    /// The Guide tells the truth: each shortcut in it is in the menus with the same keys, and each button leads to its page.
    private static func checkGuide(_ model: AppModel) async {
        func keys(_ item: NSMenuItem) -> String {
            let mask = item.keyEquivalentModifierMask
            let names = ["\u{8}": "⌫", "\u{7F}": "⌫", "\r": "↩", " ": "Space", "\u{F702}": "←", "\u{F703}": "→"]
            let key = item.keyEquivalent
            // A capital letter in a menu stands for Shift.
            let isShifted = mask.contains(.shift) || (key != key.lowercased())
            return (mask.contains(.control) ? "⌃" : "") + (mask.contains(.option) ? "⌥" : "") + (isShifted ? "⇧" : "") + (mask.contains(.command) ? "⌘" : "") + (names[key] ?? key.uppercased())
        }
        func commands(_ menu: NSMenu?) -> [(title: String, keys: String)] {
            (menu?.items ?? []).flatMap { item in [(item.title, item.keyEquivalent.isEmpty ? "" : keys(item))] + commands(item.submenu) }
        }
        let menus = commands(NSApp.mainMenu)
        let told = Guide.topics.flatMap(\.items).compactMap(\.command) + Guide.pages
        let wrong = told.filter { command in !menus.contains { $0.keys == command.keys && $0.title.contains(command.name) } }
        check("every shortcut in the Guide is the one in the menus", !told.isEmpty && wrong.isEmpty, wrong.map { "\($0.name) \($0.keys)" }.joined(separator: ", "))
        check("the Help menu opens the Guide", menus.contains { $0.title == "Segue Guide" } && menus.contains { $0.title == "Keyboard Shortcuts" })

        let pages: [GuidePlace: SidebarItem] = [.home: .home, .downloads: .home, .studio: .studio, .crate: .crate, .watchedFolders: .crate, .practice: .practice, .playlists: .playlists, .sets: .sets, .learn: .learn]
        var lost: [String] = []
        for (place, page) in pages {
            model.showGuide()
            model.open(place)
            if model.sidebar != page || (place == .downloads && model.musicTab != .downloads) || (place == .watchedFolders && !model.showsWatchedFolders) { lost.append(place.rawValue) }
            model.showsWatchedFolders = false
        }
        check("each button of the Guide leads to its page", lost.isEmpty, lost.joined(separator: ", "))
        model.guideSearch = "key"
        model.showGuide(Guide.colors)
        check("a topic opens over the search", model.sidebar == .guide && model.guideTopic == Guide.colors && model.guideSearch.isEmpty)
        try? await Task.sleep(for: .milliseconds(400))
        model.guideTopic = Guide.start
        model.showMusic(.forYou)
    }

    // MARK: Tool fetch

    /// Fetches fake tools from file:// links: a good checksum installs, a bad one installs nothing.
    private static func checkToolFetch() async {
        let fm = FileManager.default
        let root = URL(fileURLWithPath: "/tmp/Segue-fetch-test", isDirectory: true)
        try? fm.removeItem(at: root)
        try? fm.createDirectory(at: root, withIntermediateDirectories: true)

        let plain = root.appending(path: "yt-dlp_macos")
        try? "#!/bin/bash\necho ok\n".write(to: plain, atomically: true, encoding: .utf8)
        let hash = (try? Checksum.sha256Hex(of: plain)) ?? ""
        let sums = root.appending(path: "SHA2-256SUMS")
        try? "\(hash)  yt-dlp_macos\n".write(to: sums, atomically: true, encoding: .utf8)
        let badSums = root.appending(path: "BAD-SUMS")
        try? "\(String(repeating: "0", count: 64))  yt-dlp_macos\n".write(to: badSums, atomically: true, encoding: .utf8)

        let staging = root.appending(path: "zipsrc", directoryHint: .isDirectory)
        try? fm.createDirectory(at: staging, withIntermediateDirectories: true)
        try? "#!/bin/bash\necho ffmpeg\n".write(to: staging.appending(path: "ffmpeg"), atomically: true, encoding: .utf8)
        let zip = root.appending(path: "ffmpeg.zip")
        let ditto = Process()
        ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        ditto.arguments = ["-c", "-k", staging.path, zip.path]
        try? ditto.run()
        ditto.waitUntilExit()
        let zipHash = root.appending(path: "ffmpeg.zip.sha256")
        try? "\((try? Checksum.sha256Hex(of: zip)) ?? "")  ffmpeg.zip\n".write(to: zipHash, atomically: true, encoding: .utf8)

        let good = [
            ToolSource(fileName: "yt-dlp", label: "Downloader", url: plain, check: .sums(sums, entry: "yt-dlp_macos"), isZip: false),
            ToolSource(fileName: "ffmpeg", label: "Converter", url: zip, check: .sidecar, isZip: true),
        ]
        let goodDir = root.appending(path: "good-tools", directoryHint: .isDirectory)
        let manager = ToolsManager(directory: goodDir, sources: good)
        await manager.prepare()
        check("fetching tools installs them and marks them ready", manager.isReady && manager.isInstalled)
        check("a fetched tool can run", fm.isExecutableFile(atPath: manager.ytDlp.path) && fm.isExecutableFile(atPath: manager.ffmpeg.path))

        let badDir = root.appending(path: "bad-tools", directoryHint: .isDirectory)
        let bad = ToolsManager(directory: badDir, sources: [
            ToolSource(fileName: "yt-dlp", label: "Downloader", url: plain, check: .sums(badSums, entry: "yt-dlp_macos"), isZip: false),
        ])
        await bad.prepare()
        var failed = false
        if case .failed = bad.state { failed = true }
        let left = ((try? fm.contentsOfDirectory(atPath: badDir.path)) ?? []).filter { !$0.hasPrefix(".") }
        check("a wrong checksum installs nothing and reports an error", failed && left.isEmpty, left.joined(separator: ", "))
    }

    // MARK: Helpers

    private static func waitUntil(_ seconds: Double, _ condition: () -> Bool) async -> Bool {
        let end = Date.now.addingTimeInterval(seconds)
        while Date.now < end {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return condition()
    }

    private static func toolIsRunning(_ directory: URL) -> Bool {
        let pgrep = Process()
        pgrep.executableURL = URL(fileURLWithPath: "/usr/bin/pgrep")
        pgrep.arguments = ["-f", directory.appending(path: "yt-dlp").path]
        pgrep.standardOutput = FileHandle.nullDevice
        try? pgrep.run()
        pgrep.waitUntilExit()
        return pgrep.terminationStatus == 0
    }

    private static func check(_ name: String, _ ok: Bool, _ detail: String = "") {
        count += 1
        if !ok { failures += 1 }
        print(ok ? "PASS \(name)" : "FAIL \(name)\(detail.isEmpty ? "" : ": \(detail)")")
    }

    /// Quits through NSApp.terminate, never exit(), and closes sheets first:
    /// an open sheet refuses terminate, and the run would wait forever.
    static func finish(code: Int32) {
        exitCode = code
        for window in NSApp.windows { if let sheet = window.attachedSheet { window.endSheet(sheet) } }
        NSApp.terminate(nil)
    }
}

/// What YouTube Music would say about the self-test's artists and songs for Home.
private nonisolated enum HomeReplies {
    static func answer(_ request: URLRequest) -> Data? {
        let body = (request.httpBody.flatMap { try? JSONSerialization.jsonObject(with: $0) }) as? [String: Any] ?? [:]
        func open(_ id: String) -> String { #""navigationEndpoint":{"browseEndpoint":{"browseId":"\#(id)"}}"# }
        func text(_ words: String) -> String { #"{"runs":[{"text":"\#(words)"}]}"# }
        func column(_ words: String) -> String { #"{"musicResponsiveListItemFlexColumnRenderer":{"text":\#(text(words))}}"# }
        // Six songs of its own for each seed.
        if let seed = body["videoId"] as? String {
            let rows = (1...6).map { #"{"playlistPanelVideoRenderer":{"videoId":"\#(seed.suffix(3))radio00\#($0)","title":\#(text("Like \(seed) \($0)")),"longBylineText":\#(text("New Artist")),"lengthText":\#(text("3:00"))}}"# }
            return Data("[\(rows.joined(separator: ","))]".utf8)
        }
        if let page = body["browseId"] as? String {
            let number = page.suffix(3)
            return Data((page.hasPrefix("MPREb_")
                ? #"[{"musicResponsiveListItemRenderer":{"playlistItemData":{"videoId":"new\#(number)aaaaa"},"flexColumns":[\#(column("New \(number)"))]}}]"#
                : #"[{"musicTwoRowItemRenderer":{"title":\#(text("New")),"subtitle":\#(text("Single • 2999")),\#(open("MPREb_\(number)"))}}]"#).utf8)
        }
        guard let artist = body["query"] as? String, let number = artist.split(separator: " ").last.flatMap({ Int($0) }) else { return nil }
        return Data(#"[{"musicResponsiveListItemRenderer":{\#(open("UCstubartist\(100 + number)")),"flexColumns":[\#(column(artist))]}}]"#.utf8)
    }
}
