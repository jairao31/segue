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

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 0) {
            ComposerView()
                .padding(Space.margin)
            Divider()
            List(queue, selection: $model.selection) { download in
                DownloadRow(download: download)
                    .tag(download.uuid)
            }
            .overlay {
                if queue.isEmpty {
                    ContentUnavailableView(
                        "No Downloads",
                        systemImage: "arrow.down.circle",
                        description: Text("Paste a link above to save a video or just its audio.")
                    )
                }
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
        VStack(alignment: .leading, spacing: Space.md) {
            HStack(spacing: Space.sm) {
                TextField("Paste a link", text: $composer.text)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityLabel("Link")
                    .onSubmit { submit() }
                    .onExitCommand { composer.clear() }
                    .gridProbe("link-field", area: "home", edge: nil)
                if !composer.text.isEmpty {
                    Button("Clear", systemImage: "xmark.circle.fill") { composer.clear() }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                        .help("Clear the link (⎋)")
                }
                Button("Paste Link", systemImage: "doc.on.clipboard") { model.pasteLink() }
                    .help("Paste the link from the clipboard (⇧⌘V)")
            }
            lookup
            controls
        }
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
        case .loaded(_, let preview):
            PreviewRow(preview: preview)
        case .playlist:
            Label("This is a playlist. Playlist downloads are coming in the next update.", systemImage: "list.bullet")
                .foregroundStyle(.secondary)
        case .failed(let message):
            Label(message, systemImage: "exclamationmark.triangle")
                .foregroundStyle(.red)
        }
    }

    private var controls: some View {
        @Bindable var composer = model.composer
        return HStack(spacing: Space.md) {
            Picker("Type", selection: $composer.options.kind) {
                ForEach(MediaKind.allCases, id: \.self) { Text($0.title).tag($0) }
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

            Button("Download", systemImage: "arrow.down.circle.fill") { model.startDownloadFromComposer() }
                .buttonStyle(.borderedProminent)
                .disabled(!composer.canDownload)
                .help("Save this link to your Save folder (↩)")
        }
    }

    /// Return downloads when the link is ready, and looks the link up when it is not.
    private func submit() {
        if model.composer.canDownload {
            model.startDownloadFromComposer()
        } else {
            model.composer.lookUpNow()
        }
    }
}

struct PreviewRow: View {
    let preview: MediaPreview

    var body: some View {
        HStack(spacing: Space.md) {
            Thumbnail(url: preview.thumbnail)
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

    var body: some View {
        AsyncImage(url: url) { image in
            image.resizable().aspectRatio(contentMode: .fill)
        } placeholder: {
            Rectangle()
                .fill(.quaternary)
                .overlay { Image(systemName: "play.rectangle").foregroundStyle(.secondary) }
        }
        .frame(width: 64, height: 36)
        .clipShape(.rect(cornerRadius: Space.xs))
        .accessibilityHidden(true)
    }
}
