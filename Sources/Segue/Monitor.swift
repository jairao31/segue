import AVFoundation
import SwiftUI
import SegueKit

/// Bounded memory even for full recorded sets. Read one buffer at a time.
nonisolated struct Envelope: Sendable {
    var peaks = [Float](repeating: 0, count: 720)
    var peak: Float = 0
    var rms: Double = 0
    var hotSpots: [Double] = []
    var structure: TrackStructure?
    /// Longer than this is a recorded set, which has many tempos.
    static let longestTrack = 15.0 * 60

    static func read(_ url: URL, bpm: Double? = nil) throws -> Envelope {
        let file = try AVAudioFile(forReading: url)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 8192),
              file.length > 0 else { throw CocoaError(.fileReadCorruptFile) }
        var result = Envelope()
        var sum = 0.0, count = 0
        let length = file.length
        let rate = file.processingFormat.sampleRate
        let channels = Int(file.processingFormat.channelCount)
        // Beats need no more than about 22 kHz, so high rates are averaged down.
        let step = max(1, Int((rate / 22_050).rounded()))
        let wantsBeats = bpm != nil && Double(length) / rate <= longestTrack
        var mono: [Float] = []
        if wantsBeats { mono.reserveCapacity(Int(length) / step + 1) }
        while file.framePosition < length {
            try Task.checkCancellation()
            let start = file.framePosition
            try file.read(into: buffer)
            guard buffer.frameLength > 0, let data = buffer.floatChannelData else { break }
            if wantsBeats {
                for i in stride(from: 0, to: Int(buffer.frameLength) - step + 1, by: step) {
                    var sum: Float = 0
                    for k in 0..<step { for c in 0..<channels { sum += data[c][i + k] } }
                    mono.append(sum / Float(step * channels))
                }
            }
            for c in 0..<channels {
                for i in 0..<Int(buffer.frameLength) {
                    let x = abs(data[c][i])
                    let bucket = min(719, Int((start + Int64(i)) * 720 / length))
                    if x >= 1 && result.hotSpots.count < 20 {
                        let seconds = Double(start + Int64(i)) / file.processingFormat.sampleRate
                        if seconds > (result.hotSpots.last ?? -6) + 5 { result.hotSpots.append(seconds) }
                    }
                    result.peaks[bucket] = max(result.peaks[bucket], x)
                    sum += Double(x * x)
                    count += 1
                }
            }
        }
        result.peak = result.peaks.max() ?? 0
        result.rms = sqrt(sum / Double(max(1,count)))
        if wantsBeats, let bpm { result.structure = TrackStructure.find(mono, rate: rate / Double(step), bpm: bpm) }
        return result
    }
}

/// Waveforms with their phrases, read once and shared by the player and the Practice decks.
@Observable final class Waves {
    private var cache: [String: Envelope] = [:]
    private var order: [String] = []
    private var running: [String: Task<Envelope?, Never>] = [:]

    private func key(_ t: Track) -> String {
        let stamp = try? t.fileURL.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        return "\(t.path)|\(stamp?.timeIntervalSince1970 ?? 0)|\(t.bpm)"
    }

    func envelope(for t: Track) async -> Envelope? {
        let key = key(t), url = t.fileURL, bpm = t.bpmValue
        if let saved = cache[key] { return saved }
        let task = running[key] ?? Task.detached(priority: .userInitiated) { try? Envelope.read(url, bpm: bpm) }
        running[key] = task
        let value = await task.value
        running[key] = nil
        if let value, cache[key] == nil {
            cache[key] = value
            order.append(key)
            if order.count > 40 { cache[order.removeFirst()] = nil }
        }
        return value
    }
}

@Observable final class Monitor {
    private var audio: AVAudioPlayer?
    private var clock: Task<Void, Never>?
    var waves = Waves()
    /// Runs when a track is loaded, so two songs never play together.
    @ObservationIgnored var onStart: (() -> Void)?
    private(set) var track: Track?
    var id: UUID? { track?.uuid }
    private(set) var time = 0.0
    private(set) var duration = 0.0
    private(set) var playing = false
    private(set) var wave: Envelope?
    private(set) var loop = 0
    private var start = 0.0
    var rate = 1.0 { didSet { audio?.rate = Float(rate) } }
    var volume = 0.7 { didSet { audio?.volume = Float(volume) } }

    func load(_ t: Track, at seconds: Double, autoPlay: Bool = true) throws {
        let url = t.fileURL
        let next = try AVAudioPlayer(contentsOf: url)
        guard next.duration > 0, next.prepareToPlay() else { throw CocoaError(.fileReadCorruptFile) }
        close()
        onStart?()
        next.enableRate = true
        next.volume = Float(volume)
        audio = next; track = t; duration = next.duration
        seek(seconds)
        if autoPlay { toggle() }
        let id = t.uuid
        Task { [weak self] in
            guard let value = await self?.waves.envelope(for: t), let self, self.id == id else { return }
            wave = value
        }
    }

    /// Jumps to the phrase before or after the current moment. Without phrases, 10 seconds.
    func skipPhrase(_ direction: Int) {
        guard let phrases = wave?.structure?.phrases, !phrases.isEmpty else { seek(time + Double(direction) * 10); return }
        if direction > 0 { seek(phrases.first { $0 > time + 0.2 } ?? duration) }
        else { seek(phrases.last { $0 < time - 1 } ?? 0) }
    }

    func toggle() {
        guard let audio else { return }
        if playing { audio.pause(); playing = false; clock?.cancel(); return }
        if time >= duration { seek(0) }
        playing = audio.play()
        clock?.cancel()
        clock = Task { [weak self] in
            while !Task.isCancelled && self?.playing == true {
                self?.tick()
                try? await Task.sleep(for: .milliseconds(30))
            }
        }
    }

    private func tick() {
        guard let audio else { return }
        if loop > 0, let length = Transition.seconds(beats: loop, bpm: track?.bpmValue),
           audio.currentTime >= start + length || !audio.isPlaying {
            audio.currentTime = start
            if !audio.isPlaying { playing = audio.play() }
        } else if !audio.isPlaying { playing = false; time = duration; return }
        time = audio.currentTime
    }

    func seek(_ value: Double) {
        loop = 0
        time = min(duration, max(0, value))
        audio?.currentTime = time
    }

    func repeatBeats(_ beats: Int) {
        guard let length = Transition.seconds(beats: beats, bpm: track?.bpmValue), length <= duration else { loop = 0; return }
        start = min(time, duration - length)
        seek(start)
        loop = beats
        if !playing { toggle() }
    }

    func close() {
        clock?.cancel()
        audio?.stop(); audio = nil; playing = false; time = 0; loop = 0; wave = nil
        track = nil; rate = 1; duration = 0
    }
}

/// The player floats over every page while a track is loaded.
struct MonitorBar: View {
    @Environment(AppModel.self) private var model
    let player: Monitor

    var body: some View {
        if let track = player.track {
            VStack(spacing: Space.sm) {
                // Volume and speed leave first when the window is narrow.
                ViewThatFits(in: .horizontal) {
                    controls(track, full: true)
                    controls(track, full: false)
                }
                HStack(spacing: Space.md) {
                    Text(StatusText.duration(Int(player.time)))
                    WaveStrip(player: player)
                    Text(StatusText.duration(Int(player.duration)))
                }.font(.callout).monospacedDigit().foregroundStyle(.secondary)
            }
            .padding(.horizontal, Space.lg).padding(.vertical, Space.md)
            .glassEffect(.regular, in: .rect(cornerRadius: Space.xxl))
            .padding(.horizontal, Space.lg).padding(.bottom, Space.lg).padding(.top, Space.sm)
            .frame(maxWidth: 1040)
        }
    }

    private func controls(_ track: Track, full: Bool) -> some View {
        @Bindable var p = player
        return HStack(spacing: Space.md) {
            Cover(track: track)
            VStack(alignment: .leading, spacing: 0) {
                Text(track.title).font(.headline).help(track.title)
                Text(track.artist).font(.callout).foregroundStyle(.secondary)
            }.lineLimit(1).frame(minWidth: 88, maxWidth: 200, alignment: .leading)
            Spacer(minLength: 0)
            Button("Previous phrase", systemImage: "backward.end.fill") { p.skipPhrase(-1) }.help("Go back one phrase (⌥⌘←)")
            // The circle is part of the button's label, so a click anywhere inside it works.
            Button { p.toggle() } label: {
                Label(p.playing ? "Pause" : "Play", systemImage: p.playing ? "pause.fill" : "play.fill")
                    .font(.title3).foregroundStyle(Palette.onAccent)
                    .frame(width: 36, height: 36).background(Palette.accent, in: .circle)
                    .contentShape(.circle)
            }.help("Play or pause (Space)")
            Button("Next phrase", systemImage: "forward.end.fill") { p.skipPhrase(1) }.help("Go to the next phrase (⌥⌘→)")
            Spacer(minLength: 0)
            if full, let bpm = track.bpmValue {
                Text(String(format: "%.1f BPM", bpm * p.rate)).font(.callout.monospacedDigit()).fixedSize()
            }
            Menu(p.loop == 0 ? "Loop" : "\(p.loop) beats") {
                Button("Release") { p.repeatBeats(0) }
                ForEach([4, 8, 16, 32], id: \.self) { beats in
                    Button("\(beats) beats") { p.repeatBeats(beats) }
                }
            }.disabled(track.bpmValue == nil).fixedSize().foregroundStyle(p.loop == 0 ? Color.primary : Palette.accentText)
            Menu {
                if let wave = p.wave {
                    Text(String(format: "Peak %.1f dBFS · RMS %.1f dBFS", 20 * log10(max(0.00001, Double(wave.peak))), 20 * log10(max(0.00001, wave.rms))))
                    if wave.peak >= 1 { Text("Full-scale peaks · Check for clipping") }
                    Divider()
                }
                Button("Mark here") { track.markers.append(p.time); track.markers.sort(); model.saveChanges() }
                ForEach(track.markers.indices, id: \.self) { i in
                    Button("Cue \(i + 1) · \(StatusText.duration(Int(track.markers[i])))") { p.seek(track.markers[i]) }
                }
                Button("Clear markers", role: .destructive) { track.markers = []; model.saveChanges() }
            } label: { Image(systemName: "flag.fill") }.fixedSize().help("Cue markers")
            if full {
                Menu {
                    ForEach([0.75, 0.9, 0.95, 1, 1.05, 1.1, 1.25], id: \.self) { v in
                        Button(String(format: "%.2f×", v)) { p.rate = v }
                    }
                } label: { Text(String(format: "%.2f×", p.rate)) }.fixedSize().help("Playing speed")
                Image(systemName: "speaker.wave.2").foregroundStyle(.secondary).accessibilityHidden(true)
                Slider(value: $p.volume).controlSize(.small).frame(width: 64).accessibilityLabel("Volume")
            }
            Button("Close player", systemImage: "xmark") { p.close() }.help("Close the player")
        }.buttonStyle(.plain).labelStyle(.iconOnly)
    }
}

/// Draws a waveform with its phrases: a thin line at each, a brighter one with a cap where the music changes.
enum WaveDrawing {
    static func draw(_ ctx: GraphicsContext, size: CGSize, wave: Envelope?, duration: Double, played: Double?, cues: [Double] = [], mix: ClosedRange<Double>? = nil) {
        let w = size.width, h = size.height, length = max(0.01, duration)
        if let mix {
            let zone = CGRect(x: w * mix.lowerBound / length, y: 0, width: w * (mix.upperBound - mix.lowerBound) / length, height: h)
            ctx.fill(Path(roundedRect: zone, cornerRadius: 4), with: .color(Palette.accent.opacity(0.22)))
        }
        for x in stride(from: CGFloat(0), to: w, by: 3) {
            let sample = wave?.peaks[min(719, Int(720 * x / w))] ?? 0
            let height = max(2, (h - 8) * min(1, CGFloat(sample / max(wave?.peak ?? 1, 0.001))))
            let on = played.map { x <= w * $0 / length } ?? false
            ctx.fill(Path(roundedRect: CGRect(x: x, y: (h - height) / 2, width: 2, height: height), cornerRadius: 1),
                     with: .color(on ? Palette.accentText : Color.secondary.opacity(0.45)))
        }
        if let structure = wave?.structure {
            let changes = Set(structure.changes)
            for phrase in structure.phrases {
                let x = w * phrase / length, strong = changes.contains(phrase)
                ctx.fill(Path(CGRect(x: x, y: 0, width: 1, height: h)), with: .color(Color.primary.opacity(strong ? 0.55 : 0.14)))
                if strong {
                    var cap = Path()
                    cap.move(to: CGPoint(x: x - 3, y: 0)); cap.addLine(to: CGPoint(x: x + 4, y: 0)); cap.addLine(to: CGPoint(x: x + 0.5, y: 5))
                    ctx.fill(cap, with: .color(Palette.accentText))
                }
            }
        }
        for cue in cues { ctx.fill(Path(CGRect(x: w * cue / length, y: 0, width: 2, height: h)), with: .color(.orange)) }
    }
}

struct WaveStrip: View {
    let player: Monitor
    var height: CGFloat = 36
    var body: some View {
        GeometryReader { proxy in
            Canvas { ctx, size in
                WaveDrawing.draw(ctx, size: size, wave: player.wave, duration: player.duration, played: player.time, cues: player.track?.markers ?? [])
            }
            .contentShape(.rect)
            .gesture(DragGesture(minimumDistance: 0).onChanged { player.seek($0.location.x / max(1, proxy.size.width) * player.duration) })
        }
        .frame(height: height)
        .help("Lines mark every 8 bars. A small arrow marks a clear change, like a drop or a break")
        .accessibilityLabel("Seek")
        .accessibilityAdjustableAction { player.seek(player.time + ($0 == .increment ? 5 : -5)) }
    }
}

/// A deck's waveform on the Practice page. A click plays from there.
struct DeckWave: View {
    @Environment(AppModel.self) private var model
    let track: Track
    let wave: Envelope?
    let mix: ClosedRange<Double>?

    var body: some View {
        let playing = model.player.id == track.uuid
        GeometryReader { proxy in
            Canvas { ctx, size in
                WaveDrawing.draw(ctx, size: size, wave: wave, duration: Double(track.durationSeconds), played: playing ? model.player.time : nil, cues: track.markers, mix: mix)
            }
            .contentShape(.rect)
            .onTapGesture { point in
                let time = point.x / max(1, proxy.size.width) * Double(track.durationSeconds)
                if playing { model.player.seek(time) } else { model.preview(track, at: time) }
            }
        }
        .frame(height: 56)
        .opacity(wave == nil ? 0.4 : 1)
        .help("Click to play from there. The shaded part is where the two tracks overlap")
        .accessibilityLabel("Waveform of \(track.title)")
    }
}
