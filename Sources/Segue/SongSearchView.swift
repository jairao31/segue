import AppKit
import SwiftUI
import SegueKit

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

struct SongRow: View {
    @Environment(AppModel.self) private var model
    let song: FoundSong
    let download: Download?

    var body: some View {
        let has = download?.isHere == true
        // A download on its way, or just made, says so itself.
        let copy = download == nil ? model.copy(of: song) : nil
        let fade = copy?.isSame == true ? OwnedSongs.Copy.dimmed : 1
        let free = !has && download?.state.isActive != true
        HStack(spacing: Space.md) {
            Button { model.composer.toggleSong(song.id) } label: {
                mark(has: has).frame(width: Space.lg, height: 48).contentShape(.rect)
            }
            .buttonStyle(.plain).allowsHitTesting(free)
            .accessibilityLabel(has ? "Downloaded" : "Choose \(song.title)")
            .accessibilityAddTraits(model.composer.chosenSongs.contains(song.id) ? .isSelected : [])
            PlayableCover(song: song, size: 48).opacity(fade)
            if free {
                Button { model.composer.toggleSong(song.id) } label: { words(has: has, showsTime: copy == nil).opacity(fade).contentShape(.rect) }
                    .buttonStyle(.plain)
                    .help([song.title, details].filter { !$0.isEmpty }.joined(separator: "\n"))
                    .accessibilityAddTraits(model.composer.chosenSongs.contains(song.id) ? .isSelected : [])
            } else {
                words(has: has)
            }
            if let copy {
                OwnedMark(copy: copy, song: song.id).frame(maxWidth: 240, alignment: .trailing)
                time
            }
            HStack(spacing: Space.sm) {
                MusicPageButton(song: song)
                LikeButton(title: song.title) { model.moreLike(song) }
                DownloadMark(song: song, download: download)
            }
        }
        .padding(.vertical, Space.xs)
        .contextMenu { SongMenu(song: song, download: download) }
    }

    @ViewBuilder private var time: some View {
        if let seconds = song.seconds { Text(StatusText.duration(seconds)).foregroundStyle(.secondary).monospacedDigit() }
    }

    private func words(has: Bool, showsTime: Bool = true) -> some View {
        HStack(spacing: Space.md) {
            VStack(alignment: .leading, spacing: Space.xs) {
                HStack(spacing: Space.xs) {
                    Text(song.title).fontWeight(.medium).lineLimit(1)
                    if song.isExplicit {
                        Image(systemName: "e.square.fill").font(.caption).foregroundStyle(.secondary).accessibilityLabel("Explicit")
                    }
                }
                if let download, download.state.isActive || download.state == .failed {
                    DownloadProgress(download: download)
                } else if has || !details.isEmpty { SongStatus(download: download, details: details) }
            }
            Spacer(minLength: Space.md)
            if showsTime { time }
        }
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

/// Download as a small round mark: an arrow, then a ring that fills, then a tick. It sits on a cover, or at the end of a row.
struct DownloadMark: View {
    @Environment(AppModel.self) private var model
    let song: FoundSong
    let download: Download?
    var isOnCover = false
    @State private var hovering = false

    var body: some View {
        let running = download?.state.isActive == true
        Button(action: act) {
            if isOnCover {
                CoverDisc(isBright: hovering || running) { mark(running) }
            } else {
                mark(running).frame(width: 32, height: 32).background(hovering ? Light.raisedHover : Light.raised, in: .circle).contentShape(.circle)
            }
        }
        .buttonStyle(.plain).onHover { hovering = $0 }
        .help(words).accessibilityLabel("\(words), \(song.title)")
    }

    @ViewBuilder private func mark(_ running: Bool) -> some View {
        ZStack {
            if running, let download {
                Circle().stroke(.primary.opacity(0.2), lineWidth: 2).padding(Space.xs)
                Circle().trim(from: 0, to: download.state == .converting ? 1 : max(0.02, download.progress))
                    .stroke(.primary, style: StrokeStyle(lineWidth: 2, lineCap: .round)).rotationEffect(.degrees(-90)).padding(Space.xs)
            }
            Image(systemName: symbol).font(running ? .caption.bold() : .body.weight(.semibold))
        }
    }

    private var symbol: String {
        guard let download else { return "arrow.down" }
        if download.state.isActive { return hovering ? "xmark" : download.state == .queued ? "clock" : download.state == .paused ? "pause.fill" : "arrow.down" }
        return download.isHere ? "checkmark" : download.state == .failed ? "arrow.clockwise" : "arrow.down"
    }

    private var words: String {
        if let download {
            if download.state.isActive { return "\(download.shortStatus). Click to cancel" }
            if download.isHere { return "Show in Crate" }
            if download.state == .failed { return "Try again. \(download.errorMessage.isEmpty ? FailureMessage.generic : download.errorMessage)" }
        }
        return "Download to “\(model.saveFolder.lastPathComponent)”"
    }

    private func act() {
        guard let download else { return model.download(song) }
        if download.state.isActive { model.cancel(download) }
        else if download.isHere { Task { await model.showInCrate(download) } }
        else if download.state == .failed { model.retry(download) }
        else { model.download(song) }
    }
}

/// The line under a song's title: its artist, or what happens with its download.
struct SongStatus: View {
    @Environment(AppModel.self) private var model
    let download: Download?
    let details: String

    var body: some View {
        Group {
            if let download, download.isHere {
                Button { Task { await model.showInCrate(download) } } label: {
                    HStack(spacing: Space.xs) { Text("Show in Crate"); Image(systemName: "chevron.right").imageScale(.small) }.foregroundStyle(Palette.accentText)
                }.buttonStyle(.plain).help("Select this track in the Crate and see what mixes with it")
            } else if let download, download.state.isActive {
                Text(download.shortStatus).monospacedDigit().foregroundStyle(.secondary)
            } else if let download, download.state == .failed {
                Text("Not downloaded").foregroundStyle(.orange).help(download.errorMessage.isEmpty ? FailureMessage.generic : download.errorMessage)
            } else {
                Text(details).foregroundStyle(.secondary)
            }
        }.font(.callout).lineLimit(1)
    }
}

/// Download, and what becomes of it, in the player.
struct SongAction: View {
    @Environment(AppModel.self) private var model
    let song: FoundSong
    let download: Download?

    var body: some View {
        if let download, download.state.isActive {
            HStack(spacing: Space.sm) {
                if download.state.isRunning { DownloadBar(download: download).frame(width: 64) }
                Text(download.shortStatus).font(.callout).foregroundStyle(.secondary).monospacedDigit().fixedSize()
            }
        } else if let download, download.isHere {
            Button("Show in Crate", systemImage: "music.note.list") { Task { await model.showInCrate(download) } }
                .help("Show in Crate: select this track and see what mixes with it")
        } else if let download, download.state == .failed {
            Button("Retry", systemImage: "exclamationmark.triangle") { model.retry(download) }
                .help(download.errorMessage.isEmpty ? FailureMessage.generic : download.errorMessage)
        } else {
            Button("Download", systemImage: "arrow.down") { model.download(song) }
                .help("Save this song to “\(model.saveFolder.lastPathComponent)”")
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
        else if let copy = model.copy(of: song), copy.track != nil { Button(copy.isSame ? "Show in Crate" : "Show Other Version in Crate") { if let track = copy.track.flatMap({ model.track($0) }) { model.openInCrate(track) } } }
        Button(download?.isHere == true ? "Download Again" : "Download") { model.download(song) }.disabled(download?.state.isActive == true)
        Button("More Like This") { model.moreLike(song) }
        Divider()
        Button("Open in YouTube Music") { model.openInYouTubeMusic(song) }
        Button("Copy Link") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(song.musicLink.absoluteString, forType: .string)
        }
    }
}

private extension Download {
    /// Finished, and the file is still there.
    var isHere: Bool { state == .done && fileExists }

    var shortStatus: String {
        switch state {
        case .queued: "Queued"
        case .paused: "Paused"
        case .converting: "Converting"
        default: progress.formatted(.percent.precision(.fractionLength(0)))
        }
    }
}
