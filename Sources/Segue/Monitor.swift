import AVFoundation
import SwiftUI
import SegueKit

/// Bounded memory even for full recorded sets. Read one buffer at a time.
nonisolated struct Envelope: Sendable {
    var peaks = [Float](repeating: 0, count: 720)
    var peak: Float = 0
    var rms: Double = 0
    var hotSpots: [Double] = []
    static func read(_ url: URL) throws -> Envelope {
        let file = try AVAudioFile(forReading: url)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 8192),
              file.length > 0 else { throw CocoaError(.fileReadCorruptFile) }
        var result = Envelope()
        var sum = 0.0, count = 0
        let length = file.length
        while file.framePosition < length {
            try Task.checkCancellation()
            let start = file.framePosition
            try file.read(into: buffer)
            guard buffer.frameLength > 0, let data = buffer.floatChannelData else { break }
            for c in 0..<Int(file.processingFormat.channelCount) {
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
        return result
    }
}

@Observable final class Monitor {
    private var audio: AVAudioPlayer?
    private var clock: Task<Void, Never>?
    private var analysis: Task<Envelope?, Never>?
    private var cache: [String: Envelope] = [:]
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
        next.enableRate = true
        next.volume = Float(volume)
        audio = next; track = t; duration = next.duration
        seek(seconds)
        if autoPlay { toggle() }
        let stamp = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        let key = url.path + String(stamp?.timeIntervalSince1970 ?? 0)
        if let saved = cache[key] { wave = saved; return }
        let work = Task.detached(priority: .userInitiated) { try? Envelope.read(url) }
        analysis = work
        Task { [weak self] in
            guard let value = await work.value, let self, !work.isCancelled else { return }
            if cache.count >= 30, let old = cache.keys.first { cache.removeValue(forKey: old) }
            cache[key] = value
            wave = value
        }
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
        clock?.cancel(); analysis?.cancel()
        audio?.stop(); audio = nil; playing = false; time = 0; loop = 0; wave = nil
        track = nil; rate = 1; duration = 0
    }
}

struct MonitorBar: View {
    @Environment(AppModel.self) private var model
    let player: Monitor
    var body: some View {
        @Bindable var p = player
        if let track = p.track {
            VStack(spacing: Space.sm) {
                HStack(spacing: Space.md) {
                    Cover(title: track.title)
                    VStack(alignment: .leading, spacing: Space.xs) {
                        Text(track.title).font(.headline).lineLimit(1)
                        Text(track.artist).foregroundStyle(.secondary).lineLimit(1)
                    }.frame(maxWidth: 172, alignment: .leading)
                    Button("Back 10 seconds", systemImage: "gobackward.10") { p.seek(p.time - 10) }
                    // The circle is part of the button's label, so a click anywhere inside it works.
                    Button { p.toggle() } label: {
                        Label(p.playing ? "Pause" : "Play", systemImage: p.playing ? "pause.fill" : "play.fill")
                            .font(.title3).foregroundStyle(Palette.onAccent)
                            .frame(width: 36, height: 36).background(Palette.accent, in: .circle)
                            .contentShape(.circle)
                    }
                    Button("Forward 10 seconds", systemImage: "goforward.10") { p.seek(p.time + 10) }
                    Spacer(minLength: 0)
                    if let bpm = track.bpmValue {
                        Text(String(format: "%.1f BPM", bpm * p.rate)).font(.callout.monospacedDigit())
                    }
                    Menu(p.loop == 0 ? "Loop" : "\(p.loop) beats") {
                        Button("Release") { p.repeatBeats(0) }
                        ForEach([4,8,16,32], id: \.self) { beats in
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
                    Menu {
                        ForEach([0.75,0.9,0.95,1,1.05,1.1,1.25], id: \.self) { v in
                            Button(String(format: "%.2f×", v)) { p.rate = v }
                        }
                    } label: { Text(String(format: "%.2f×", p.rate)) }.fixedSize()
                    Image(systemName: "speaker.wave.2").foregroundStyle(.secondary)
                    Slider(value: $p.volume).frame(width: 64).accessibilityLabel("Volume")
                    Button("Close player", systemImage: "xmark") { p.close() }
                }.buttonStyle(.plain).labelStyle(.iconOnly)
                HStack {
                    Text(StatusText.duration(Int(p.time)))
                    WaveStrip(player: player)
                    Text(StatusText.duration(Int(p.duration)))
                }.monospacedDigit().foregroundStyle(.secondary)
            }
            .padding(.horizontal, Space.xl).padding(.vertical, Space.md)
            .background(StudioStyle.panel)
            .overlay(alignment: .top) { Divider() }
        }
    }
}

struct WaveStrip: View {
    let player: Monitor
    var height: CGFloat = 32
    var body: some View {
        GeometryReader { proxy in
            Canvas { ctx, size in
                let w = size.width, h = size.height
                let progress = player.time / max(0.01, player.duration)
                let wave = player.wave
                for x in stride(from: CGFloat(0), to: w, by: 3) {
                    let sample = wave?.peaks[min(719, Int(720 * x / w))] ?? 0
                    let height = max(2, h * min(1, CGFloat(sample / max(wave?.peak ?? 1, 0.001))))
                    let rect = CGRect(x: x, y: (h-height)/2, width: 2, height: height)
                    ctx.fill(Path(rect), with: .color(x <= w * progress ? Palette.accentText : Color.secondary.opacity(0.45)))
                }
                for cue in player.track?.markers ?? [] {
                    ctx.fill(Path(CGRect(x: w * cue / player.duration, y: 0, width: 2, height: h)), with: .color(.orange))
                }
            }
            .contentShape(.rect)
            .gesture(DragGesture(minimumDistance: 0).onChanged { player.seek($0.location.x / max(1,proxy.size.width) * player.duration) })
        }
        .frame(height: height)
        .accessibilityLabel("Seek")
        .accessibilityAdjustableAction { player.seek(player.time + ($0 == .increment ? 5 : -5)) }
    }
}
