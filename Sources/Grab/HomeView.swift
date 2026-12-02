import AppKit
import SwiftData
import SwiftUI
import GrabKit

/// Home: paste a link, choose Video or Audio, and watch the queue.
struct HomeView: View {
    @Environment(AppModel.self) private var model
    @Query(sort: \Download.createdAt, order: .reverse) private var downloads: [Download]

    /// Running or waiting rows, rows that ended badly, and what finished since launch.
    private var queue: [Download] {
        downloads.filter { $0.state != .done || ($0.finishedAt ?? .distantPast) >= model.launchedAt }
    }

    @State private var dropTargeted = false

    /// A link or text from a drop or paste.
    private static func text(from provider: NSItemProvider) async -> String? {
        if provider.canLoadObject(ofClass: URL.self) {
            let url: URL? = await withCheckedContinuation { c in _ = provider.loadObject(ofClass: URL.self) { u, _ in c.resume(returning: u) } }
            if let url { return url.absoluteString }
        }
        if provider.canLoadObject(ofClass: String.self) {
            return await withCheckedContinuation { c in _ = provider.loadObject(ofClass: String.self) { t, _ in c.resume(returning: t) } }
        }
        return nil
    }

    /// The Pause All button sits on the first section that still has work.
    private func isFirstActive(_ section: QueueSection, _ entries: [QueueEntry]) -> Bool {
        let active = QueueSection.allCases.filter { candidate in candidate != .finished && entries.contains { $0.section == candidate } }
        return active.first == section
    }

    private func sectionHeader(_ section: QueueSection, count: Int, isFirstActive: Bool) -> some View {
        HStack {
            Text(section.title)
            Text("\(count)").foregroundStyle(.tertiary).monospacedDigit()
            Spacer()
            if isFirstActive {
                Button(model.queuePaused ? "Resume All" : "Pause All",
                       systemImage: model.queuePaused ? "play.fill" : "pause.fill") {
                    if model.queuePaused { model.resumeQueue() } else { model.pauseQueue() }
                }
                .buttonStyle(.borderless)
                .controlSize(.small)
                .help(model.queuePaused ? "Continue every download (⌥⌘P)" : "Hold every download until you resume (⌥⌘P)")
            }
        }
    }

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 0) {
            ComposerView()
                .padding(Space.margin)
            if queue.isEmpty {
                ContentUnavailableView(
                    "No Downloads",
                    systemImage: "arrow.down.circle",
                    description: Text("Paste a link above to save a video or just its audio.")
                )
                .frame(maxHeight: .infinity)
            } else {
                List(selection: $model.selection) {
                    let entries = QueueEntry.group(queue)
                    ForEach(QueueSection.allCases, id: \.self) { section in
                        let items = entries.filter { $0.section == section }
                        if !items.isEmpty {
                            Section {
                                ForEach(items) { entry in
                                    switch entry {
                                    case .single(let download):
                                        DownloadRow(download: download).tag(download.uuid)
                                    case .batch(let id, let batch):
                                        BatchRow(batchID: id, items: batch)
                                    }
                                }
                            } header: {
                                sectionHeader(section, count: items.count, isFirstActive: isFirstActive(section, entries))
                            }
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onPasteCommand(of: [.plainText, .url]) { providers in
            Task { @MainActor in
                for provider in providers {
                    if let text = await Self.text(from: provider) { model.addLink(text); return }
                }
            }
        }
        .onDrop(of: [.url, .plainText], isTargeted: $dropTargeted) { providers in
            Task { @MainActor in
                for provider in providers {
                    if let text = await Self.text(from: provider) { model.addLink(text); return }
                }
            }
            return true
        }
        .overlay {
            if dropTargeted {
                RoundedRectangle(cornerRadius: Space.md)
                    .strokeBorder(.tint, style: StrokeStyle(lineWidth: 2, dash: [8]))
                    .background(.ultraThinMaterial, in: .rect(cornerRadius: Space.md))
                    .overlay { Label("Drop link to add", systemImage: "link.badge.plus").font(.title2) }
                    .padding(Space.margin)
                    .allowsHitTesting(false)
            }
        }
        .navigationTitle("Home")
        .gridArea("home")
    }
}

/// The paste field, the preview of the link, and the choices before Download.
struct ComposerView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var composer = model.composer
        VStack(alignment: .leading, spacing: Space.lg) {
            HStack(spacing: Space.md) {
                Image(systemName: "link")
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                TextField("Paste a video or playlist link", text: $composer.text)
                    .textFieldStyle(.plain)
                    .font(.title3)
                    .accessibilityLabel("Link")
                    .onSubmit { submit() }
                    .onExitCommand { composer.clear() }
                if !composer.text.isEmpty {
                    Button("Clear", systemImage: "xmark.circle.fill") { composer.clear() }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                        .help("Clear the link (⎋)")
                }
                Button("Paste Link", systemImage: "doc.on.clipboard") { model.pasteLink() }
                    .help("Paste the link from the clipboard (⇧⌘V)")
            }
            .padding(.horizontal, Space.lg)
            .padding(.vertical, Space.md)
            .background(.background, in: .rect(cornerRadius: Space.md))
            .gridProbe("link-field", area: "home", edge: nil)
            lookup
            controls
        }
        .padding(Space.lg)
        .background(.fill.quaternary, in: .rect(cornerRadius: Space.lg))
    }

    @ViewBuilder
    private var lookup: some View {
        switch model.composer.lookup {
        case .idle:
            EmptyView()
        case .loading:
            HStack(spacing: Space.sm) {
                ProgressView().controlSize(.small)
                Text("Looking up link…").foregroundStyle(.secondary)
            }
        case .loadingPlaylist:
            HStack(spacing: Space.sm) {
                ProgressView().controlSize(.small)
                Text("Reading playlist…").foregroundStyle(.secondary)
            }
        case .loaded(let link, let preview):
            VStack(alignment: .leading, spacing: Space.sm) {
                PreviewRow(preview: preview)
                if link.asPlaylist != nil {
                    HStack(spacing: Space.sm) {
                        Label("This video is part of a playlist.", systemImage: "list.bullet")
                            .foregroundStyle(.secondary)
                        Button("Use Playlist") { model.composer.usePlaylist() }
                            .controlSize(.small)
                            .help("Download the whole playlist instead of this video")
                    }
                }
            }
        case .playlist(_, let info):
            PlaylistRow(info: info)
        case .failed(let message):
            Label(message, systemImage: "exclamationmark.triangle")
                .foregroundStyle(.red)
        }
    }

    private var controls: some View {
        @Bindable var composer = model.composer
        return HStack(spacing: Space.md) {
            Picker("Type", selection: $composer.options.kind) {
                ForEach([MediaKind.audio, .video], id: \.self) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            .help("Choose whether to save picture and sound or sound only")

            if composer.options.kind == .video {
                Picker("Quality", selection: $composer.options.videoQuality) {
                    ForEach(VideoQuality.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .frame(width: 164)
            } else {
                Picker("Quality", selection: $composer.options.audioFormat) {
                    ForEach(AudioFormat.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .frame(width: 220)
            }

            Spacer()

            Button(model.saveFolder.lastPathComponent, systemImage: "folder") { model.chooseSaveFolder() }
                .help("Saving to \(model.saveFolder.path(percentEncoded: false)). Click to choose another folder")

            Button(downloadTitle, systemImage: "arrow.down.circle.fill") { model.startFromComposer() }
                .buttonStyle(.borderedProminent)
                .disabled(!composer.canDownload)
                .help("Save this link to your Save folder (↩)")
        }
    }

    private var downloadTitle: String {
        if case .playlist = model.composer.lookup { return model.composer.selection.buttonTitle }
        return "Download"
    }

    /// Return downloads when the link is ready, and looks the link up when it is not.
    private func submit() {
        if model.composer.canDownload {
            model.startFromComposer()
        } else {
            model.composer.lookUpNow()
        }
    }
}

/// A playlist found by a link: its title, how many items, and a way to choose them.
struct PlaylistRow: View {
    @Environment(AppModel.self) private var model
    let info: PlaylistInfo

    var body: some View {
        @Bindable var composer = model.composer
        HStack(spacing: Space.md) {
            Thumbnail(url: info.entries.first?.thumbnail, square: model.composer.isMusic)
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(info.title).lineLimit(2).help(info.title)
                Text(details).font(.callout).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Button("View Items") { composer.showsItems = true }
                .help("Choose which videos to download")
        }
        .sheet(isPresented: $composer.showsItems) { PlaylistSheet(info: info) }
    }

    private var details: String {
        let count = info.entries.count
        var parts = ["Playlist · \(count) \(count == 1 ? "item" : "items")"]
        let chosen = model.composer.selection.count
        if chosen != model.composer.selection.total { parts.append("\(chosen) selected") }
        if let uploader = info.uploader { parts.append(uploader) }
        return parts.joined(separator: " · ")
    }
}

/// The list of a playlist's videos with a checkbox each.
struct PlaylistSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let info: PlaylistInfo

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(info.title).font(.headline).lineLimit(1)
                Spacer()
                Button("Select All") { model.composer.selection.selectAll() }
                Button("Select None") { model.composer.selection.selectNone() }
            }
            .padding(Space.margin)
            Divider()
            List(info.entries) { entry in
                HStack(spacing: Space.md) {
                    Toggle(entry.title, isOn: binding(for: entry))
                        .toggleStyle(.checkbox)
                        .labelsHidden()
                        .disabled(!entry.isAvailable)
                    Thumbnail(url: entry.thumbnail, square: model.composer.isMusic)
                    Text(entry.title).lineLimit(1).help(entry.title)
                        .foregroundStyle(entry.isAvailable ? .primary : .secondary)
                    Spacer(minLength: Space.md)
                    Text(entry.isAvailable ? (entry.durationSeconds.map(StatusText.duration) ?? "") : "Unavailable")
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
            Divider()
            HStack {
                Text("\(model.composer.selection.count) of \(model.composer.selection.total) selected")
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
            .padding(Space.margin)
        }
        .frame(width: 560, height: 480)
        .noInitialFocus()
    }

    private func binding(for entry: PlaylistEntry) -> Binding<Bool> {
        Binding(
            get: { model.composer.selection.contains(entry.id) },
            set: { _ in model.composer.selection.toggle(entry.id) }
        )
    }
}

struct PreviewRow: View {
    @Environment(AppModel.self) private var model
    let preview: MediaPreview

    var body: some View {
        HStack(spacing: Space.md) {
            Thumbnail(url: preview.thumbnail, square: model.composer.isMusic)
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(preview.title)
                    .lineLimit(2)
                    .help(preview.title)
                Text(details)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
    }

    private var details: String {
        [preview.durationSeconds.map(StatusText.duration), preview.uploader]
            .compactMap { $0 }
            .joined(separator: " · ")
    }
}

/// A small picture of the video. Shows a plain tile while it loads or when there is none.
struct Thumbnail: View {
    let url: URL?
    /// Album art is square. YouTube Music sends it inside a wide picture, so cut out the middle.
    var square = false

    var body: some View {
        AsyncImage(url: url) { image in
            image.resizable().aspectRatio(contentMode: .fill)
        } placeholder: {
            Rectangle()
                .fill(.quaternary)
                .overlay { Image(systemName: "play.rectangle").foregroundStyle(.secondary) }
        }
        .frame(width: square ? 48 : 80, height: square ? 48 : 45)
        .clipShape(.rect(cornerRadius: Space.xs))
        .accessibilityHidden(true)
    }
}
