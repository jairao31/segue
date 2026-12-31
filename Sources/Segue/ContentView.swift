import SwiftData
import SwiftUI

struct ContentView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openSettings) private var openSettings

    @State private var room = CGSize.zero
    @Query private var all: [Download]
    var activeCount: Int { all.filter { $0.state.isActive }.count }

    /// On the Crate the player sits under the list, not over the Mix Finder.
    private var besideMixFinder: CGFloat {
        model.sidebar == .crate && model.showsMixFinder && !model.lacksMixFinderRoom ? CrateView.mixFinderWidth : 0
    }

    var body: some View {
        @Bindable var model = model
        Group {
            if model.tools.state != .ready || model.showSetupPreview {
                SetupView()
            } else {
                HStack(spacing: 0) {
                    if model.showsSidebar { SideRail(count: activeCount).frame(width: Shell.sidebarWidth).frame(minHeight: 0, maxHeight: .infinity, alignment: .top).transition(.move(edge: .leading)) }
                    Group {
                        switch model.sidebar ?? .home {
                        case .studio: StudioView().topBar()
                        case .practice: PracticeView().topBar()
                        case .playlists: PlaylistsView().topBar()
                        // These have controls in the bar.
                        case .home: HomeView()
                        case .crate: CrateView()
                        case .learn: LearnView()
                        case .sets: SetsView()
                        case .guide: GuideView()
                        }
                    }
                    .safeAreaInset(edge: .bottom, spacing: 0) { VStack(spacing: 0) { SaveNoticeBar(); MonitorBar(); PreviewBar() }.padding(.trailing, besideMixFinder) }
                    .scrollEdgeEffectStyle(.soft, for: .top)
                    // A page that wants more room than a small window has is cut off below. It must not push the bar down.
                    .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .top).clipped()
                }
                .background { Room() }
                // Behind the full player nothing can be clicked or read out.
                .allowsHitTesting(!model.fullPlayer.isOpen).accessibilityHidden(model.fullPlayer.isOpen)
                .overlay { ZStack { if model.fullPlayer.isOpen { FullPlayerView().transition(.opacity) } }.animation(Light.quick, value: model.fullPlayer.isOpen) }
                .ignoresSafeArea()
                // A command that leads to another place, or the end of the song's stay, brings the page back.
                .onChange(of: model.sidebar) { model.fullPlayer.close() }
                .onChange(of: model.crateSearchRequest) { model.fullPlayer.close() }
                .onChange(of: model.canFillWindow) { if !model.canFillWindow { model.fullPlayer.close() } }
                .sheet(item: $model.editingTrack) { TrackEditor(track: $0).sheetLook() }
                .sheet(isPresented: $model.showsWatchedFolders) { WatchedFoldersSheet().sheetLook() }
                .sheet(isPresented: $model.showsRekordboxExport) { RekordboxExportSheet().sheetLook() }
                .sheet(isPresented: $model.showsBatchEditor) { BatchEditor().sheetLook() }
                .sheet(item: $model.pickingDeck) { TrackPicker(job: .deck($0)).sheetLook() }
                .sheet(item: $model.goodMixFor) { TrackPicker(job: .goodMix($0)).sheetLook() }
                .background { DeckWatcher() }
                .windowButtonsInBar()
                .modifier(PlaylistNamePrompt())
                .modifier(FolderSheetHost())
                .sheet(isPresented: Bindable(model.setFinder).isOpen) { SetFinderSheet().sheetLook() }
                .ask("Segue", isPresented: Binding(get: { model.problem != nil }, set: { if !$0 { model.problem = nil } }), message: model.problem ?? "",
                     actions: [AskAction(title: "OK", kind: .main)])
            }
        }
        .environment(\.roomSize, room)
        .quietControls()
        .onGeometryChange(for: CGSize.self) { $0.size } action: { room = $0 }
        .onGeometryChange(for: Bool.self) { $0.size.width < 980 } action: { model.isNarrow = $0 }
        .onGeometryChange(for: Bool.self) { $0.size.width < 1140 } action: { model.lacksMixFinderRoom = $0 }
        // Renames happen in Finder, so look when the person comes back.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in model.followFolders() }
        .task {
            StubTools.installIfRequested(into: model.tools.directory)
            await model.tools.prepare()
            if !Store.isOverridden { await model.tools.dailyUpdateIfDue(enabled: Preferences.autoUpdate) }
            if !Store.isOverridden { await model.retryFailed(); model.analysePending(); model.startWatching() }
            SeedData.insertIfRequested(into: model)
            SelfTest.runIfRequested(model: model)
            StudioCheck.runIfRequested(model)
            RealCheck.runIfRequested(model: model)
            Snapshot.runIfRequested(model: model, openSettings: openSettings)
        }
    }
}

/// Keeps the decks up to date. On its own, so a new song does not draw the whole window again.
private struct DeckWatcher: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        Color.clear.accessibilityHidden(true)
            .onChange(of: [model.player.id, model.practicePair?.0, model.practicePair?.1], initial: true) { model.refreshDecks() }
            .onChange(of: model.sidebar == .practice) { model.refreshDecks() }
    }
}

/// The first-launch page: Segue fetches its tools before anything else works.
struct SetupView: View {
    @Environment(AppModel.self) private var model

    private var state: ToolsManager.State {
        model.showSetupPreview ? .fetching(label: "Downloader", fraction: 0.4) : model.tools.state
    }

    var body: some View {
        VStack(spacing: Space.lg) {
            Image(systemName: "arrow.down.circle")
                .font(.system(size: 48))
                .foregroundStyle(.tint)
                .accessibilityHidden(true)
            Text("Getting ready")
                .font(.sectionTitle)
            detail
        }
        .padding(Space.section)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .noInitialFocus()
    }

    @ViewBuilder
    private var detail: some View {
        switch state {
        case .checking, .ready:
            ProgressView()
                .controlSize(.small)
            Text("Checking the Downloader and the Converter…")
                .foregroundStyle(.secondary)
        case .fetching(let label, let fraction):
            ProgressView(value: fraction)
                .frame(width: 280)
                .accessibilityLabel("Getting the \(label)")
                .accessibilityValue("\(Int(fraction * 100)) percent")
            Text("Getting the \(label)…")
                .foregroundStyle(.secondary)
        case .failed(let message):
            Text(message)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 360)
            Button("Retry") { Task { await model.tools.retry() } }
                .mainAction()
                .keyboardShortcut(.defaultAction)
        }
    }
}
