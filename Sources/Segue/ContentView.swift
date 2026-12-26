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
                NavigationSplitView {
                    SideRail(count: activeCount)
                } detail: {
                    Group {
                        switch model.sidebar ?? .studio {
                        case .studio: StudioView()
                        case .practice: PracticeView()
                        case .review: ReviewView()
                        case .home: HomeView()
                        case .crate: CrateView()
                        case .learn: LearnView()
                        case .sets: SetsView()
                        case .playlists: PlaylistsView()
                        }
                    }
                    .safeAreaInset(edge: .bottom, spacing: 0) { VStack(spacing: 0) { SaveNoticeBar(); MonitorBar(); PreviewBar() }.padding(.trailing, besideMixFinder) }
                    .background { Room().ignoresSafeArea() }
                    // Pages are narrower than the window, so the toolbar's own background would show as a band.
                    .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
                    .scrollEdgeEffectStyle(.soft, for: .top)
                }
                .sheet(item: $model.editingTrack) { TrackEditor(track: $0) }
                .sheet(isPresented: $model.showsWatchedFolders) { WatchedFoldersSheet() }
                .sheet(isPresented: $model.showsBatchEditor) { BatchEditor() }
                .sheet(item: $model.pickingDeck) { TrackPicker(job: .deck($0)) }
                .sheet(item: $model.goodMixFor) { TrackPicker(job: .goodMix($0)) }
                .background { DeckWatcher() }
                .modifier(PlaylistNamePrompt())
                .sheet(isPresented: Bindable(model.setFinder).isOpen) { SetFinderSheet() }
                .alert("Segue", isPresented: Binding(get: { model.problem != nil }, set: { if !$0 { model.problem = nil } })) {
                    Button("OK") { model.problem = nil }
                } message: {
                    Text(model.problem ?? "")
                }
            }
        }
        .environment(\.roomSize, room)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { room = $0 }
        .onGeometryChange(for: Bool.self) { $0.size.width < 980 } action: { model.isNarrow = $0 }
        .onGeometryChange(for: Bool.self) { $0.size.width < 1140 } action: { model.lacksMixFinderRoom = $0 }
        .task {
            StubTools.installIfRequested(into: model.tools.directory)
            await model.tools.prepare()
            if !Store.isOverridden { await model.tools.dailyUpdateIfDue(enabled: Preferences.autoUpdate) }
            if !Store.isOverridden { model.analysePending(); model.startWatching() }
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
                .font(.title2.bold())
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
