import AppKit
import SwiftUI
import SegueKit

/// The Settings window (Command-Comma). One tab per topic, at most about
/// six. Each tab is a grouped Form that sizes to its content, so the
/// window grows to fit and shows no scroll bar it does not need.
struct SettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 0) {
            Segments(title: "Settings", selection: $model.settingsTab, options: SettingsTab.allCases.map { ($0, $0.title) })
                .padding(.top, Space.lg)
            // Each tab measures its own height.
            page(model.settingsTab).id(model.settingsTab)
        }
        .background { StudioStyle.panel.ignoresSafeArea() }
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        .quietControls()
        .noInitialFocus()
    }

    @ViewBuilder
    private func page(_ tab: SettingsTab) -> some View {
        Form {
            switch tab {
            case .general: GeneralSettings()
            case .downloader: DownloaderSettings()
            case .about: AboutSettings()
            case .appearance: AppearanceSettings()
            }
        }
        .formStyle(.grouped).scrollContentBackground(.hidden)
        .fitsContent()
        .frame(width: 520)
    }
}

/// The Settings tabs. Snapshot mode walks through every case.
enum SettingsTab: String, CaseIterable, Identifiable {
    case general, downloader, appearance, about

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: "General"
        case .downloader: "Downloader"
        case .about: "About"
        case .appearance: "Appearance"
        }
    }
}

struct GeneralSettings: View {
    @Environment(AppModel.self) private var model
    @State private var limit = Preferences.concurrentDownloads
    @State private var speed = Preferences.speedLimit

    var body: some View {
        Section("Downloads") {
            LabeledContent("Save folder") {
                HStack(spacing: Space.sm) {
                    Text(model.saveFolder.path(percentEncoded: false).replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                    Button("Choose…") { model.chooseSaveFolder() }
                        .help("Pick the folder downloads are saved in")
                }
            }
            Steps(title: "Downloads at once", value: $limit, range: Preferences.concurrentRange)
                .onChange(of: limit) { _, value in
                    Preferences.concurrentDownloads = value
                    model.pump()
                }
            LabeledContent("Speed limit") {
                PillPicker(title: "Speed limit", selection: $speed, options: SpeedLimit.presets.map { ($0, SpeedLimit.title($0)) }, showsTitle: false)
            }
            .onChange(of: speed) { _, value in Preferences.speedLimit = value }
            .help("The most Segue downloads in total. It applies to downloads that start after you change it")
            Button("Show in Finder") {
                model.followFolders()
                let folder = Preferences.saveFolder
                try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                NSWorkspace.shared.activateFileViewerSelecting([folder])
            }
        }
        WatchedFoldersSettings()
        Section("Defaults") {
            @Bindable var composer = model.composer
            LabeledContent("Audio format") {
                PillPicker(title: "Audio format", selection: $composer.options.audioFormat, options: AudioFormat.allCases.map { ($0, $0.title) }, showsTitle: false)
            }
            Text("M4A preserves AAC when available. MP3 bitrate is the output setting and cannot restore detail missing from the source.")
                .font(.caption).foregroundStyle(.secondary)
        }
        LinkSettings()
    }

}

/// Which browser opens the links of Segue.
private struct LinkSettings: View {
    @State private var browsers = Browser.installed()
    @State private var macDefault = Browser.macDefault?.name
    @State private var choice = Browser.chosen?.id

    var body: some View {
        Section("Links") {
            LabeledContent("Open links in") {
                PillPicker(title: "Open links in", selection: $choice,
                           options: [(nil, macDefault.map { "Mac's default (\($0))" } ?? "Mac's default")] + browsers.map { (Optional($0.id), $0.name) }, showsTitle: false)
            }
            .help("The browser for YouTube Music pages and every other link in Segue")
            .onChange(of: choice) { _, value in Preferences.browser = value }
        }
    }
}

struct DownloaderSettings: View {
    @Environment(AppModel.self) private var model
    @State private var auto = Preferences.autoUpdate

    var body: some View {
        let tools = model.tools
        Section("Downloader") {
            LabeledContent("Version", value: tools.ytDlpVersion.map { "yt-dlp \($0)" } ?? (tools.isInstalled ? "Unknown" : "Missing"))
            LabeledContent("Last checked", value: tools.lastChecked.map { $0.formatted(date: .abbreviated, time: .shortened) } ?? "Never")
            LabeledContent("Status") {
                HStack(spacing: Space.sm) {
                    if tools.updateState == .checking || tools.updateState == .updating { ProgressView().controlSize(.small) }
                    Text(status).foregroundStyle(.secondary)
                }
            }
            HStack {
                Button("Check for Update") { Task { await tools.checkForUpdate() } }
                    .disabled(busy)
                    .help("Look for a newer Downloader (⌥⌘U)")
                if case .available = tools.updateState {
                    Button("Update Downloader") { Task { await tools.updateDownloader() } }
                        .disabled(busy)
                        .help("Install the newer Downloader")
                }
            }
        }
        Section {
            Toggle("Update automatically", isOn: $auto)
                .onChange(of: auto) { _, value in Preferences.autoUpdate = value }
        } footer: {
            Text("Checks once a day, and updates once when a site changes and a download fails.")
        }
        Section("Converter") {
            LabeledContent("Status", value: tools.isInstalled ? "Installed" : "Missing")
        }
    }

    private var busy: Bool { model.tools.updateState == .checking || model.tools.updateState == .updating }

    private var status: String {
        switch model.tools.updateState {
        case .idle: "Not checked yet"
        case .checking: "Checking…"
        case .updating: "Updating…"
        case .upToDate: "Up to date"
        case .available(let version): "yt-dlp \(version) is available"
        case .failed(let message): message
        }
    }
}

struct AboutSettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let info = Bundle.main.infoDictionary
        Section {
            HStack(spacing: Space.md) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 64, height: 64)
                VStack(alignment: .leading, spacing: Space.xs) {
                    Wordmark(letters: Space.lg, showsWheel: false)
                    Text("Version \(info?["CFBundleShortVersionString"] as? String ?? "")")
                        .foregroundStyle(.secondary)
                }
            }
            MakerCredit()
        }
        Section("Built on") {
            LabeledContent("yt-dlp", value: model.tools.ytDlpVersion ?? "Not installed")
            LabeledContent("License", value: "The Unlicense")
            LabeledContent("FFmpeg", value: model.tools.ffmpegVersion ?? (model.tools.isInstalled ? "Installed" : "Not installed"))
            LabeledContent("License", value: "GPL 3 or later")
            LabeledContent("Outfit", value: "The font of titles and big numbers")
            LabeledContent("License", value: "SIL Open Font License 1.1")
        }
        Section {
            Text("Segue saves music you are allowed to keep. It does not bypass sign-ins, paywalls, or private links.")
                .foregroundStyle(.secondary)
        }
    }
}
