import AppKit
import SwiftData
import SwiftUI

// Grab
//   Grab                      the app
//   APP_STORE=<file> Grab     use another database (tests, experiments)
//   APP_SNAPSHOT=<dir> Grab   save a PNG of every sidebar page and Settings tab in light and dark mode, then quit
//   APP_SEED=1 Grab           fill an empty /tmp store with sample downloads (tools/snap.sh)
//   GRAB_STUB_TOOLS=1 Grab    use fake tools from GRAB_TOOLS_DIR (/tmp stores only): tests and snapshots never touch the network
//   GRAB_TOOLS_DIR=<dir> Grab use another folder for yt-dlp and ffmpeg
//   GRAB_SAVE_DIR=<dir> Grab  save downloads somewhere else (tests)
//   Grab --selftest           run the self-test on a /tmp store and quit with 0 or 1 (tools/selftest.sh)
//   APP_ACCENT=<id> Grab      run with another accent from Theme.all (UI/Theme.swift)
//   APP_GRID=1 Grab           draw the 8 pt grid and the layout probes over the window

@main
struct GrabApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var model = AppModel(container: Store.makeContainer())

    var body: some Scene {
        Window("Grab", id: "main") {
            ContentView()
                .environment(model)
                .themed()
                .overlay { if GridOverlay.enabled { GridOverlay() } }
                .frame(minWidth: 760, minHeight: 480)
                .onOpenURL { url in
                    // A grab://add?url=<link> address, or a link handed over by the system.
                    if url.scheme == "grab" {
                        let link = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "url" }?.value
                        if let link { model.addLink(link) }
                    } else {
                        model.addLink(url.absoluteString)
                    }
                }
        }
        .modelContainer(model.container)
        .defaultSize(width: 1100, height: 720)
        .windowToolbarStyle(.unified)
        .commands {
            ToolbarCommands()
            SidebarCommands()
            CommandGroup(after: .sidebar) {
                Button("Show Downloads") { model.sidebar = .home }
                    .keyboardShortcut("1")
                Button("Show Crate") { model.sidebar = .crate }
                    .keyboardShortcut("2")
                Button("Show Learn") { model.sidebar = .learn }
                    .keyboardShortcut("3")
                Button("Show Sets") { model.sidebar = .sets }
                    .keyboardShortcut("4")
                Divider()
                Button("Deck Guide") { model.sidebar = .learn; model.learnSection = .deck }
                    .keyboardShortcut("1", modifiers: [.command, .option])
                Button("Mark Drill as Done") {
                    guard let id = model.learnDrill else { return }
                    if model.drillsDone.contains(id) { model.drillsDone.remove(id) } else { model.drillsDone.insert(id) }
                }
                .disabled(model.sidebar != .learn || model.learnSection != .drills)
                Button("Drills") { model.sidebar = .learn; model.learnSection = .drills }
                    .keyboardShortcut("2", modifiers: [.command, .option])
                Button("Glossary") { model.sidebar = .learn; model.learnSection = .glossary }
                    .keyboardShortcut("3", modifiers: [.command, .option])
            }
            CommandGroup(after: .pasteboard) {
                Button("Paste Link") { model.pasteLink() }
                    .keyboardShortcut("v", modifiers: [.command, .shift])
            }
            CommandGroup(replacing: .newItem) {
                Button("Download") { model.startFromComposer() }
                    .keyboardShortcut(.return, modifiers: .command)
                Divider()
                Button("Cancel Download") { if let d = model.selectedDownload { model.cancel(d) } }
                    .keyboardShortcut(".", modifiers: .command)
                Button("Retry Download") { if let d = model.selectedDownload, d.state.canRetry { model.retry(d) } }
                    .keyboardShortcut("r", modifiers: [.command, .shift])
                Button("Show in Finder") { model.revealSelected() }
                    .keyboardShortcut("r")
                Divider()
                Button("Add Music to Crate…") { model.chooseMusicToAdd() }
                    .keyboardShortcut("o", modifiers: [.command, .shift])
                Button("Pick a Practice Pair") { model.pickPracticePair() }
                    .keyboardShortcut("p", modifiers: [.command, .shift])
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
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Started from a terminal, the process is not a foreground app yet.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    /// The self-test's result becomes the exit code, after a normal quit.
    func applicationWillTerminate(_ notification: Notification) {
        if SelfTest.requested { exit(SelfTest.exitCode) }
    }
}

/// Where the data lives: ~/Library/Application Support/Grab/Grab.store
enum Store {
    /// True when APP_STORE points somewhere else (tests, snapshots, seed data).
    static var isOverridden: Bool {
        !(ProcessInfo.processInfo.environment["APP_STORE"] ?? "").isEmpty
    }

    static var url: URL {
        if let path = ProcessInfo.processInfo.environment["APP_STORE"], !path.isEmpty {
            return URL(fileURLWithPath: path)
        }
        let dir = URL.applicationSupportDirectory.appending(path: "Grab", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appending(path: "Grab.store")
    }

    static func makeContainer() -> ModelContainer {
        do {
            return try ModelContainer(for: Download.self, Track.self, MixSet.self, configurations: ModelConfiguration(url: url))
        } catch {
            fatalError("Could not open the database at \(url.path): \(error)")
        }
    }
}
