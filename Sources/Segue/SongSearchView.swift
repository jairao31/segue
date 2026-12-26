import AppKit
import SwiftUI
import SegueKit

/// The songs YouTube Music found. Each row downloads its song and then leads to it in the Crate.
struct SongSearchView: View {
    @Environment(AppModel.self) private var model
    let query: String
    let songs: [FoundSong]
    let downloads: [Download]

    var body: some View {
        let latest = latestDownloads
        VStack(spacing: 0) {
            HStack(spacing: Space.md) {
                Text("Songs for “\(query)”").font(.headline).lineLimit(1).help(query)
                Text("\(songs.count)").foregroundStyle(.tertiary).monospacedDigit()
                Spacer(minLength: Space.md)
                Button("Done") { model.composer.clear() }
                    .controlSize(.small)
                    .help("Close the results and show your downloads (⎋)")
            }
            .padding(.horizontal, Space.margin)
            .padding(.bottom, Space.sm)
            List(songs) { song in
                SongRow(song: song, download: latest[song.link.absoluteString])
            }
            .scrollContentBackground(.hidden)
            .environment(\.defaultMinListRowHeight, DownloadRow.minHeight)
        }
    }

    /// The newest download of each song, of the kind that is chosen now.
    private var latestDownloads: [String: Download] {
        let links = Set(songs.map(\.link.absoluteString)), kind = model.composer.options.kind
        var latest: [String: Download] = [:]
        // The list comes newest first.
        for item in downloads where links.contains(item.urlString) && item.options.kind == kind && latest[item.urlString] == nil {
            latest[item.urlString] = item
        }
        return latest
    }
}

private struct SongRow: View {
    @Environment(AppModel.self) private var model
    let song: FoundSong
    let download: Download?

    private var finished: Download? { download.flatMap { $0.state == .done && $0.fileExists ? $0 : nil } }
    /// The Crate holds this song already. That says nothing about a video of it.
    private var ownedTrack: Track? {
        guard model.composer.options.kind == .audio else { return nil }
        return model.composer.ownedSongs[song.id].flatMap { model.track($0) }
    }

    var body: some View {
        let track = ownedTrack
        let has = finished != nil || track != nil
        let free = !has && download?.state.isActive != true
        HStack(spacing: Space.md) {
            Button { model.composer.toggleSong(song.id) } label: {
                HStack(spacing: Space.md) {
                    mark(has: has)
                    Thumbnail(url: song.cover, square: true)
                    VStack(alignment: .leading, spacing: Space.xs) {
                        HStack(spacing: Space.xs) {
                            Text(song.title).fontWeight(.medium).lineLimit(1)
                            if song.isExplicit {
                                Image(systemName: "e.square.fill").font(.caption).foregroundStyle(.secondary).accessibilityLabel("Explicit")
                            }
                        }
                        if !details.isEmpty { Text(details).font(.callout).foregroundStyle(.secondary).lineLimit(1) }
                    }
                    Spacer(minLength: Space.md)
                    if let seconds = song.seconds {
                        Text(StatusText.duration(seconds)).foregroundStyle(.secondary).monospacedDigit()
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .allowsHitTesting(free)
            .help([song.title, details].filter { !$0.isEmpty }.joined(separator: "\n"))
            .accessibilityAddTraits(model.composer.chosenSongs.contains(song.id) ? .isSelected : [])
            action(track).frame(width: 112, alignment: .trailing)
        }
        .padding(.vertical, Space.xs)
        .contextMenu {
            if let track { Button("Show in Crate") { model.showInCrate(track) } }
            Button(has ? "Download Again" : "Download") { model.download(song) }.disabled(download?.state.isActive == true)
            Divider()
            Button("Open in YouTube Music") { NSWorkspace.shared.open(song.musicLink) }
            Button("Copy Link") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(song.musicLink.absoluteString, forType: .string)
            }
        }
    }

    private var details: String { [song.artist, song.album].filter { !$0.isEmpty }.joined(separator: " · ") }

    @ViewBuilder private func mark(has: Bool) -> some View {
        let on = model.composer.chosenSongs.contains(song.id)
        if has {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).accessibilityLabel("On this Mac")
        } else {
            Image(systemName: on ? "checkmark.square.fill" : "square")
                .foregroundStyle(on ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                .opacity(download?.state.isActive == true ? 0 : 1)
        }
    }

    @ViewBuilder private func action(_ track: Track?) -> some View {
        if let download, download.state.isActive {
            HStack(spacing: Space.sm) {
                Text(progress(download)).font(.callout).foregroundStyle(.secondary).monospacedDigit()
                if download.state.isRunning { ProgressView().controlSize(.small) }
            }
        } else if let finished {
            if finished.joinsCrate {
                Button("Show in Crate") { Task { await model.showInCrate(finished) } }
                    .controlSize(.small).help("Select this track in the Crate and see what mixes with it")
            } else {
                Button("Show in Finder") { if let url = finished.fileURL { NSWorkspace.shared.activateFileViewerSelecting([url]) } }
                    .controlSize(.small).help("Reveal the file in Finder")
            }
        } else if let track {
            Button("Show in Crate") { model.showInCrate(track) }
                .controlSize(.small).help("You have this song. Select it in the Crate and see what mixes with it")
        } else if let download, download.state == .failed {
            Button("Retry", systemImage: "exclamationmark.triangle") { model.retry(download) }
                .controlSize(.small).help(download.errorMessage.isEmpty ? FailureMessage.generic : download.errorMessage)
        } else {
            Button("Download") { model.download(song) }
                .controlSize(.small).help("Save this song to your Save folder")
        }
    }

    private func progress(_ download: Download) -> String {
        switch download.state {
        case .queued: "Queued"
        case .paused: "Paused"
        case .converting: "Converting"
        default: download.progress.formatted(.percent.precision(.fractionLength(0)))
        }
    }
}
