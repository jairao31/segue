import SwiftData
import SwiftUI

struct ContentView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openSettings) private var openSettings

    @Query private var all: [Download]
    var activeCount: Int { all.filter { $0.state.isActive }.count }

    var body: some View {
        Group {
            if model.tools.state != .ready || model.showSetupPreview {
                SetupView()
            } else {
                NavigationSplitView {
                    sidebar
                } detail: {
                    switch model.sidebar ?? .home {
                    case .home: HomeView()
                    case .crate: CrateView()
                    case .learn: LearnView()
                    case .sets: SetsView()
                    }
                }
            }
        }
        .task {
            StubTools.installIfRequested(into: model.tools.directory)
            await model.tools.prepare()
            if !Store.isOverridden { await model.tools.dailyUpdateIfDue(enabled: Preferences.autoUpdate) }
            if !Store.isOverridden { model.analysePending() }
            SeedData.insertIfRequested(into: model)
            SelfTest.runIfRequested(model: model)
            RealCheck.runIfRequested(model: model)
            Snapshot.runIfRequested(model: model, openSettings: openSettings)
        }
    }
}

extension ContentView {
    var sidebar: some View {
        @Bindable var model = model
        return List(SidebarItem.allCases, selection: $model.sidebar) { page in
            Label(page.title, systemImage: page.symbol)
                .badge(page == .home ? activeCount : 0)
                .tag(page)
        }
        .navigationSplitViewColumnWidth(min: 180, ideal: 212)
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
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
        }
    }
}
