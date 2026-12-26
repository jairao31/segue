import AppKit
import SwiftUI
import SegueKit

/// The songs YouTube Music found, as it lists them. Each row downloads its song and then leads to it in the Crate.
/// Songs that are on this Mac already look like any other: Download asks about them.
struct SongSearchView: View {
    @Environment(AppModel.self) private var model
    let query: String
    let songs: [FoundSong]
    let downloads: [Download]

    var body: some View {
        let latest = downloads.latest(of: songs, since: model.composer.foundAt)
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
}

extension [Download] {
    /// The newest download of each song: one that is running, or one made since the songs came up. The list comes newest first.
    func latest(of songs: [FoundSong], since start: Date) -> [String: Download] {
        let links = Set(songs.map(\.link.absoluteString))
        var latest: [String: Download] = [:]
        for item in self where links.contains(item.urlString) && !item.isOldVideo && latest[item.urlString] == nil
            && (item.state.isActive || item.createdAt >= start) {
            latest[item.urlString] = item
        }
        return latest
    }
}

private struct SongRow: View {
    @Environment(AppModel.self) private var model
    let song: FoundSong
    let download: Download?


    var body: some View {
        let has = download?.isHere == true
        let free = !has && download?.state.isActive != true
        HStack(spacing: Space.md) {
            Button { model.composer.toggleSong(song.id) } label: {
                mark(has: has).frame(width: Space.lg, height: 48).contentShape(.rect)
            }
            .buttonStyle(.plain).allowsHitTesting(free)
            .accessibilityLabel(has ? "Downloaded" : "Choose \(song.title)")
            .accessibilityAddTraits(model.composer.chosenSongs.contains(song.id) ? .isSelected : [])
            PlayableCover(song: song, size: 48)
            Button { model.composer.toggleSong(song.id) } label: {
                HStack(spacing: Space.md) {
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
            SongAction(song: song, download: download).frame(width: 112, alignment: .trailing)
        }
        .padding(.vertical, Space.xs)
        .contextMenu { SongMenu(song: song, download: download) }
    }

    private var details: String { [song.artist, song.album].filter { !$0.isEmpty }.joined(separator: " · ") }

    @ViewBuilder private func mark(has: Bool) -> some View {
        let on = model.composer.chosenSongs.contains(song.id)
        if has {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).accessibilityLabel("Downloaded")
        } else {
            Image(systemName: on ? "checkmark.square.fill" : "square")
                .foregroundStyle(on ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                .opacity(download?.state.isActive == true ? 0 : 1)
        }
    }
}

/// Download, its progress, or the way to the finished song. Search rows and suggestion cards share it.
struct SongAction: View {
    @Environment(AppModel.self) private var model
    let song: FoundSong
    let download: Download?

    var body: some View {
        if let download, download.state.isActive {
            HStack(spacing: Space.sm) {
                Text(progress(download)).font(.callout).foregroundStyle(.secondary).monospacedDigit()
                if download.state.isRunning { ProgressView().controlSize(.small) }
            }
        } else if let download, download.isHere {
            Button("Show in Crate") { Task { await model.showInCrate(download) } }
                .controlSize(.small).help("Select this track in the Crate and see what mixes with it")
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

struct SongMenu: View {
    @Environment(AppModel.self) private var model
    let song: FoundSong
    let download: Download?

    var body: some View {
        Button(model.songPreview.state(of: song) == .playing ? "Pause" : "Play") { model.songPreview.toggle(song) }
        if let download, download.isHere { Button("Show in Crate") { Task { await model.showInCrate(download) } } }
        Button(download?.isHere == true ? "Download Again" : "Download") { model.download(song) }.disabled(download?.state.isActive == true)
        Divider()
        Button("Open in YouTube Music") { NSWorkspace.shared.open(song.musicLink) }
        Button("Copy Link") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(song.musicLink.absoluteString, forType: .string)
        }
    }
}

private extension Download {
    /// Finished, and the file is still there.
    var isHere: Bool { state == .done && fileExists }
}
