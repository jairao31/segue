import AVFoundation
import SwiftData
import SwiftUI
import SegueKit

/// Plays a song straight from YouTube, before it is downloaded. Nothing is saved.
@Observable
final class SongPreview {
    enum State: Equatable { case loading, playing, paused, failed(String) }

    private(set) var song: FoundSong?
    private(set) var state = State.paused
    private(set) var time = 0.0
    private(set) var duration = 0.0
    var volume = 0.7 { didSet { audio?.volume = Float(volume) } }

    @ObservationIgnored weak var tools: ToolsManager?
    /// Runs before a song starts, so two songs never play together.
    @ObservationIgnored var onStart: (() -> Void)?
    @ObservationIgnored private var audio: AVPlayer?
    @ObservationIgnored private var clock: Task<Void, Never>?
    @ObservationIgnored private var generation = 0
    /// Addresses work for some hours, so a song played twice starts at once.
    @ObservationIgnored private var known: [String: SongStream] = [:]

    func state(of song: FoundSong) -> State? { self.song?.id == song.id ? state : nil }

    /// Plays the song, or pauses and continues when it is the one that is open.
    func toggle(_ song: FoundSong) {
        guard self.song?.id == song.id else { play(song); return }
        toggle()
    }

    func toggle() {
        switch state {
        case .loading: close()
        case .playing: audio?.pause(); state = .paused
        case .paused: if audio != nil { onStart?(); audio?.play(); state = .playing; watch() }
        case .failed: if let song { play(song) }
        }
    }

    func seek(_ seconds: Double) {
        time = min(max(0, seconds), duration)
        audio?.seek(to: CMTime(seconds: time, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    func close() {
        stop()
        song = nil
        state = .paused
    }

    /// Snapshots show the bar without playing anything.
    func setForTesting(_ song: FoundSong, _ state: State, time: Double = 0) {
        stop()
        self.song = song
        self.state = state
        self.time = time
        duration = Double(song.seconds ?? 0)
    }

    private func stop() {
        generation += 1
        clock?.cancel()
        audio?.pause()
        audio = nil
        time = 0
        duration = 0
    }

    private func play(_ song: FoundSong, retries: Bool = true) {
        stop()
        onStart?()
        self.song = song
        state = .loading
        duration = Double(song.seconds ?? 0)
        let mine = generation
        Task {
            guard let stream = await stream(for: song, generation: mine), mine == generation else { return }
            let item = AVPlayerItem(url: stream.url)
            if let seconds = stream.seconds {
                duration = seconds
                item.forwardPlaybackEndTime = CMTime(seconds: seconds, preferredTimescale: 600)
            }
            let player = AVPlayer(playerItem: item)
            player.volume = Float(volume)
            audio = player
            player.play()
            watch(retries: retries)
        }
    }

    private func stream(for song: FoundSong, generation mine: Int) async -> SongStream? {
        if let saved = known[song.id] { return saved }
        guard let tools, tools.isInstalled else { state = .failed("Segue is still getting ready. Try again in a moment."); return nil }
        let result = await ProcessRunner.run(tools.ytDlp, arguments: SongStream.arguments() + [song.link.absoluteString], toolsPath: tools.directory.path, timeout: 40)
        guard mine == generation else { return nil }
        guard result.status == 0, let stream = SongStream(output: String(decoding: result.stdout, as: UTF8.self)) else {
            let message = FailureMessage.from(result.stderr)
            state = .failed(message == FailureMessage.generic ? "Unable to play this song. Check your internet connection and try again." : message)
            return nil
        }
        known[song.id] = stream
        return stream
    }

    /// Follows the player: when sound starts, where it is, and how it ends.
    private func watch(retries: Bool = false) {
        clock?.cancel()
        clock = Task { [weak self] in
            while !Task.isCancelled, let self, let audio, let item = audio.currentItem {
                if item.status == .failed {
                    guard let song else { return }
                    // An address can be too old, or refused. Ask for a new one, once.
                    known[song.id] = nil
                    if retries { play(song, retries: false) } else { state = .failed("Unable to play this song. Check your internet connection and try again.") }
                    return
                }
                let now = audio.currentTime().seconds
                if now.isFinite, now > 0 { time = now }
                // YouTube rounds its length up, and the end would never come.
                if item.duration.isNumeric, item.duration.seconds > 0, duration == 0 || item.duration.seconds < duration { duration = item.duration.seconds }
                if state == .loading, audio.timeControlStatus == .playing { state = .playing }
                if state == .paused { return }
                if duration > 0, time >= duration - 0.15 {
                    audio.pause()
                    state = .paused
                    seek(0)
                    return
                }
                try? await Task.sleep(for: .milliseconds(200))
            }
        }
    }
}

/// The bar at the bottom while a song plays before it is downloaded.
struct PreviewBar: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let song = model.songPreview.song { Bar(song: song, preview: model.songPreview) }
    }

    private struct Bar: View {
        @Environment(AppModel.self) private var model
        @Query(sort: \Download.createdAt, order: .reverse) private var downloads: [Download]
        let song: FoundSong
        let preview: SongPreview
        @State private var dragged: Double?

        var body: some View {
            // A small window leaves out the volume, and then the seek bar.
            ViewThatFits(in: .horizontal) {
                controls(hasVolume: true, hasSeek: true)
                controls(hasVolume: false, hasSeek: true)
                controls(hasVolume: false, hasSeek: false)
            }
            .buttonStyle(.plain)
            .padding(.horizontal, Space.lg).padding(.vertical, Space.md)
            .glassEffect(.regular, in: .rect(cornerRadius: Space.xxl))
            .padding(.horizontal, Space.lg).padding(.bottom, Space.lg).padding(.top, Space.sm)
            .frame(maxWidth: 1040)
        }

        private func controls(hasVolume: Bool, hasSeek: Bool) -> some View {
            HStack(spacing: Space.md) {
                SongArt(song: song, size: 40)
                VStack(alignment: .leading, spacing: 0) {
                    Text(song.title).font(.headline).help(song.title)
                    Text(song.artist.isEmpty ? "Not downloaded" : song.artist).font(.callout).foregroundStyle(.secondary)
                }.lineLimit(1).frame(minWidth: 88, idealWidth: 88, maxWidth: hasVolume ? 200 : 88, alignment: .leading)
                Button { preview.toggle() } label: {
                    PlayMark(state: preview.state)
                        .font(.title3).foregroundStyle(Palette.onAccent)
                        .frame(width: 36, height: 36).background(Palette.accent, in: .circle).contentShape(.circle)
                }.help("Play or pause (Space)")
                if hasSeek { middle.frame(maxWidth: .infinity) } else { Spacer(minLength: 0) }
                if hasVolume { volume }
                SongAction(song: song, download: downloads.latest(of: [song], since: model.launchedAt)[song.link.absoluteString])
                    .buttonStyle(.bordered).fixedSize()
                Button("Close player", systemImage: "xmark") { preview.close() }.labelStyle(.iconOnly).help("Stop and close the player (⌥⌘.)")
            }
        }

        @ViewBuilder private var middle: some View {
            if case .failed(let message) = preview.state {
                Label(message, systemImage: "exclamationmark.triangle").font(.callout).foregroundStyle(.secondary).lineLimit(2).help(message)
                    .frame(minWidth: 120, idealWidth: 160, maxWidth: .infinity, alignment: .leading)
            } else {
                HStack(spacing: Space.sm) {
                    Text(StatusText.duration(Int(dragged ?? preview.time))).fixedSize()
                    Slider(value: Binding(get: { min(dragged ?? preview.time, max(preview.duration, 1)) }, set: { dragged = $0 }), in: 0...max(preview.duration, 1)) { editing in
                        if !editing, let dragged { preview.seek(dragged); self.dragged = nil }
                    }
                    .controlSize(.small).disabled(preview.state == .loading || preview.duration == 0).accessibilityLabel("Seek")
                    .frame(minWidth: 64, idealWidth: 64)
                    Text(StatusText.duration(Int(preview.duration))).fixedSize()
                }.font(.callout).monospacedDigit().foregroundStyle(.secondary)
            }
        }

        private var volume: some View {
            @Bindable var preview = preview
            return HStack(spacing: Space.sm) {
                Image(systemName: "speaker.wave.2").foregroundStyle(.secondary).accessibilityHidden(true)
                Slider(value: $preview.volume).controlSize(.small).frame(width: 64).accessibilityLabel("Volume")
            }.fixedSize()
        }
    }
}

/// Play, pause, or a spinner while the song is on its way.
struct PlayMark: View {
    let state: SongPreview.State?

    var body: some View {
        if state == .loading {
            ProgressView().controlSize(.small).accessibilityLabel("Loading. Click to stop")
        } else {
            Label(state == .playing ? "Pause" : "Play", systemImage: state == .playing ? "pause.fill" : "play.fill").labelStyle(.iconOnly)
        }
    }
}

/// A found song's cover, or a drawing made from its title.
struct SongArt: View {
    let song: FoundSong
    let size: CGFloat

    var body: some View {
        AsyncImage(url: song.cover) { image in
            image.resizable().aspectRatio(contentMode: .fill)
        } placeholder: {
            DrawnCover(title: song.title, size: size)
        }
        .frame(width: size, height: size)
        .clipShape(.rect(cornerRadius: size > 64 ? Space.md : Space.sm))
        .accessibilityHidden(true)
    }
}

/// A cover that plays its song when clicked.
struct PlayableCover: View {
    @Environment(AppModel.self) private var model
    let song: FoundSong
    let size: CGFloat
    @State private var hovering = false

    var body: some View {
        let state = model.songPreview.state(of: song), small = size <= 64
        Button { model.songPreview.toggle(song) } label: {
            SongArt(song: song, size: size)
                .overlay(alignment: small ? .center : .bottomLeading) {
                    PlayMark(state: state)
                        .font(small ? .callout : .body).foregroundStyle(.primary)
                        .frame(width: small ? 28 : 32, height: small ? 28 : 32)
                        .background(hovering || state != nil ? AnyShapeStyle(.thickMaterial) : AnyShapeStyle(.regularMaterial), in: .circle)
                        .padding(small ? 0 : Space.sm)
                }
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(state == .playing ? "Pause" : "Play this song before you download it")
        .accessibilityLabel("\(state == .playing ? "Pause" : "Play") \(song.title)")
    }
}
