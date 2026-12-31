import AppKit
import SegueKit
import SwiftData
import SwiftUI

// Segue
//   Segue                      the app
//   APP_STORE=<file> Segue     use another database (tests, experiments)
//   APP_SNAPSHOT=<dir> Segue   save a PNG of every sidebar page and Settings tab in light and dark mode, then quit
//   APP_SEED=1 Segue           fill an empty /tmp store with sample downloads (tools/snap.sh)
//   SEGUE_STUB_TOOLS=1 Segue    use fake tools from SEGUE_TOOLS_DIR (/tmp stores only): tests and snapshots never touch the network
//   SEGUE_TOOLS_DIR=<dir> Segue use another folder for yt-dlp and ffmpeg
//   SEGUE_SAVE_DIR=<dir> Segue  save downloads somewhere else (tests)
//   Segue --selftest           run the self-test on a /tmp store and quit with 0 or 1 (tools/selftest.sh)
//   APP_ACCENT=<id> Segue      run with another accent from Theme.all (UI/Theme.swift)
//   APP_GRID=1 Segue           draw the 8 pt grid and the layout probes over the window

@main
struct SegueApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var model: AppModel

    init() {
        // Settings come over before anything reads them.
        if !Store.isOverridden {
            LegacyData.carryOverSettings(UserDefaults.standard.persistentDomain(forName: LegacyData.oldBundleID), into: .standard)
        }
        let model = AppModel(container: Store.makeContainer())
        _model = State(initialValue: model)
        AppDelegate.model = model
    }

    var body: some Scene {
        Window("Segue", id: "main") {
            ContentView()
                .environment(model)
                .themed()
                .overlay { if GridOverlay.enabled { GridOverlay() } }
                .frame(minWidth: 784, minHeight: 480)
                .onOpenURL { url in
                    // A segue://add?url=<link> address, or a link handed over by the system.
                    if url.scheme == "segue" {
                        let link = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "url" }?.value
                        if let link { model.addLink(link) }
                    } else {
                        model.addLink(url.absoluteString)
                    }
                }
        }
        .modelContainer(model.container)
        .defaultSize(width: 1220, height: 820)
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandGroup(replacing: .appInfo) { AboutCommand(model: model) }
            CommandGroup(after: .sidebar) {
                Button(model.showsSidebar ? "Hide Sidebar" : "Show Sidebar") { model.showsSidebar.toggle() }
                    .keyboardShortcut("s", modifiers: [.command, .control])
                Button(model.showsMixFinder ? "Hide Mix Finder" : "Show Mix Finder") { model.showsMixFinder.toggle() }
                    .keyboardShortcut("i", modifiers: [.command, .control]).disabled(model.sidebar != .crate || model.lacksMixFinderRoom)
                Button(model.showsCrateFolders ? "Hide Folders in Crate" : "Show Folders in Crate") { model.showsCrateFolders.toggle() }
                    .keyboardShortcut("e", modifiers: [.command, .control]).disabled(model.sidebar != .crate || model.lacksFolderRoom || model.crateFolders.isEmpty)
                Divider()
                Button("Home") { model.sidebar = .home }.keyboardShortcut("1")
                Button("Studio") { model.sidebar = .studio }.keyboardShortcut("0")
                Button("Practice") { model.sidebar = .practice }.keyboardShortcut("5")
                Button("Show Crate") { model.sidebar = .crate }
                    .keyboardShortcut("2")
                Button("Show Learn") { model.sidebar = .learn }
                    .keyboardShortcut("3")
                Button("Show Sets") { model.sidebar = .sets }
                    .keyboardShortcut("4")
                Button("Show Playlists") { model.sidebar = .playlists }
                    .keyboardShortcut("7")
                Button("Show Guide") { model.showGuide() }
                    .keyboardShortcut("6")
                Divider()
                Button("Deck Guide") { model.sidebar = .learn; model.learnSection = .deck }
                    .keyboardShortcut("1", modifiers: [.command, .option])
                Button("Reset Controls") { model.deckPanel.resetAll() }
                    .keyboardShortcut("0", modifiers: [.command, .control])
                    .disabled(model.sidebar != .learn || model.learnSection != .deck || model.deckPanel.isAtStart)
                Button("Toggle Drill Completion") {
                    guard let id = model.learnDrill else { return }
                    if model.drillsDone.contains(id) { model.drillsDone.remove(id) } else { model.drillsDone.insert(id) }
                }
                .keyboardShortcut(.return, modifiers: [.command, .shift])
                .disabled(model.sidebar != .learn || model.learnSection != .drills || model.learnDrill == nil)
                Button("Drills") { model.sidebar = .learn; model.learnSection = .drills }
                    .keyboardShortcut("2", modifiers: [.command, .option])
                Button("Glossary") { model.sidebar = .learn; model.learnSection = .glossary }
                    .keyboardShortcut("3", modifiers: [.command, .option])
                Divider()
                Menu("Appearance") {
                    ForEach(Array(AppearanceMode.allCases.enumerated()), id: \.element) { index, mode in
                        Toggle(mode.title, isOn: Binding { ThemeStore.shared.mode == mode } set: { _ in ThemeStore.shared.mode = mode })
                            .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: [.command, .option, .control])
                    }
                }
            }
            CommandMenu("Studio") {
                Button("Play or Pause") {
                    if let field = NSApp.keyWindow?.firstResponder as? NSTextView, field.isEditable { field.insertText(" ", replacementRange: field.selectedRange()); return }
                    if model.fullPlayer.isOpen { model.player.toggle(); return }
                    if model.songPreview.song != nil { model.songPreview.toggle() }
                    else if model.sidebar == .crate, let t = model.selectedTrack, t.uuid != model.player.id { model.preview(t) }
                    else if model.player.track == nil { if model.sidebar == .practice { model.playDeck(.a) } }
                    else { model.player.toggle() }
                }.keyboardShortcut(.space, modifiers: [])
                Button("Stop Playing Before Download") { model.songPreview.close() }
                    .keyboardShortcut(".", modifiers: [.command, .option]).disabled(model.songPreview.song == nil)
                Button("Previous Phrase") { model.player.skipPhrase(-1) }
                    .keyboardShortcut(.leftArrow, modifiers: [.command, .option]).disabled(model.player.track == nil)
                Button("Next Phrase") { model.player.skipPhrase(1) }
                    .keyboardShortcut(.rightArrow, modifiers: [.command, .option]).disabled(model.player.track == nil)
                Toggle("Play Next Song in Crate", isOn: Bindable(model).playsNext)
                    .keyboardShortcut("n", modifiers: [.command, .control])
                Button("Show Playing Song in Crate") { model.showPlayingInCrate() }
                    .keyboardShortcut("l", modifiers: [.command, .control]).disabled(model.songToShowInCrate == nil && !model.fullPlayer.isOpen)
                Button(model.fullPlayer.isOpen ? "Minimize Player" : "Full Player") { model.toggleFullPlayer() }
                    .keyboardShortcut("p", modifiers: [.command, .control]).disabled(!model.fullPlayer.isOpen && !model.canFillWindow)
                Divider()
                Button(model.crateMulti.count > 1 ? "Edit \(model.crateMulti.count) Tracks…" : "Edit Track…") {
                    if model.crateMulti.count > 1 { model.showsBatchEditor = true } else { model.editingTrack = model.selectedTrack }
                }
                .keyboardShortcut("i").disabled(model.selectedTrack == nil && model.crateMulti.count < 2)
                Divider()
                Button("Start Practice") { model.startPractice() }.keyboardShortcut("j")
                Button("Next Practice Pair") { model.nextPracticePair(); model.sidebar = .practice }
                    .keyboardShortcut("j", modifiers: [.command, .shift])
                Button("Change Deck A…") { model.sidebar = .practice; model.pickingDeck = .a }
                    .keyboardShortcut("1", modifiers: [.command, .control]).disabled(model.practicePair == nil)
                Button("Change Deck B…") { model.sidebar = .practice; model.pickingDeck = .b }
                    .keyboardShortcut("2", modifiers: [.command, .control]).disabled(model.practicePair == nil)
                Button("Show Folder of Song") { if let t = model.selectedTrack { model.openFolder(of: t) } }
                    .keyboardShortcut("e", modifiers: [.command, .option]).disabled(model.selectedTrack.flatMap(model.crateFolder(of:)) == nil)
                Button("Put on Deck A") { if let t = model.selectedTrack { model.load(t, on: .a) } }
                    .keyboardShortcut("a", modifiers: [.command, .control]).disabled(model.selectedTrack == nil)
                Button("Put on Deck B") { if let t = model.selectedTrack { model.load(t, on: .b) } }
                    .keyboardShortcut("b", modifiers: [.command, .control]).disabled(model.selectedTrack == nil)
                Button("Swap Decks") { model.swapDecks() }
                    .keyboardShortcut("x", modifiers: [.command, .control]).disabled(model.decks.b == nil)
                Divider()
                Button("Find Songs in Set…") { model.sidebar = .home; model.findSetSongs() }
                    .keyboardShortcut("f", modifiers: [.command, .option]).disabled(model.setInField == nil)
                Button("Generate Set…") { model.sidebar = .sets; model.showsGenerator = true }.keyboardShortcut("g", modifiers: [.command,.option])
                Button("Add Multiple Links…") { model.sidebar = .home; model.showsBatch = true }.keyboardShortcut("b", modifiers: [.command,.shift])
            }
            CommandMenu("Cues") {
                Button("Show Hot Cues") { model.showHotCues() }
                    .keyboardShortcut("c", modifiers: [.command, .shift]).disabled(!model.hasTracks)
                Button("Suggest Cues") { if let t = model.selectedTrack { model.showHotCues(); Task { await model.suggestCues(for: t) } } }
                    .keyboardShortcut("c", modifiers: [.command, .option]).disabled(model.selectedTrack == nil)
                Toggle("Snap to Beat", isOn: Bindable(model).snapsCues)
                    .keyboardShortcut("s", modifiers: [.command, .option, .shift])
                Button("Export to rekordbox…") { model.beginRekordboxExport() }
                    .keyboardShortcut("x", modifiers: [.command, .option]).disabled(!model.hasTracks)
                Divider()
                Button("Move Cue One Beat Earlier") { model.nudgeCue(-1) }
                    .keyboardShortcut(.leftArrow, modifiers: [.command, .control]).disabled(model.cueSong == nil || model.cuePad == nil)
                Button("Move Cue One Beat Later") { model.nudgeCue(1) }
                    .keyboardShortcut(.rightArrow, modifiers: [.command, .control]).disabled(model.cueSong == nil || model.cuePad == nil)
                Button("Delete Cue") { model.deleteCue() }
                    .keyboardShortcut("d", modifiers: [.command, .control, .option]).disabled(model.cueSong == nil || model.cuePad == nil)
                Button("Use Segue's Suggestion") { if let track = model.cueSong, let pad = model.cuePad { model.useSuggestion(for: pad, of: track) } }
                    .keyboardShortcut("u", modifiers: [.command, .control, .option]).disabled(model.cueSong.flatMap { song in model.cuePad.flatMap { model.suggestion(for: $0, of: song) } } == nil)
                Button("Undo Cue Change") { model.undoCueChange() }
                    .keyboardShortcut("z", modifiers: [.command, .control]).disabled(model.cuesBefore == nil)
                Divider()
                // The keys 1 to 8 press them too (PadKeys). As shortcuts here they would be lost in every field of the app.
                ForEach(HotCue.pads, id: \.self) { pad in
                    Button("Pad \(HotCue.letter(pad))") { if let track = model.cueSong { model.press(pad: pad, of: track) } }.disabled(model.cueSong == nil)
                }
            }
            CommandGroup(after: .pasteboard) {
                Button("Search Crate") { model.sidebar = .crate; Task { model.crateSearchRequest += 1 } }
                    .keyboardShortcut("f").disabled(!model.hasTracks)
                Button("Search YouTube Music") { model.beginSongSearch() }
                    .keyboardShortcut("f", modifiers: [.command, .shift])
                Menu("Search For") {
                    ForEach(Array(SearchKind.allCases.enumerated()), id: \.element) { index, kind in
                        Button(kind.title) { model.sidebar = .home; model.composer.show(kind) }
                            .keyboardShortcut(KeyEquivalent(Character("\(index + 4)")), modifiers: [.command, .option])
                    }
                }
                Button("Back to Results") { model.closeMusicPage() }
                    .keyboardShortcut("[", modifiers: .command).disabled(model.composer.pages.isEmpty)
                Button("More Like This") { model.moreLikeThis() }
                    .keyboardShortcut("y", modifiers: [.command, .control]).disabled(!model.canFindMoreLikeThis)
                Button("Open in YouTube Music") { if let song = model.songPreview.song { model.openInYouTubeMusic(song) } }
                    .keyboardShortcut("u", modifiers: [.command, .control]).disabled(model.songPreview.song == nil)
                Button("Show Suggestions") { model.showMusic(.forYou) }
                    .keyboardShortcut("y", modifiers: [.command, .option])
                Button("Next Folder on Home") { model.stepSuggestionFolder(1) }
                    .keyboardShortcut("]", modifiers: [.command, .shift]).disabled(model.suggestionFolders.isEmpty)
                Button("Previous Folder on Home") { model.stepSuggestionFolder(-1) }
                    .keyboardShortcut("[", modifiers: [.command, .shift]).disabled(model.suggestionFolders.isEmpty)
                Button("Show Downloads") { model.showMusic(.downloads) }
                    .keyboardShortcut("l", modifiers: [.command, .option])
                Button("Refresh Suggestions") { model.showMusic(.forYou); model.refreshSuggestions() }
                    .keyboardShortcut("r", modifiers: [.command, .control])
                    .disabled(!model.hasTracks)
                Button("Paste Link") { model.pasteLink() }
                    .keyboardShortcut("v", modifiers: [.command, .shift])
            }
            CommandGroup(replacing: .help) {
                Button("Segue Guide") { model.showGuide(Guide.start) }
                    .keyboardShortcut("?")
                Button("Keyboard Shortcuts") { model.showGuide(Guide.shortcuts) }
                    .keyboardShortcut("/", modifiers: [.command, .option])
            }
            CommandGroup(replacing: .newItem) {
                Button("Download") { model.startFromComposer() }
                    .keyboardShortcut(.return, modifiers: .command)
                Divider()
                Button("Cancel Download") { if let d = model.selectedDownload { model.cancel(d) } }
                    .keyboardShortcut(".", modifiers: .command)
                Button("Retry Download") { if let d = model.selectedDownload, d.state.canRetry { model.retry(d) } }
                    .keyboardShortcut("r", modifiers: [.command, .shift])
                Button("Resume Interrupted Downloads") { model.resumeInterrupted() }
                    .keyboardShortcut("r", modifiers: [.command, .option])
                Button("Skip Duplicates") { model.skipDuplicatesInQueue() }
                    .keyboardShortcut("k", modifiers: [.command, .shift])
                Button("Choose Save Folder…") { model.chooseSaveFolder() }
                    .keyboardShortcut("o", modifiers: [.command, .control])
                Button("Move Download To…") { model.moveSelectedDownload() }
                    .keyboardShortcut("m", modifiers: [.command, .control])
                    .disabled(model.selectedDownload.map { !($0.state.isActive || $0.state == .done) } ?? true)
                Button("Show in Finder") { model.revealSelected() }
                    .keyboardShortcut("r")
                Button("Show in Crate") { if let d = model.selectedDownload { Task { await model.showInCrate(d) } } }
                    .keyboardShortcut("l")
                    .disabled(model.selectedDownload?.joinsCrate != true)
                Divider()
                Button("Add Music to Crate…") { model.chooseMusicToAdd() }
                    .keyboardShortcut("o", modifiers: [.command, .shift])
                Button("Watched Folders…") { model.sidebar = .crate; model.showsWatchedFolders = true }
                    .keyboardShortcut("m", modifiers: [.command, .shift])
                Button("New Folder…") { model.askForNewFolder() }
                    .keyboardShortcut("n", modifiers: [.command, .option, .shift])
                Button("Move to Folder…") { model.askToMoveSongs() }
                    .keyboardShortcut("m", modifiers: [.command, .option, .shift])
                    .disabled(model.sidebar != .crate || (model.crateSelection == nil && model.crateMulti.isEmpty))
                Button("Undo Move to Folder") { Task { await model.undoMoveSongs() } }
                    .keyboardShortcut("z", modifiers: [.command, .option, .shift])
                    .disabled(model.movedSongs == nil)
                Button("Check for New Songs") { Task { await model.checkFoldersNow() } }
                    .keyboardShortcut("u", modifiers: [.command, .shift])
                Button("Pick a Practice Pair") { model.pickPracticePair() }
                    .keyboardShortcut("p", modifiers: [.command, .shift])
                Button("Good With…") { if let t = model.selectedTrack { model.beginGoodMix(with: t) } }
                    .keyboardShortcut("g", modifiers: [.command, .shift])
                    .disabled(model.selectedTrack == nil)
                Button("Save Decks as Good Mix") {
                    if let pair = model.practicePair, let a = model.track(pair.0), let b = model.track(pair.1) { model.saveGoodMix(a, b) }
                }
                .keyboardShortcut("g", modifiers: [.command, .control])
                .disabled(model.practicePair == nil)
                Button(model.currentPlaylist.map { "Add Track to “\($0.name)”" } ?? "Add Track to Playlist") {
                    guard let t = model.selectedTrack else { return }
                    if let list = model.currentPlaylist { model.add([t], to: list) } else { model.beginNewPlaylist(with: [t]) }
                }
                .keyboardShortcut("l", modifiers: [.command, .shift])
                .disabled(model.selectedTrack == nil)
                Button("New Playlist…") { model.beginNewPlaylist() }
                    .keyboardShortcut("n", modifiers: [.command, .shift])
                Button("Add Track to Set") { if let t = model.selectedTrack { model.addToCurrentSet([t]) } }
                    .keyboardShortcut("s", modifiers: [.command, .option])
                    .disabled(model.selectedTrack == nil)
                Button("New Set…") { model.beginNewSet() }
                    .keyboardShortcut("n", modifiers: [.command, .option])
                Button("Suggest Set Order") { model.suggestOrderForCurrentSet() }
                    .keyboardShortcut("o", modifiers: [.command, .option])
                    .disabled(model.currentSet == nil)
                Button("Export Set as Playlist…") { model.exportCurrentSet() }
                    .keyboardShortcut("e", modifiers: [.command, .shift])
                    .disabled(model.currentSet == nil)
                Button("Export Set as Folder…") { model.exportCurrentSetAsFolder() }
                    .keyboardShortcut("e", modifiers: [.command, .shift, .option])
                    .disabled(model.currentSet == nil)
                Button("Rename Set…") { model.beginRenameSet() }
                    .disabled(model.currentSet == nil)
                Button("Delete Set…") { model.asksToDeleteSet = true }
                    .keyboardShortcut(.delete, modifiers: [.control, .command])
                    .disabled(model.currentSet == nil)
                Divider()
                Button("Remove from Crate") { if let t = model.selectedTrack { model.removeFromCrate(t) } }
                    .keyboardShortcut(.delete, modifiers: [.command, .option])
                    .disabled(model.selectedTrack == nil)
                Divider()
                Button("Download Again") { if let d = model.selectedDownload { model.downloadAgain(d) } }
                    .keyboardShortcut("d", modifiers: [.command, .shift])
                Button("Remove from List") { if let d = model.selectedDownload { model.remove(d, trashFile: false) } }
                    .keyboardShortcut(.delete, modifiers: .command)
                Button("Remove and Move File to Trash") { if let d = model.selectedDownload { model.remove(d, trashFile: true) } }
                    .keyboardShortcut(.delete, modifiers: [.command, .shift])
                Button("Clear Finished") { model.clearFinished() }
                    .keyboardShortcut("k")
                    .disabled(!model.hasFinished)
                Button("Analyse Track Again") { if let t = model.selectedTrack { model.analyseAgain(t) } }
                    .keyboardShortcut("a", modifiers: [.command, .option])
                    .disabled(model.selectedTrack == nil)
                Button("Analyse All Tracks Again") { model.analyseAllAgain() }
                    .keyboardShortcut("a", modifiers: [.command, .option, .shift])
                    .disabled(!model.hasTracks)
                Button("Tidy Crate…") { model.sidebar = .crate; model.showsTidy = true }
                    .keyboardShortcut("t", modifiers: [.command, .option])
                    .disabled(!model.hasTracks)
                Button("Remove Missing Songs…") { Task { await model.askToRemoveMissing() } }
                    .keyboardShortcut(.delete, modifiers: [.control, .option, .command])
                    .disabled(!model.hasTracks)
                Button("Undo Remove Missing Songs") { Task { await model.undoRemoveMissing() } }
                    .keyboardShortcut("z", modifiers: [.command, .option])
                    .disabled(model.removedMissing.isEmpty)
                Button("Restore Original Names") { model.restoreNames() }
                    .keyboardShortcut("t", modifiers: [.command, .option, .shift])
                    .disabled(!model.hasCleanedNames)
                Button("Clear Crate…") { model.asksToClearCrate = true }
                    .keyboardShortcut(.delete, modifiers: [.command, .option, .shift])
                    .disabled(!model.hasTracks)
                Divider()
                Button("Update Downloader") { Task { if await model.tools.checkForUpdate() != nil { await model.tools.updateDownloader() } } }
                    .keyboardShortcut("u", modifiers: [.command, .option])
                Button(model.queuePaused ? "Resume Queue" : "Pause Queue") {
                    if model.queuePaused { model.resumeQueue() } else { model.pauseQueue() }
                }
                .keyboardShortcut("p", modifiers: [.command, .option])
            }
        }

        Settings {
            SettingsView()
                .environment(model)
                .themed()
        }
        .windowResizability(.contentSize)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        ThemeStore.shared.applyMode()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Started from a terminal, the process is not a foreground app yet.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
    }

    static weak var model: AppModel?

    /// Closing the window keeps running downloads going. Without any, it quits.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        (Self.model?.activeDownloadCount ?? 0) == 0
    }

    /// Asks before a quit that would stop downloads. Tests quit without asking.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard !Store.isOverridden, let count = Self.model?.activeDownloadCount, count > 0 else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = "Quit and Stop \(count) \(count == 1 ? "Download" : "Downloads")?"
        alert.informativeText = "You can resume them the next time you open Segue."
        alert.addButton(withTitle: "Keep Downloading")
        alert.addButton(withTitle: "Quit")
        return alert.runModal() == .alertFirstButtonReturn ? .terminateCancel : .terminateNow
    }

    /// The self-test's result becomes the exit code, after a normal quit.
    func applicationWillTerminate(_ notification: Notification) {
        Self.model?.notePlayed()
        try? Self.model?.context.save()
        if SelfTest.requested { exit(SelfTest.exitCode) }
    }
}

/// Where the data lives: ~/Library/Application Support/Segue/Segue.store
enum Store {
    /// True when APP_STORE points somewhere else (tests, snapshots, seed data).
    static var isOverridden: Bool {
        !(ProcessInfo.processInfo.environment["APP_STORE"] ?? "").isEmpty
    }

    static var url: URL {
        if let path = ProcessInfo.processInfo.environment["APP_STORE"], !path.isEmpty {
            return URL(fileURLWithPath: path)
        }
        return LegacyData.store(in: .applicationSupportDirectory)
    }

    static func makeContainer() -> ModelContainer {
        do {
            if !isOverridden {
                try StoreBackup.beforeUpgrade(at: url)
            }
            return try ModelContainer(for: Download.self, Track.self, MixSet.self, Playlist.self, GoodMix.self, configurations: ModelConfiguration(url: url))
        } catch {
            let alert = NSAlert()
            alert.messageText = "Couldn’t back up or open your library"
            alert.informativeText = "\(url.path)\n\(error.localizedDescription)\nCheck free space and access, then reopen Segue."
            alert.runModal()
            exit(1)
        }
    }
}
