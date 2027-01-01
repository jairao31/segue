import Foundation

/// Where a track's phrases start, for the waveform and for planning a mix.
/// Dance music changes every 8 bars (32 beats), so once the beat is found, the phrase line that
/// falls on the most changes is the right one.
public struct TrackStructure: Equatable, Sendable {
    /// Seconds between two beats.
    public var beat: Double
    /// The first beat of every 8-bar phrase, in seconds.
    public var phrases: [Double]
    /// The phrases where the music clearly changes: a drop, a break, drums in or out.
    public var changes: [Double]
    /// A good place to bring the next track in: the last clear change that leaves room for a blend.
    public var mixOut: Double?
    /// The first phrase, where this track can start under another one.
    public var mixIn: Double?
    /// The places Segue suggests for hot cues.
    public var places: [CuePlace] = []

    public init(beat: Double, phrases: [Double], changes: [Double], mixOut: Double?, mixIn: Double?) {
        self.beat = beat; self.phrases = phrases; self.changes = changes; self.mixOut = mixOut; self.mixIn = mixIn
    }

    static let window = 1024, hop = 512
    static let beatsInPhrase = 32
    /// A kick shows in the levels this many steps after it starts. Measured against the beats of rekordbox in 90 songs.
    static let lag = 2.58

    /// The beat nearest to a moment.
    public func snap(_ time: Double) -> Double {
        guard beat > 0, let first = phrases.first else { return time }
        let place = first + ((time - first) / beat).rounded() * beat
        return place < 0 ? place + beat : place
    }

    /// `samples` is the whole track as mono audio at `rate`. Nil when there is no tempo or too little music.
    public static func find(_ samples: [Float], rate: Double, bpm: Double) -> TrackStructure? {
        let seconds = Double(samples.count) / rate
        guard (60...220).contains(bpm), seconds > 60 / (bpm) * Double(beatsInPhrase) * 3 else { return nil }
        let (bands, levels) = bandLevels(samples, rate: rate)
        let fps = rate / Double(hop)
        guard bands.count > 100, var tempo = refine(bands, fps: fps, bpm: bpm) else { return nil }
        let step = 60 / tempo.bpm * fps
        // Beat 0 is the first one in the song, and `bar` the first one that starts a bar.
        let parts = SongParts(sound: SongSound(levels: levels, samples: samples), step: step)
        let first = parts.firstBeat(near: BarFinder.firstBeat(bands, phase: tempo.phase, step: step) ?? tempo.phase)
        let songBars = parts.bars(from: first)
        tempo.phase = (first + lag).truncatingRemainder(dividingBy: step) - lag
        let bar = Int(((first - tempo.phase) / step).rounded()) % 4
        let count = Int((Double(bands.count) - tempo.phase) / step)
        guard count > beatsInPhrase * 2 else { return nil }

        // How each beat sounds: low, middle, and high level.
        let beats: [[Double]] = (0..<count).map { n in
            let a = max(0, Int(tempo.phase + Double(n) * step)), b = min(bands.count, max(a + 1, Int(tempo.phase + Double(n + 1) * step)))
            var sum = [0.0, 0, 0]
            for i in a..<b { for k in 0..<3 { sum[k] += bands[i][k] } }
            return sum.map { $0 / Double(b - a) }
        }
        // How much the four bars after a beat differ from the four bars before it.
        var running = [[0.0, 0, 0]]
        for beat in beats { running.append(zip(running[running.count - 1], beat).map(+)) }
        func mean(_ a: Int, _ b: Int) -> [Double] {
            let lo = max(0, a), hi = min(count, b)
            return hi > lo ? zip(running[hi], running[lo]).map { ($0 - $1) / Double(hi - lo) } : [0, 0, 0]
        }
        let novelty = (0..<count).map { beat in
            beat < 4 || beat > count - 4 ? 0 : zip(mean(beat - 16, beat), mean(beat, beat + 16)).reduce(0) { $0 + abs($1.0 - $1.1) }
        }
        let line = bar + songBars.line * 4

        func time(_ beat: Int) -> Double { (tempo.phase + lag + Double(beat) * step) / fps }
        let starts = Array(stride(from: line, to: count, by: beatsInPhrase))
        let typical = starts.map { novelty[$0] }.sorted()
        let least = max(0.35, typical[typical.count / 2] * 1.3)
        let strong = starts.filter { novelty[$0] >= least }
        // Leave at least one phrase after it to blend, and stay in the last part of the track.
        let late = strong.filter { time($0) > seconds * 0.55 && count - $0 >= 32 }
        let out = late.last ?? starts.last { count - $0 >= 64 }
        var found = TrackStructure(beat: 60 / tempo.bpm, phrases: starts.map(time), changes: strong.map(time),
                                   mixOut: out.map(time), mixIn: starts.first.map(time))
        found.places = parts.cues(songBars, from: first).map { CuePlace(kind: $0.kind, time: time(bar + $0.bar * 4)) }
        found.places = BeatDrift.settle(found.places, in: samples, rate: rate, beat: found.beat)
        return found
    }

    /// The level of the low, middle, and high part of the sound in each step, on a log scale. Then the same for the nine
    /// bands of `SongSound`.
    static func bandLevels(_ samples: [Float], rate: Double) -> (three: [[Double]], nine: [Float]) {
        let fft = FFT(size: window), hann = FFT.hann(window)
        let width = rate / Double(window)
        let low = max(2, Int(160 / width)), middle = Int(2_000 / width), high = min(window / 2, Int(9_000 / width))
        var re = [Float](repeating: 0, count: window), im = re
        var out: [[Double]] = [], nine: [Float] = []
        out.reserveCapacity(samples.count / hop); nine.reserveCapacity(samples.count / hop * SongSound.bands)
        let edges = SongSound.edges
        var start = 0
        while start + window <= samples.count {
            for i in 0..<window { re[i] = samples[start + i] * hann[i]; im[i] = 0 }
            fft.transform(re: &re, im: &im)
            var sum: (Float, Float, Float) = (0, 0, 0)
            for b in 1..<high {
                let power = re[b] * re[b] + im[b] * im[b]
                if b <= low { sum.0 += power } else if b <= middle { sum.1 += power } else { sum.2 += power }
            }
            out.append([sum.0, sum.1, sum.2].map { log10(1 + Double($0)) })
            for band in 0..<SongSound.bands {
                var power: Float = 0
                for b in edges[band]..<edges[band + 1] { power += re[b] * re[b] + im[b] * im[b] }
                nine.append(log10(1 + power))
            }
            start += hop
        }
        return (out, nine)
    }

    /// The exact tempo and the step of the first beat: the pair whose beats land on the most hits.
    static func refine(_ bands: [[Double]], fps: Double, bpm: Double) -> (bpm: Double, phase: Double)? {
        var hits = [Double](repeating: 0, count: bands.count)
        for i in 1..<bands.count {
            hits[i] = max(0, bands[i][0] - bands[i - 1][0]) * 2 + max(0, bands[i][1] - bands[i - 1][1]) * 0.5 + max(0, bands[i][2] - bands[i - 1][2]) * 0.5
        }
        guard hits.contains(where: { $0 > 0 }) else { return nil }
        func total(_ bpm: Double, _ phase: Double) -> Double {
            let step = 60 / bpm * fps
            var at = phase, sum = 0.0
            while at < Double(hits.count - 1) {
                let i = Int(at), f = at - Double(i)
                sum += hits[i] * (1 - f) + hits[i + 1] * f
                at += step
            }
            return sum
        }
        // A whole-number tempo is nearly always exact. Any other may be a little off, so try its neighbours.
        let tries = bpm == bpm.rounded() ? [bpm] : stride(from: -0.05, through: 0.05, by: 0.01).map { bpm + $0 }
        var best = (bpm: bpm, phase: 0.0, score: -1.0)
        for candidate in tries {
            let step = 60 / candidate * fps
            var phase = 0.0
            while phase < step {
                let score = total(candidate, phase)
                if score > best.score { best = (candidate, phase, score) }
                phase += 0.5
            }
        }
        return (best.bpm, best.phase)
    }
}
