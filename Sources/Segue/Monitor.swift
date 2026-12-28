import AVFoundation
import SwiftUI
import SegueKit

/// Bounded memory even for full recorded sets. Read one buffer at a time.
nonisolated struct Envelope: Sendable {
    /// How loud each small part of the song is, for the drawing. The loudest moment of a part does not work for this:
    /// a mastered song reaches full scale all the time, so every bar would have the same height.
    var loudness = [Float](repeating: 0, count: parts)
    var loudest: Float = 0
    /// The loudest stretch of about a second, which is lower than one loud beat. A whole song is drawn against this one.
    var fullest: Float = 0
    static let parts = 2880
    /// The lows, mids and highs, fifty times a second whatever the length, so a beat stays a beat in a long song too.
    var moments: [SIMD3<Float>] = []
    static let perSecond = 50.0
    /// The strongest band of the loudest second, for a whole song, and of a strong beat, for a moving wave.
    var fullestBand: Float = 0
    var strong: Float = 0
    /// What comes in new at each moment, mostly kicks, from 0 to 1.
    var hits: [Float] = []
    /// From the beat lines to where the kicks really are, in seconds.
    var beatShift = 0.0
    var peak: Float = 0
    var rms: Double = 0
    var structure: TrackStructure?
    /// Longer than this is a recorded set, which has many tempos.
    static let longestTrack = 15.0 * 60

    func average(_ range: Range<Int>) -> SIMD3<Float> { moments[range].reduce(.zero, +) / Float(max(1, range.count)) }

    static func read(_ url: URL, bpm: Double? = nil) throws -> Envelope {
        let file = try AVAudioFile(forReading: url)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 8192),
              file.length > 0 else { throw CocoaError(.fileReadCorruptFile) }
        var result = Envelope()
        var sum = 0.0, count = 0
        var power = [Double](repeating: 0, count: parts), counts = [Int](repeating: 0, count: parts)
        let length = file.length
        let rate = file.processingFormat.sampleRate
        let channels = Int(file.processingFormat.channelCount)
        // Beats need no more than about 22 kHz, so high rates are averaged down.
        let step = max(1, Int((rate / 22_050).rounded()))
        let wantsBeats = bpm != nil && Double(length) / rate <= longestTrack
        var mono: [Float] = [], piece: [Float] = []
        var splitter = BandSplitter(rate: rate / Double(step))
        var bandPower = [SIMD3<Double>](repeating: .zero, count: Int(Double(length) / rate * perSecond) + 1), bandCounts = bandPower.map { _ in 0 }
        if wantsBeats { mono.reserveCapacity(Int(length) / step + 1) }
        while file.framePosition < length {
            try Task.checkCancellation()
            let start = file.framePosition
            try file.read(into: buffer)
            guard buffer.frameLength > 0, let data = buffer.floatChannelData else { break }
            piece.removeAll(keepingCapacity: true)
            for i in stride(from: 0, to: Int(buffer.frameLength) - step + 1, by: step) {
                var sum: Float = 0
                for k in 0..<step { for c in 0..<channels { sum += data[c][i + k] } }
                piece.append(sum / Float(step * channels))
            }
            if wantsBeats { mono += piece }
            splitter.add(piece, to: &bandPower) { index in
                let moment = min(bandCounts.count - 1, Int(Double(start + Int64(index * step)) / rate * perSecond))
                bandCounts[moment] += 1
                return moment
            }
            for c in 0..<channels {
                for i in 0..<Int(buffer.frameLength) {
                    let x = abs(data[c][i])
                    let part = min(parts - 1, Int((start + Int64(i)) * Int64(parts) / length))
                    result.peak = max(result.peak, x)
                    power[part] += Double(x * x)
                    counts[part] += 1
                    sum += Double(x * x)
                    count += 1
                }
            }
        }
        for i in 0..<parts where counts[i] > 0 { result.loudness[i] = Float(sqrt(power[i] / Double(counts[i]))) }
        result.loudest = result.loudness.max() ?? 0
        let stretch = 12
        result.fullest = stride(from: 0, to: parts, by: stretch).map { result.loudness[$0..<$0 + stretch].reduce(0, +) / Float(stretch) }.max() ?? 0
        result.moments = zip(bandPower, bandCounts).map { SIMD3<Float>(($0 / Double(max(1, $1))).squareRoot()) }
        let second = Int(perSecond), most = result.moments.map { $0.max() }.sorted()
        result.strong = most[Int(Double(most.count - 1) * 0.98)]
        result.fullestBand = stride(from: 0, to: result.moments.count, by: second).map { result.average($0..<min(result.moments.count, $0 + second)).max() }.max() ?? 0
        result.rms = sqrt(sum / Double(max(1,count)))
        if wantsBeats, let bpm { result.structure = TrackStructure.find(mono, rate: rate / Double(step), bpm: bpm) }
        result.findHits()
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
    /// Runs when a song has played to its end.
    @ObservationIgnored var onEnd: (() -> Void)?
    private(set) var track: Track?
    var id: UUID? { track?.uuid }
    private(set) var time = 0.0
    private(set) var duration = 0.0
    /// The exact moment you hear, for a drawing with its own clock. Reading it does not draw a view again.
    var now: Double { playing ? audio?.currentTime ?? time : time }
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
        } else if !audio.isPlaying {
            // Sound can also stop halfway, when the speakers are unplugged. That is not the end of the song.
            let isEnd = time > duration - 2
            playing = false; time = duration
            if isEnd { onEnd?() }
            return
        }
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

/// The player floats over every page. It shows the song that plays. On the Practice page it shows the pair: Deck A, the blend, Deck B.
struct MonitorBar: View {
    nonisolated enum Room { case small, middle, wide }

    @Environment(AppModel.self) private var model
    @State private var room = Room.wide

    var body: some View {
        let decks = model.decks, isPair = model.playerShowsPair
        if isPair ? !decks.isHidden : model.player.track != nil, model.songPreview.song == nil {
            HStack(spacing: Space.lg) {
                if isPair, let a = decks.a { DeckEnd(song: a, side: .a, room: room) }
                else if let song = model.player.track { DeckEnd(song: DeckSong(song), side: nil, room: room) }
                VStack(spacing: Space.sm) {
                    controls(isPair)
                    if isPair {
                        Seam()
                        if room != .small { Verdict() }
                    } else {
                        HStack(spacing: Space.md) {
                            Clock(player: model.player)
                            WaveStrip(player: model.player, height: 40)
                        }
                    }
                }.frame(maxWidth: .infinity)
                if isPair, let b = decks.b { DeckEnd(song: b, side: .b, room: room) }
            }
            .padding(.horizontal, Space.lg).padding(.vertical, Space.md)
            .floatingGlass()
            .overlay(alignment: .topTrailing) {
                HStack(spacing: 0) {
                    if !isPair {
                        Button { model.fullPlayer.open() } label: {
                            Label("Full Player", systemImage: "arrow.up.left.and.arrow.down.right").frame(width: Space.xxl, height: Space.xxl).contentShape(.circle)
                        }.help("Fill the window with this song (⌃⌘P)")
                    }
                    Button { model.player.close(); decks.isHidden = true } label: {
                        Label("Close player", systemImage: "xmark").frame(width: Space.xxl, height: Space.xxl).contentShape(.circle)
                    }.help("Close the player")
                }
                .buttonStyle(.plain).labelStyle(.iconOnly).font(.caption.bold()).foregroundStyle(.secondary).padding(Space.xs)
            }
            .padding(.horizontal, Space.lg).padding(.bottom, Space.lg).padding(.top, Space.sm)
            // The least width is 0, so the player takes the space there is and never pushes the page wider.
            .frame(minWidth: 0, maxWidth: 1040)
            .onGeometryChange(for: Room.self) { $0.size.width < 632 ? .small : $0.size.width < 892 ? .middle : .wide } action: { room = $0 }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Player")
        }
    }

    private func controls(_ isPair: Bool) -> some View {
        @Bindable var p = model.player
        let track = p.track
        return HStack(spacing: Space.md) {
            HStack(spacing: Space.md) {
                LoopMenu(player: p) { Text(p.loop == 0 ? "Loop" : "\(p.loop) beats") }.foregroundStyle(p.loop == 0 ? Color.primary : Palette.accentText)
                CueMenu()
                if room == .wide {
                    Menu {
                        ForEach([0.75, 0.9, 0.95, 1, 1.05, 1.1, 1.25], id: \.self) { v in
                            Button(String(format: "%.2f×", v)) { p.rate = v }
                        }
                    } label: { Text(String(format: "%.2f×", p.rate)).monospacedDigit() }.fixedSize().help("Playing speed").disabled(track == nil)
                }
            }.frame(maxWidth: .infinity, alignment: .trailing)
            Button("Previous phrase", systemImage: "backward.end.fill") { p.skipPhrase(-1) }.help("Go back one phrase (⌥⌘←)").disabled(track == nil)
            // The circle is part of the button's label, so a click anywhere inside it works.
            Button { if track == nil { model.playDeck(.a) } else { p.toggle() } } label: {
                PlayDisc { Label(p.playing ? "Pause" : "Play", systemImage: p.playing ? "pause.fill" : "play.fill") }
            }.help("Play or pause (Space)")
            Button("Next phrase", systemImage: "forward.end.fill") { p.skipPhrase(1) }.help("Go to the next phrase (⌥⌘→)").disabled(track == nil)
            HStack(spacing: Space.md) {
                if isPair {
                    Button("Swap Decks", systemImage: "arrow.left.arrow.right") { model.swapDecks() }.help("Put each song on the other deck (⌃⌘X)")
                    if let a = model.decks.a.flatMap({ model.track($0.id) }), let b = model.decks.b.flatMap({ model.track($0.id) }) {
                        GoodMixButton(a: a, b: b)
                    }
                } else if model.songToShowInCrate != nil {
                    let button = Button("Show in Crate", systemImage: "music.note.list") { model.showPlayingInCrate() }
                        .help("See the songs that mix well with this one (⌃⌘L)")
                    if room == .small { button } else { button.labelStyle(.titleAndIcon).buttonStyle(QuietButton()).controlSize(.small).fixedSize() }
                }
                if room == .wide {
                    Image(systemName: "speaker.wave.2").foregroundStyle(.secondary).accessibilityHidden(true)
                    Fader(title: "Volume", value: $p.volume).frame(width: 56)
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
        }.buttonStyle(.plain).labelStyle(.iconOnly)
    }
}

/// Repeats a few beats from where the song is.
struct LoopMenu<Name: View>: View {
    let player: Monitor
    @ViewBuilder var name: Name

    var body: some View {
        Menu {
            Button("Release") { player.repeatBeats(0) }
            ForEach([4, 8, 16, 32], id: \.self) { beats in
                Button("\(beats) beats") { player.repeatBeats(beats) }
            }
        } label: { name }
            .fixedSize().disabled(player.track?.bpmValue == nil)
            .accessibilityLabel("Loop").accessibilityValue(player.loop == 0 ? "Off" : "\(player.loop) beats")
    }
}

/// Cue marks and levels of the song that plays.
private struct CueMenu: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let p = model.player
        Menu {
            if let track = p.track {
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
            }
        } label: { Image(systemName: "flag.fill") }.fixedSize().help("Cue markers").disabled(p.track == nil)
    }
}

/// One end of the player: a cover that plays, and the song's name. Without a side it is the one song that plays.
private struct DeckEnd: View {
    @Environment(AppModel.self) private var model
    let song: DeckSong
    let side: Blend.Side?
    let room: MonitorBar.Room
    @State private var hovering = false

    var body: some View {
        let isOn = model.player.id == song.id, isA = side != .b
        let cover: CGFloat = room == .wide ? 64 : 48
        HStack(spacing: Space.md) {
            if isA { art(cover, isOn) }
            if room != .small || side == nil {
                VStack(alignment: isA ? .leading : .trailing, spacing: Space.xs) {
                    VStack(alignment: isA ? .leading : .trailing, spacing: 0) {
                        Text(song.title).font(.headline).help(song.title)
                        Text(song.artist.isEmpty ? "Unknown artist" : song.artist).font(.callout).foregroundStyle(.secondary)
                    }
                    HStack(spacing: Space.sm) {
                        KeyBadge(key: song.key, unsure: song.isUnsure).fixedSize()
                        if room == .wide, let bpm = song.bpm {
                            Text("\((bpm * (isOn ? model.player.rate : 1)).formatted(.number.precision(.fractionLength(0...1)))) BPM")
                                .font(.callout).monospacedDigit().foregroundStyle(.secondary).fixedSize()
                        }
                    }
                }.lineLimit(1).frame(width: room == .wide ? 168 : 96, alignment: isA ? .leading : .trailing)
            }
            if !isA { art(cover, isOn) }
        }
    }

    private func art(_ size: CGFloat, _ isOn: Bool) -> some View {
        let playing = isOn && model.player.playing
        let name = side.map { " Deck \($0 == .a ? "A" : "B")" } ?? ""
        return Button { if let side { model.playDeck(side) } else { model.player.toggle() } } label: {
            Cover(path: song.path, title: song.title, size: size)
                .overlay {
                    if hovering {
                        Image(systemName: playing ? "pause.fill" : "play.fill").font(.title3).foregroundStyle(.white)
                            .frame(width: size, height: size).background(.black.opacity(0.45), in: .rect(cornerRadius: Space.sm))
                    }
                }
                .overlay { RoundedRectangle(cornerRadius: Space.sm).strokeBorder(CamelotColor.tint(song.key), lineWidth: 2).opacity(isOn ? 1 : 0) }
                .contentShape(.rect)
        }
        .buttonStyle(.plain).onHover { hovering = $0 }
        .help((playing ? "Pause" : "Play") + name)
        .accessibilityLabel("\(playing ? "Pause" : "Play")\(name), \(song.title)")
    }
}

/// What the two songs do together, in a few words.
private struct Verdict: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: Space.md) {
            Clock(player: model.player)
            Spacer(minLength: 0)
            if let a = model.decks.a, let b = model.decks.b {
                JoinNote(join: SetPlanner.join(from: a.item, to: b.item))
            }
            Spacer(minLength: 0)
            // As wide as the time, so the words stay in the middle.
            Clock(player: model.player).hidden()
        }.font(.callout).foregroundStyle(.secondary)
    }
}

/// How well two songs fit, in one line.
struct JoinNote: View {
    let join: SetJoin

    var body: some View {
        HStack(spacing: Space.sm) {
            Image(systemName: join.level == .smooth ? "checkmark.circle.fill" : "exclamationmark.circle")
                .foregroundStyle(join.level == .smooth ? Palette.accentText : .orange).accessibilityHidden(true)
            Text(join.note).foregroundStyle(.primary)
            if let gap = join.bpmDifference {
                Text(abs(gap) < 0.5 ? "Same BPM" : "\(gap.formatted(.number.precision(.fractionLength(0)).sign(strategy: .always()))) BPM").monospacedDigit()
            }
        }.lineLimit(1)
    }
}

/// Reads the time by itself, so the rest of the player is not drawn again 30 times a second.
private struct Clock: View {
    let player: Monitor
    var body: some View {
        SongTime(now: player.time, length: player.duration).opacity(player.track == nil ? 0 : 1)
    }
}

/// "1:26 / 6:12", at the left end of every player. Both times stand together, so on a wide screen the eye does not travel.
struct SongTime: View {
    let now: Double
    let length: Double

    var body: some View {
        HStack(spacing: Space.xs) {
            Text(StatusText.duration(Int(now))).foregroundStyle(.primary)
            Text("/ \(StatusText.duration(Int(length)))").foregroundStyle(.secondary)
        }
        .font(.callout).monospacedDigit().lineLimit(1).fixedSize()
        .accessibilityElement(children: .ignore).accessibilityLabel("Time")
        .accessibilityValue("\(StatusText.duration(Int(now))) of \(StatusText.duration(Int(length)))")
    }
}

/// The seam: Deck A stands on the line, Deck B hangs below it, and they overlap where one hands over to the other.
struct Seam: View {
    @Environment(AppModel.self) private var model
    var height: CGFloat = 48

    var body: some View {
        let decks = model.decks
        if let a = decks.a, let b = decks.b, let blend = decks.blend {
            GeometryReader { proxy in
                ZStack {
                    SeamDrawing(blend: blend, a: decks.waves[a.id], b: decks.waves[b.id], keyA: a.key, keyB: b.key)
                    SeamHead(player: model.player, blend: blend, side: decks.side(of: model.player.id))
                }
                .contentShape(.rect)
                .gesture(DragGesture(minimumDistance: 0).onEnded { move in
                    let place = move.location.x / max(1, proxy.size.width)
                    if let hit = blend.hit(position: place, upper: move.location.y < proxy.size.height / 2) { model.playDeck(hit.side, at: hit.time) }
                })
            }
            .frame(height: height)
            .help("Click a song to play it from there. Deck A is above the line, Deck B is below, and they overlap where B can come in")
            .accessibilityElement()
            .accessibilityLabel("Seek in \(model.player.track?.title ?? a.title)")
            .accessibilityValue(StatusText.duration(Int(model.player.time)))
            .accessibilityAdjustableAction { model.player.seek(model.player.time + ($0 == .increment ? 5 : -5)) }
        } else {
            WaveStrip(player: model.player, height: height)
        }
    }
}

private struct SeamHead: View {
    let player: Monitor
    let blend: Blend
    let side: Blend.Side?

    var body: some View {
        if let side {
            GeometryReader { proxy in
                let half = proxy.size.height / 2
                Capsule().fill(.primary).frame(width: 2, height: half)
                    .offset(x: proxy.size.width * blend.position(side, at: player.time) - 1, y: side == .a ? 0 : half) // grid: ok the playhead follows the time
            }.allowsHitTesting(false)
        }
    }
}

/// Drawn once for a pair, not while it plays.
struct SeamDrawing: View {
    let blend: Blend
    let a: Envelope?
    let b: Envelope?
    let keyA: CamelotKey?
    let keyB: CamelotKey?

    var body: some View {
        Canvas { ctx, size in
            let middle = size.height / 2
            let zone = CGRect(x: size.width * blend.position(.a, at: blend.start), y: 0, width: size.width * blend.length / blend.total, height: size.height) // grid: ok places come from the time
            ctx.fill(Path(roundedRect: zone, cornerRadius: Space.xs), with: .color(.primary.opacity(0.10)))
            for (side, wave, key) in [(Blend.Side.a, a, keyA), (.b, b, keyB)] {
                var full = Path(), faint = Path()
                for x in stride(from: CGFloat(0), to: size.width, by: 4) {
                    let place = Double(x / size.width)
                    guard let time = blend.time(side, at: place) else { continue }
                    let level = blend.level(side, at: place)
                    let height = max(2, WaveDrawing.sample(wave, at: time, over: blend.total * 4 / Double(size.width), of: side == .a ? blend.aLength : blend.bLength) * (middle - 2) * (0.35 + 0.65 * level))
                    let bar = CGRect(x: x, y: side == .a ? middle - 1 - height : middle + 1, width: 3, height: height) // grid: ok bars of a waveform
                    if level > 0.6 { full.addRoundedRect(in: bar, cornerSize: CGSize(width: 1, height: 1)) }
                    else { faint.addRoundedRect(in: bar, cornerSize: CGSize(width: 1, height: 1)) }
                }
                let color = CamelotColor.bar(key)
                ctx.fill(full, with: .color(color))
                ctx.fill(faint, with: .color(color.opacity(0.4)))
            }
        }.accessibilityHidden(true)
    }
}

/// Draws a waveform in the color of its key: in three shades for the lows, mids and highs, or on a deck as a rich body with a bright core.
enum WaveDrawing {
    /// Loudness from 0 to 1 at a moment, or on average over the seconds after it. Quiet parts look clearly lower than loud ones.
    static func sample(_ wave: Envelope?, at time: Double, over seconds: Double = 0, of length: Double) -> CGFloat {
        guard let wave, wave.loudest > 0 else { return 0 }
        let last = wave.loudness.count - 1, scale = Double(last) / max(0.01, length)
        let place = min(1, max(0, time / max(0.01, length))) * Double(last)
        let low = Int(place), high = min(last, Int(place + seconds * scale))
        let value: Float
        if high > low + 1 {
            value = wave.loudness[low..<high].reduce(0, +) / Float(high - low)
        } else {
            let part = Float(place - Double(low))
            value = wave.loudness[low] * (1 - part) + wave.loudness[min(last, low + 1)] * part
        }
        // Up close the beats give the shape. From afar the parts of the song do, so their difference is drawn a bit larger.
        return high - low > 4 ? min(1, pow(CGFloat(value / wave.fullest), 1.4)) : min(1, CGFloat(value / wave.loudest))
    }

    /// The same for the lows, mids and highs. How they compare stays as it is in the song.
    static func bands(_ wave: Envelope?, at time: Double, over seconds: Double) -> SIMD3<Double> {
        guard let wave, wave.fullestBand > 0 else { return .zero }
        let last = wave.moments.count - 1, first = min(last, max(0, Int(time * Envelope.perSecond)))
        let end = min(last, max(first, Int((time + seconds) * Envelope.perSecond) - 1))
        return (wave.average(first..<end + 1) / wave.fullestBand).steeper(1.4)
    }

    /// A waveform centered on `middle`. `value` gives the bands at a place, or nil where there is no song.
    static func bands(_ ctx: GraphicsContext, from: CGFloat, to: CGFloat, middle: CGFloat, reach: CGFloat, key: CamelotKey?, value: (CGFloat) -> SIMD3<Double>?) {
        var lows = Path(), mids = Path(), highs = Path()
        for x in stride(from: from, to: to, by: 3) {
            guard let value = value(x) else { continue }
            func add(_ level: Double, to path: inout Path, atLeast least: CGFloat = 0) {
                let height = max(least, level * reach)
                guard height >= 0.5 else { return }
                path.addRoundedRect(in: CGRect(x: x, y: middle - height, width: 2, height: height * 2), cornerSize: CGSize(width: 1, height: 1))
            }
            add(value.x, to: &lows, atLeast: 1)
            add(value.y, to: &mids)
            add(value.z, to: &highs)
        }
        for (path, color) in zip([lows, mids, highs], CamelotColor.wave(key)) { ctx.fill(path, with: .color(color)) }
    }

    /// The same on the Practice page, without the bands.
    static func deck(_ ctx: GraphicsContext, from: CGFloat, to: CGFloat, middle: CGFloat, reach: CGFloat, key: CamelotKey?, value: (CGFloat) -> CGFloat?) {
        var body = Path(), core = Path()
        for x in stride(from: from, to: to, by: 3) {
            guard let value = value(x) else { continue }
            let height = max(1, value * reach)
            body.addRoundedRect(in: CGRect(x: x, y: middle - height, width: 2, height: height * 2), cornerSize: CGSize(width: 1, height: 1))
            core.addRect(CGRect(x: x, y: middle - height * 0.42, width: 2, height: height * 0.84))
        }
        let color = CamelotColor.deck(key)
        ctx.fill(body, with: .color(color.body))
        ctx.fill(core, with: .color(color.core))
    }

    static func marks(_ ctx: GraphicsContext, size: CGSize, wave: Envelope?, duration: Double, cues: [Double], mix: ClosedRange<Double>?, key: CamelotKey?) {
        let w = size.width, h = size.height, length = max(0.01, duration)
        if let mix {
            let zone = CGRect(x: w * mix.lowerBound / length, y: 0, width: w * (mix.upperBound - mix.lowerBound) / length, height: h)
            ctx.fill(Path(roundedRect: zone, cornerRadius: 4), with: .color(CamelotColor.tint(key).opacity(0.28)))
        }
        if let structure = wave?.structure {
            let changes = Set(structure.changes)
            for phrase in structure.phrases {
                let x = w * phrase / length, strong = changes.contains(phrase)
                ctx.fill(Path(CGRect(x: x, y: 0, width: 1, height: h)), with: .color(Color.primary.opacity(strong ? 0.55 : 0.12)))
                if strong {
                    var cap = Path()
                    cap.move(to: CGPoint(x: x - 3, y: 0)); cap.addLine(to: CGPoint(x: x + 4, y: 0)); cap.addLine(to: CGPoint(x: x + 0.5, y: 5))
                    ctx.fill(cap, with: .color(.primary))
                }
            }
        }
        for cue in cues { ctx.fill(Path(CGRect(x: w * cue / length, y: 0, width: 2, height: h)), with: .color(.orange)) }
    }
}

/// A whole song's waveform. The drawing stays; only the lit part and the line move with the time.
private struct SongWave: View {
    let wave: Envelope?
    let duration: Double
    let key: CamelotKey?
    var cues: [Double] = []
    var mix: ClosedRange<Double>?
    var isDeck = false
    /// Nil when another song plays.
    let player: Monitor?

    var body: some View {
        ZStack {
            Canvas { ctx, size in WaveDrawing.marks(ctx, size: size, wave: wave, duration: duration, cues: cues, mix: mix, key: key) }
            bars.opacity(player == nil ? 1 : 0.4)
            if let player { bars.mask { Head(player: player, duration: duration, isMask: true) } }
            if let player { Head(player: player, duration: duration, isMask: false, onGlass: !isDeck) }
        }
    }

    private var bars: some View {
        Canvas { ctx, size in
            let middle = size.height / 2, bar = duration * 3 / Double(size.width)
            func time(_ x: CGFloat) -> Double { Double(x / size.width) * duration }
            if isDeck {
                WaveDrawing.deck(ctx, from: 0, to: size.width, middle: middle, reach: middle - 4, key: key) { WaveDrawing.sample(wave, at: time($0), over: bar, of: duration) }
            } else {
                WaveDrawing.bands(ctx, from: 0, to: size.width, middle: middle, reach: middle - 4, key: key) { WaveDrawing.bands(wave, at: time($0), over: bar) }
            }
        }
    }

    private struct Head: View {
        let player: Monitor
        let duration: Double
        let isMask: Bool
        var onGlass = false
        var body: some View {
            GeometryReader { proxy in
                let x = proxy.size.width * min(1, player.time / max(0.01, duration))
                if isMask { Rectangle().frame(width: x) }
                else {
                    // The primary color turns gray on the player's glass, so the line has the shade of the highs there.
                    Capsule().fill(onGlass ? CamelotColor.wave(player.track?.key)[2] : Color.primary).frame(width: 2).offset(x: max(0, x - 1)) // grid: ok the playhead follows the time
                }
            }.allowsHitTesting(false)
        }
    }
}

struct WaveStrip: View {
    let player: Monitor
    var height: CGFloat = 36
    var body: some View {
        GeometryReader { proxy in
            SongWave(wave: player.wave, duration: player.duration, key: player.track?.key, cues: player.track?.markers ?? [], player: player)
                .contentShape(.rect)
                .gesture(DragGesture(minimumDistance: 0).onChanged { player.seek($0.location.x / max(1, proxy.size.width) * player.duration) })
        }
        .frame(height: height)
        .help("Lines mark every 8 bars. A small arrow marks a clear change, like a drop or a break")
        .accessibilityElement()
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
            SongWave(wave: wave, duration: Double(track.durationSeconds), key: track.key, cues: track.markers, mix: mix, isDeck: true, player: playing ? model.player : nil)
                .contentShape(.rect)
                .onTapGesture { point in
                    let time = point.x / max(1, proxy.size.width) * Double(track.durationSeconds)
                    if playing { model.player.seek(time) } else { model.preview(track, at: time) }
                }
        }
        .frame(height: 64)
        .opacity(wave == nil ? 0.4 : 1)
        .help("Click to play from there. The shaded part is where the two tracks overlap")
        .accessibilityLabel("Waveform of \(track.title)")
    }
}

/// The blend up close: Deck A on top, Deck B below, and the bars they share lit from behind.
struct Lanes: View {
    @Environment(AppModel.self) private var model
    let a: Track
    let b: Track
    let blend: Blend
    let waveA: Envelope?
    let waveB: Envelope?

    var body: some View {
        let range = blend.closeUp
        GeometryReader { proxy in
            ZStack(alignment: .topLeading) {
                LaneDrawing(blend: blend, range: range, a: waveA, b: waveB, keyA: a.key, keyB: b.key)
                name("A", a, at: 0)
                name("B", b, at: proxy.size.height / 2)
                if let side = model.player.id == a.uuid ? Blend.Side.a : model.player.id == b.uuid ? .b : nil {
                    LaneHead(player: model.player, blend: blend, range: range, side: side)
                }
            }
            .contentShape(.rect)
            .onTapGesture { point in
                let place = range.lowerBound + point.x / max(1, proxy.size.width) * (range.upperBound - range.lowerBound)
                guard let hit = blend.hit(position: place, upper: point.y < proxy.size.height / 2) else { return }
                let song = hit.side == .a ? a : b
                if model.player.id == song.uuid { model.player.seek(hit.time) } else { model.preview(song, at: hit.time) }
            }
        }
        .frame(height: 200)
        .background(StudioStyle.track, in: .rect(cornerRadius: Space.md))
        .clipShape(.rect(cornerRadius: Space.md))
        .help("Click a song to play it from there. The lit part is where both play")
        .accessibilityElement()
        .accessibilityLabel("The blend from \(a.title) into \(b.title)")
    }

    private func name(_ deck: String, _ track: Track, at y: CGFloat) -> some View {
        HStack(spacing: Space.sm) {
            Text(deck).fontWeight(.bold)
            Text(track.title).lineLimit(1)
        }
        .font(.callout.weight(.medium)).padding(.horizontal, Space.sm).padding(.vertical, Space.xs)
        .frame(maxWidth: 280, alignment: .leading)
        .offset(x: Space.xs, y: y + Space.xs) // grid: ok each name sits in its half
        .allowsHitTesting(false)
    }
}

private struct LaneHead: View {
    let player: Monitor
    let blend: Blend
    let range: ClosedRange<Double>
    let side: Blend.Side
    var body: some View {
        GeometryReader { proxy in
            let place = (blend.position(side, at: player.time) - range.lowerBound) / (range.upperBound - range.lowerBound) // grid: ok places come from the time
            if (0...1).contains(place) {
                Capsule().fill(.primary).frame(width: 2).offset(x: proxy.size.width * place) // grid: ok the playhead follows the time
            }
        }.allowsHitTesting(false)
    }
}

private struct LaneDrawing: View {
    let blend: Blend
    let range: ClosedRange<Double>
    let a: Envelope?
    let b: Envelope?
    let keyA: CamelotKey?
    let keyB: CamelotKey?

    var body: some View {
        Canvas { ctx, size in
            let w = size.width, h = size.height, span = range.upperBound - range.lowerBound
            func x(_ seconds: Double) -> CGFloat { CGFloat((seconds / blend.total - range.lowerBound) / span) * w }
            let zone = CGRect(x: x(blend.start), y: 0, width: x(blend.start + blend.length) - x(blend.start), height: h)
            ctx.fill(Path(zone), with: .color(Light.zone))
            // A line for each quarter of the blend, across the whole picture.
            for step in -8...16 {
                ctx.fill(Path(CGRect(x: x(blend.start + blend.length * Double(step) / 4), y: 0, width: 1, height: h)), with: .color(.primary.opacity(step == 0 || step == 4 ? 0.3 : 0.07)))
            }
            for (side, wave, key, middle) in [(Blend.Side.a, a, keyA, h * 0.32), (.b, b, keyB, h * 0.82)] {
                WaveDrawing.deck(ctx, from: 0, to: w, middle: middle, reach: h * 0.16, key: key) { place in
                    let position = range.lowerBound + Double(place / w) * span
                    guard let time = blend.time(side, at: position) else { return nil }
                    return WaveDrawing.sample(wave, at: time, of: side == .a ? blend.aLength : blend.bLength) * blend.level(side, at: position)
                }
            }
        }
    }
}
